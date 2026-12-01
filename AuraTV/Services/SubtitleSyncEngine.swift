import Foundation

// MARK: - Subtitle Sync & Alignment Engine

struct SubtitleSyncEngine: Sendable {

    enum SyncSourceKind: String, Sendable {
        case embeddedText = "Embedded Track"
        case embeddedBitmap = "Embedded PGS"
        case audioDialogue = "Audio Dialogue"
        case externalEnglish = "English Reference"
    }

    struct AlignmentResult: Sendable {
        let offset: Double
        let confidence: Double
        let matchedCueCount: Int
    }

    private struct TimingCue: Sendable {
        let start: Double
        let end: Double

        var duration: Double { max(0.05, end - start) }
        var mid: Double { 0.5 * (start + end) }
    }

    /// Manually shift subtitles earlier (negative) or later (positive), rounded to 0.01s
    static func adjustOffset(current: Double, delta: Double) -> Double {
        let next = current + delta
        let clamped = max(-180.0, min(180.0, next))
        let rounded = (clamped * 100.0).rounded() / 100.0
        return abs(rounded) < 0.005 ? 0.0 : rounded
    }

    /// Reset subtitle offset back to original track timestamps
    static func resetOffset() -> Double {
        return 0.0
    }

    /// Returns `false` for non-dialogue cues such as musical lyrics (`♪`/`♫`), pure SDH
    /// stage-direction cues (`[applause]`, `(sighs)`), and translator/release watermarks.
    static func isSpokenDialogueText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        if trimmed.contains("♪") || trimmed.contains("♫") {
            return false
        }

        let lower = trimmed.lowercased()
        let watermarkTokens = [
            "subscene", "opensubtitles", "www.", "http://", "https://",
            "translated by", "synced by", "resync", "ترجمة", "تعديل", "مزامنة"
        ]
        if watermarkTokens.contains(where: { lower.contains($0) }) {
            return false
        }

        // Reject pure single-line stage directions like "[Door slams]" or "(music playing)"
        if !trimmed.contains("\n") {
            let isSquareSDH = trimmed.hasPrefix("[") && trimmed.hasSuffix("]")
            let isParenSDH = trimmed.hasPrefix("(") && trimmed.hasSuffix(")")
            if isSquareSDH || isParenSDH {
                return false
            }
        }

