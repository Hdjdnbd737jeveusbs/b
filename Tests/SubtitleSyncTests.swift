import XCTest
import SwiftData
import os
@testable import AuraTV

final class SubtitleSyncTests: XCTestCase {

    // MARK: - Helpers

    private func makeNonUniformDialogueIntervals(count: Int, startOffset: Double = 10.0) -> [SubtitleTimeInterval] {
        // Genuinely non-periodic durations & gaps (coprime 10 x 13 x 7 tables) mimicking real feature-film speech cadence
        let durations: [Double] = [1.4, 2.3, 0.9, 3.1, 1.8, 2.7, 1.1, 2.0, 3.6, 1.5]
        let gaps: [Double] = [0.6, 2.4, 0.4, 4.2, 1.3, 0.8, 5.5, 1.9, 0.5, 3.3, 7.1, 0.9, 2.8]
        let jitter: [Double] = [0.0, 0.23, 0.57, 0.11, 0.41, 0.79, 0.31]

        var result: [SubtitleTimeInterval] = []
        result.reserveCapacity(count)
        var t = startOffset
        for i in 0..<count {
            let dur = durations[i % durations.count] + jitter[(i * 5 + 2) % jitter.count] * 0.45
            result.append(SubtitleTimeInterval(startTime: t, endTime: t + dur))
            t += dur + gaps[(i * 7 + 3) % gaps.count] + jitter[(i * 3 + 1) % jitter.count]
        }
        return result
    }

