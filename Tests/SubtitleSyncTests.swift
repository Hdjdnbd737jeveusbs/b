import XCTest
import SwiftData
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

    // MARK: - Phase 10.3 Arabic Accuracy, Independent Controls & ASS Preservation Tests

    func testPhase10_3ArabicRTLPunctuationIndependenceIdempotencyAndASS() {
        // 1. Balanced parentheses & mixed Arabic/English/numerals MUST NOT be inverted or corrupted.
        let validMixed = "يا (007) أنا ضابط الإعاشة في MI6 عام 2012!"
        let processedBoth = SubtitleProcessor.process(
            text: validMixed,
            isArabic: true,
            fixRTL: true,
            fixReversedPunctuation: true
        )
        XCTAssertTrue(processedBoth.contains("(007)"), "Balanced parentheses must never be inverted to )007(: \(processedBoth)")
        XCTAssertFalse(processedBoth.contains(")007("))
        XCTAssertTrue(processedBoth.contains("MI6"))
        XCTAssertTrue(processedBoth.contains("2012"))

        // Strict idempotency: repeated processing never double-reverses or stacks BiDi marks
        let processedTwice = SubtitleProcessor.process(
            text: processedBoth,
            isArabic: true,
            fixRTL: true,
            fixReversedPunctuation: true
        )
        XCTAssertEqual(processedBoth, processedTwice)

        // 2. Genuinely inverted brackets )007( and ]موسيقى[ ARE repaired cleanly and idempotently.
        let inverted = "مرحبا )007( في ]موسيقى["
        let repaired = SubtitleProcessor.fixInvertedBracketsOnly(inverted)
        XCTAssertEqual(repaired, "مرحبا (007) في [موسيقى]")
        XCTAssertEqual(SubtitleProcessor.fixInvertedBracketsOnly(repaired), repaired)

        // 3. Fix RTL and Fix Reversed Punctuation are strictly independent.
        let rawArabic = "!هل سمعت هذا, يا (007)?"
        let neither = SubtitleProcessor.process(text: rawArabic, isArabic: true, fixRTL: false, fixReversedPunctuation: false)
        XCTAssertEqual(neither, rawArabic)
        XCTAssertFalse(neither.contains("\u{202B}"))
        XCTAssertFalse(neither.contains("\u{200F}"))

        let rtlOnly = SubtitleProcessor.process(text: rawArabic, isArabic: true, fixRTL: true, fixReversedPunctuation: false)
        XCTAssertTrue(rtlOnly.contains("\u{202B}"), "Fix RTL should wrap in RLE")
        XCTAssertTrue(rtlOnly.contains("?"), "Fix RTL alone must NOT rewrite ASCII '?' when Fix Reversed Punctuation is Off")
        XCTAssertTrue(rtlOnly.contains(","), "Fix RTL alone must NOT rewrite ASCII ',' when Fix Reversed Punctuation is Off")

        let punctOnly = SubtitleProcessor.process(text: rawArabic, isArabic: true, fixRTL: false, fixReversedPunctuation: true)
        XCTAssertFalse(punctOnly.contains("\u{202B}"), "Fix Reversed Punctuation alone must NOT inject RLE")
        XCTAssertFalse(punctOnly.contains("\u{200F}"), "Fix Reversed Punctuation alone must NOT leak RLM")
        XCTAssertTrue(punctOnly.contains("؟"), "Fix Reversed Punctuation must convert '?' to '؟'")
        XCTAssertTrue(punctOnly.contains("،"), "Fix Reversed Punctuation must convert ',' to '،'")
        XCTAssertTrue(punctOnly.contains("(007)"))
        XCTAssertTrue(punctOnly.hasSuffix("!"), "Leading '!' in reversed Arabic line must move to trailing end")

        // 4. Multiline dialogue & bilingual lines keep pure English lines untouched while anchoring Arabic lines.
        let bilingual = "- هل هذا 100% حقيقي؟\nMI6 Headquarters (London)"
        let bilingualOut = SubtitleProcessor.process(text: bilingual, isArabic: true, fixRTL: true, fixReversedPunctuation: true)
        let outLines = bilingualOut.components(separatedBy: "\n")
        XCTAssertEqual(outLines.count, 2)
        XCTAssertTrue(outLines[0].contains("\u{202B}"))
        XCTAssertTrue(outLines[0].contains("100%"))
        XCTAssertEqual(outLines[1], "MI6 Headquarters (London)", "Pure English line in bilingual cue must remain unmodified")

        // 5. SRT parser strips inline HTML while keeping raw punctuation intact for runtime Fix Punctuation control.
        let srt = """
        1
        00:00:10,000 --> 00:00:13,500
        <i>!مرحبا, كيف حالك?</i>
        """
        let srtCues = SubtitleService.shared.parseSRTorVTT(srt, isArabicHint: true)
        XCTAssertEqual(srtCues.count, 1)
        XCTAssertEqual(srtCues[0].text, "!مرحبا, كيف حالك?")
        XCTAssertTrue(srtCues[0].isArabic)

        // 6. ASS/SSA overrides and timestamps remain preserved intact.
        let ass = """
        [Script Info]
        Title: Arabic Test

        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: 0,0:00:05.00,0:00:08.50,Default,,0,0,0,,{\\an8\\b1}<i>لا أعتقد أن هذا مجرد صدفة.</i>
        """
        let cleanASS = ArabicSubtitleSanitizer.sanitizeExternalASSContent(ass)
        XCTAssertTrue(cleanASS.contains("{\\an8\\b1}"), "ASS override tags must be preserved")
        XCTAssertTrue(cleanASS.contains("0:00:05.00,0:00:08.50"), "ASS timestamps must be preserved")
        XCTAssertFalse(cleanASS.contains("<i>"))
        let assCues = SubtitleService.shared.parseASS(cleanASS, isArabicHint: true)
        XCTAssertEqual(assCues.count, 1)
        XCTAssertEqual(assCues[0].startTime, 5.0, accuracy: 0.01)
        XCTAssertEqual(assCues[0].endTime, 8.5, accuracy: 0.01)
    }

    // MARK: - Phase 10.3 Sync Confidence, Rapid Switching, Cancellation & Style Persistence Tests

    func testPhase10_3SyncEngineRejectsAmbiguousPeriodicCadence() {
        // Strictly periodic 4.0s repeating cues have multiple identical peaks >= 1.5s apart -> ambiguous -> reject
        let periodicIntervals = (0..<12).map { i in
            SubtitleTimeInterval(startTime: Double(i) * 4.0 + 10.0, endTime: Double(i) * 4.0 + 11.2)
        }
        let target = makeCues(from: periodicIntervals, shiftBy: -1.0)
        let result = SubtitleSyncEngine.calculateAlignmentResult(targetCues: target, referenceIntervals: periodicIntervals)
        XCTAssertNil(result, "Periodic ambiguous cadence with multiple equal peaks must be rejected rather than fabricating sync")
    }

    @MainActor
    func testPhase10_3SyncPipelineSuccessUnavailableCancellationAndStaleGuard() async {
        let vm = PlayerViewModel()
        let streamURL = URL(string: "https://example.com/skyfall.mkv")!
        vm.configure(
            url: streamURL,
            title: "Skyfall",
            backdropPath: nil,
            posterPath: nil,
            tmdbId: 0,
            mediaType: "movie",
            resumeFrom: 250
        )
        vm.playerEngineName = "AVPlayer"
        vm.onTransportPlaying(duration: 8589, hasFirstFrame: true)
        vm.onTimeUpdate(current: 250, total: 8589)

        let refIntervals = makeNonUniformDialogueIntervals(count: 25, startOffset: 20.0)
        let earlyTargetCues = makeCues(from: refIntervals, shiftBy: -2.40)
        let onTimeTargetCues = makeCues(from: refIntervals, shiftBy: 0.0)

        let trackA = SubtitleTrackItem(
            id: "test_ar_a",
            name: "Arabic A",
            language: "Arabic",
            languageCode: "ar",
            source: .subdl,
            downloadURL: nil,
            releaseInfo: "Release A",
            hearingImpaired: false,
            isEmbedded: false,
            embeddedTrackId: nil
        )
        let trackB = SubtitleTrackItem(
            id: "test_ar_b",
            name: "Arabic B",
            language: "Arabic",
            languageCode: "ar",
            source: .subdl,
            downloadURL: nil,
            releaseInfo: "Release B",
            hearingImpaired: false,
            isEmbedded: false,
            embeddedTrackId: nil
        )

        vm.externalSubtitleLoader = { track in
            if track.id == "test_ar_a" {
                return SubtitleService.LoadedSubtitleTrack(cues: earlyTargetCues, rawASSContent: nil)
            }
            return SubtitleService.LoadedSubtitleTrack(cues: onTimeTargetCues, rawASSContent: nil)
        }

        // 1. Select Track A & sync successfully against Tier 1 embedded reference
        await vm.selectExternalSubtitleTrack(trackA, userInitiated: true)
        vm.fetchTier1EmbeddedReference = { _, _ in refIntervals }
        await vm.performSyncNow()
        XCTAssertEqual(vm.syncStatusKind, .succeeded)
        XCTAssertEqual(vm.subtitleSyncSettings.manualOffset, 2.40, accuracy: 0.05)
        XCTAssertEqual(vm.currentTime, 250, accuracy: 0.5, "Sync must preserve playback position")
        XCTAssertEqual(vm.streamURL, streamURL, "Sync must never reload video stream")
        XCTAssertEqual(vm.playerEngineName, "AVPlayer", "Sync must preserve active engine")

        // 2. Manual offset adjustments & Reset preserve exact precision without drift
        vm.adjustManualSubtitleOffset(by: -0.1)
        XCTAssertEqual(vm.subtitleSyncSettings.manualOffset, 2.30, accuracy: 0.001)
        vm.adjustManualSubtitleOffset(by: 0.1)
        XCTAssertEqual(vm.subtitleSyncSettings.manualOffset, 2.40, accuracy: 0.001)
        vm.adjustManualSubtitleOffset(by: -1.0)
        XCTAssertEqual(vm.subtitleSyncSettings.manualOffset, 1.40, accuracy: 0.001)
        vm.adjustManualSubtitleOffset(by: 1.0)
        XCTAssertEqual(vm.subtitleSyncSettings.manualOffset, 2.40, accuracy: 0.001)

        // 3. Unavailable reference preserves previous valid offset (+2.40 s) and exposes truthful unavailable state
        vm.fetchTier1EmbeddedReference = { _, _ in [] }
        await vm.performSyncNow()
        XCTAssertEqual(vm.syncStatusKind, .unavailable)
        XCTAssertEqual(vm.subtitleSyncSettings.manualOffset, 2.40, accuracy: 0.001, "Failed/unavailable sync must preserve prior valid offset")

        // 4. Stale sync result discarded after switching track mid-sync
        vm.fetchTier1EmbeddedReference = { _, _ in
            try? await Task.sleep(for: .milliseconds(140))
            return refIntervals
        }
        let staleSyncTask = Task { @MainActor in
            await vm.performSyncNow()
        }
        try? await Task.sleep(for: .milliseconds(30))
        await vm.selectExternalSubtitleTrack(trackB, userInitiated: true)
        await staleSyncTask.value
        XCTAssertEqual(vm.selectedExternalSubtitle?.id, "test_ar_b")
        XCTAssertEqual(vm.subtitleSyncSettings.manualOffset, 0.0, accuracy: 0.001, "Stale sync from Track A must NEVER overwrite Track B offset")

        // 5. Reset restores zero offset cleanly
        vm.adjustManualSubtitleOffset(by: -0.5)
        XCTAssertEqual(vm.subtitleSyncSettings.manualOffset, -0.5, accuracy: 0.001)
        vm.resetManualSubtitleOffset()
        XCTAssertEqual(vm.subtitleSyncSettings.manualOffset, 0.0, accuracy: 0.001)
    }

    @MainActor
    func testPhase10_3RapidSubtitleSwitchingOffBehaviorAndStylePersistence() async throws {
        let vm = PlayerViewModel()
        let streamURL = URL(string: "https://example.com/movie.mkv")!
        vm.configure(
            url: streamURL,
            title: "Skyfall",
            backdropPath: nil,
            posterPath: nil,
            tmdbId: 37724,
            mediaType: "movie",
            resumeFrom: 600
        )
        vm.onTransportPlaying(duration: 8589, hasFirstFrame: true)
        vm.onTimeUpdate(current: 600, total: 8589)

        let slowTrack = SubtitleTrackItem(
            id: "rapid_slow",
            name: "Slow Track",
            language: "Arabic",
            languageCode: "ar",
            source: .subdl,
            downloadURL: nil,
            releaseInfo: "Slow",
            hearingImpaired: false,
            isEmbedded: false,
            embeddedTrackId: nil
        )
        let fastTrack = SubtitleTrackItem(
            id: "rapid_fast",
            name: "Fast Track",
            language: "Arabic",
            languageCode: "ar",
            source: .subdl,
            downloadURL: nil,
            releaseInfo: "Fast",
            hearingImpaired: false,
            isEmbedded: false,
            embeddedTrackId: nil
        )

        let fastCue = AuraSubtitleCue(id: 99, startTime: 590, endTime: 620, text: "لا أعتقد أن هذا مجرد صدفة.", processedText: nil, isArabic: true)
        vm.externalSubtitleLoader = { track in
            if track.id == "rapid_slow" {
                // Deliberately slow + failing track to verify stale error never wipes fastTrack
                await Task.detached {
                    try? await Task.sleep(for: .milliseconds(160))
                }.value
                throw URLError(.timedOut)
            }
            try await Task.sleep(for: .milliseconds(15))
            return SubtitleService.LoadedSubtitleTrack(cues: [fastCue], rawASSContent: nil)
        }

        // Rapid switch: slow -> fast
        vm.requestExternalSubtitleTrack(slowTrack, userInitiated: true)
        try? await Task.sleep(for: .milliseconds(25))
        vm.requestExternalSubtitleTrack(fastTrack, userInitiated: true)
        try? await Task.sleep(for: .milliseconds(220))

        XCTAssertEqual(vm.selectedExternalSubtitle?.id, "rapid_fast")
        XCTAssertEqual(vm.subtitleState.currentCue?.text, fastCue.text, "Late error from superseded slowTrack must not wipe fastTrack cue")
        XCTAssertEqual(vm.currentTime, 600, accuracy: 0.5, "Rapid subtitle switch must preserve playback position")
        XCTAssertEqual(vm.streamURL, streamURL, "Rapid subtitle switch must never reload stream")

        // Turning subtitles Off clears cue & selection cleanly without affecting playback
        vm.turnSubtitlesOff(userInitiated: true)
        XCTAssertNil(vm.selectedExternalSubtitle)
        XCTAssertEqual(vm.selectedSubtitleTrackId, -1)
        XCTAssertNil(vm.subtitleState.currentCue)
        XCTAssertEqual(vm.currentTime, 600, accuracy: 0.5)

        // Subtitle Style persistence across isolated in-memory SwiftData container
        let originalEdge = SubtitleEdgeStyle.loadPersisted()
        defer { originalEdge.persist() }

        let container = AuraTVApp.makeResilientModelContainer(inMemory: true)
        let context = container.mainContext
        vm.loadSubtitleSettingsFromPreferences(context: context)
        vm.subtitleStyle.fontSize = 64
        vm.subtitleStyle.fontName = "IBM Plex Sans Arabic"
        vm.subtitleStyle.textColor = "White"
        vm.subtitleStyle.backgroundOpacity = 0.50
        vm.subtitleStyle.bottomOffset = 100
        vm.subtitleStyle.edgeStyle = .outline
        vm.saveSubtitlePreferences()

        let reloadedVM = PlayerViewModel()
        reloadedVM.loadSubtitleSettingsFromPreferences(context: context)
        XCTAssertEqual(reloadedVM.subtitleStyle.fontSize, 64)
        XCTAssertEqual(reloadedVM.subtitleStyle.fontName, "IBM Plex Sans Arabic")
        XCTAssertEqual(reloadedVM.subtitleStyle.textColor, "White")
        XCTAssertEqual(reloadedVM.subtitleStyle.backgroundOpacity, 0.50, accuracy: 0.001)
        XCTAssertEqual(reloadedVM.subtitleStyle.bottomOffset, 100)
        XCTAssertEqual(reloadedVM.subtitleStyle.edgeStyle, .outline)

        // SubtitleOverlayView Equatable prevents redundant layout/render churn when cue & style are unchanged
        let overlay1 = SubtitleOverlayView(currentCue: fastCue, style: reloadedVM.subtitleStyle, fixRTL: true, fixReversedPunctuation: true, isHUDVisible: true)
        let overlay2 = SubtitleOverlayView(currentCue: fastCue, style: reloadedVM.subtitleStyle, fixRTL: true, fixReversedPunctuation: true, isHUDVisible: true)
        XCTAssertEqual(overlay1, overlay2)
    }
}