        return true
    }

    /// Language-independent dialogue timing alignment.
    /// Signed offset convention verified against renderer (`adjustedTime = playbackTime - manualOffset`):
    /// `offset = referenceTime - targetTime`.
    /// Example: reference speech at 100.0s, early target cue at 97.0s -> offset = +3.0s.
    static func calculateAutoSyncOffset(
        targetCues: [AuraSubtitleCue],
        referenceCues: [AuraSubtitleCue],
        anchorPlaybackTime: Double? = nil
    ) -> Double? {
        calculateAlignmentResult(
            targetCues: targetCues,
            referenceCues: referenceCues,
            anchorPlaybackTime: anchorPlaybackTime
        )?.offset
    }

    /// Aligns target subtitle cues against reference cue objects.
    static func calculateAlignmentResult(
        targetCues: [AuraSubtitleCue],
        referenceCues: [AuraSubtitleCue],
        anchorPlaybackTime: Double? = nil
    ) -> AlignmentResult? {
        let spokenRef = referenceCues.filter { isSpokenDialogueText($0.text) }
        let usableRef = spokenRef.count >= 6 ? spokenRef : referenceCues
        let refIntervals = usableRef.map {
            SubtitleTimeInterval(startTime: $0.startTime, endTime: $0.endTime)
        }
        return calculateAlignmentResult(
            targetCues: targetCues,
            referenceIntervals: refIntervals,
            anchorPlaybackTime: anchorPlaybackTime
        )
    }

    /// Aligns target subtitle cues against pure timing intervals (including PGS/VobSub/DVB bitmap cues).
    /// Supports both full-file references and short rolling windows around `anchorPlaybackTime`.
    static func calculateAlignmentResult(
        targetCues: [AuraSubtitleCue],
        referenceIntervals: [SubtitleTimeInterval],
        anchorPlaybackTime: Double? = nil
    ) -> AlignmentResult? {
        let spokenTarget = targetCues.filter { isSpokenDialogueText($0.text) }
        let usableTarget = spokenTarget.count >= 6 ? spokenTarget : targetCues
        let target = normalizeTimingCues(usableTarget.map { SubtitleTimeInterval(startTime: $0.startTime, endTime: $0.endTime) })
        let reference = normalizeTimingCues(referenceIntervals)

        guard target.count >= 6, reference.count >= 6 else { return nil }

        let maxOffset = 180.0

        // When reference intervals form a rolling window (much shorter than the target file or focused around playback),
        // restrict target candidates to [minRefStart - maxOffset - margin, maxRefEnd + maxOffset + margin] so sampling
        // concentrates cleanly on the overlapping region rather than spreading samples across unbuffered hours.
        let targetSpan = (target.last?.end ?? 0) - (target.first?.start ?? 0)
        let refMin = reference.first?.start ?? 0
        let refMax = reference.last?.end ?? 0
        let refSpan = refMax - refMin
        let isRollingReference = (reference.count < 48) || (targetSpan > 120 && refSpan < targetSpan * 0.45)

        if isRollingReference {
            let windowLow = refMin - maxOffset - 10.0
            let windowHigh = refMax + maxOffset + 10.0
            let windowedTarget = target.filter { $0.end >= windowLow && $0.start <= windowHigh }
            if windowedTarget.count >= 6,
               let rollingResult = findBestAlignment(target: windowedTarget, reference: reference, maxOffset: maxOffset) {
                return rollingResult
            }
        }

        // Full-timeline alignment across +/- 180s window
        if let global = findBestAlignment(target: target, reference: reference, maxOffset: maxOffset) {
            return global
        }

        // Local anchor fallback for linear FPS drift or spliced cuts
        if let anchor = anchorPlaybackTime, anchor > 20 {
            let localTarget = target.filter { abs($0.start - anchor) <= 600.0 }
            let localReference = reference.filter { abs($0.start - anchor) <= 800.0 }
            if localTarget.count >= 6, localReference.count >= 6 {
                return findBestAlignment(target: localTarget, reference: localReference, maxOffset: maxOffset)
            }
        }

        return nil
    }

    private static func normalizeTimingCues(_ intervals: [SubtitleTimeInterval]) -> [TimingCue] {
        var result: [TimingCue] = []
        result.reserveCapacity(intervals.count)
        for item in intervals {
            let start = item.startTime
            let end = item.endTime
            let duration = end - start
            guard start.isFinite, end.isFinite, start >= 0, duration >= 0.20, duration <= 14.0 else { continue }
            result.append(TimingCue(start: start, end: end))
        }
        result.sort { $0.start < $1.start }
        return result
    }

    private static func findBestAlignment(
        target: [TimingCue],
        reference: [TimingCue],
        maxOffset: Double
    ) -> AlignmentResult? {
        let sampleTarget = sampleEvenly(target, maxCount: 900)
        guard !sampleTarget.isEmpty else { return nil }

        // Stage 1: Coarse histogram voting (0.10s bins across [-maxOffset, +maxOffset])
        // delta = r.start - t.start === referenceTime - targetTime
        let coarseBinSize = 0.10
        let binCount = Int((maxOffset * 2.0 / coarseBinSize).rounded()) + 1
        var histogram = [Double](repeating: 0, count: binCount)

        for t in sampleTarget {
            let minRefStart = t.start - maxOffset - coarseBinSize
            let maxRefStart = t.start + maxOffset + coarseBinSize
            var j = lowerBound(in: reference, startAtOrAfter: minRefStart)

            while j < reference.count && reference[j].start <= maxRefStart {
                let r = reference[j]
                let delta = r.start - t.start
                if abs(delta) <= maxOffset {
                    let durRatio = min(t.duration, r.duration) / max(t.duration, r.duration)
                    let weight = 0.35 + 0.65 * durRatio

                    let exactBin = (delta + maxOffset) / coarseBinSize
                    let bin = Int(exactBin.rounded())
                    if bin >= 0 && bin < binCount {
                        histogram[bin] += weight
                        if bin > 0 { histogram[bin - 1] += weight * 0.45 }
                        if bin + 1 < binCount { histogram[bin + 1] += weight * 0.45 }
                    }
                }
                j += 1
            }
        }

        // Extract top 8 separated coarse peaks (>= 1.2s apart)
        let sortedBins = histogram.indices.sorted { histogram[$0] > histogram[$1] }
        var coarsePeaks: [Double] = []
        for idx in sortedBins {
            guard histogram[idx] > 0 else { break }
            let candidate = (Double(idx) * coarseBinSize) - maxOffset
            if coarsePeaks.allSatisfy({ abs($0 - candidate) >= 1.2 }) {
                coarsePeaks.append(candidate)
                if coarsePeaks.count >= 8 { break }
            }
        }
        guard !coarsePeaks.isEmpty else { return nil }

        // Stage 2: Fine 0.025s (25ms) onset kernel sweep around top coarse peaks
        var fineCandidates: [Double] = []
        let kernelHalfWidth = 0.35
        for peak in coarsePeaks {
            var bestLocalScore = -1.0
            var bestLocalOffset = peak
            var offset = peak - 0.65
            let limit = peak + 0.65
            while offset <= limit + 0.0005 {
                var score = 0.0
                for t in sampleTarget {
                    let expectedStart = t.start + offset
                    var j = lowerBound(in: reference, startAtOrAfter: expectedStart - kernelHalfWidth)
                    while j < reference.count && reference[j].start <= expectedStart + kernelHalfWidth {
                        let err = abs(reference[j].start - expectedStart)
                        if err < kernelHalfWidth {
                            let durRatio = min(t.duration, reference[j].duration) / max(t.duration, reference[j].duration)
                            score += (1.0 - err / kernelHalfWidth) * (0.35 + 0.65 * durRatio)
                        }
                        j += 1
                    }
                }
                if score > bestLocalScore {
                    bestLocalScore = score
                    bestLocalOffset = offset
                }
                offset += 0.025
            }
            if fineCandidates.allSatisfy({ abs($0 - bestLocalOffset) >= 0.75 }) {
                fineCandidates.append(bestLocalOffset)
            }
        }

        // Stage 3: Full-timeline O(N + M) two-pointer dialogue-interval verification & trimmed-median refinement
        var bestResult: AlignmentResult?
        let minStreamCount = min(target.count, reference.count)

        for candidate in fineCandidates {
            let pass1 = evaluateOverlap(offset: candidate, target: target, reference: reference)
            guard !pass1.inlierDeltas.isEmpty else { continue }

            let refinedRaw = robustTrimmedMedian(pass1.inlierDeltas)
            let clamped = max(-maxOffset, min(maxOffset, refinedRaw))
            let rounded = (clamped * 100.0).rounded() / 100.0
            let finalOffset = abs(rounded) < 0.005 ? 0.0 : rounded

            let pass2 = evaluateOverlap(offset: finalOffset, target: target, reference: reference)
            let coverage = Double(pass2.matchedCount) / Double(max(1, minStreamCount))
            let minMatches = max(5, min(14, minStreamCount / 5))

            guard pass2.matchedCount >= minMatches,
                  pass2.totalScore >= 3.2,
                  (coverage >= 0.06 || pass2.matchedCount >= 16) else {
                continue
            }

            let candidateResult = AlignmentResult(
                offset: finalOffset,
                confidence: pass2.totalScore,
                matchedCueCount: pass2.matchedCount
            )
            if bestResult == nil || candidateResult.confidence > bestResult!.confidence {
                bestResult = candidateResult
            }
        }

        return bestResult
    }

    private struct OverlapEvaluation {
        let totalScore: Double
        let matchedCount: Int
        let inlierDeltas: [Double]
    }

    private static func evaluateOverlap(
        offset: Double,
        target: [TimingCue],
        reference: [TimingCue]
    ) -> OverlapEvaluation {
        var totalScore = 0.0
        var matchedCount = 0
        var consecutiveMatches = 0
        var maxConsecutiveMatches = 0
        var inlierDeltas: [Double] = []
        inlierDeltas.reserveCapacity(min(target.count, reference.count))

        var refPtr = 0
        let tolerance = 0.45

        for t in target {
            let tStart = t.start + offset
            let tEnd = t.end + offset

            while refPtr < reference.count && reference[refPtr].end < tStart - tolerance {
                refPtr += 1
            }

            var bestCueScore = 0.0
            var bestDelta: Double?
            var isStrongMatch = false

            var k = refPtr
            while k < reference.count && reference[k].start <= tEnd + tolerance {
                let r = reference[k]
                let inter = max(0.0, min(tEnd, r.end) - max(tStart, r.start))
                let union = max(tEnd, r.end) - min(tStart, r.start)
                let iou = union > 0 ? inter / union : 0.0
                let startErr = abs(r.start - tStart)
                let startScore = max(0.0, 1.0 - startErr / tolerance)
                let durRatio = min(t.duration, r.duration) / max(t.duration, r.duration)

                // Onset-weighted score avoids long reading-tail bias present in pure IoU matching
                let pairScore = (0.72 * startScore) + (0.18 * durRatio) + (0.10 * iou)
                if pairScore > bestCueScore {
                    bestCueScore = pairScore
                    if startErr <= 0.42 || (startErr <= 0.55 && iou >= 0.35) {
                        bestDelta = r.start - t.start
                        isStrongMatch = true
                    }
                }
                k += 1
            }

            if bestCueScore > 0.25 {
                totalScore += bestCueScore
            }
            if isStrongMatch, let bestDelta {
                matchedCount += 1
                consecutiveMatches += 1
                if consecutiveMatches > maxConsecutiveMatches {
                    maxConsecutiveMatches = consecutiveMatches
                }
                inlierDeltas.append(bestDelta)
            } else {
                consecutiveMatches = 0
            }
        }

        // Coherence bonus when >= 3 consecutive spoken lines align in cadence
        if maxConsecutiveMatches >= 3 {
            totalScore += Double(min(maxConsecutiveMatches, 20)) * 0.20
        }

        return OverlapEvaluation(
            totalScore: totalScore,
            matchedCount: matchedCount,
            inlierDeltas: inlierDeltas
        )
    }

    private static func robustTrimmedMedian(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard sorted.count >= 4 else {
            return sorted[sorted.count / 2]
        }
        let lowerIdx = sorted.count / 4
        let upperIdx = (sorted.count * 3) / 4
        let slice = sorted[lowerIdx...min(upperIdx, sorted.count - 1)]
        return slice.reduce(0.0, +) / Double(slice.count)
    }

    private static func sampleEvenly(_ cues: [TimingCue], maxCount: Int) -> [TimingCue] {
        guard cues.count > maxCount, maxCount > 0 else { return cues }
        var sampled: [TimingCue] = []
        sampled.reserveCapacity(maxCount)
        let step = Double(cues.count - 1) / Double(maxCount - 1)
        for i in 0..<maxCount {
            let idx = min(cues.count - 1, Int((Double(i) * step).rounded()))
            sampled.append(cues[idx])
        }
        return sampled
    }

    private static func lowerBound(in cues: [TimingCue], startAtOrAfter targetTime: Double) -> Int {
        var low = 0
        var high = cues.count
        while low < high {
            let mid = (low + high) / 2
            if cues[mid].start < targetTime {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    /// Formatted string representation of offset (e.g. "+1.50 s", "-0.40 s", "+0.00 s")
    static func formatOffset(_ offset: Double) -> String {
        let normalized = abs(offset) < 0.005 ? 0.0 : offset
        return String(format: "%+.2f s", normalized)
    }
}