    private func makeStrictlyRepeatingIntervals(count: Int, startOffset: Double = 15.0) -> [SubtitleTimeInterval] {
        // Strictly periodic 10-cue cycle (~41.3s period) to construct genuinely ambiguous distant competing peaks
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

    private func makeMinimalZip(fileName: String, compressionMethod: UInt16, payload: Data, declaredUncompressedSize: UInt32) -> Data {
        let nameData = Data(fileName.utf8)
        var out = Data()
        func appendLE16(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
        }
        func appendLE32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
        }
        out.append(contentsOf: [0x50, 0x4B, 0x03, 0x04]) // Local file header signature
        appendLE16(20)                                   // Version needed
        appendLE16(0)                                    // Flags
        appendLE16(compressionMethod)                    // 0 = stored, 8 = deflate
        appendLE16(0)                                    // Mod time
        appendLE16(0)                                    // Mod date
        appendLE32(0)                                    // CRC-32
        appendLE32(UInt32(payload.count))                // Compressed size
        appendLE32(declaredUncompressedSize)             // Uncompressed size
        appendLE16(UInt16(nameData.count))               // File name length
        appendLE16(0)                                    // Extra field length
        out.append(nameData)
        out.append(payload)
        return out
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

    // MARK: - Phase 11 Reliability, Ambiguity Rejection, FPS Drift, Detached Cancellation & Archive Limits

    @MainActor
    func testPhase11DistantCompetingPeaksRejectedAndWrongReleasePreservesPriorOffset() async {
        // 1. Distant competing peaks (41.3s apart, equal scores) MUST be rejected rather than choosing smaller |offset|.
        let repeating = makeStrictlyRepeatingIntervals(count: 1200, startOffset: 15.0)
        let repeatingTarget = makeCues(from: repeating)
        let windowSlice = Array(repeating.filter { $0.startTime >= 1150.0 }.prefix(15)).map {
            SubtitleTimeInterval(startTime: $0.startTime + 12.50, endTime: $0.endTime + 12.50)
        }
        let ambiguousResult = SubtitleSyncEngine.calculateAlignmentResult(
            targetCues: repeatingTarget,
            referenceIntervals: windowSlice,
            anchorPlaybackTime: 1200.0
        )
        XCTAssertNil(
            ambiguousResult,
            "Distant competing peaks with equal plausibility must return nil instead of picking smaller |offset|"
        )

        // 2. Wrong / unrelated subtitle release returns nil and preserves prior valid manual offset on PlayerViewModel.
        let referenceFilm = makeNonUniformDialogueIntervals(count: 40, startOffset: 30.0)
        let unrelatedRelease = (0..<40).map { i -> SubtitleTimeInterval in
            let s = 30.0 + Double(i) * 11.7 + Double((i * 19) % 7) * 0.85
            return SubtitleTimeInterval(startTime: s, endTime: s + 0.75 + Double(i % 4) * 0.45)
        }
        let unrelatedCues = makeCues(from: unrelatedRelease)
        XCTAssertNil(
            SubtitleSyncEngine.calculateAlignmentResult(targetCues: unrelatedCues, referenceIntervals: referenceFilm),
            "Unrelated subtitle release must fail alignment cleanly rather than fabricating an offset"
        )

        let vm = PlayerViewModel()
        vm.configure(
            url: URL(string: "https://example.com/skyfall.mkv")!,
            title: "Skyfall",
            backdropPath: nil,
            posterPath: nil,
            tmdbId: 0,
            mediaType: "movie",
            resumeFrom: 180
        )
        vm.onTransportPlaying(duration: 8589, hasFirstFrame: true)
        vm.onTimeUpdate(current: 180, total: 8589)

        let track = SubtitleTrackItem(
            id: "wrong_rel_ar",
            name: "Wrong Release Arabic",
            language: "Arabic",
            languageCode: "ar",
            source: .subdl,
            downloadURL: nil,
            releaseInfo: "Unrelated Cut",
            hearingImpaired: false,
            isEmbedded: false,
            embeddedTrackId: nil
        )
        vm.externalSubtitleLoader = { _ in
            SubtitleService.LoadedSubtitleTrack(cues: unrelatedCues, rawASSContent: nil)
        }
        await vm.selectExternalSubtitleTrack(track, userInitiated: true)
        vm.adjustManualSubtitleOffset(by: 2.10)
        XCTAssertEqual(vm.subtitleSyncSettings.manualOffset, 2.10, accuracy: 0.001)

        vm.fetchTier1EmbeddedReference = { _, _ in referenceFilm }
        await vm.performSyncNow()
        XCTAssertTrue(vm.syncStatusKind == .failed || vm.syncStatusKind == .unavailable)
        XCTAssertEqual(
            vm.subtitleSyncSettings.manualOffset,
            2.10,
            accuracy: 0.001,
            "Unreliable / wrong release sync must preserve previous valid +2.10 s offset"
        )
    }

    @MainActor
    func testPhase11FrameRateDriftLocalAnchorAlignmentAndRepeatedSeeks() async throws {
        let refIntervals = makeNonUniformDialogueIntervals(count: 900, startOffset: 15.0)
        let anchor: Double = 1800.0

        // 1. Realistic Blu-ray (23.976 fps) vs WEB-DL (24.000 fps) drift (0.1% + 3.0s cut offset = ~7.5s spread across film):
        // Global alignment rejects spread peaks and local anchor fallback aligns accurately around playback anchor = 1800s.
        let cinemaFpsRatio = 23.976 / 24.000
        let cinemaDriftCues = refIntervals.enumerated().map { idx, interval in
            AuraSubtitleCue(
                id: idx + 1,
                startTime: interval.startTime * cinemaFpsRatio - 3.0,
                endTime: interval.endTime * cinemaFpsRatio - 3.0,
                text: "Line \(idx + 1)",
                processedText: nil,
                isArabic: true
            )
        }
        let expectedLocalOffset = 3.0 + anchor * (1.0 - cinemaFpsRatio) // ~+4.80s at t=1800s
        let aligned = try XCTUnwrap(
            SubtitleSyncEngine.calculateAlignmentResult(
                targetCues: cinemaDriftCues,
                referenceIntervals: refIntervals,
                anchorPlaybackTime: anchor
            ),
            "Local scene anchor fallback should align 23.976 vs 24.000 fps drift around active playback position"
        )
        XCTAssertEqual(aligned.offset, expectedLocalOffset, accuracy: 0.35)

        // 2. Steep PAL (25.000 fps) vs NTSC (23.976 fps) speed mismatch (~4.1% = ~2.5s drift/min):
        // Uncorrectable by a single constant manualOffset -> engine honestly returns nil rather than fabricating sync.
        let palNtscRatio = 23.976 / 25.000
        let palDriftedCues = refIntervals.enumerated().map { idx, interval in
            AuraSubtitleCue(
                id: idx + 1,
                startTime: interval.startTime * palNtscRatio,
                endTime: interval.endTime * palNtscRatio,
                text: "PAL \(idx + 1)",
                processedText: nil,
                isArabic: true
            )
        }
        XCTAssertNil(
            SubtitleSyncEngine.calculateAlignmentResult(
                targetCues: palDriftedCues,
                referenceIntervals: refIntervals,
                anchorPlaybackTime: anchor
            ),
            "Steep 23.976 vs 25.000 fps rate mismatch cannot be fixed by a constant offset and must return nil"
        )

        // 3. Repeated rapid seeks on PlayerViewModel must NOT spawn duplicate sync runs or corrupt manual offset
        let syncCallCounter = OSAllocatedUnfairLock(initialState: 0)
        let vm = PlayerViewModel()
        vm.configure(
            url: URL(string: "https://example.com/fps.mkv")!,
            title: "FPS Drift Test",
            backdropPath: nil,
            posterPath: nil,
            tmdbId: 0,
            mediaType: "movie",
            resumeFrom: 300
        )
        vm.onTransportPlaying(duration: 5400, hasFirstFrame: true)
        vm.subtitleSyncSettings.autoSyncEnabled = true
        vm.adjustManualSubtitleOffset(by: 1.50)
        vm.fetchTier1EmbeddedReference = { _, _ in
            syncCallCounter.withLock { $0 += 1 }
            return refIntervals
        }

        for step in 1...20 {
            vm.seek(to: Double(step * 150))
            vm.onTimeUpdate(current: Double(step * 150), total: 5400)
        }
        XCTAssertEqual(syncCallCounter.withLock { $0 }, 0, "Repeated seeks must never automatically trigger sync runs")
        XCTAssertEqual(vm.subtitleSyncSettings.manualOffset, 1.50, accuracy: 0.001)
        vm.cleanup()
    }

    func testPhase11DetachedCancellationCacheIntegrityAndArchiveResourceLimits() async throws {
        // 1. AuraBackgroundWork propagates parent cancellation immediately into detached background workers
        let workerObservedCancel = OSAllocatedUnfairLock(initialState: false)
        let cancelStart = ContinuousClock.now
        let parentTask = Task {
            try await AuraBackgroundWork.run(priority: .userInitiated) { () async throws -> String in
                for _ in 0..<200 {
                    if Task.isCancelled {
                        workerObservedCancel.withLock { $0 = true }
                        throw CancellationError()
                    }
                    try await Task.sleep(for: .milliseconds(10))
                }
                return "completed"
            }
        }
        try await Task.sleep(for: .milliseconds(45))
        parentTask.cancel()
        do {
            _ = try await parentTask.value
            XCTFail("Cancelled AuraBackgroundWork task must throw CancellationError")
        } catch is CancellationError {
            // Expected
        }
        let cancelDur = cancelStart.duration(to: .now).components
        let cancelElapsedMs = cancelDur.seconds * 1000 + cancelDur.attoseconds / 1_000_000_000_000_000
        XCTAssertTrue(workerObservedCancel.withLock { $0 } || cancelElapsedMs < 500, "Cancellation must propagate quickly into detached worker")

        // 2. Cancelling SubtitleService.loadSubtitleTrack leaves zero partial/corrupt disk cache files
        let tempCacheDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraPhase11SubCancel_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempCacheDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempCacheDir) }

