import Foundation
import AVFoundation
import os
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

    private enum TimedCollectionRaceEvent<Result: Sendable>: Sendable {
        case finished(Result?)
        case timedOut
    }

    /// Structured off-MainActor timed collector helper.
    /// Ensures `stopTap()` runs deterministically at most once across completion, timeout, and parent cancellation.
    static func runTimedTapCollection<Result: Sendable>(
        timeout: TimeInterval = maximumCaptureTimeout,
        stopTap: @MainActor @Sendable @escaping () -> Void,
        collect: @Sendable @escaping () async -> Result?
    ) async -> Result? {
        let didStopLock = OSAllocatedUnfairLock(initialState: false)
        let stopTapOnce: @Sendable () async -> Void = {
            let shouldStop = didStopLock.withLock { didStop -> Bool in
                guard !didStop else { return false }
                didStop = true
                return true
            }
            if shouldStop {
                await stopTap()
            }
        }

        return await withTaskCancellationHandler {
            let result = await withTaskGroup(of: TimedCollectionRaceEvent<Result>.self) { group in
                group.addTask {
                    let value = await collect()
                    return .finished(value)
                }

                group.addTask {
                    let sleepNs = UInt64(max(0.01, timeout) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: sleepNs)
                    if !Task.isCancelled {
                        await stopTapOnce()
                    }
                    return .timedOut
                }

                var finalResult: Result? = nil
                while let event = await group.next() {
                    switch event {
                    case .finished(let value):
                        finalResult = value
                        group.cancelAll()
                        return finalResult
                    case .timedOut:
                        break
                    }
                }
                return finalResult
            }

            await stopTapOnce()
            return Task.isCancelled ? nil : result
        } onCancel: {
            let shouldStop = didStopLock.withLock { didStop -> Bool in
                guard !didStop else { return false }
                didStop = true
                return true
            }
            if shouldStop {
                Task { @MainActor in
                    stopTap()
                }
            }
        }
    }

    #if canImport(AetherEngine)
    /// Consumes decoded mono 48kHz PCM buffers from `AetherEngine.installAudioTap(channels: .dialogue)`
    /// completely off `@MainActor`, detects adaptive speech activity, and correlates against `targetCues`.
    /// Calls `stopTap()` once in all exit paths (success, timeout, cancellation).
    static func collectAndAlign(
        stream: AsyncStream<AudioTapBuffer>,
        targetCues: [AuraSubtitleCue],
        timeout: TimeInterval = maximumCaptureTimeout,
        stopTap: @MainActor @Sendable @escaping () -> Void
    ) async -> AlignmentResult? {
        let cuesSnapshot = targetCues
        let deadline = Date().addingTimeInterval(timeout)

        return await runTimedTapCollection(timeout: timeout, stopTap: stopTap) {
            var bins: [AudioRMSBin] = []
            bins.reserveCapacity(640)

            var accumulator = SampleAccumulator()
            var nextCorrelationAt = Date().addingTimeInterval(minimumAnalyzedDuration)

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
                    if let result = correlate(bins: bins, targetCues: cuesSnapshot) {
                        return result
                    }
                }
            }
            guard !Task.isCancelled else { return nil }
            return correlate(bins: bins, targetCues: cuesSnapshot)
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

    /// Builds adaptive speech activity flags (`true` = dialogue speech) using a 25th-percentile noise floor.
    static func detectSpeechFlags(in bins: [AudioRMSBin]) -> [Bool]? {
        let totalDuration = Double(bins.count) * AudioRMSBin.duration
        guard totalDuration >= minimumAnalyzedDuration, bins.count >= 280 else { return nil }

        let sortedDB = bins.map(\.rmsDB).sorted()
        let p25 = sortedDB[Int(Double(sortedDB.count - 1) * 0.25)]
        let p90 = sortedDB[Int(Double(sortedDB.count - 1) * 0.90)]

        // Reject silent or flat-noise audio with insufficient speech dynamic range
        guard p90 > -62.0, (p90 - p25) >= 5.0 else { return nil }

        let margin = max(6.5, min(14.0, (p90 - p25) * 0.38))
        let threshold = p25 + margin

        var rawSpeech = bins.map { $0.rmsDB >= threshold }

        // Morphological 50ms smoothing within contiguous segments
        var smoothed = rawSpeech
        for i in 1..<(bins.count - 1) {
            let sameSegment = bins[i - 1].segmentID == bins[i].segmentID
                && bins[i + 1].segmentID == bins[i].segmentID
                && abs(bins[i].startTime - bins[i - 1].startTime - AudioRMSBin.duration) < 0.03
                && abs(bins[i + 1].startTime - bins[i].startTime - AudioRMSBin.duration) < 0.03
            guard sameSegment else { continue }
            if rawSpeech[i - 1] && rawSpeech[i + 1] && !rawSpeech[i] {
                smoothed[i] = true
            } else if !rawSpeech[i - 1] && !rawSpeech[i + 1] && rawSpeech[i] {
                smoothed[i] = false
            }
        }
        rawSpeech = smoothed

        let speechBins = rawSpeech.reduce(0) { $0 + ($1 ? 1 : 0) }
        guard Double(speechBins) * AudioRMSBin.duration >= minimumSpeechDuration else {
            return nil
        }
        return rawSpeech
    }

    /// Correlates 50ms dialogue audio bins against `targetCues` across `[-30s, +30s]`
    /// (coarse 0.25s, fine 0.05s, ±0.15s edge tolerance).
    /// Returns `nil` when noise is flat or correlation peak is ambiguous across distant lags (> 1.5s apart).
    static func correlate(
        bins: [AudioRMSBin],
        targetCues: [AuraSubtitleCue]
    ) -> AlignmentResult? {
        let sortedBins = bins.sorted { $0.startTime < $1.startTime }
        guard let speechFlags = detectSpeechFlags(in: sortedBins),
              let firstAudio = sortedBins.first?.startTime,
              let lastAudioStart = sortedBins.last?.startTime else {
            return nil
        }

        let speechCount = speechFlags.reduce(0) { $0 + ($1 ? 1 : 0) }
        let lastAudioEnd = lastAudioStart + AudioRMSBin.duration

        // Extract relevant sorted cue intervals around audio window
        let intervals = targetCues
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

        // Stage 1: Coarse scan across [-30.0s, +30.0s] at 0.25s step
        var coarseScores: [(offset: Double, score: Double)] = []
        coarseScores.reserveCapacity(241)

        var lag = -maxLagSeconds
        while lag <= maxLagSeconds + 0.001 {
            let s = scoreLag(
                offset: lag,
                bins: sortedBins,
                speechFlags: speechFlags,
                speechCount: speechCount,
                intervals: intervals
            )
            coarseScores.append((offset: lag, score: s))
            lag += 0.25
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

        // Stage 2: Fine 0.05s scan over ±0.50s around top coarse peaks
        var fineCandidates: [(offset: Double, score: Double)] = []
        for peak in topPeaks {
            var localBestOffset = peak
            var localBestScore = -1.0
            var candidate = max(-maxLagSeconds, peak - 0.50)
            let upper = min(maxLagSeconds, peak + 0.50)
            while candidate <= upper + 0.001 {
                let s = scoreLag(
                    offset: candidate,
                    bins: sortedBins,
                    speechFlags: speechFlags,
                    speechCount: speechCount,
                    intervals: intervals
                )
                if s > localBestScore {
                    localBestScore = s
                    localBestOffset = candidate
                }
                candidate += 0.05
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

        return AlignmentResult(
            offset: best.offset,
            confidence: best.score,
            speechSeconds: Double(speechCount) * AudioRMSBin.duration,
            analyzedSeconds: Double(sortedBins.count) * AudioRMSBin.duration
        )
    }

    /// Evaluates Dice overlap of audio speech bins against target cues shifted by `offset = referenceTime - targetTime`,
    /// giving full credit inside cue bounds and 0.70 weight within ±0.15s boundary tolerance.
    private static func scoreLag(
        offset: Double,
        bins: [AudioRMSBin],
        speechFlags: [Bool],
        speechCount: Int,
        intervals: [SubtitleTimeInterval]
    ) -> Double {
        let edgeTolerance = 0.15
        var ptr = 0
        var weightedHits = 0.0
        var subActiveStrictCount = 0

        for i in 0..<bins.count {
            let tMid = bins[i].startTime + (AudioRMSBin.duration * 0.5)
            // Target time corresponding to video playback `tMid` under `manualOffset = offset`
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
                weightedHits += 0.70
            }
        }

        guard subActiveStrictCount >= 12 else { return 0.0 }
        return (2.0 * weightedHits) / Double(speechCount + subActiveStrictCount)
    }
}
