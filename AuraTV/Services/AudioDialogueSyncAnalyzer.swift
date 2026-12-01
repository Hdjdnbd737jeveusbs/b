import Foundation
import AVFoundation
#if canImport(AetherEngine)
import AetherEngine
#endif

// MARK: - Live Audio Dialogue VAD & Cross-Correlation Analyzer (Off-MainActor)

struct AudioRMSBin: Sendable, Hashable {
    let startTime: Double
    let rmsDB: Double
    let segmentID: Int

    static let duration: Double = 0.05 // 50ms bins
}

struct AudioDialogueSyncAnalyzer: Sendable {

    struct AlignmentResult: Sendable {
        let offset: Double
        let confidence: Double
        let speechSeconds: Double
        let analyzedSeconds: Double
    }

    static let minimumAnalyzedDuration: Double = 14.0 // >= 280 bins @ 50ms
    static let minimumSpeechDuration: Double = 3.0    // >= 60 speech bins @ 50ms
    static let maximumCaptureTimeout: TimeInterval = 20.0
    static let maxLagSeconds: Double = 30.0

    #if canImport(AetherEngine)
    /// Consumes decoded mono 48kHz PCM buffers from `AetherEngine.installAudioTap(channels: .dialogue)`
    /// completely off `@MainActor`, detects adaptive speech activity, and correlates against `targetCues`.
    /// Calls `stopTap()` in all exit paths (success, timeout, cancellation).
    static func collectAndAlign(
        stream: AsyncStream<AudioTapBuffer>,
        targetCues: [AuraSubtitleCue],
        playbackLatencySeconds: Double = 0.0,
        stopTap: @MainActor @Sendable @escaping () -> Void
    ) async -> AlignmentResult? {
        let cuesSnapshot = targetCues
        let task = Task.detached(priority: .userInitiated) { () -> AlignmentResult? in
            let deadline = Date().addingTimeInterval(maximumCaptureTimeout)
            var bins: [AudioRMSBin] = []
            bins.reserveCapacity(640)

            var accumulator = SampleAccumulator()
            var nextCorrelationAt = Date().addingTimeInterval(minimumAnalyzedDuration)

            let collector = Task.detached(priority: .userInitiated) { () -> AlignmentResult? in
                for await tapBuffer in stream {
                    if Task.isCancelled || Date() >= deadline { break }

                    extractBins(from: tapBuffer, accumulator: &accumulator, into: &bins)
                    if bins.count > 700 {
                        bins.removeFirst(bins.count - 700)
                    }

                    let analyzedSeconds = Double(bins.count) * AudioRMSBin.duration
                    let now = Date()
                    if analyzedSeconds >= minimumAnalyzedDuration && now >= nextCorrelationAt {
                        nextCorrelationAt = now.addingTimeInterval(2.0)
                        if let result = correlate(
                            bins: bins,
                            targetCues: cuesSnapshot,
                            playbackLatencySeconds: playbackLatencySeconds
                        ) {
                            return result
                        }
                    }
                }
                guard !Task.isCancelled else { return nil }
                return correlate(
                    bins: bins,
                    targetCues: cuesSnapshot,
                    playbackLatencySeconds: playbackLatencySeconds
                )
            }

            let timeoutWatchdog = Task.detached(priority: .utility) {
                while !Task.isCancelled && Date() < deadline {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
                await stopTap()
            }

            let result = await collector.value
            timeoutWatchdog.cancel()
            await stopTap()
            return result
        }

        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private static func extractBins(
        from tapBuffer: AudioTapBuffer,
        accumulator: inout SampleAccumulator,
        into outBins: inout [AudioRMSBin]
    ) {
        let pcm = tapBuffer.buffer
        let frameLength = Int(pcm.frameLength)
        guard frameLength > 0, let channelData = pcm.floatChannelData?[0] else { return }

        let sampleRate = pcm.format.sampleRate > 0 ? pcm.format.sampleRate : 48_000.0
        let samplesPerBin = max(1, Int((sampleRate * AudioRMSBin.duration).rounded()))

        if tapBuffer.discontinuity || !accumulator.isContiguous(nextStartTime: tapBuffer.sourceTime) {
            accumulator.resetSegment(startTime: tapBuffer.sourceTime)
        }

        var idx = 0
        while idx < frameLength {
            let needed = samplesPerBin - accumulator.count
            let take = min(needed, frameLength - idx)
            var sumSq = 0.0
            for j in idx..<(idx + take) {
                let s = Double(channelData[j])
                sumSq += s * s
            }
            accumulator.append(sumSquares: sumSq, count: take, sampleRate: sampleRate)
            idx += take

            if accumulator.count >= samplesPerBin {
                outBins.append(accumulator.emitBin())
            }
        }
    }
    #endif

    private struct SampleAccumulator: Sendable {
        var segmentID: Int = 0
        var sumSquares: Double = 0
        var count: Int = 0
        var binStartTime: Double = 0
        var expectedNextTime: Double?

        func isContiguous(nextStartTime: Double) -> Bool {
            guard let expectedNextTime else { return true }
            return abs(nextStartTime - expectedNextTime) <= 0.12
        }

        mutating func resetSegment(startTime: Double) {
            segmentID += 1
            sumSquares = 0
            count = 0
            binStartTime = startTime
            expectedNextTime = startTime
        }

        mutating func append(sumSquares delta: Double, count n: Int, sampleRate: Double) {
            if count == 0 && expectedNextTime == nil {
                binStartTime = 0
            }
            self.sumSquares += delta
            self.count += n
            let addedTime = Double(n) / sampleRate
            self.expectedNextTime = (self.expectedNextTime ?? binStartTime) + addedTime
        }

        mutating func emitBin() -> AudioRMSBin {
            let meanSq = sumSquares / Double(max(1, count))
            let rms = sqrt(max(0.0, meanSq))
            let rmsDB = 20.0 * log10(max(rms, 1e-7))
            let bin = AudioRMSBin(startTime: binStartTime, rmsDB: rmsDB, segmentID: segmentID)
            binStartTime = expectedNextTime ?? (binStartTime + AudioRMSBin.duration)
            sumSquares = 0
            count = 0
            return bin
        }
    }

    // MARK: - Adaptive 50ms Speech Envelope & Cross-Correlation (Test-Ready)

    /// Builds adaptive dual-threshold hysteresis speech activity flags (`true` = dialogue speech)
    /// using a 20th-percentile noise floor so soft speech onsets are preserved accurately.
    static func detectSpeechFlags(in bins: [AudioRMSBin]) -> [Bool]? {
        let totalDuration = Double(bins.count) * AudioRMSBin.duration
        guard totalDuration >= minimumAnalyzedDuration, bins.count >= 280 else { return nil }

        let sortedDB = bins.map(\.rmsDB).sorted()
        let p20 = sortedDB[Int(Double(sortedDB.count - 1) * 0.20)]
        let p90 = sortedDB[Int(Double(sortedDB.count - 1) * 0.90)]

        // Reject silent or flat-noise audio with insufficient speech dynamic range
        guard p90 > -62.0, (p90 - p20) >= 5.0 else { return nil }

        let dynamicRange = p90 - p20
        let enterThreshold = p20 + max(6.0, min(13.0, dynamicRange * 0.34))
        let sustainThreshold = p20 + max(3.5, min(8.5, dynamicRange * 0.20))

        var rawSpeech = bins.map { $0.rmsDB >= enterThreshold }

        // Hysteresis onset/offset extension: capture soft consonants leading into or trailing peaks
        let anchored = rawSpeech
        for i in 0..<bins.count where anchored[i] {
            var b = i - 1
            var steps = 0
            while b >= 0 && steps < 7 && isContiguous(bins[b], next: bins[b + 1]) {
                if bins[b].rmsDB >= sustainThreshold {
                    rawSpeech[b] = true
                    b -= 1
                    steps += 1
                } else {
                    break
                }
            }

            var f = i + 1
            steps = 0
            while f < bins.count && steps < 8 && isContiguous(bins[f - 1], next: bins[f]) {
                if bins[f].rmsDB >= sustainThreshold {
                    rawSpeech[f] = true
                    f += 1
                    steps += 1
                } else {
                    break
                }
            }
        }

        // Fill isolated 1-bin gaps within contiguous segments
        var smoothed = rawSpeech
        for i in 1..<(bins.count - 1) {
            guard isContiguous(bins[i - 1], next: bins[i]),
                  isContiguous(bins[i], next: bins[i + 1]) else { continue }
            if rawSpeech[i - 1] && rawSpeech[i + 1] && !rawSpeech[i] {
                smoothed[i] = true
            }
        }

        // Prune brief (< 150ms / < 3 bins) impulsive transient clicks
        var idx = 0
        while idx < smoothed.count {
            if !smoothed[idx] {
                idx += 1
                continue
            }
            var end = idx + 1
            while end < smoothed.count && smoothed[end] && isContiguous(bins[end - 1], next: bins[end]) {
                end += 1
            }
            if (end - idx) < 3 {
                for j in idx..<end { smoothed[j] = false }
            }
            idx = end
        }
        rawSpeech = smoothed

        let speechBins = rawSpeech.reduce(0) { $0 + ($1 ? 1 : 0) }
        guard Double(speechBins) * AudioRMSBin.duration >= minimumSpeechDuration else {
            return nil
        }
        return rawSpeech
    }

    private static func isContiguous(_ prev: AudioRMSBin, next: AudioRMSBin) -> Bool {
        prev.segmentID == next.segmentID
            && abs((next.startTime - prev.startTime) - AudioRMSBin.duration) < 0.03
    }

    private static func extractSpeechOnsets(in bins: [AudioRMSBin], flags: [Bool]) -> [Double] {
        var onsets: [Double] = []
        for i in 0..<bins.count where flags[i] {
            let precededBySpeech = i > 0 && flags[i - 1] && isContiguous(bins[i - 1], next: bins[i])
            if !precededBySpeech {
                onsets.append(bins[i].startTime)
            }
        }
        return onsets
    }

    /// Correlates 50ms dialogue audio bins against `targetCues` across `[-30s, +30s]`
    /// (coarse 0.10s, fine 0.025s, Dice + silence-to-speech onset alignment + optional latency compensation).
    /// Returns `nil` when noise is flat, fewer than 3 dialogue clusters exist, or peak is ambiguous.
    static func correlate(
        bins: [AudioRMSBin],
        targetCues: [AuraSubtitleCue],
        playbackLatencySeconds: Double = 0.0
    ) -> AlignmentResult? {
        let sortedBins = bins.sorted { $0.startTime < $1.startTime }
        guard let speechFlags = detectSpeechFlags(in: sortedBins),
              let firstAudio = sortedBins.first?.startTime,
              let lastAudioStart = sortedBins.last?.startTime else {
            return nil
        }

        let speechOnsets = extractSpeechOnsets(in: sortedBins, flags: speechFlags)
        guard speechOnsets.count >= 3 else { return nil }

        let speechCount = speechFlags.reduce(0) { $0 + ($1 ? 1 : 0) }
        let lastAudioEnd = lastAudioStart + AudioRMSBin.duration

        let spokenCues = targetCues.filter { SubtitleSyncEngine.isSpokenDialogueText($0.text) }
        let usableCues = spokenCues.count >= 6 ? spokenCues : targetCues

        // Extract relevant sorted cue intervals around audio window
        let intervals = usableCues
            .compactMap { cue -> SubtitleTimeInterval? in
                guard cue.startTime.isFinite, cue.endTime.isFinite,
                      cue.endTime > cue.startTime,
                      cue.endTime >= firstAudio - maxLagSeconds - 2.0,
                      cue.startTime <= lastAudioEnd + maxLagSeconds + 2.0 else {
                    return nil
                }
                return SubtitleTimeInterval(startTime: cue.startTime, endTime: cue.endTime)
            }
            .sorted { $0.startTime < $1.startTime }

        guard !intervals.isEmpty else { return nil }

        // Stage 1: Coarse scan across [-30.0s, +30.0s] at 0.10s (100ms) step
        var coarseScores: [(offset: Double, score: Double)] = []
        coarseScores.reserveCapacity(601)

        var lag = -maxLagSeconds
        while lag <= maxLagSeconds + 0.001 {
            let s = scoreLag(
                offset: lag,
                bins: sortedBins,
                speechFlags: speechFlags,
                speechCount: speechCount,
                speechOnsets: speechOnsets,
                intervals: intervals
            )
            coarseScores.append((offset: lag, score: s))
            lag += 0.10
        }

        // Top 6 separated coarse peaks (>= 1.0s apart)
        let sortedPeaks = coarseScores.sorted { $0.score > $1.score }
        var topPeaks: [Double] = []
        for entry in sortedPeaks where entry.score > 0 {
            if topPeaks.allSatisfy({ abs($0 - entry.offset) >= 1.0 }) {
                topPeaks.append(entry.offset)
                if topPeaks.count >= 6 { break }
            }
        }
        guard !topPeaks.isEmpty else { return nil }

        // Stage 2: Fine 0.025s (25ms) scan over ±0.50s around top coarse peaks
        var fineCandidates: [(offset: Double, score: Double)] = []
        for peak in topPeaks {
            var localBestOffset = peak
            var localBestScore = -1.0
            var candidate = max(-maxLagSeconds, peak - 0.50)
            let upper = min(maxLagSeconds, peak + 0.50)
            while candidate <= upper + 0.0005 {
                let s = scoreLag(
                    offset: candidate,
                    bins: sortedBins,
                    speechFlags: speechFlags,
                    speechCount: speechCount,
                    speechOnsets: speechOnsets,
                    intervals: intervals
                )
                if s > localBestScore {
                    localBestScore = s
                    localBestOffset = candidate
                }
                candidate += 0.025
            }
            let rounded = (localBestOffset * 100.0).rounded() / 100.0
            let normalized = abs(rounded) < 0.005 ? 0.0 : rounded
            fineCandidates.append((offset: normalized, score: localBestScore))
        }

        guard let best = fineCandidates.max(by: { $0.score < $1.score }),
              best.score >= 0.34 else {
            return nil
        }

        // Confidence check: best peak must meaningfully beat every distant peak (> 1.5s away)
        let distantCoarseMax = coarseScores
            .filter { abs($0.offset - best.offset) > 1.5 }
            .map(\.score)
            .max() ?? 0.0
        let distantFineMax = fineCandidates
            .filter { abs($0.offset - best.offset) > 1.5 }
            .map(\.score)
            .max() ?? 0.0
        let secondDistantScore = max(distantCoarseMax, distantFineMax)

        guard (best.score - secondDistantScore) >= 0.08,
              best.score >= secondDistantScore * 1.18 else {
            return nil
        }

        let safeLatency = playbackLatencySeconds.isFinite ? max(-1.5, min(1.5, playbackLatencySeconds)) : 0.0
        let compensated = ((best.offset + safeLatency) * 100.0).rounded() / 100.0
        let finalOffset = abs(compensated) < 0.005 ? 0.0 : compensated

        return AlignmentResult(
            offset: finalOffset,
            confidence: best.score,
            speechSeconds: Double(speechCount) * AudioRMSBin.duration,
            analyzedSeconds: Double(sortedBins.count) * AudioRMSBin.duration
        )
    }

    /// Evaluates Dice overlap (62%) + silence-to-speech onset alignment (38%) against target cues
    /// shifted by `offset = referenceTime - targetTime`.
    private static func scoreLag(
        offset: Double,
        bins: [AudioRMSBin],
        speechFlags: [Bool],
        speechCount: Int,
        speechOnsets: [Double],
        intervals: [SubtitleTimeInterval]
    ) -> Double {
        let edgeTolerance = 0.12
        var ptr = 0
        var weightedHits = 0.0
        var subActiveStrictCount = 0

        for i in 0..<bins.count {
            let tMid = bins[i].startTime + (AudioRMSBin.duration * 0.5)
            let targetTime = tMid - offset

            while ptr < intervals.count && intervals[ptr].endTime + edgeTolerance < targetTime {
                ptr += 1
            }

            var inStrictCue = false
            var inEdgeBand = false
            var k = ptr
            while k < intervals.count && intervals[k].startTime - edgeTolerance <= targetTime {
                let c = intervals[k]
                if targetTime >= c.startTime && targetTime <= c.endTime {
                    inStrictCue = true
                    break
                } else if targetTime >= c.startTime - edgeTolerance && targetTime <= c.endTime + edgeTolerance {
                    inEdgeBand = true
                }
                k += 1
            }

            if inStrictCue {
                subActiveStrictCount += 1
                if speechFlags[i] {
                    weightedHits += 1.0
                }
            } else if inEdgeBand && speechFlags[i] {
                weightedHits += 0.65
            }
        }

        guard subActiveStrictCount >= 12 else { return 0.0 }
        let diceScore = (2.0 * weightedHits) / Double(speechCount + subActiveStrictCount)

        // Silence -> Speech onset correlation against cue start edges within ±0.30s
        let onsetTolerance = 0.30
        let firstAudioTime = (bins.first?.startTime ?? 0) - 0.5
        let lastAudioTime = (bins.last?.startTime ?? 0) + AudioRMSBin.duration + 0.5
        var activeCueCount = 0
        var onsetScoreSum = 0.0
        var onsetMatchCount = 0

        for interval in intervals {
            let expectedStart = interval.startTime + offset
            guard expectedStart >= firstAudioTime && expectedStart <= lastAudioTime else { continue }
            activeCueCount += 1
            var bestErr = onsetTolerance + 1.0
            for onset in speechOnsets {
                let err = abs(onset - expectedStart)
                if err < bestErr { bestErr = err }
            }
            if bestErr <= onsetTolerance {
                onsetMatchCount += 1
                onsetScoreSum += (1.0 - bestErr / onsetTolerance)
            }
        }

        let avgOnsetScore = activeCueCount > 0 ? (onsetScoreSum / Double(activeCueCount)) : 0.0
        if activeCueCount >= 3 && onsetMatchCount == 0 && diceScore < 0.45 {
            return diceScore * 0.5
        }
        return (0.62 * diceScore) + (0.38 * avgOnsetScore)
    }
}