        let cancelTrack = SubtitleTrackItem(
            id: "cancel_integrity_1",
            name: "Cancel Test",
            language: "Arabic",
            languageCode: "ar",
            source: .subdl,
            downloadURL: URL(string: "https://example.com/sub.srt"),
            releaseInfo: nil,
            hearingImpaired: false,
            isEmbedded: false,
            embeddedTrackId: nil
        )
        let subLoadTask = Task {
            try await SubtitleService.shared.loadSubtitleTrack(
                for: cancelTrack,
                cacheDirectoryOverride: tempCacheDir
            ) { _ in
                try await Task.sleep(for: .milliseconds(400))
                return Data("1\n00:00:01,000 --> 00:00:03,000\nمرحبا\n".utf8)
            }
        }
        try await Task.sleep(for: .milliseconds(40))
        subLoadTask.cancel()
        do {
            _ = try await subLoadTask.value
            XCTFail("Expected cancelled loadSubtitleTrack to throw")
        } catch is CancellationError {
            // Expected
        }
        let leftoverFiles = (try? FileManager.default.contentsOfDirectory(atPath: tempCacheDir.path)) ?? []
        XCTAssertTrue(leftoverFiles.isEmpty, "Cancelled subtitle download must leave zero cache files behind, found: \(leftoverFiles)")

