import XCTest
@testable import AuraTV

final class SubtitleSyncTests: XCTestCase {

    // MARK: - Helpers

    private func makeNonUniformDialogueIntervals(count: Int, startOffset: Double = 10.0) -> [SubtitleTimeInterval] {
        // Non-periodic durations & gaps mimicking real spoken dialogue across a feature film
        let durations: [Double] = [1.4, 2.3, 0.9, 3.1, 1.8, 2.7, 1.1, 2.0, 3.6, 1.5]
        let gaps: [Double] = [0.6, 2.4, 0.4, 4.2, 1.3, 0.8, 5.5, 1.9, 0.5, 3.3]

        var result: [SubtitleTimeInterval] = []
        result.reserveCapacity(count)
        var t = startOffset
        for i in 0..<count {
            let dur = durations[i % durations.count]
            result.append(SubtitleTimeInterval(startTime: t, endTime: t + dur))
            t += dur + gaps[(i * 3 + 1) % gaps.count]
        }
        return result
    }

    private func makeCues(from intervals: [SubtitleTimeInterval], shiftBy delta: Double = 0.0) -> [AuraSubtitleCue] {
        intervals.enumerated().map { idx, interval in
            AuraSubtitleCue(
                id: idx + 1,
                startTime: interval.startTime + delta,
                endTime: interval.endTime + delta,
                text: "Dialogue \(idx + 1)",
                processedText: nil,
                isArabic: false
            )
        }
    }

    // MARK: - Sign Convention & Cadence Alignment Tests

    func testTargetEarlyByThreeSecondsReturnsPositiveThreeOffset() throws {
        // Video / reference speaks at t = R; target Arabic appears 3.0s too early (T = R - 3.0).
        // Required manualOffset = referenceTime - targetTime = +3.0s
        // because renderer computes adjustedTime = playbackTime - manualOffset.
        let referenceIntervals = makeNonUniformDialogueIntervals(count: 35, startOffset: 20.0)
        let referenceCues = makeCues(from: referenceIntervals)
        let targetCues = makeCues(from: referenceIntervals, shiftBy: -3.0)

        let result = try XCTUnwrap(
            SubtitleSyncEngine.calculateAlignmentResult(
                targetCues: targetCues,
                referenceCues: referenceCues
            )
        )

        XCTAssertEqual(result.offset, 3.0, accuracy: 0.05)
        XCTAssertGreaterThanOrEqual(result.matchedCueCount, 20)
    }

    func testTargetLateByFourSecondsReturnsNegativeFourOffset() throws {
        // Video / reference speaks at t = R; target subtitle appears 4.0s too late (T = R + 4.0).
        // Required manualOffset = referenceTime - targetTime = -4.0s.
        let referenceIntervals = makeNonUniformDialogueIntervals(count: 35, startOffset: 20.0)
        let referenceCues = makeCues(from: referenceIntervals)
        let targetCues = makeCues(from: referenceIntervals, shiftBy: 4.0)

        let result = try XCTUnwrap(
            SubtitleSyncEngine.calculateAlignmentResult(
                targetCues: targetCues,
                referenceCues: referenceCues
            )
        )

        XCTAssertEqual(result.offset, -4.0, accuracy: 0.05)
        XCTAssertGreaterThanOrEqual(result.matchedCueCount, 20)
    }

    func testRollingWindowAlignmentAgainstFullNinetyMinuteSubtitle() throws {
        // Full 90-minute target subtitle (1,200 non-uniform cues covering ~5,400s)
        let fullBaseline = makeNonUniformDialogueIntervals(count: 1200, startOffset: 15.0)
        let targetCues = makeCues(from: fullBaseline)

        // Simulate a 15-cue PGS/bitmap rolling window captured around playback anchor = 1200s,
        // where true video speech occurs 12.50s AFTER the target subtitle timestamps (offset = +12.50s).
        let windowBaseline = fullBaseline.filter { $0.startTime >= 1150.0 }
        let rolling15Intervals = Array(windowBaseline.prefix(15)).map {
            SubtitleTimeInterval(startTime: $0.startTime + 12.50, endTime: $0.endTime + 12.50)
        }
        XCTAssertEqual(rolling15Intervals.count, 15)

        let result = try XCTUnwrap(
            SubtitleSyncEngine.calculateAlignmentResult(
                targetCues: targetCues,
                referenceIntervals: rolling15Intervals,
                anchorPlaybackTime: 1200.0
            )
        )

        XCTAssertEqual(result.offset, 12.50, accuracy: 0.05)
        XCTAssertGreaterThanOrEqual(result.matchedCueCount, 10)
    }

