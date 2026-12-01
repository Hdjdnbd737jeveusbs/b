import Foundation
import AVFoundation
import CoreGraphics
import SwiftData
import XCTest
@testable import AuraTV

final class Phase5Tests: XCTestCase {

    // MARK: - Helpers

    private func makeStream(
        name: String,
        title: String,
        url: String,
        videoSizeBytes: Int? = nil
    ) -> StremioStream {
        StremioStream(
            name: name,
            title: title,
            description: nil,
            url: url,
            infoHash: nil,
            fileIdx: nil,
            behaviorHints: videoSizeBytes.map { StreamBehaviorHints(bingeGroup: nil, filename: nil, videoSize: $0) }
        )
    }

    private func makeTestCGImage(width: Int = 320, height: Int = 180) throws -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ), let image = context.makeImage() else {
            throw XCTSkip("CoreGraphics context unavailable for test image")
        }
        return image
    }

    // MARK: - 1. StreamAutoSelector Ladder, Hybrid DV/HDR10+ Rules & Zero Bitrate Cap

    func testStreamAutoSelectorDisplayLadderAndHybridHDRCompatibility() {
        let smallSDR = makeStream(
            name: "⚡ RealDebrid 4K",
            title: "Movie.2025.2160p.WEB-DL.H265.12GB",
            url: "https://cdn.example/4k-sdr.mkv"
        )
        let fourKHLG = makeStream(
            name: "⚡ RealDebrid 4K",
            title: "Movie.2025.2160p.WEB-DL.HLG.20GB",
            url: "https://cdn.example/4k-hlg.mkv"
        )
        let fourKHDR10BluRay = makeStream(
            name: "⚡ RealDebrid 4K",
            title: "Movie.2025.2160p.BluRay.HDR10.42GB",
            url: "https://cdn.example/4k-hdr10-bluray.mkv"
        )
        let massiveHDR10PlusRemuxHybrid = makeStream(
            name: "⚡ RealDebrid 4K",
            title: "Movie.2025.2160p.UHD.REMUX.DV.HDR10+.Atmos.92GB",
            url: "https://cdn.example/4k-dv-hdr10plus-remux.mkv"
        )
        let bareDVProfile5 = makeStream(
            name: "⚡ RealDebrid 4K",
            title: "Movie.2025.2160p.WEB-DL.DV.P5.Atmos.25GB",
            url: "https://cdn.example/4k-dv-p5.mkv"
        )
        let dvOnlyNoFallback = makeStream(
            name: "⚡ RealDebrid 4K",
            title: "Movie.2025.2160p.WEB-DL.Dolby Vision.Atmos.22GB",
            url: "https://cdn.example/4k-dv-only.mkv"
        )
        let fhdHDR10Plus = makeStream(
            name: "⚡ RealDebrid 1080p",
            title: "Movie.2025.1080p.BluRay.HDR10+.14GB",
            url: "https://cdn.example/1080p-hdr10plus.mkv"
        )
        let dvProfile7RemuxFallback = makeStream(
            name: "⚡ RealDebrid 4K",
            title: "Movie.2025.2160p.REMUX.DoVi.P7.TrueHD.75GB",
            url: "https://cdn.example/4k-dv-p7-remux.mkv"
        )

        let shuffled = [
            fhdHDR10Plus,
            bareDVProfile5,
            smallSDR,
            dvOnlyNoFallback,
            fourKHLG,
            fourKHDR10BluRay,
            dvProfile7RemuxFallback,
            massiveHDR10PlusRemuxHybrid
        ]

        // Best compatible auto-play pick MUST be massive 92 GB 4K DV+HDR10+ Remux (no bitrate/size cap!)
        let best = StreamAutoSelector.selectBestStream(from: shuffled)
        XCTAssertEqual(best?.url, "https://cdn.example/4k-dv-hdr10plus-remux.mkv")

        // Incompatible DV Profile 5 & bare DV must be excluded from auto-play candidates
        let compatibleRanked = StreamAutoSelector.rankedCandidates(from: shuffled, includeIncompatibleDVFallback: false)
        XCTAssertFalse(compatibleRanked.contains(where: { $0.url == "https://cdn.example/4k-dv-p5.mkv" }))
        XCTAssertFalse(compatibleRanked.contains(where: { $0.url == "https://cdn.example/4k-dv-only.mkv" }))

        // Ladder order check:
        // 1. 4K HDR10+ (Remux) -> 2. 4K HDR10 (DV P7 Remux) -> 3. 4K HDR10 (BluRay) -> 4. 4K HLG -> 5. 4K SDR -> 6. 1080p
        XCTAssertEqual(compatibleRanked.map(\.url), [
            "https://cdn.example/4k-dv-hdr10plus-remux.mkv",
            "https://cdn.example/4k-dv-p7-remux.mkv",
            "https://cdn.example/4k-hdr10-bluray.mkv",
            "https://cdn.example/4k-hlg.mkv",
            "https://cdn.example/4k-sdr.mkv",
            "https://cdn.example/1080p-hdr10plus.mkv"
        ])

        // Manual fallback mode includes DV P5/bare DV strictly at the bottom after all compatible streams
        let manualRanked = StreamAutoSelector.rankedCandidates(from: shuffled, includeIncompatibleDVFallback: true)
        XCTAssertEqual(manualRanked.count, shuffled.count)
        XCTAssertEqual(manualRanked.suffix(2).map(\.url), [
            "https://cdn.example/4k-dv-p5.mkv",
            "https://cdn.example/4k-dv-only.mkv"
        ])
    }

    func testStreamAutoSelectorPrefersCachedAndRemuxQualityWithinTierWithoutBitrateCap() {
        let cachedWebDL = makeStream(
            name: "⚡ Cached RD 4K",
            title: "Movie.2160p.WEB-DL.HDR10+.22GB",
            url: "https://cdn.example/cached-webdl.mkv"
        )
        let cachedHugeRemux = makeStream(
            name: "⚡ Cached RD 4K",
            title: "Movie.2160p.REMUX.HDR10+.88GB.85Mbps",
            url: "https://cdn.example/cached-huge-remux.mkv"
        )
        let cachedBluRay = makeStream(
            name: "⚡ Cached RD 4K",
            title: "Movie.2160p.BluRay.HDR10+.45GB",
            url: "https://cdn.example/cached-bluray.mkv"
        )
        let uncachedRemux = makeStream(
            name: "⏳ Uncached RD 4K",
            title: "Movie.2160p.REMUX.HDR10+.95GB",
            url: "https://cdn.example/uncached-remux.mkv"
        )

        let ranked = StreamAutoSelector.rankedCandidates(
            from: [uncachedRemux, cachedWebDL, cachedBluRay, cachedHugeRemux]
        )
        XCTAssertEqual(ranked.map(\.url), [
            "https://cdn.example/cached-huge-remux.mkv",
            "https://cdn.example/cached-bluray.mkv",
            "https://cdn.example/cached-webdl.mkv",
            "https://cdn.example/uncached-remux.mkv"
        ])
    }

    // MARK: - 2. Auto-Fallback Progression & Exact Timestamp Preservation

    @MainActor
    func testAutoFallbackCyclesRankedCandidatesPreservingExactTimestampThenOpensPicker() {
        let stream1 = makeStream(
            name: "⚡ RD 4K",
            title: "Movie.2160p.REMUX.HDR10+.80GB",
            url: "https://cdn.example/s1.mkv"
        )
        let stream2 = makeStream(
            name: "⚡ RD 4K",
            title: "Movie.2160p.BluRay.HDR10.40GB",
            url: "https://cdn.example/s2.mkv"
        )
        let stream3 = makeStream(
            name: "⚡ RD 1080p",
            title: "Movie.1080p.WEB-DL.10GB",
            url: "https://cdn.example/s3.mkv"
        )

        let vm = PlayerViewModel()
        vm.configure(
            url: URL(string: "https://cdn.example/s1.mkv")!,
            title: "Test Film",
            backdropPath: nil,
            posterPath: nil,
            tmdbId: 901,
            mediaType: "movie",
            resumeFrom: 1425.5,
            availableStreams: [stream3, stream1, stream2],
            selectedStream: stream1
        )
        vm.onTimeUpdate(current: 1842.75, total: 5400)

        // First failure falls back to stream2 at exact timestamp 1842.75s
        let switchedTo2 = vm.handleStreamFailureOrFatalStall(reason: "Timeout")
        XCTAssertTrue(switchedTo2)
        XCTAssertEqual(vm.selectedStream?.url, "https://cdn.example/s2.mkv")
        XCTAssertEqual(vm.streamURL?.absoluteString, "https://cdn.example/s2.mkv")
        XCTAssertEqual(vm.resumeFromTime, 1842.75, accuracy: 0.01)
        XCTAssertEqual(vm.currentTime, 1842.75, accuracy: 0.01)
        XCTAssertFalse(vm.showStreamPicker)

        // Second failure falls back to stream3 keeping timestamp 1842.75s
        let switchedTo3 = vm.handleStreamFailureOrFatalStall(reason: "Network dropped")
        XCTAssertTrue(switchedTo3)
        XCTAssertEqual(vm.selectedStream?.url, "https://cdn.example/s3.mkv")
        XCTAssertEqual(vm.resumeFromTime, 1842.75, accuracy: 0.01)
        XCTAssertFalse(vm.showStreamPicker)

        // Exhausting all compatible streams opens the manual picker without fatal playback error
        let switchedFurther = vm.handleStreamFailureOrFatalStall(reason: "Exhausted")
        XCTAssertFalse(switchedFurther)
        XCTAssertTrue(vm.showStreamPicker)
        XCTAssertNil(vm.playbackError)
    }

    // MARK: - 3. Next Episode <= 120s Prefetch Trigger, In-Place Transition & Teardown

    @MainActor
    func testNextEpisodePrefetchTriggerWindowAndInPlaceHandoff() {
        XCTAssertFalse(PlayerViewModel.shouldTriggerNextEpisodePrefetch(
            mediaType: "series",
            currentTime: 500,
            totalDuration: 2700,
            hasNextEpisode: true,
            hasPrefetchedOrInFlight: false
        ))
        XCTAssertTrue(PlayerViewModel.shouldTriggerNextEpisodePrefetch(
            mediaType: "series",
            currentTime: 2580,
            totalDuration: 2700,
            hasNextEpisode: true,
            hasPrefetchedOrInFlight: false
        ))
        XCTAssertFalse(PlayerViewModel.shouldTriggerNextEpisodePrefetch(
            mediaType: "series",
            currentTime: 2620,
            totalDuration: 2700,
            hasNextEpisode: true,
            hasPrefetchedOrInFlight: true
        ))
        XCTAssertFalse(PlayerViewModel.shouldTriggerNextEpisodePrefetch(
            mediaType: "movie",
            currentTime: 6500,
            totalDuration: 6600,
            hasNextEpisode: true,
            hasPrefetchedOrInFlight: false
        ))

        let ep1 = TMDBEpisode(
            id: 101, name: "Pilot", overview: nil, episodeNumber: 1, seasonNumber: 1,
            stillPath: "/e1.jpg", airDate: nil, voteAverage: nil, runtime: 45
        )
        let ep2 = TMDBEpisode(
            id: 102, name: "Episode Two", overview: nil, episodeNumber: 2, seasonNumber: 1,
            stillPath: "/e2.jpg", airDate: nil, voteAverage: nil, runtime: 48
        )
        let ep3 = TMDBEpisode(
            id: 103, name: "Episode Three", overview: nil, episodeNumber: 3, seasonNumber: 1,
            stillPath: "/e3.jpg", airDate: nil, voteAverage: nil, runtime: 50
        )

        let nextStream = makeStream(
            name: "⚡ RD 4K",
            title: "Show.S01E02.2160p.WEB-DL.HDR10+.mkv",
            url: "https://cdn.example/s01e02.mkv"
        )
        let initialStream = makeStream(
            name: "⚡ RD 4K",
            title: "Show.S01E01.2160p.WEB-DL.HDR10+.mkv",
            url: "https://cdn.example/s01e01.mkv"
        )

        let vm = PlayerViewModel()
        vm.configure(
            url: URL(string: "https://cdn.example/s01e01.mkv")!,
            title: "Test Show",
            backdropPath: "/show.jpg",
            posterPath: "/poster.jpg",
            tmdbId: 555,
            mediaType: "series",
            seasonNumber: 1,
            episodeNumber: 1,
            episodeTitle: ep1.name,
            episodeStillPath: ep1.stillPath,
            availableStreams: [initialStream],
            selectedStream: initialStream,
            nextEpisode: ep2,
            seasonEpisodes: [ep1, ep2, ep3]
        )

        vm.prefetchedNextEpisode = PlayerViewModel.PrefetchedNextEpisodeResult(
            season: 2,
            episode: 2,
            streams: [],
            rankedStreams: [],
            selectedStream: nextStream,
            streamURL: URL(string: "https://cdn.example/s01e02.mkv")!
        )
        // Re-set with exact matching S1E2 for in-place handoff test
        vm.prefetchedNextEpisode = PlayerViewModel.PrefetchedNextEpisodeResult(
            season: 1,
            episode: 2,
            streams: [nextStream],
            rankedStreams: [nextStream],
            selectedStream: nextStream,
            streamURL: URL(string: "https://cdn.example/s01e02.mkv")!
        )

        vm.playNextEpisodeNow()

        XCTAssertEqual(vm.seasonNumber, 1)
        XCTAssertEqual(vm.episodeNumber, 2)
        XCTAssertEqual(vm.episodeTitle, "Episode Two")
        XCTAssertEqual(vm.streamURL?.absoluteString, "https://cdn.example/s01e02.mkv")
        XCTAssertEqual(vm.selectedStream?.url, "https://cdn.example/s01e02.mkv")
        XCTAssertEqual(vm.nextEpisode?.episodeNumber, 3)
        XCTAssertNil(vm.prefetchedNextEpisode)

        // Cleanup cancels and clears prefetch + thumbnails cleanly
        vm.cleanup()
        XCTAssertNil(vm.prefetchedNextEpisode)
        XCTAssertFalse(vm.isNextEpisodePrefetchStarted)
    }

    // MARK: - 4. SeekThumbnailLRUCache & Debounced SeekThumbnailCoordinator

    func testSeekThumbnailLRUCacheEvictsBeyondMaxCountAndMemoryBudget() throws {
        let img = try makeTestCGImage(width: 320, height: 180)

        // Count cap = 24
        var countCache = SeekThumbnailLRUCache(maxCount: 24, maxMemoryBytes: 50 * 1024 * 1024)
        for i in 0..<26 {
            countCache.insert(img, forKey: i * 2, explicitByteCost: 100_000)
        }
        XCTAssertEqual(countCache.count, 24)
        XCTAssertFalse(countCache.containsKey(0))
        XCTAssertFalse(countCache.containsKey(2))
        XCTAssertTrue(countCache.containsKey(50))

        // Reading key 4 bumps it to MRU so key 6 gets evicted next instead of 4
        _ = countCache.image(forKey: 4)
        countCache.insert(img, forKey: 52, explicitByteCost: 100_000)
        XCTAssertTrue(countCache.containsKey(4))
        XCTAssertFalse(countCache.containsKey(6))

        // Byte budget cap = 15 MB
        var byteCache = SeekThumbnailLRUCache(maxCount: 100, maxMemoryBytes: 15 * 1024 * 1024)
        for i in 0..<6 {
            byteCache.insert(img, forKey: i * 10, explicitByteCost: 4 * 1024 * 1024)
        }
        XCTAssertLessThanOrEqual(byteCache.totalBytes, 15 * 1024 * 1024)
        XCTAssertEqual(byteCache.count, 3)
    }

    @MainActor
    func testSeekThumbnailCoordinatorDebounceCancellationTimeoutAndClear() async throws {
        let sampleImage = try makeTestCGImage()
        let coordinator = SeekThumbnailCoordinator(
            maxCount: 24,
            maxMemoryBytes: 15 * 1024 * 1024,
            debounceNanoseconds: 40_000_000, // 40ms for deterministic fast test
            extractionTimeoutNanoseconds: 90_000_000 // 90ms timeout
        )

        var invokedTimestamps: [Double] = []
        let latestExp = expectation(description: "Superseded request resolves only newest bucket")

        coordinator.requestThumbnail(
            at: 20,
            extractor: { sec, _ in
                invokedTimestamps.append(sec)
                return sampleImage
            },
            onResolved: { _, _ in }
        )
        // Immediately scrub again to 42s -> cancels 20s before debounce elapses
        coordinator.requestThumbnail(
            at: 42,
            extractor: { sec, _ in
                invokedTimestamps.append(sec)
                return sampleImage
            },
            onResolved: { bucket, image in
                XCTAssertEqual(bucket, 42)
                XCTAssertNotNil(image)
                latestExp.fulfill()
            }
        )

        await fulfillment(of: [latestExp], timeout: 1.5)
        XCTAssertEqual(invokedTimestamps, [42])
        XCTAssertEqual(coordinator.cacheCount, 1)

        // Slow extractor > timeout triggers silent nil fallback without crashing or caching garbage
        let timeoutExp = expectation(description: "Timeout triggers nil fallback")
        coordinator.requestThumbnail(
            at: 88,
            extractor: { _, flag in
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !flag.isCancelled else { return nil }
                return sampleImage
            },
            onResolved: { bucket, image in
                XCTAssertEqual(bucket, 88)
                XCTAssertNil(image)
                timeoutExp.fulfill()
            }
        )

        await fulfillment(of: [timeoutExp], timeout: 1.5)

        coordinator.clear()
        XCTAssertEqual(coordinator.cacheCount, 0)
        XCTAssertEqual(coordinator.cacheTotalBytes, 0)
    }

    // MARK: - 5. Backup Compatibility for Phase 5 Settings

    @MainActor
    func testBackupAppSettingsDTOBackwardCompatibleWithPhase5Flags() throws {
        let model = AppSettings()
        model.autoPlayBestStream = false
        model.dialogueBoostEnabled = true
        model.seekPreviewThumbnailsEnabled = false

        let snapshot = AuraBackupSnapshot(
            schemaVersion: AuraBackupSnapshot.currentSchemaVersion,
            exportedAt: Date(timeIntervalSince1970: 1_760_000_123),
            appVersion: "1.0",
            settings: BackupAppSettingsDTO(from: model),
            watchHistory: [],
            watchlist: [],
            customArtwork: [],
            installedAddons: [],
            hasManagedAddons: false,
            homeCatalogLayout: [],
            subtitleSyncOffsets: [:],
            globalPreferredAudioLanguage: nil,
            recentSearches: [],
            watchedEpisodesBySeries: [:],
            seriesPreferencesBySeries: [:]
        )

        let encoded = try AuraBackupService.encodeSnapshot(snapshot)
        let decodedExplicit = try AuraBackupService.decodeAndValidate(encoded)
        XCTAssertEqual(decodedExplicit.settings?.autoPlayBestStream, false)
        XCTAssertEqual(decodedExplicit.settings?.dialogueBoostEnabled, true)
        XCTAssertEqual(decodedExplicit.settings?.seekPreviewThumbnailsEnabled, false)

        // Remove Phase 5 keys to verify legacy backup files restore safe defaults
        var rootObject = try XCTUnwrap(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var settingsObject = try XCTUnwrap(rootObject["settings"] as? [String: Any])
        settingsObject.removeValue(forKey: "autoPlayBestStream")
        settingsObject.removeValue(forKey: "dialogueBoostEnabled")
        settingsObject.removeValue(forKey: "seekPreviewThumbnailsEnabled")
        rootObject["settings"] = settingsObject
        let legacyData = try JSONSerialization.data(withJSONObject: rootObject)

        let decodedLegacy = try AuraBackupService.decodeAndValidate(legacyData)
        XCTAssertEqual(decodedLegacy.settings?.autoPlayBestStream, true)
        XCTAssertEqual(decodedLegacy.settings?.dialogueBoostEnabled, false)
        XCTAssertEqual(decodedLegacy.settings?.seekPreviewThumbnailsEnabled, true)
    }

    // MARK: - 6. Dialogue Boost, Scrub Acceleration, Subtitle Offset & Resilient ModelContainer

    @MainActor
    func testDialogueBoostScrubAcceleratorSubtitleOffsetAndResilientStore() throws {
        let eqNode = AVAudioUnitEQ(numberOfBands: 2)
        DialogueBoostConfiguration.configureAVAudioUnitEQ(eqNode, enabled: true)
        XCTAssertFalse(eqNode.bypass)
        XCTAssertEqual(eqNode.bands[0].filterType, .highPass)
        XCTAssertEqual(eqNode.bands[0].frequency, 150, accuracy: 0.1)
        XCTAssertEqual(eqNode.bands[1].frequency, 2200, accuracy: 0.1)
        XCTAssertEqual(eqNode.bands[1].gain, 5.0, accuracy: 0.1)

        DialogueBoostConfiguration.configureAVAudioUnitEQ(eqNode, enabled: false)
        XCTAssertTrue(eqNode.bypass)
        XCTAssertEqual(eqNode.bands[1].gain, 0, accuracy: 0.1)

        // Progressive hold scrubbing accelerates smoothly with hold time & scales for long movies
        let vStart = ScrubAccelerator.holdVelocitySecondsPerSecond(holdElapsed: 0.1, totalDuration: 7200)
        let vMid = ScrubAccelerator.holdVelocitySecondsPerSecond(holdElapsed: 1.5, totalDuration: 7200)
        let vMax = ScrubAccelerator.holdVelocitySecondsPerSecond(holdElapsed: 4.5, totalDuration: 7200)
        XCTAssertLessThan(vStart, vMid)
        XCTAssertLessThan(vMid, vMax)

        // Manual subtitle offset helpers work directly in PlayerViewModel
        let vm = PlayerViewModel()
        vm.adjustManualSubtitleOffset(by: 0.25)
        XCTAssertEqual(vm.subtitleSyncSettings.manualOffset, 0.25, accuracy: 0.001)
        vm.adjustManualSubtitleOffset(by: -0.5)
        XCTAssertEqual(vm.subtitleSyncSettings.manualOffset, -0.25, accuracy: 0.001)
        vm.resetManualSubtitleOffset()
        XCTAssertEqual(vm.subtitleSyncSettings.manualOffset, 0.0, accuracy: 0.001)

        // Resilient ModelContainer creates cleanly and recovers from corrupt sqlite file without fatalError
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraTVStoreTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storeURL = tempDir.appendingPathComponent("test.store")
        try Data("CORRUPT_SQLITE_HEADER_BYTES".utf8).write(to: storeURL)

        let container = AuraTVApp.makeResilientModelContainer(storeURL: storeURL)
        let context = ModelContext(container)
        let settings = AppSettings()
        context.insert(settings)
        try context.save()
        XCTAssertEqual(try context.fetch(FetchDescriptor<AppSettings>()).count, 1)
    }
}