        // 3. Oversized raw download (> 8 MB) is rejected cleanly
        let oversizedTrack = SubtitleTrackItem(
            id: "oversized_1",
            name: "Oversized",
            language: "Arabic",
            languageCode: "ar",
            source: .wyzie,
            downloadURL: URL(string: "https://example.com/big.srt"),
            releaseInfo: nil,
            hearingImpaired: false,
            isEmbedded: false,
            embeddedTrackId: nil
        )
        do {
            _ = try await SubtitleService.shared.loadSubtitleTrack(
                for: oversizedTrack,
                cacheDirectoryOverride: tempCacheDir
            ) { _ in
                Data(repeating: 0x41, count: SubtitleService.maxDownloadBytes + 128)
            }
            XCTFail("Oversized subtitle download must be rejected with payloadTooLarge")
        } catch let err as SubtitleService.SubtitleLoadError {
            XCTAssertEqual(err, .payloadTooLarge(limitBytes: SubtitleService.maxDownloadBytes))
        }

        // 4. ZIP decompression limit rejects both declared oversized entries and streaming deflate bombs
        let smallLimit = 4096
        let declaredBombZip = makeMinimalZip(
            fileName: "movie.srt",
            compressionMethod: 0,
            payload: Data(repeating: 0x20, count: 64),
            declaredUncompressedSize: UInt32(smallLimit + 1024)
        )
        XCTAssertThrowsError(
            try SubtitleService.shared.extractSubtitleDataFromZip(declaredBombZip, maxOutputBytes: smallLimit)
        ) { error in
            XCTAssertEqual(error as? SubtitleService.SubtitleLoadError, .payloadTooLarge(limitBytes: smallLimit))
        }

        // Real RFC 1951 raw deflate payload (64 KB zeroes compressed to ~90 bytes, with header declaring 0)
        // forces inflate() to enforce runtime streaming maxOutputBytes guard!
        let largeZeroes = Data(repeating: 0x41, count: 64 * 1024)
        if let rawDeflate = try? (largeZeroes as NSData).compressed(using: .zlib) as Data {
            let streamingBombZip = makeMinimalZip(
                fileName: "bomb.srt",
                compressionMethod: 8,
                payload: rawDeflate,
                declaredUncompressedSize: 0
            )
            XCTAssertThrowsError(
                try SubtitleService.shared.extractSubtitleDataFromZip(streamingBombZip, maxOutputBytes: smallLimit)
            ) { error in
                XCTAssertEqual(error as? SubtitleService.SubtitleLoadError, .payloadTooLarge(limitBytes: smallLimit))
            }
        }

        // 5. Malformed ZIP & malformed SRT handle gracefully without crashes
        let corruptZip = Data([0x50, 0x4B, 0x03, 0x04, 0xFF, 0xFF, 0x00, 0x00]) + Data(repeating: 0xAA, count: 32)
        XCTAssertThrowsError(try SubtitleService.shared.extractSubtitleDataFromZip(corruptZip))

        let malformedSRT = "NOT A SUBTITLE\n\n00:00:05,000 --> 00:00:02,000\nReversed timestamps ignored\n\n2\n00:00:04,000 --> 00:00:06,500\nValid cue\n"
        let parsedMalformed = SubtitleService.shared.parseSRTorVTT(malformedSRT, isArabicHint: false)
        XCTAssertEqual(parsedMalformed.count, 1)
        XCTAssertEqual(parsedMalformed.first?.text, "Valid cue")