    // MARK: - Tier 2 Audio Dialogue VAD & Cross-Correlation Tests

    func testAudioDialogueVADEnvelopeAlignmentFindsExactOffset() throws {
        // Build 18 seconds of 50ms audio energy bins around t = 100.0...118.0s
        let speechBursts: [(Double, Double)] = [
            (100.8, 102.6),
            (103.5, 104.3),
            (106.2, 108.9),
            (110.1, 111.0),
            (113.4, 116.2)
        ]

        var bins: [AudioRMSBin] = []
        let totalBins = Int((18.0 / AudioRMSBin.duration).rounded())
        for i in 0..<totalBins {
            let t = 100.0 + Double(i) * AudioRMSBin.duration
            let mid = t + (AudioRMSBin.duration * 0.5)
            let isSpeech = speechBursts.contains { mid >= $0.0 && mid <= $0.1 }
            let rmsDB = isSpeech ? -14.0 : -56.0
            bins.append(AudioRMSBin(startTime: t, rmsDB: rmsDB, segmentID: 1))
        }

        // Target subtitle appears 2.35s earlier than speech audio -> expected offset = +2.35s
        let refIntervals = speechBursts.map { SubtitleTimeInterval(startTime: $0.0, endTime: $0.1) }
        let targetEarlyCues = makeCues(from: refIntervals, shiftBy: -2.35)

        let earlyResult = try XCTUnwrap(
            AudioDialogueSyncAnalyzer.correlate(bins: bins, targetCues: targetEarlyCues)
        )
        XCTAssertEqual(earlyResult.offset, 2.35, accuracy: 0.05)

        // Target subtitle appears 3.60s later than speech audio -> expected offset = -3.60s
        let targetLateCues = makeCues(from: refIntervals, shiftBy: 3.60)
        let lateResult = try XCTUnwrap(
            AudioDialogueSyncAnalyzer.correlate(bins: bins, targetCues: targetLateCues)
        )
        XCTAssertEqual(lateResult.offset, -3.60, accuracy: 0.05)
    }

    func testAudioDialogueVADRejectsFlatAndAmbiguousNoise() {
        let cues = makeCues(from: [
            SubtitleTimeInterval(startTime: 101.0, endTime: 102.0),
            SubtitleTimeInterval(startTime: 103.0, endTime: 104.0),
            SubtitleTimeInterval(startTime: 105.0, endTime: 106.0),
            SubtitleTimeInterval(startTime: 107.0, endTime: 108.0),
            SubtitleTimeInterval(startTime: 109.0, endTime: 110.0),
            SubtitleTimeInterval(startTime: 111.0, endTime: 112.0),
            SubtitleTimeInterval(startTime: 113.0, endTime: 114.0),
            SubtitleTimeInterval(startTime: 115.0, endTime: 116.0),
            SubtitleTimeInterval(startTime: 117.0, endTime: 118.0)
        ])

        // 1. Flat continuous background noise -> must reject (low dynamic range)
        let flatBins = (0..<360).map { i in
            AudioRMSBin(
                startTime: 100.0 + Double(i) * AudioRMSBin.duration,
                rmsDB: -36.0 + Double(i % 3) * 0.4,
                segmentID: 1
            )
        }
        XCTAssertNil(AudioDialogueSyncAnalyzer.correlate(bins: flatBins, targetCues: cues))

        // 2. Ambiguous periodic square wave repeating every 2.0s -> multiple peaks > 1.5s apart tie -> must reject
        let periodicBins = (0..<360).map { i in
            let t = 100.0 + Double(i) * AudioRMSBin.duration
            let secInPeriod = (t - 100.0).truncatingRemainder(dividingBy: 2.0)
            let rmsDB = (secInPeriod >= 1.0 && secInPeriod <= 2.0) ? -14.0 : -56.0
            return AudioRMSBin(startTime: t, rmsDB: rmsDB, segmentID: 1)
        }
        XCTAssertNil(AudioDialogueSyncAnalyzer.correlate(bins: periodicBins, targetCues: cues))
    }

    func testNonSpeechSDHMusicAndWatermarkCuesExcludedFromAlignment() throws {
        XCTAssertFalse(SubtitleSyncEngine.isSpokenDialogueText("♪ Epic orchestral music ♪"))
        XCTAssertFalse(SubtitleSyncEngine.isSpokenDialogueText("[Thunder crashing outside]"))
        XCTAssertFalse(SubtitleSyncEngine.isSpokenDialogueText("(sighs softly)"))
        XCTAssertFalse(SubtitleSyncEngine.isSpokenDialogueText("Synced by Subscene.com"))
        XCTAssertTrue(SubtitleSyncEngine.isSpokenDialogueText("We need to leave before dawn."))

        let refIntervals = makeNonUniformDialogueIntervals(count: 30, startOffset: 25.0)
        let refCues = makeCues(from: refIntervals)

        var targetWithNoise = makeCues(from: refIntervals, shiftBy: -1.85)
        // Inject misleading long non-speech cues at wrong offsets
        targetWithNoise.insert(
            AuraSubtitleCue(id: 901, startTime: 2.0, endTime: 10.0, text: "♪ Opening Theme ♪", processedText: nil, isArabic: false),
            at: 0
        )
        targetWithNoise.insert(
            AuraSubtitleCue(id: 902, startTime: 65.0, endTime: 74.0, text: "[Crowd cheering]", processedText: nil, isArabic: false),
            at: 10
        )

        let result = try XCTUnwrap(
            SubtitleSyncEngine.calculateAlignmentResult(
                targetCues: targetWithNoise,
                referenceCues: refCues
            )
        )
        XCTAssertEqual(result.offset, 1.85, accuracy: 0.05)
    }

    func testOnsetWeightedCorrelationResistsReadingTailElongationDrift() throws {
        let refIntervals = makeNonUniformDialogueIntervals(count: 40, startOffset: 40.0)
        let refCues = makeCues(from: refIntervals)

        // Mimic real translated subtitles: dialogue starts 2.45s early (true offset = +2.45s),
        // while every cue's end time lingers +1.2s longer for reading speed.
        let elongatedEarlyTarget = refIntervals.enumerated().map { idx, interval in
            AuraSubtitleCue(
                id: idx + 1,
                startTime: interval.startTime - 2.45,
                endTime: interval.endTime - 2.45 + 1.20,
                text: "Translated line \(idx + 1)",
                processedText: nil,
                isArabic: false
            )
        }

        let result = try XCTUnwrap(
            SubtitleSyncEngine.calculateAlignmentResult(
                targetCues: elongatedEarlyTarget,
                referenceCues: refCues
            )
        )
        XCTAssertEqual(result.offset, 2.45, accuracy: 0.08)
    }

    func testAudioDialogueHysteresisOnsetAndLatencyCompensation() throws {
        let speechBursts: [(Double, Double)] = [
            (201.0, 202.8),
            (204.2, 205.5),
            (207.4, 209.6),
            (211.0, 212.2),
            (214.5, 217.0)
        ]

        var bins: [AudioRMSBin] = []
        let totalBins = Int((18.0 / AudioRMSBin.duration).rounded())
        for i in 0..<totalBins {
            let t = 200.0 + Double(i) * AudioRMSBin.duration
            let mid = t + (AudioRMSBin.duration * 0.5)
            var rmsDB = -56.0
            for burst in speechBursts {
                if mid >= burst.0 && mid < burst.0 + 0.20 {
                    // Quiet consonant onset (-38 dB) before main vowel peak
                    rmsDB = -38.0
                } else if mid >= burst.0 + 0.20 && mid <= burst.1 {
                    rmsDB = -16.0
                }
            }
            bins.append(AudioRMSBin(startTime: t, rmsDB: rmsDB, segmentID: 1))
        }

        let refIntervals = speechBursts.map { SubtitleTimeInterval(startTime: $0.0, endTime: $0.1) }
        let targetCues = makeCues(from: refIntervals, shiftBy: -1.50)

        let compensatedResult = try XCTUnwrap(
            AudioDialogueSyncAnalyzer.correlate(
                bins: bins,
                targetCues: targetCues,
                playbackLatencySeconds: 0.30
            )
        )
        XCTAssertEqual(compensatedResult.offset, 1.80, accuracy: 0.08)
    }
}