        // 6. Benchmark 2,500-cue SRT parse + 1,200-cue rolling sync latency for Phase 11 evidence report
        var largeSRT = ""
        largeSRT.reserveCapacity(180_000)
        for i in 1...2500 {
            let startSec = i * 2
            let h = startSec / 3600
            let m = (startSec % 3600) / 60
            let s = startSec % 60
            let endSec = startSec + 1
            let eh = endSec / 3600
            let em = (endSec % 3600) / 60
            let es = endSec % 60
            largeSRT += "\(i)\n\(String(format: "%02d:%02d:%02d,000", h, m, s)) --> \(String(format: "%02d:%02d:%02d,800", eh, em, es))\nسطر ترجمة رقم \(i)\n\n"
        }
        let parseStart = CFAbsoluteTimeGetCurrent()
        let parsed2500 = SubtitleService.shared.parseSRTorVTT(largeSRT, isArabicHint: true)
        let parseMs = (CFAbsoluteTimeGetCurrent() - parseStart) * 1000.0
        XCTAssertEqual(parsed2500.count, 2500)

        let fullIntervals = makeNonUniformDialogueIntervals(count: 1200, startOffset: 15.0)
        let fullTarget = makeCues(from: fullIntervals)
        let rollingRef = Array(fullIntervals.filter { $0.startTime >= 1150.0 }.prefix(15)).map {
            SubtitleTimeInterval(startTime: $0.startTime + 4.5, endTime: $0.endTime + 4.5)
        }
        let syncStart = CFAbsoluteTimeGetCurrent()
        let syncAligned = SubtitleSyncEngine.calculateAlignmentResult(
            targetCues: fullTarget,
            referenceIntervals: rollingRef,
            anchorPlaybackTime: 1200.0
        )
        let syncMs = (CFAbsoluteTimeGetCurrent() - syncStart) * 1000.0
        XCTAssertNotNil(syncAligned)
        print(String(format: "[Phase11Metric] SRT2500Parse=%.1fms Rolling1200Sync=%.1fms", parseMs, syncMs))
    }

    // MARK: - Phase 12: Bounded Streaming Subtitle Download Tests

    private struct CountingByteSequence: AsyncSequence, Sendable {
        typealias Element = UInt8
        let totalBytes: Int
        let pulledCounter: OSAllocatedUnfairLock<Int>

        struct AsyncIterator: AsyncIteratorProtocol {
            let totalBytes: Int
            let pulledCounter: OSAllocatedUnfairLock<Int>
            var index = 0

            mutating func next() async throws -> UInt8? {
                guard index < totalBytes else { return nil }
                index += 1
                pulledCounter.withLock { $0 += 1 }
                return 0x41
            }
        }

        func makeAsyncIterator() -> AsyncIterator {
            AsyncIterator(totalBytes: totalBytes, pulledCounter: pulledCounter)
        }
    }

    private final class Phase12StreamingSubtitleURLProtocol: URLProtocol {
        enum Mode: Sendable {
            case declaredOversize(declaredLength: Int64)
            case chunkedOversize(chunkSize: Int, totalChunks: Int)
            case validChunkedSRT(chunks: [Data])
            case hangingAfterFirstChunk(firstChunk: Data)
        }

        struct Metrics: Sendable {
            var chunksSent: Int = 0
            var bytesSent: Int = 0
            var didStopLoading: Bool = false
        }

        private static let configLock = OSAllocatedUnfairLock<Mode?>(initialState: nil)
        private static let metricsLock = OSAllocatedUnfairLock<Metrics>(initialState: Metrics())
        private let stoppedFlag = OSAllocatedUnfairLock<Bool>(initialState: false)

        static func configure(mode: Mode) {
            configLock.withLock { $0 = mode }
            metricsLock.withLock { $0 = Metrics() }
        }

        static func snapshotMetrics() -> Metrics {
            metricsLock.withLock { $0 }
        }

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            guard let url = request.url, let mode = Self.configLock.withLock({ $0 }) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badURL))
                return
            }

            let stopLock = stoppedFlag
            switch mode {
            case .declaredOversize(let declaredLength):
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: [
                        "Content-Type": "text/plain; charset=utf-8",
                        "Content-Length": "\(declaredLength)"
                    ]
                )!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                let body = Data(repeating: 0x41, count: 1024)
                DispatchQueue.global(qos: .utility).async {
                    for _ in 0..<32 {
                        if stopLock.withLock({ $0 }) {
                            return
                        }
                        Self.metricsLock.withLock {
                            $0.chunksSent += 1
                            $0.bytesSent += body.count
                        }
                        self.client?.urlProtocol(self, didLoad: body)
                        Thread.sleep(forTimeInterval: 0.025)
                    }
                    if !stopLock.withLock({ $0 }) {
                        self.client?.urlProtocolDidFinishLoading(self)
                    }
                }

            case .chunkedOversize(let chunkSize, let totalChunks):
                // No Content-Length header -> URLResponse.expectedContentLength == -1 (chunked/unknown length)
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "text/plain; charset=utf-8"]
                )!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                let chunkData = Data(repeating: 0x42, count: chunkSize)
                DispatchQueue.global(qos: .utility).async {
                    for _ in 0..<totalChunks {
                        if stopLock.withLock({ $0 }) {
                            return
                        }
                        Self.metricsLock.withLock {
                            $0.chunksSent += 1
                            $0.bytesSent += chunkData.count
                        }
                        self.client?.urlProtocol(self, didLoad: chunkData)
                        Thread.sleep(forTimeInterval: 0.015)
                    }
                    if !stopLock.withLock({ $0 }) {
                        self.client?.urlProtocolDidFinishLoading(self)
                    }
                }

            case .validChunkedSRT(let chunks):
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "text/plain; charset=utf-8"]
                )!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                DispatchQueue.global(qos: .utility).async {
                    for chunk in chunks {
                        if stopLock.withLock({ $0 }) {
                            return
                        }
                        Self.metricsLock.withLock {
                            $0.chunksSent += 1
                            $0.bytesSent += chunk.count
                        }
                        self.client?.urlProtocol(self, didLoad: chunk)
                    }
                    if !stopLock.withLock({ $0 }) {
                        self.client?.urlProtocolDidFinishLoading(self)
                    }
                }

            case .hangingAfterFirstChunk(let firstChunk):
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "text/plain; charset=utf-8"]
                )!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                DispatchQueue.global(qos: .utility).async {
                    guard !stopLock.withLock({ $0 }) else { return }
                    Self.metricsLock.withLock {
                        $0.chunksSent += 1
                        $0.bytesSent += firstChunk.count
                    }
                    self.client?.urlProtocol(self, didLoad: firstChunk)
                }
            }
        }

        override func stopLoading() {
            stoppedFlag.withLock { $0 = true }
            Self.metricsLock.withLock { $0.didStopLoading = true }
        }
    }

    func testPhase12BoundedStreamingSubtitleDownloadsAndPromptAbort() async throws {
        // 1. Direct streaming reader enforces declared Content-Length without pulling any bytes
        let declaredPulls = OSAllocatedUnfairLock(initialState: 0)
        do {
            _ = try await SubtitleService.readBoundedBytes(
                from: CountingByteSequence(totalBytes: 50_000, pulledCounter: declaredPulls),
                expectedContentLength: 2048,
                maxBytes: 1024
            )
            XCTFail("Declared Content-Length exceeding maxBytes must throw payloadTooLarge")
        } catch let err as SubtitleService.SubtitleLoadError {
            XCTAssertEqual(err, .payloadTooLarge(limitBytes: 1024))
        }
        XCTAssertEqual(declaredPulls.withLock { $0 }, 0, "Oversized declared length must reject before reading any body bytes")

        // 2. Direct streaming reader aborts unknown/chunked transfer promptly at maxBytes + 1
        let chunkedPulls = OSAllocatedUnfairLock(initialState: 0)
        do {
            _ = try await SubtitleService.readBoundedBytes(
                from: CountingByteSequence(totalBytes: 100_000, pulledCounter: chunkedPulls),
                expectedContentLength: -1,
                maxBytes: 1024
            )
            XCTFail("Unknown-length stream exceeding maxBytes must throw payloadTooLarge")
        } catch let err as SubtitleService.SubtitleLoadError {
            XCTAssertEqual(err, .payloadTooLarge(limitBytes: 1024))
        }
        XCTAssertEqual(chunkedPulls.withLock { $0 }, 1025, "Chunked stream must abort immediately on the first byte past maxBytes")

        // 3. End-to-end URLSession.bytes(for:) tests through SubtitleService.loadSubtitleTrack
        let tempCacheDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraPhase12StreamBounds_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempCacheDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempCacheDir) }

        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.protocolClasses = [Phase12StreamingSubtitleURLProtocol.self]
        let mockSession = URLSession(configuration: sessionConfig)
        defer { mockSession.invalidateAndCancel() }

        let limitBytes = 4096

        // 3a. Declared oversized Content-Length cancels transfer before body delivery and writes 0 cache files
        Phase12StreamingSubtitleURLProtocol.configure(mode: .declaredOversize(declaredLength: 10 * 1024 * 1024))
        let declaredTrack = SubtitleTrackItem(
            id: "phase12_declared_oversize",
            name: "Declared Oversize",
            language: "Arabic",
            languageCode: "ar",
            source: .wyzie,
            downloadURL: URL(string: "https://example.com/declared-huge.srt"),
            releaseInfo: nil,
            hearingImpaired: false,
            isEmbedded: false,
            embeddedTrackId: nil
        )
        do {
            _ = try await SubtitleService.shared.loadSubtitleTrack(
                for: declaredTrack,
                cacheDirectoryOverride: tempCacheDir,
                sessionOverride: mockSession,
                maxDownloadBytesOverride: limitBytes
            )
            XCTFail("Declared oversized HTTP subtitle must throw payloadTooLarge")
        } catch let err as SubtitleService.SubtitleLoadError {
            XCTAssertEqual(err, .payloadTooLarge(limitBytes: limitBytes))
        }
        try await Task.sleep(for: .milliseconds(30))
        let declaredMetrics = Phase12StreamingSubtitleURLProtocol.snapshotMetrics()
        XCTAssertTrue(declaredMetrics.didStopLoading, "Oversized Content-Length transfer must cancel URLSessionTask immediately")
        XCTAssertLessThan(declaredMetrics.bytesSent, limitBytes, "Oversized Content-Length transfer must abort before reaching limitBytes")
        XCTAssertTrue(
            ((try? FileManager.default.contentsOfDirectory(atPath: tempCacheDir.path)) ?? []).isEmpty,
            "Rejected download must leave zero cache files"
        )

        // 3b. Chunked/unknown-length oversized transfer cancels mid-stream before full payload is transmitted
        Phase12StreamingSubtitleURLProtocol.configure(mode: .chunkedOversize(chunkSize: 1024, totalChunks: 48))
        let chunkedOversizeTrack = SubtitleTrackItem(
            id: "phase12_chunked_oversize",
            name: "Chunked Oversize",
            language: "Arabic",
            languageCode: "ar",
            source: .subdl,
            downloadURL: URL(string: "https://example.com/chunked-huge.srt"),
            releaseInfo: nil,
            hearingImpaired: false,
            isEmbedded: false,
            embeddedTrackId: nil
        )
        do {
            _ = try await SubtitleService.shared.loadSubtitleTrack(
                for: chunkedOversizeTrack,
                cacheDirectoryOverride: tempCacheDir,
                sessionOverride: mockSession,
                maxDownloadBytesOverride: limitBytes
            )
            XCTFail("Chunked oversized HTTP subtitle must throw payloadTooLarge")
        } catch let err as SubtitleService.SubtitleLoadError {
            XCTAssertEqual(err, .payloadTooLarge(limitBytes: limitBytes))
        }
        try await Task.sleep(for: .milliseconds(40))
        let chunkedMetrics = Phase12StreamingSubtitleURLProtocol.snapshotMetrics()
        XCTAssertLessThan(chunkedMetrics.chunksSent, 48, "Chunked oversized transfer must abort promptly instead of downloading all 48 chunks")
        XCTAssertTrue(
            ((try? FileManager.default.contentsOfDirectory(atPath: tempCacheDir.path)) ?? []).isEmpty,
            "Aborted chunked download must leave zero partial cache files"
        )

        // 3c. Mid-stream cancellation propagates to URLSessionTask and leaves zero partial cache files
        Phase12StreamingSubtitleURLProtocol.configure(mode: .hangingAfterFirstChunk(firstChunk: Data("1\n00:00:01,000 --> ".utf8)))
        let hangingTrack = SubtitleTrackItem(
            id: "phase12_cancel_stream",
            name: "Hanging Stream",
            language: "Arabic",
            languageCode: "ar",
            source: .wyzie,
            downloadURL: URL(string: "https://example.com/hanging.srt"),
            releaseInfo: nil,
            hearingImpaired: false,
            isEmbedded: false,
            embeddedTrackId: nil
        )
        let cancelTask = Task {
            try await SubtitleService.shared.loadSubtitleTrack(
                for: hangingTrack,
                cacheDirectoryOverride: tempCacheDir,
                sessionOverride: mockSession,
                maxDownloadBytesOverride: limitBytes
            )
        }
        try await Task.sleep(for: .milliseconds(50))
        cancelTask.cancel()
        do {
            _ = try await cancelTask.value
            XCTFail("Cancelled streaming download must throw CancellationError")
        } catch is CancellationError {
            // Expected
        }
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(Phase12StreamingSubtitleURLProtocol.snapshotMetrics().didStopLoading)
        XCTAssertTrue(
            ((try? FileManager.default.contentsOfDirectory(atPath: tempCacheDir.path)) ?? []).isEmpty,
            "Cancelled streaming download must leave zero cache files"
        )

        // 3d. Valid chunked multi-part Arabic SRT streams, parses, and commits atomically to cache
        let srtChunks = [
            Data("1\n00:00:01,000 --> 00:00:03,500\n".utf8),
            Data("مرحبا بالعالم\n\n2\n00:00:04,000 --> ".utf8),
            Data("00:00:06,200\nالسطر الثاني\n".utf8)
        ]
        Phase12StreamingSubtitleURLProtocol.configure(mode: .validChunkedSRT(chunks: srtChunks))
        let validChunkedTrack = SubtitleTrackItem(
            id: "phase12_valid_chunked",
            name: "Valid Chunked Arabic",
            language: "Arabic",
            languageCode: "ar",
            source: .wyzie,
            downloadURL: URL(string: "https://example.com/valid-chunked.srt"),
            releaseInfo: nil,
            hearingImpaired: false,
            isEmbedded: false,
            embeddedTrackId: nil
        )
        let loaded = try await SubtitleService.shared.loadSubtitleTrack(
            for: validChunkedTrack,
            cacheDirectoryOverride: tempCacheDir,
            sessionOverride: mockSession,
            maxDownloadBytesOverride: limitBytes
        )
        XCTAssertEqual(loaded.cues.count, 2)
        XCTAssertTrue(loaded.cues.first?.text.contains("مرحبا") == true)
        let cachedFiles = (try? FileManager.default.contentsOfDirectory(atPath: tempCacheDir.path)) ?? []
        XCTAssertEqual(cachedFiles.count, 1, "Valid chunked subtitle must write exactly one atomic cache file")

        // 3e. Non-http/https subtitle URL scheme is rejected cleanly
        let unsafeSchemeTrack = SubtitleTrackItem(
            id: "phase12_file_scheme",
            name: "Unsafe Scheme",
            language: "English",
            languageCode: "en",
            source: .addon,
            downloadURL: URL(string: "file:///etc/hosts"),
            releaseInfo: nil,
            hearingImpaired: false,
            isEmbedded: false,
            embeddedTrackId: nil
        )
        do {
            _ = try await SubtitleService.shared.loadSubtitleTrack(
                for: unsafeSchemeTrack,
                cacheDirectoryOverride: tempCacheDir,
                sessionOverride: mockSession,
                maxDownloadBytesOverride: limitBytes
            )
            XCTFail("Non-http/https subtitle URL must be rejected")
        } catch let urlErr as URLError {
            XCTAssertEqual(urlErr.code, .unsupportedURL)
        }
    }
}
