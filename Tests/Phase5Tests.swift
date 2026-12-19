import Foundation
import AVFoundation
import ImageIO
import MediaPlayer
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import XCTest
import os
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

    // MARK: - 4. Home Snapshot, Person Credits, Glow Fallback & Cinematic Up Next PiP

    @MainActor
    func testInstantSnapshotPersonMapperGlowFallbackAndUpNextPiP() async throws {
        let fm = FileManager.default
        let cacheSandbox = fm.temporaryDirectory.appendingPathComponent("auratv-snapshot-\(UUID().uuidString)")
        try fm.createDirectory(at: cacheSandbox, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: cacheSandbox) }

        // 1. Instant Home Snapshot Save & Load Roundtrip
        let movie = TMDBMovie(
            id: 693134,
            title: "Dune: Part Two",
            overview: "Paul Atreides unites with the Fremen.",
            posterPath: "/poster.jpg",
            backdropPath: "/backdrop.jpg",
            releaseDate: "2024-02-27",
            voteAverage: 8.3,
            genreIds: [878, 12],
            adult: false,
            popularity: 950.0
        )
        let series = TMDBSeries(
            id: 95396,
            name: "Severance",
            overview: "Mark leads a team of office workers.",
            posterPath: "/sev-poster.jpg",
            backdropPath: "/sev-backdrop.jpg",
            firstAirDate: "2022-02-18",
            voteAverage: 8.4,
            genreIds: [18, 9648],
            popularity: 700.0,
            originCountry: ["US"]
        )
        let catalog = LoadedAddonCatalog(
            addonName: "Cinemeta",
            addonURL: "https://v3-cinemeta.strem.io/manifest.json",
            addonId: "com.linvo.cinemeta",
            catalogId: "top",
            catalogName: "Top Movies",
            mediaType: "movie",
            items: [StremioMetaPreview(id: "tt15239678", type: "movie", name: "Dune: Part Two", poster: nil)]
        )
        let snapshot = AuraHomeSnapshot(
            spotlightItems: [movie],
            spotlightLogos: [693134: "/logo.png"],
            spotlightRuntimes: [693134: 166],
            spotlightCertifications: [693134: "PG-13"],
            spotlightRatings: [693134: 4.3],
            rowLogos: ["series_95396": "/sev-logo.png"],
            trendingMovies: [movie],
            trendingSeries: [series],
            addonCatalogs: [catalog]
        )
        AuraHomeSnapshotStore.save(snapshot, cachesDirectory: cacheSandbox)
        let loadedSnapshot = try XCTUnwrap(AuraHomeSnapshotStore.load(cachesDirectory: cacheSandbox))
        XCTAssertEqual(loadedSnapshot, snapshot)

        // 2. Person Credit Mapper Deduplicates, Maps Movies/Series & Excludes Talk/News Noise
        let film = TMDBPersonCredit(
            id: 550, mediaType: "movie", title: "Fight Club", name: nil, character: "Tyler Durden",
            job: nil, overview: nil, posterPath: "/fc.jpg", backdropPath: nil,
            releaseDate: "1999-10-15", firstAirDate: nil, voteAverage: 8.4, voteCount: 28000,
            popularity: 120.0, genreIds: [18], originCountry: nil
        )
        let duplicateFilm = TMDBPersonCredit(
            id: 550, mediaType: "movie", title: "Fight Club", name: nil, character: nil,
            job: "Producer", overview: nil, posterPath: "/fc.jpg", backdropPath: nil,
            releaseDate: "1999-10-15", firstAirDate: nil, voteAverage: 8.4, voteCount: 28000,
            popularity: 95.0, genreIds: [18], originCountry: nil
        )
        let tvCredit = TMDBPersonCredit(
            id: 95396, mediaType: "tv", title: nil, name: "Severance", character: "Mark Scout",
            job: nil, overview: nil, posterPath: "/sev.jpg", backdropPath: "/sev-bg.jpg",
            releaseDate: nil, firstAirDate: "2022-02-18", voteAverage: 8.4, voteCount: 4000,
            popularity: 110.0, genreIds: [18], originCountry: ["US"]
        )
        let talkShow = TMDBPersonCredit(
            id: 99999, mediaType: "tv", title: nil, name: "Late Night Talk", character: "Self",
            job: nil, overview: nil, posterPath: "/talk.jpg", backdropPath: nil,
            releaseDate: nil, firstAirDate: "2020-01-01", voteAverage: 6.0, voteCount: 12,
            popularity: 80.0, genreIds: [10767], originCountry: ["US"]
        )
        let mappedWorks = TMDBPersonCreditMapper.sortedUniqueWorks(from: [duplicateFilm, talkShow, tvCredit, film])
        XCTAssertEqual(mappedWorks.map(\.id), [550, 95396])
        XCTAssertEqual(mappedWorks[0].toTMDBMovie().title, "Fight Club")
        XCTAssertEqual(mappedWorks[1].toTMDBSeries().name, "Severance")

        // 3. Dominant Glow Color Extraction & Safe Nil Fallback
        let missingGlowURL = cacheSandbox.appendingPathComponent("missing-artwork.png")
        let fallbackGlow = await AuraImageCache.shared.extractGlowColor(for: missingGlowURL)
        XCTAssertNil(fallbackGlow)

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8))
        let swatchData = renderer.pngData { ctx in
            UIColor(red: 0.15, green: 0.45, blue: 0.85, alpha: 1.0).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        let swatchURL = cacheSandbox.appendingPathComponent("glow-swatch.png")
        try swatchData.write(to: swatchURL)
        let extractedGlow = await AuraImageCache.shared.extractGlowColor(for: swatchURL)
        XCTAssertNotNil(extractedGlow)

        // Verify CIAreaAverage samples strictly the bottom 28% strip and keeps shades dark-harmonized
        let splitRenderer = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40))
        let splitData = splitRenderer.pngData { ctx in
            UIColor(red: 0.95, green: 0.08, blue: 0.08, alpha: 1.0).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 29))
            UIColor(red: 0.06, green: 0.24, blue: 0.48, alpha: 1.0).setFill()
            ctx.fill(CGRect(x: 0, y: 29, width: 40, height: 11))
        }
        let splitURL = cacheSandbox.appendingPathComponent("glow-bottom-strip.png")
        try splitData.write(to: splitURL)
        let splitGlow = await AuraImageCache.shared.extractGlowColor(for: splitURL)
        XCTAssertNotNil(splitGlow)
        if let splitGlow {
            let ui = UIColor(splitGlow)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            XCTAssertTrue(ui.getRed(&r, green: &g, blue: &b, alpha: &a))
            XCTAssertGreaterThan(b, r, "Bottom-strip extraction must reflect bottom blue edge rather than top bright red")
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0
            XCTAssertTrue(ui.getHue(&h, saturation: &s, brightness: &v, alpha: &a))
            XCTAssertLessThanOrEqual(v, 0.40, "Bottom-strip glow brightness must stay deep/dark-harmonized")
            XCTAssertLessThanOrEqual(s, 0.48, "Bottom-strip glow saturation must stay restrained")
        }

        let neutralData = splitRenderer.pngData { ctx in
            UIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1.0).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }
        let neutralURL = cacheSandbox.appendingPathComponent("glow-neutral-dark.png")
        try neutralData.write(to: neutralURL)
        if let neutralGlow = await AuraImageCache.shared.extractGlowColor(for: neutralURL) {
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
            XCTAssertTrue(UIColor(neutralGlow).getHue(&h, saturation: &s, brightness: &v, alpha: &a))
            XCTAssertLessThanOrEqual(s, 0.16, "Near-neutral dark bottom edges must not be artificially over-saturated")
        }

        // 4. PlayerViewModel PiP Up Next Transitions
        let nextEp = TMDBEpisode(
            id: 202, name: "Half Loop", overview: "Next episode synopsis.",
            episodeNumber: 2, seasonNumber: 1, stillPath: "/ep2.jpg",
            airDate: "2022-02-18", voteAverage: 8.2, runtime: 47
        )
        let vm = PlayerViewModel()
        vm.configure(
            url: URL(string: "https://example.com/s01e01.mkv")!,
            title: "Severance",
            overview: "Mark leads an office team.",
            backdropPath: "/sev-backdrop.jpg",
            posterPath: "/sev-poster.jpg",
            tmdbId: 95396,
            mediaType: "series",
            seasonNumber: 1,
            episodeNumber: 1,
            episodeTitle: "Good News About Hell",
            nextEpisode: nextEp,
            cast: [TMDBCastMember(id: 36801, name: "Adam Scott", character: "Mark Scout", profilePath: "/adam.jpg", order: 0)]
        )
        vm.nextEpisodeBehavior = "On · 10 s"
        vm.onTransportPlaying(duration: 2800, hasFirstFrame: true)
        vm.onTimeUpdate(current: 2765, total: 2800)
        vm.hideHUD()
        XCTAssertTrue(vm.showUpNextOverlay)
        XCTAssertTrue(vm.isCinematicUpNextActive)
    }

    @MainActor
    func testHomeBuiltInRowVisibilityOrderingSnapshotHydrationAndBackupCompatibility() throws {
        let fm = FileManager.default
        let cacheSandbox = fm.temporaryDirectory.appendingPathComponent("auratv-row-layout-\(UUID().uuidString)")
        try fm.createDirectory(at: cacheSandbox, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: cacheSandbox) }

        let suiteName = "auratv.rowlayout.test.\(UUID().uuidString)"
        let isolatedDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

        let addonAIO = HomeCatalogRowDescriptor(
            id: HomeCatalogRowConfig.addonCatalogID(
                addonId: "org.aiostreams.v1",
                addonURL: "https://aiostreams.example/manifest.json",
                mediaType: "movie",
                catalogId: "trending"
            ),
            kind: .addon,
            defaultTitle: "AIOStreams · Trending",
            addonName: "AIOStreams",
            mediaType: "movie"
        )
        let addonTrakt = HomeCatalogRowDescriptor(
            id: HomeCatalogRowConfig.addonCatalogID(
                addonId: "org.aiostreams.v1",
                addonURL: "https://aiostreams.example/manifest.json",
                mediaType: "series",
                catalogId: "popular"
            ),
            kind: .addon,
            defaultTitle: "AIOStreams · Popular Series",
            addonName: "AIOStreams",
            mediaType: "series"
        )

        var rows = HomeCatalogRowConfig.defaultRows(
            from: HomeCatalogRowConfig.builtInDescriptors + [addonAIO, addonTrakt]
        )
        // Move AIOStreams Trending above Movies & TV Shows, swap Movies before TV Shows, and hide TV Shows
        rows = HomeCatalogRowConfig.applyingPreferences(
            showTVShows: false,
            showMovies: true,
            orderedIds: [addonAIO.id, HomeCatalogRowConfig.moviesID, addonTrakt.id, HomeCatalogRowConfig.tvShowsID],
            to: rows
        )
        XCTAssertEqual(rows.map(\.id), [addonAIO.id, HomeCatalogRowConfig.moviesID, addonTrakt.id, HomeCatalogRowConfig.tvShowsID])
        XCTAssertFalse(HomeCatalogRowConfig.isBuiltInRowVisible(HomeCatalogRowConfig.tvShowsID, in: rows))
        XCTAssertTrue(HomeCatalogRowConfig.isBuiltInRowVisible(HomeCatalogRowConfig.moviesID, in: rows))
        HomeCatalogRowConfig.save(rows, to: isolatedDefaults)

        // Hydrating disk snapshot must keep hidden TV Shows empty at launch and preserve custom addon order
        let movie = TMDBMovie(
            id: 11, title: "Interstellar", overview: "Space.", posterPath: "/int.jpg", backdropPath: "/int-bg.jpg",
            releaseDate: "2014-11-05", voteAverage: 8.7, genreIds: [12, 878], adult: false, popularity: 500
        )
        let series = TMDBSeries(
            id: 22, name: "Dark", overview: "Time.", posterPath: "/dark.jpg", backdropPath: "/dark-bg.jpg",
            firstAirDate: "2017-12-01", voteAverage: 8.8, genreIds: [18, 9648], popularity: 400, originCountry: ["DE"]
        )
        let catA = LoadedAddonCatalog(
            addonName: "AIOStreams", addonURL: "https://aiostreams.example/manifest.json",
            addonId: "org.aiostreams.v1", catalogId: "trending", catalogName: "AIOStreams · Trending",
            mediaType: "movie", items: [StremioMetaPreview(id: "tt0816692", type: "movie", name: "Interstellar", poster: nil)]
        )
        let catB = LoadedAddonCatalog(
            addonName: "AIOStreams", addonURL: "https://aiostreams.example/manifest.json",
            addonId: "org.aiostreams.v1", catalogId: "popular", catalogName: "AIOStreams · Popular Series",
            mediaType: "series", items: [StremioMetaPreview(id: "tt5753856", type: "series", name: "Dark", poster: nil)]
        )
        let snapshot = AuraHomeSnapshot(
            spotlightItems: [movie], spotlightLogos: [:], spotlightRuntimes: [:],
            spotlightCertifications: [:], spotlightRatings: [:], rowLogos: [:],
            trendingMovies: [movie], trendingSeries: [series], addonCatalogs: [catB, catA]
        )
        AuraHomeSnapshotStore.save(snapshot, cachesDirectory: cacheSandbox)

        let hydratedVM = HomeViewModel(hydrateFromDiskSnapshot: false)
        hydratedVM.hydrateFromDiskSnapshotIfNeeded(
            layoutRows: rows,
            cachesDirectory: cacheSandbox,
            defaults: isolatedDefaults,
            force: true
        )
        XCTAssertTrue(hydratedVM.trendingSeries.isEmpty, "Hidden built-in TV Shows row must not hydrate on launch")
        XCTAssertEqual(hydratedVM.trendingMovies.map(\.id), [11])
        XCTAssertEqual(hydratedVM.addonCatalogs.map(\.catalogId), ["trending", "popular"])

        // Verify BackupAppSettingsDTO encodes new Home row fields and gracefully decodes legacy backups without them
        let settingsModel = AppSettings()
        settingsModel.showHomeTVShowsRow = false
        settingsModel.showHomeMoviesRow = true
        settingsModel.homeRowOrder = [addonAIO.id, HomeCatalogRowConfig.moviesID, HomeCatalogRowConfig.tvShowsID]

        let backupSnapshot = AuraBackupSnapshot(
            schemaVersion: AuraBackupSnapshot.currentSchemaVersion,
            exportedAt: Date(timeIntervalSince1970: 1_760_000_999),
            appVersion: "1.0",
            settings: BackupAppSettingsDTO(from: settingsModel),
            watchHistory: [],
            watchlist: [],
            customArtwork: [],
            installedAddons: [],
            hasManagedAddons: false,
            homeCatalogLayout: rows,
            subtitleSyncOffsets: [:],
            globalPreferredAudioLanguage: nil,
            recentSearches: [],
            watchedEpisodesBySeries: [:],
            seriesPreferencesBySeries: [:]
        )
        let encoded = try AuraBackupService.encodeSnapshot(backupSnapshot)
        let decodedExplicit = try AuraBackupService.decodeAndValidate(encoded)
        XCTAssertEqual(decodedExplicit.settings?.showHomeTVShowsRow, false)
        XCTAssertEqual(decodedExplicit.settings?.showHomeMoviesRow, true)
        XCTAssertEqual(decodedExplicit.settings?.homeRowOrder, [addonAIO.id, HomeCatalogRowConfig.moviesID, HomeCatalogRowConfig.tvShowsID])

        var rootObject = try XCTUnwrap(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var settingsObject = try XCTUnwrap(rootObject["settings"] as? [String: Any])
        settingsObject.removeValue(forKey: "showHomeTVShowsRow")
        settingsObject.removeValue(forKey: "showHomeMoviesRow")
        settingsObject.removeValue(forKey: "homeRowOrder")
        rootObject["settings"] = settingsObject
        let legacyData = try JSONSerialization.data(withJSONObject: rootObject)

        let decodedLegacy = try AuraBackupService.decodeAndValidate(legacyData)
        XCTAssertEqual(decodedLegacy.settings?.showHomeTVShowsRow, true)
        XCTAssertEqual(decodedLegacy.settings?.showHomeMoviesRow, true)
        XCTAssertEqual(decodedLegacy.settings?.homeRowOrder, [])
    }

    @MainActor
    func testSubtitleOverlayCenterAlignmentInvariants() {
        XCTAssertEqual(SubtitleOverlayView.overlayHorizontalAlignment, .center)
        XCTAssertEqual(SubtitleOverlayView.textHorizontalAlignment, .center)
        XCTAssertEqual(SubtitleOverlayView.resolvedBottomPadding(baseOffset: 56, isHUDVisible: false), 56, accuracy: 0.01)
        XCTAssertEqual(SubtitleOverlayView.resolvedBottomPadding(baseOffset: 56, isHUDVisible: true), 140, accuracy: 0.01)
        XCTAssertEqual(SubtitleOverlayView.resolvedBottomPadding(baseOffset: 180, isHUDVisible: true), 180, accuracy: 0.01)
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

    // MARK: - 7. Phase 5.5 Arabic Subtitle Sanitizer (Encodings, Tag Stripping, RTL BiDi Punctuation)

    func testArabicSubtitleSanitizerDecodesWindows1256ISO8859_6AndStripsMarkupIdempotently() throws {
        // 1. Windows-1256 transcoding -> UTF-8 (including Letter Kaf 0xDF which ISO-8859-6 lacks)
        let winSample = "مرحبا بكم في بيتكم، كيف حالك؟"
        let winEncoding = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.windowsArabic.rawValue)
            )
        )
        let winData = try XCTUnwrap(winSample.data(using: winEncoding))
        XCTAssertEqual(ArabicSubtitleSanitizer.decodeText(from: winData), winSample)

        // 2. ISO-8859-6 transcoding -> UTF-8
        let isoSample = "أين أنت اليوم؟ مرحبا بكم"
        let isoEncoding = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.isoLatinArabic.rawValue)
            )
        )
        let isoData = try XCTUnwrap(isoSample.data(using: isoEncoding))
        XCTAssertEqual(ArabicSubtitleSanitizer.decodeText(from: isoData), isoSample)

        // 3. UTF-8 with BOM decoding
        let bomData = Data([0xEF, 0xBB, 0xBF]) + Data("السلام عليكم!".utf8)
        XCTAssertEqual(ArabicSubtitleSanitizer.decodeText(from: bomData), "السلام عليكم!")

        // 4. Inline HTML, ASS override tag stripping & RTL BiDi punctuation normalization + idempotency
        let dirtyCue = ##"{\an8}<i><font color="#FFD700">- كيف حالك, هل سمعت?</font></i><br/>!أهلاً بك"##
        let sanitizedOnce = ArabicSubtitleSanitizer.sanitize(dirtyCue, isArabicHint: true)
        XCTAssertFalse(sanitizedOnce.contains("<i>"))
        XCTAssertFalse(sanitizedOnce.contains("</font>"))
        XCTAssertFalse(sanitizedOnce.contains("{\\an8}"))
        XCTAssertTrue(sanitizedOnce.contains("؟"))
        XCTAssertTrue(sanitizedOnce.contains("،"))
        XCTAssertTrue(sanitizedOnce.contains("\n"))
        XCTAssertTrue(sanitizedOnce.contains("أهلاً بك!"))

        let sanitizedTwice = ArabicSubtitleSanitizer.sanitize(sanitizedOnce, isArabicHint: true)
        XCTAssertEqual(sanitizedOnce, sanitizedTwice)

        // 5. External ASS preserves ASS headers & overrides for libass while cleaning stray HTML tags
        let rawASS = """
        [Script Info]
        Title: Arabic Test
        [Events]
        Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
        Dialogue: 0,0:00:01.00,0:00:04.00,Default,,0,0,0,,{\\pos(100,200)}<i>مرحبا بكم</i>
        """
        let sanitizedASS = ArabicSubtitleSanitizer.sanitizeExternalASSContent(rawASS)
        XCTAssertTrue(sanitizedASS.contains("[Script Info]"))
        XCTAssertTrue(sanitizedASS.contains("{\\pos(100,200)}"))
        XCTAssertFalse(sanitizedASS.contains("<i>"))
        XCTAssertTrue(sanitizedASS.contains("مرحبا بكم"))
    }

    // MARK: - 8. Phase 5.5 Per-Series Audio & Subtitle Track Memory (Characteristics + "off" + Fallback)

    func testPerSeriesAudioAndSubtitleTrackCharacteristicMatchingAndOffOverride() {
        let suiteName = "AuraPhase55TrackMemoryTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let seriesId = 94997

        // Record audio choice (Japanese Atmos 7.1) + subtitle choice (English SDH) for this series
        SeriesPlaybackPreferencesStore.recordAudioChoice(
            seriesId: seriesId,
            mediaType: "series",
            language: "jpn",
            trackName: "Japanese Atmos 7.1",
            channels: 8,
            codec: "truehd",
            isAtmos: true,
            isDTSX: false,
            defaults: defaults
        )
        SeriesPlaybackPreferencesStore.recordSubtitleChoice(
            seriesId: seriesId,
            mediaType: "series",
            language: "en",
            trackName: "English [SDH]",
            isOff: false,
            isHearingImpaired: true,
            isForced: false,
            isEmbedded: true,
            defaults: defaults
        )

        let pref = SeriesPlaybackPreferencesStore.load(seriesId: seriesId, defaults: defaults)
        XCTAssertEqual(pref?.audioLanguage, "ja")
        XCTAssertEqual(pref?.subtitleLanguage, "en")

        // Next episode reorders track IDs completely: matching MUST follow language & characteristics, never index!
        let ep2Audio = [
            AudioTrackCandidate(id: 0, name: "English Stereo", language: "eng", codec: "aac", channels: 2, isAtmos: false, isDefault: true),
            AudioTrackCandidate(id: 1, name: "Japanese Stereo", language: "jpn", codec: "aac", channels: 2, isAtmos: false, isDefault: false),
            AudioTrackCandidate(id: 5, name: "Japanese Atmos 7.1", rawName: "Japanese Atmos 7.1", language: "ja", codec: "truehd", channels: 8, isAtmos: true, isDefault: false)
        ]
        let matchedAudioId = SeriesPlaybackPreferencesStore.bestMatchingAudioTrack(
            in: ep2Audio,
            preference: pref,
            globalLanguage: "en"
        )
        XCTAssertEqual(matchedAudioId, 5)

        let ep2Subtitles = [
            SubtitleTrackCandidate(id: 0, name: "Arabic", language: "ara", codec: "subrip", isHearingImpaired: false, isForced: false, isDefault: true),
            SubtitleTrackCandidate(id: 2, name: "English Forced", language: "eng", codec: "subrip", isHearingImpaired: false, isForced: true, isDefault: false),
            SubtitleTrackCandidate(id: 4, name: "English [SDH]", rawName: "English [SDH]", language: "eng", codec: "subrip", isHearingImpaired: true, isForced: false, isDefault: false)
        ]
        let matchedSubId = SeriesPlaybackPreferencesStore.bestMatchingEmbeddedSubtitleTrack(
            in: ep2Subtitles,
            preference: pref,
            globalPrimaryLanguage: "ar",
            autoMode: "Preferred Languages"
        )
        XCTAssertEqual(matchedSubId, 4)

        // Verify explicit "off" suppresses auto-selection even when global autoMode prefers Arabic
        SeriesPlaybackPreferencesStore.recordSubtitleChoice(
            seriesId: seriesId,
            mediaType: "series",
            language: nil,
            trackName: nil,
            isOff: true,
            defaults: defaults
        )
        let offPref = SeriesPlaybackPreferencesStore.load(seriesId: seriesId, defaults: defaults)
        XCTAssertNil(SeriesPlaybackPreferencesStore.bestMatchingEmbeddedSubtitleTrack(
            in: ep2Subtitles,
            preference: offPref,
            globalPrimaryLanguage: "ar",
            autoMode: "Preferred Languages"
        ))

        // Verify an unrelated series without per-series preference falls back cleanly to AppSettings global defaults
        let fallbackSubId = SeriesPlaybackPreferencesStore.bestMatchingEmbeddedSubtitleTrack(
            in: ep2Subtitles,
            preference: nil,
            globalPrimaryLanguage: "ar",
            autoMode: "Preferred Languages"
        )
        XCTAssertEqual(fallbackSubId, 0)
    }

    // MARK: - 9. Phase 5.5 Orphan Stream Cache Cleanup, Chapters & Continue Watching New Episodes

    @MainActor
    func testOrphanCacheCleanupChaptersAndContinueWatchingManagement() throws {
        // 1. Orphan temporary/disk stream caches are deleted while protected SubtitleFonts remain intact
        let fm = FileManager.default
        let sandbox = fm.temporaryDirectory.appendingPathComponent("AuraPhase55OrphanTest-\(UUID().uuidString)", isDirectory: true)
        let tempRoot = sandbox.appendingPathComponent("tmp", isDirectory: true)
        let cachesRoot = sandbox.appendingPathComponent("caches", isDirectory: true)
        try fm.createDirectory(at: tempRoot.appendingPathComponent("AuraStreamCache"), withIntermediateDirectories: true)
        try fm.createDirectory(at: tempRoot.appendingPathComponent("aether-segments"), withIntermediateDirectories: true)
        try fm.createDirectory(at: tempRoot.appendingPathComponent("parked-session-99"), withIntermediateDirectories: true)
        try fm.createDirectory(at: cachesRoot.appendingPathComponent("AuraStreamCache"), withIntermediateDirectories: true)
        try fm.createDirectory(at: cachesRoot.appendingPathComponent("SubtitleFonts"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: sandbox) }

        let tempPayload = tempRoot.appendingPathComponent("AuraStreamCache/seg.bin")
        let parkedPayload = tempRoot.appendingPathComponent("parked-session-99/data.bin")
        let protectedFont = cachesRoot.appendingPathComponent("SubtitleFonts/camel.ttf")
        try Data(repeating: 1, count: 64).write(to: tempPayload)
        try Data(repeating: 2, count: 64).write(to: parkedPayload)
        try Data(repeating: 3, count: 64).write(to: protectedFont)

        CacheMaintenanceService.cleanupOrphanStreamCaches(in: tempRoot, cachesRoot: cachesRoot)
        XCTAssertFalse(fm.fileExists(atPath: tempPayload.path))
        XCTAssertFalse(fm.fileExists(atPath: parkedPayload.path))
        XCTAssertTrue(fm.fileExists(atPath: protectedFont.path))

        // 2. Chapter-backed Skip Intro overlay activation without chapter UI markers
        let playerVM = PlayerViewModel()
        let rawChapters = [
            AuraMediaChapter(id: 1, title: "Prologue", startSeconds: 0, endSeconds: 120),
            AuraMediaChapter(id: 2, title: "Opening", startSeconds: 120, endSeconds: 210),
            AuraMediaChapter(id: 3, title: "Act One", startSeconds: 210, endSeconds: 1800)
        ]
        playerVM.mediaType = "series"
        playerVM.skipIntroMode = "Show Button"
        playerVM.updateMediaChapters(rawChapters, duration: 1800)
        playerVM.onTimeUpdate(current: 150, total: 1800)
        XCTAssertTrue(playerVM.showSkipIntroPill)

        // 3. New Episode surfacing & Continue Watching sort-to-front + Remove/Watched management
        let watchedStorePos = ContinueWatchingEpisodeTracker.EpisodePosition(season: 2, episode: 4)
        let candidateEpisodes = [
            TMDBEpisode(id: 1, name: "Old", overview: nil, episodeNumber: 4, seasonNumber: 2, stillPath: nil, airDate: "2026-01-01", voteAverage: nil, runtime: 45),
            TMDBEpisode(id: 2, name: "New Aired", overview: nil, episodeNumber: 5, seasonNumber: 2, stillPath: "/ep5.jpg", airDate: "2026-11-28", voteAverage: nil, runtime: 48),
            TMDBEpisode(id: 3, name: "Unaired Future", overview: nil, episodeNumber: 6, seasonNumber: 2, stillPath: nil, airDate: "2099-01-01", voteAverage: nil, runtime: 45)
        ]
        let foundNext = ContinueWatchingEpisodeTracker.findNewlyAiredNextEpisode(
            highestWatched: watchedStorePos,
            lastEpisodeToAir: candidateEpisodes[1],
            loadedEpisodes: candidateEpisodes,
            dismissedTokens: [],
            todayDateString: "2026-12-01"
        )
        XCTAssertEqual(foundNext?.episodeNumber, 5)
        XCTAssertEqual(foundNext?.name, "New Aired")

        let movieHistory = WatchHistory(
            tmdbId: 101,
            mediaType: "movie",
            title: "Recent Movie",
            currentTime: 500,
            totalDuration: 3600,
            lastWatched: Date()
        )
        let newEpSeriesHistory = WatchHistory(
            tmdbId: 202,
            mediaType: "series",
            title: "Tracked Show",
            currentTime: 0,
            totalDuration: 2880,
            seasonNumber: 2,
            episodeNumber: 5,
            episodeTitle: "New Aired",
            lastWatched: Date(timeIntervalSinceNow: -86400)
        )
        let sorted = ContinueWatchingEpisodeTracker.sortContinueWatching(
            [movieHistory, newEpSeriesHistory],
            newEpisodeSeriesIds: [202]
        )
        XCTAssertEqual(sorted.map(\.tmdbId), [202, 101])

        // Verify HomeViewModel Remove & Mark as Watched update SwiftData cleanly
        let storeURL = sandbox.appendingPathComponent("home-cw-test.store")
        let container = AuraTVApp.makeResilientModelContainer(storeURL: storeURL)
        let context = ModelContext(container)
        context.insert(movieHistory)
        context.insert(newEpSeriesHistory)
        try context.save()

        let homeVM = HomeViewModel()
        homeVM.newEpisodeSeriesIds = [202]
        homeVM.loadContinueWatching(context: context)
        XCTAssertEqual(homeVM.continueWatching.first?.tmdbId, 202)

        homeVM.markContinueWatchingAsWatched(movieHistory, context: context)
        XCTAssertTrue(homeVM.watchedMovieIds.contains(101))
        XCTAssertEqual(homeVM.continueWatching.map(\.tmdbId), [202])

        homeVM.removeFromContinueWatching(newEpSeriesHistory, context: context)
        XCTAssertTrue(homeVM.continueWatching.isEmpty)
        XCTAssertFalse(homeVM.newEpisodeSeriesIds.contains(202))
        EpisodeWatchedStore.markWatched(tmdbId: 202, season: 2, episode: 5, watched: false)
        UserDefaults.standard.removeObject(forKey: "auratv.dismissedNewEpisodes.202")
    }

    @MainActor
    func testNativeThemeTokensAndDesignSystemOverhaul() {
        XCTAssertEqual(Color.auraBackground, Color.black)
        XCTAssertEqual(AppPalette.background, Color.black)

        // Focus & motion curves remain accessible & instantiated cleanly
        _ = AuraFocusStyle.spring
        _ = AuraFocusStyle.overlaySpring
        _ = AuraFocusStyle.crossfade
        _ = AuraMotion.fluidSpring
        _ = AuraMotion.quickSpring
        _ = AuraMotion.gentleCrossfade
        _ = AuraMotion.atmosphericTransition

        // Audited technical metadata strip: zero hardcoded 4K/Dolby Vision claims unless verified metadata is passed
        let strip = TechnicalMetadataBadgeStrip(rating: 7.3)
        XCTAssertTrue(strip.badges.isEmpty)
        XCTAssertEqual(strip.rating, 7.3)
        let verifiedStrip = TechnicalMetadataBadgeStrip(badges: ["HDR"], rating: 7.3)
        XCTAssertEqual(verifiedStrip.badges, ["HDR"])

        // Addon context menu fallback navigation target round-trips through AuraNavigationMemory
        let addonPreview = StremioMetaPreview(
            id: "tt1234567",
            type: "movie",
            name: "Addon Sample",
            title: nil,
            poster: nil,
            posterShape: nil,
            background: nil,
            logo: nil,
            description: nil,
            releaseInfo: nil,
            imdbRating: nil,
            genres: nil,
            year: nil
        )
        AuraNavigationMemory.shared.pendingAddonNavigation = addonPreview
        XCTAssertEqual(AuraNavigationMemory.shared.pendingAddonNavigation?.id, "tt1234567")
        AuraNavigationMemory.shared.pendingAddonNavigation = nil

        // Approved 9-category Settings hierarchy (Phase 10.1) excludes legacy Quick Setup stub
        XCTAssertEqual(SettingsCategory.allCases, [
            .playback,
            .subtitles,
            .skipIntroCredits,
            .appearance,
            .library,
            .serversAccounts,
            .trakt,
            .artworkMetadata,
            .about
        ])
        XCTAssertFalse(SettingsCategory.allCases.map(\.rawValue).contains("Quick Setup"))
    }

    @MainActor
    func testNowPlayingAndDisplayCriteriaIntegration() {
        let movieSnap = AuraNowPlayingSnapshot(
            title: "Blade Runner 2099",
            mediaType: "movie",
            seasonNumber: nil,
            episodeNumber: nil,
            episodeTitle: nil,
            duration: 7200,
            elapsedTime: 1850,
            playbackRate: 1.25,
            isPlaying: true
        )
        let movieInfo = NowPlayingMetadataBuilder.buildInfoDictionary(from: movieSnap)
        XCTAssertEqual(movieInfo[MPMediaItemPropertyTitle] as? String, "Blade Runner 2099")
        XCTAssertNil(movieInfo[MPMediaItemPropertyArtist])
        XCTAssertEqual(movieInfo[MPMediaItemPropertyPlaybackDuration] as? Double, 7200)
        XCTAssertEqual(movieInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double, 1850)
        XCTAssertEqual(movieInfo[MPNowPlayingInfoPropertyPlaybackRate] as? Double, 1.25)
        XCTAssertEqual(movieInfo[MPNowPlayingInfoPropertyMediaType] as? UInt, MPNowPlayingInfoMediaType.video.rawValue)

        let seriesSnap = AuraNowPlayingSnapshot(
            title: "Severance",
            mediaType: "series",
            seasonNumber: 2,
            episodeNumber: 5,
            episodeTitle: "Trojan's Horse",
            duration: 3100,
            elapsedTime: 420,
            playbackRate: 1.0,
            isPlaying: false
        )
        let seriesInfo = NowPlayingMetadataBuilder.buildInfoDictionary(from: seriesSnap)
        XCTAssertEqual(seriesInfo[MPMediaItemPropertyTitle] as? String, "Severance")
        XCTAssertEqual(seriesInfo[MPMediaItemPropertyArtist] as? String, "S2 • E5 · Trojan's Horse")
        XCTAssertEqual(seriesInfo[MPNowPlayingInfoPropertyPlaybackRate] as? Double, 0.0)
        XCTAssertEqual(
            NowPlayingMetadataBuilder.formattedSubtitle(mediaType: "series", seasonNumber: 1, episodeNumber: 3, episodeTitle: " "),
            "S1 • E3"
        )

        XCTAssertEqual(AuraDisplayCriteriaMapper.normalizedCinemaFrameRate(23.978) ?? 0, Float(23.976), accuracy: 0.001)
        XCTAssertEqual(AuraDisplayCriteriaMapper.normalizedCinemaFrameRate(24.0) ?? 0, Float(24.0), accuracy: 0.001)
        XCTAssertEqual(AuraDisplayCriteriaMapper.normalizedCinemaFrameRate(29.97) ?? 0, Float(29.97), accuracy: 0.001)
        XCTAssertEqual(AuraDisplayCriteriaMapper.normalizedCinemaFrameRate(30.0) ?? 0, Float(30.0), accuracy: 0.001)
        XCTAssertEqual(AuraDisplayCriteriaMapper.normalizedCinemaFrameRate(59.95) ?? 0, Float(59.94), accuracy: 0.001)
        XCTAssertEqual(AuraDisplayCriteriaMapper.normalizedCinemaFrameRate(60.0) ?? 0, Float(60.0), accuracy: 0.001)
        XCTAssertNil(AuraDisplayCriteriaMapper.normalizedCinemaFrameRate(0))
        XCTAssertNil(AuraDisplayCriteriaMapper.normalizedCinemaFrameRate(.nan))

        XCTAssertEqual(
            AuraDisplayCriteriaMapper.dynamicRangeKind(badge: "Dolby Vision", hdrEnabled: true, dolbyVisionEnabled: true),
            .dolbyVision
        )
        XCTAssertEqual(
            AuraDisplayCriteriaMapper.dynamicRangeKind(badge: "DV", hdrEnabled: true, dolbyVisionEnabled: false),
            .hdr10
        )
        XCTAssertEqual(
            AuraDisplayCriteriaMapper.dynamicRangeKind(badge: "HDR10+", hdrEnabled: false, dolbyVisionEnabled: false),
            .sdr
        )

        let engineSpec = AuraPlaybackLoadSpec.resolve(
            seekCacheEnabled: true,
            sessionCacheLimitGB: 2,
            bufferAheadMode: "Standard",
            matchContentFrameRate: true,
            hdrEnabled: true,
            dolbyVisionEnabled: true,
            dolbyVisionP7ToHDR10Fallback: true,
            audioSyncOffsetMs: 0
        )
        XCTAssertTrue(engineSpec.clearsHostDisplayCriteriaOnTeardown)

        let displayManager = AuraDisplayCriteriaManager.shared
        displayManager.resetDisplayCriteria()
        XCTAssertFalse(displayManager.didApplyCriteria)

        let resetsBefore = displayManager.resetCallCount
        displayManager.resetDisplayCriteria()
        XCTAssertEqual(displayManager.resetCallCount, resetsBefore + 1)

        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            let testWindow = UIWindow(windowScene: scene)
            displayManager.resetDisplayCriteria(on: testWindow)
            XCTAssertEqual(displayManager.resetCallCount, resetsBefore + 2)
            XCTAssertNil(testWindow.avDisplayManager.preferredDisplayCriteria)
        }
    }

    @MainActor
    func testPhase2CleanupCompatibilityAndPreviewStoreIsolation() throws {
        // 1. Modern backups omit dead Trakt keys while still decoding cleanly
        let model = AppSettings()
        let snapshot = AuraBackupSnapshot(
            schemaVersion: AuraBackupSnapshot.currentSchemaVersion,
            exportedAt: Date(timeIntervalSince1970: 1_760_000_500),
            appVersion: "1.0.0",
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

        let modernData = try AuraBackupService.encodeSnapshot(snapshot)
        var modernJSON = try XCTUnwrap(try JSONSerialization.jsonObject(with: modernData) as? [String: Any])
        let modernSettings = try XCTUnwrap(modernJSON["settings"] as? [String: Any])
        XCTAssertNil(modernSettings["traktUsername"])
        XCTAssertNil(modernSettings["traktScrobbleEnabled"])
        XCTAssertNotNil(try AuraBackupService.decodeAndValidate(modernData).settings)

        // 2. Legacy backups containing historical Trakt keys still decode cleanly and preserve unrelated preferences
        var legacySettings = modernSettings
        legacySettings["preferredQuality"] = "1080p"
        legacySettings["homeHeroStyle"] = "Compact"
        legacySettings["traktUsername"] = "legacy_user"
        legacySettings["traktScrobbleEnabled"] = false
        modernJSON["settings"] = legacySettings
        let legacyData = try JSONSerialization.data(withJSONObject: modernJSON)
        let decodedLegacy = try AuraBackupService.decodeAndValidate(legacyData)
        XCTAssertEqual(decodedLegacy.settings?.traktUsername, "legacy_user")
        XCTAssertEqual(decodedLegacy.settings?.traktScrobbleEnabled, false)
        let restoredModel = AppSettings()
        decodedLegacy.settings?.apply(to: restoredModel)
        XCTAssertEqual(restoredModel.preferredQuality, "1080p")
        XCTAssertEqual(restoredModel.homeHeroStyle, "Compact")
        XCTAssertEqual(restoredModel.traktUsername, "legacy_user")
        XCTAssertEqual(restoredModel.traktScrobbleEnabled, false)

        // 3. Screenshot preview container & app-level preview detection stay isolated from persistent production stores
        #if DEBUG
        XCTAssertTrue(AuraTVApp.isPreviewFixtureArgument("PlayerHUD"))
        XCTAssertTrue(AuraTVApp.isPreviewFixtureArgument("MovieDetail"))
        XCTAssertTrue(AuraTVApp.isPreviewFixtureArgument("PlaybackLoading"))
        XCTAssertTrue(AuraTVApp.isPreviewFixtureArgument("ChangeArtwork"))
        XCTAssertFalse(AuraTVApp.isPreviewFixtureArgument("Home"))
        XCTAssertFalse(AuraTVApp.isPreviewFixtureArgument("Settings"))
        XCTAssertFalse(AuraTVApp.isPreviewFixtureArgument(nil))

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("auratv-preview-isolation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let persistentStoreURL = tempDir.appendingPathComponent("prod.store")
        let persistentContainer = AuraTVApp.makeResilientModelContainer(storeURL: persistentStoreURL)

        let previewContainer = ScreenshotPreviewStoreFactory.makeMovieDetailPreviewContainer()
        let previewHistory = try previewContainer.mainContext.fetch(FetchDescriptor<WatchHistory>())
        XCTAssertEqual(previewHistory.count, 1)
        XCTAssertEqual(previewHistory.first?.tmdbId, 37724)

        let persistentHistory = try persistentContainer.mainContext.fetch(FetchDescriptor<WatchHistory>())
        XCTAssertTrue(persistentHistory.isEmpty)
        #endif
    }

    // MARK: - Phase 03 Architecture, Concurrency & Modern API Regression Tests

    func testPhase3AccessLogMetricsTelemetryHelper() {
        var initial = PlaybackStats()
        initial.activeEngine = "AVPlayer"
        initial.forwardBuffer = "14.2 s"
        initial.throughput = "8.4 Mbps"
        initial.droppedFrames = 1

        let updated = AVPlayerCoordinator.applyingAccessLogMetrics(
            droppedFrames: 4,
            observedBitrate: 12_500_000,
            to: initial
        )
        XCTAssertEqual(updated.activeEngine, "AVPlayer")
        XCTAssertEqual(updated.forwardBuffer, "14.2 s")
        XCTAssertEqual(updated.droppedFrames, 4)
        XCTAssertEqual(updated.throughput, "12.5 Mbps")

        let preserved = AVPlayerCoordinator.applyingAccessLogMetrics(
            droppedFrames: nil,
            observedBitrate: 0,
            to: updated
        )
        XCTAssertEqual(preserved.droppedFrames, 4)
        XCTAssertEqual(preserved.throughput, "12.5 Mbps")
    }

    @MainActor
    func testPhase3ServiceIsolationAndConcurrentCacheSafety() async {
        let origTMDBKey = TMDBService.shared.apiKey
        let origMDBKey = MDBListService.shared.apiKey
        let origSubDLKey = SubtitleService.shared.subdlApiKey
        let origOpenSubKey = SubtitleService.shared.openSubtitlesApiKey
        defer {
            TMDBService.shared.apiKey = origTMDBKey
            TMDBService.shared.clearLogoCache()
            MDBListService.shared.apiKey = origMDBKey
            MDBListService.shared.clearMemoryCache()
            SubtitleService.shared.subdlApiKey = origSubDLKey
            SubtitleService.shared.openSubtitlesApiKey = origOpenSubKey
            AIOStreamsService.shared.clearAddonRuntimeCaches()
        }

        // Concurrent lock-protected key mutations & cache resets must not race or trap
        await withTaskGroup(of: Void.self) { group in
            for idx in 0..<24 {
                group.addTask {
                    TMDBService.shared.apiKey = "tmdb_test_\(idx)"
                    _ = TMDBService.shared.apiKey
                    TMDBService.shared.clearLogoCache()

                    MDBListService.shared.apiKey = "mdblist_test_\(idx)"
                    _ = MDBListService.shared.apiKey
                    MDBListService.shared.clearMemoryCache()

                    SubtitleService.shared.subdlApiKey = "subdl_test_\(idx)"
                    SubtitleService.shared.openSubtitlesApiKey = "opensub_test_\(idx)"
                    _ = (SubtitleService.shared.subdlApiKey, SubtitleService.shared.openSubtitlesApiKey)
                }
            }
        }

        TMDBService.shared.apiKey = "verified_key"
        XCTAssertEqual(TMDBService.shared.apiKey, "verified_key")

        let srtPayload = """
        1
        00:00:01,250 --> 00:00:03,750
        Hello world

        2
        00:00:04,000 --> 00:00:06,500
        Second line
        """
        let cues = SubtitleService.shared.parseSRTorVTT(srtPayload, isArabicHint: false)
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(cues.first?.text, "Hello world")
        XCTAssertEqual(cues.last?.startTime ?? 0, 4.0, accuracy: 0.01)

        AIOStreamsService.shared.invalidatePrefetchCache()
        AIOStreamsService.shared.clearAddonRuntimeCaches()
    }

    @MainActor
    func testPhase3SidebarRefreshConcurrentExecutionAndCancellation() async {
        let started = OSAllocatedUnfairLock(initialState: [String]())
        let completed = OSAllocatedUnfairLock(initialState: [String]())

        await ContentView.performSidebarRefresh(
            home: {
                started.withLock { $0.append("home") }
                await Task.yield()
                completed.withLock { $0.append("home") }
            },
            series: {
                started.withLock { $0.append("series") }
                try? await Task.sleep(nanoseconds: 10_000_000)
                completed.withLock { $0.append("series") }
            },
            movies: {
                started.withLock { $0.append("movies") }
                try? await Task.sleep(nanoseconds: 10_000_000)
                completed.withLock { $0.append("movies") }
            }
        )

        XCTAssertEqual(Set(started.withLock { $0 }), Set(["home", "series", "movies"]))
        XCTAssertEqual(Set(completed.withLock { $0 }), Set(["home", "series", "movies"]))

        let cancellationObserved = OSAllocatedUnfairLock(initialState: false)
        let refreshTask = Task { @MainActor in
            await ContentView.performSidebarRefresh(
                home: {},
                series: {
                    do {
                        try await Task.sleep(nanoseconds: 500_000_000)
                    } catch {
                        if error is CancellationError {
                            cancellationObserved.withLock { $0 = true }
                        }
                    }
                },
                movies: {}
            )
        }
        await Task.yield()
        refreshTask.cancel()
        await refreshTask.value
        XCTAssertTrue(cancellationObserved.withLock { $0 })
    }

    @MainActor
    func testPhase3CancellationClassificationAndViewModelResets() {
        XCTAssertTrue(DetailViewModel.isCancellationError(CancellationError()))
        XCTAssertTrue(DetailViewModel.isCancellationError(URLError(.cancelled)))
        XCTAssertTrue(
            DetailViewModel.isCancellationError(
                NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
            )
        )
        XCTAssertTrue(DetailViewModel.isCancellationError(TMDBError.networkError(CancellationError())))
        XCTAssertTrue(DetailViewModel.isCancellationError(AIOStreamsError.networkError(URLError(.cancelled))))

        XCTAssertFalse(DetailViewModel.isCancellationError(URLError(.timedOut)))
        XCTAssertFalse(DetailViewModel.isCancellationError(TMDBError.missingAPIKey))

        let detailVM = DetailViewModel()
        detailVM.isLoading = true
        detailVM.cancelPendingLoads()
        XCTAssertFalse(detailVM.isLoading)
        XCTAssertNil(detailVM.error)

        let moviesVM = MoviesViewModel()
        moviesVM.isLoading = true
        moviesVM.cancelPendingLoad()
        XCTAssertFalse(moviesVM.isLoading)
        XCTAssertNil(moviesVM.error)

        let seriesVM = SeriesViewModel()
        seriesVM.isLoading = true
        seriesVM.cancelPendingLoad()
        XCTAssertFalse(seriesVM.isLoading)
        XCTAssertNil(seriesVM.error)
    }

    func testPhase3TimedTapCollectionCancellationAndTimeoutDeterminism() async {
        struct GateState: Sendable {
            var stopped = false
            var continuation: CheckedContinuation<Int?, Never>?
        }

        func makeGateStopper(
            stops: OSAllocatedUnfairLock<Int>,
            gate: OSAllocatedUnfairLock<GateState>
        ) -> (@MainActor @Sendable () -> Void) {
            {
                stops.withLock { $0 += 1 }
                let pending = gate.withLock { state -> CheckedContinuation<Int?, Never>? in
                    state.stopped = true
                    let c = state.continuation
                    state.continuation = nil
                    return c
                }
                pending?.resume(returning: nil)
            }
        }

        // 1. Immediate completion calls stopTap once and returns value
        let completedStops = OSAllocatedUnfairLock(initialState: 0)
        let immediateResult = await AudioDialogueSyncAnalyzer.runTimedTapCollection(
            timeout: 2.0,
            stopTap: { completedStops.withLock { $0 += 1 } },
            collect: { "ok" }
        )
        XCTAssertEqual(immediateResult, "ok")
        XCTAssertEqual(completedStops.withLock { $0 }, 1)

        // 2. Timeout calls stopTap once and exits promptly
        let timeoutStops = OSAllocatedUnfairLock(initialState: 0)
        let timeoutGate = OSAllocatedUnfairLock(initialState: GateState())
        let timedOutResult: Int? = await AudioDialogueSyncAnalyzer.runTimedTapCollection(
            timeout: 0.05,
            stopTap: makeGateStopper(stops: timeoutStops, gate: timeoutGate),
            collect: {
                await withCheckedContinuation { cont in
                    let alreadyStopped = timeoutGate.withLock { state -> Bool in
                        if state.stopped { return true }
                        state.continuation = cont
                        return false
                    }
                    if alreadyStopped {
                        cont.resume(returning: nil)
                    }
                }
            }
        )
        XCTAssertNil(timedOutResult)
        XCTAssertEqual(timeoutStops.withLock { $0 }, 1)

        // 3. External cancellation invokes stopTap once and returns nil
        let cancelStops = OSAllocatedUnfairLock(initialState: 0)
        let cancelGate = OSAllocatedUnfairLock(initialState: GateState())
        let task = Task<Int?, Never> {
            await AudioDialogueSyncAnalyzer.runTimedTapCollection(
                timeout: 5.0,
                stopTap: makeGateStopper(stops: cancelStops, gate: cancelGate),
                collect: {
                    await withCheckedContinuation { cont in
                        let alreadyStopped = cancelGate.withLock { state -> Bool in
                            if state.stopped { return true }
                            state.continuation = cont
                            return false
                        }
                        if alreadyStopped {
                            cont.resume(returning: 42)
                        }
                    }
                }
            )
        }
        try? await Task.sleep(nanoseconds: 25_000_000)
        task.cancel()
        let cancelledResult = await task.value
        XCTAssertNil(cancelledResult)
        XCTAssertEqual(cancelStops.withLock { $0 }, 1)
    }

    @MainActor
    func testPhase3SystemMediaCoordinatorAttachDetachLifecycle() {
        let vm = PlayerViewModel()
        vm.configure(
            url: URL(string: "https://cdn.example/phase3.mkv")!,
            title: "Phase 3 Media",
            backdropPath: nil,
            posterPath: nil,
            tmdbId: 777,
            mediaType: "movie",
            resumeFrom: 120,
            availableStreams: [],
            selectedStream: nil
        )

        let coordinator = AuraSystemMediaCoordinator.shared
        coordinator.attach(viewModel: vm)
        XCTAssertTrue(coordinator.commandsRegistered)
        XCTAssertEqual(coordinator.lastPublishedSnapshot?.title, "Phase 3 Media")
        let countAfterAttach = coordinator.nowPlayingRefreshCount
        XCTAssertGreaterThanOrEqual(countAfterAttach, 1)

        coordinator.detach(viewModel: vm)
        XCTAssertNil(coordinator.lastPublishedSnapshot)
        XCTAssertNil(MPNowPlayingInfoCenter.default().nowPlayingInfo)

        coordinator.attach(viewModel: vm)
        XCTAssertTrue(coordinator.commandsRegistered)
        XCTAssertEqual(coordinator.lastPublishedSnapshot?.title, "Phase 3 Media")
        coordinator.detach(viewModel: vm)
    }

    @MainActor
    func testPhase4GlobalDesignSystemMetricsAndMonochromeTokens() {
        XCTAssertEqual(AuraColorSystem.canvas, Color.black)
        XCTAssertEqual(AuraDesignMetrics.detailActionIntrinsicHeight, 52)
        XCTAssertEqual(AuraDesignMetrics.detailActionFocusedHeight, 60)
        XCTAssertEqual(AuraDesignMetrics.detailActionFocusClearancePadding, 10)
        XCTAssertEqual(AuraDesignMetrics.screenHorizontalInset, 80)
        XCTAssertEqual(AuraDesignMetrics.posterCardSize, CGSize(width: 268, height: 402))
        XCTAssertEqual(AuraDesignMetrics.landscapeCardSize, CGSize(width: 400, height: 225))
        XCTAssertEqual(AuraDesignMetrics.continueWatchingCardSize, CGSize(width: 336, height: 189))
        XCTAssertEqual(AuraDesignMetrics.homeShelfCardSize, CGSize(width: 336, height: 189))
        XCTAssertEqual(AuraDesignMetrics.legacyFloatingHeaderTopOffset, 114)
        XCTAssertFalse(AuraSymbols.play.isEmpty)
        XCTAssertFalse(AuraSymbols.rewatch.isEmpty)
        XCTAssertFalse(AuraSymbols.artwork.isEmpty)

        XCTAssertNil(AuraAccessibility.effectiveAnimation(AuraMotion.fluidSpring, reduceMotion: true))
        XCTAssertNotNil(AuraAccessibility.effectiveAnimation(AuraMotion.fluidSpring, reduceMotion: false))
        XCTAssertGreaterThan(
            AuraAccessibility.hairlineOpacity(increasedContrast: true),
            AuraAccessibility.hairlineOpacity(increasedContrast: false)
        )
    }

    @MainActor
    func testPhase12_1C1NativeControlFoundationTokensAndPrimitives() {
        // Approved Control Laboratory geometry tokens: A4-2-52, A1-6, A5-3.
        XCTAssertEqual(AuraDesignMetrics.detailPlayIconCapsuleMinWidth, 52)
        XCTAssertEqual(AuraDesignMetrics.minimalCircleLabelSize, 32)
        XCTAssertEqual(AuraDesignMetrics.detailSeasonSpacing, 22)

        // Verify A1-6 minimal circular control (symbol convenience + custom label), A4-2-52 Play capsule,
        // A2-1 native Menu, and A3-3b `.regularMaterial` container compile and expose expected metadata.
        let minimalSymbol = AuraNativeMinimalCircleButton(
            systemImage: AuraSymbols.subtitles,
            accessibilityTitle: "Subtitles",
            isSelected: true
        ) {}
        XCTAssertEqual(minimalSymbol.accessibilityTitle, "Subtitles")
        XCTAssertTrue(minimalSymbol.isSelected)

        let minimalCustom = AuraNativeMinimalCircleButton(
            accessibilityTitle: "Subtitle Style",
            accessibilityHintText: "Adjust subtitle appearance"
        ) {} label: {
            Text("Aa")
        }
        XCTAssertEqual(minimalCustom.accessibilityTitle, "Subtitle Style")

        let compactPlay = AuraNativePlayCapsuleButton(title: "Play", iconOnly: true) {}
        XCTAssertTrue(compactPlay.iconOnly)
        XCTAssertEqual(compactPlay.title, "Play")

        let moreMenu = AuraNativeMoreMenu {
            Button("Choose Stream Source...") {}
        }
        XCTAssertEqual(moreMenu.accessibilityTitle, "More Options")

        _ = Text("Container").auraNativeMaterialContainerSurface(cornerRadius: 24)
    }

    @MainActor
    func testPhase5NativeDetailFixturesAndOfflinePreviewSeed() {
        #if DEBUG
        XCTAssertTrue(AuraTVApp.isPreviewFixtureArgument("SeriesDetail"))
        XCTAssertTrue(AuraTVApp.isPreviewFixtureArgument("StreamPicker"))

        let vm = DetailViewModel()
        vm.applyOfflineSeriesPreviewFixture()
        XCTAssertEqual(vm.seriesDetail?.name, "Breaking Bad")
        XCTAssertEqual(vm.seriesDetail?.seasons?.count, 3)
        XCTAssertEqual(vm.selectedSeasonNumber, 1)
        XCTAssertEqual(vm.seasonDetail?.episodes?.count, 5)

        let season2 = DetailViewModel.offlinePreviewSeasonDetail(seasonNumber: 2)
        XCTAssertEqual(season2.episodes?.first?.seasonNumber, 2)
        XCTAssertEqual(season2.episodes?.first?.name, "Seven Thirty-Seven")
        #endif
    }

    @MainActor
    func testPhase4BundleAccentColorAssetIsMonochrome() {
        guard let accent = UIColor(
            named: "AccentColor",
            in: .main,
            compatibleWith: UITraitCollection(userInterfaceStyle: .dark)
        ) else {
            XCTFail("Expected monochrome AccentColor in main bundle")
            return
        }
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        XCTAssertTrue(accent.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        XCTAssertLessThan(abs(red - blue), 0.02, "AccentColor must stay monochrome without indigo/blue tint")
        XCTAssertLessThan(abs(green - blue), 0.02, "AccentColor must stay monochrome without color tint")
        XCTAssertGreaterThan(red, 0.9)
    }

    @MainActor
    func testPhase4DebugGalleryFixtureIsolation() {
        #if DEBUG
        XCTAssertTrue(AuraTVApp.isPreviewFixtureArgument("NativeControlGallery"))
        XCTAssertTrue(AuraTVApp.isPreviewFixtureArgument(" nativecontrolgallery "))
        XCTAssertFalse(AuraTVApp.isPreviewFixtureArgument("Home"))
        #endif
    }

    @MainActor
    func testPhase4EquatableCardSnapshotDiffing() {
        let history = WatchHistory(
            tmdbId: 37724,
            mediaType: "series",
            title: "Test Show",
            posterPath: "/poster1.jpg",
            backdropPath: "/backdrop1.jpg",
            currentTime: 600,
            totalDuration: 3600,
            seasonNumber: 1,
            episodeNumber: 1,
            episodeTitle: "Pilot",
            episodeStillPath: "/still1.jpg",
            lastWatched: Date(),
            isCompleted: false
        )
        let before = ContinueWatchingCardSnapshot(item: history)

        // Mutate the underlying SwiftData @Model object in place; value snapshots must catch all visual changes.
        history.currentTime = 1800
        history.episodeTitle = "Second Act"
        history.episodeStillPath = "/still2.jpg"
        history.isCompleted = true
        let after = ContinueWatchingCardSnapshot(item: history)

        XCTAssertNotEqual(before, after)
        XCTAssertEqual(after.progress, 0.5, accuracy: 0.001)
        XCTAssertEqual(after.episodeTitle, "Second Act")
        XCTAssertEqual(after.episodeStillPath, "/still2.jpg")
        XCTAssertTrue(after.isCompleted)

        let watchlistItem = WatchlistItem(
            tmdbId: 37724,
            mediaType: "movie",
            title: "Skyfall",
            posterPath: "/p1.jpg",
            backdropPath: "/b1.jpg"
        )
        let wlBefore = WatchlistCardSnapshot(item: watchlistItem)
        watchlistItem.posterPath = "/p2.jpg"
        let wlAfter = WatchlistCardSnapshot(item: watchlistItem)
        XCTAssertNotEqual(wlBefore, wlAfter)
    }

    @MainActor
    func testPhase6NavigationMemoryReconciliationWhenFocusedItemRemoved() {
        let memory = AuraNavigationMemory.shared
        memory.recordFocus(tab: "Collections", itemId: "collection_movie_37724")
        let reassigned = memory.reconcileFocusedItem(
            tab: "Collections",
            prefix: "collection_",
            validIds: ["collection_series_1396", "collection_movie_335984"]
        )
        XCTAssertTrue(reassigned)
        XCTAssertEqual(memory.lastFocusedId(for: "Collections"), "collection_series_1396")

        // When no matching items remain, stale focus target is cleared cleanly.
        let clearedAfterEmpty = memory.reconcileFocusedItem(
            tab: "Collections",
            prefix: "collection_",
            validIds: []
        )
        XCTAssertFalse(clearedAfterEmpty)
        XCTAssertNil(memory.lastFocusedId(for: "Collections"))

        // Non-matching prefix must remain undisturbed.
        memory.recordFocus(tab: "Home", itemId: "home_movie_37724")
        XCTAssertFalse(memory.reconcileFocusedItem(tab: "Home", prefix: "cw_", validIds: []))
        XCTAssertEqual(memory.lastFocusedId(for: "Home"), "home_movie_37724")

        // Programmatic focus guard rejects transient default-focus clobbering until target focuses.
        memory.requestProgrammaticFocus(tab: "Home", itemId: "cw_movie_37724", scrollId: "cw_movie_37724")
        XCTAssertTrue(memory.shouldYieldInitialFocus(tab: "Home", currentItemId: "home_hero"))
        memory.recordFocus(tab: "Home", itemId: "home_hero", scrollId: "home_top_anchor")
        XCTAssertEqual(memory.lastFocusedId(for: "Home"), "cw_movie_37724")
        memory.recordFocus(tab: "Home", itemId: "cw_movie_37724")
        XCTAssertFalse(memory.shouldYieldInitialFocus(tab: "Home", currentItemId: "home_hero"))
        memory.recordFocus(tab: "Home", itemId: "home_hero", scrollId: "home_top_anchor")
        XCTAssertEqual(memory.lastFocusedId(for: "Home"), "home_hero")
    }

    @MainActor
    func testPhase6DebugCatalogPreviewSeedsRemainIsolatedAndNonEmpty() {
        #if DEBUG
        let container = AuraTVApp.makeResilientModelContainer(inMemory: true)
        let homeVM = HomeViewModel()
        let moviesVM = MoviesViewModel()
        let seriesVM = SeriesViewModel()
        let searchVM = SearchViewModel()

        ScreenshotPreviewStoreFactory.seedStandardPreviewCatalogIfNeeded(
            context: container.mainContext,
            homeViewModel: homeVM,
            moviesViewModel: moviesVM,
            seriesViewModel: seriesVM,
            searchViewModel: searchVM
        )
        XCTAssertFalse(homeVM.continueWatching.isEmpty)
        XCTAssertFalse(homeVM.trendingMovies.isEmpty)
        XCTAssertFalse(moviesVM.popularMovies.isEmpty)
        XCTAssertFalse(seriesVM.popularSeries.isEmpty)

        searchVM.applyDebugSearchPreview(query: "Skyfall")
        XCTAssertEqual(searchVM.query, "Skyfall")
        XCTAssertEqual(searchVM.searchResults.count, 5)
        XCTAssertEqual(searchVM.searchResults.filter(\.isMovie).count, 4)
        XCTAssertEqual(searchVM.searchResults.filter { !$0.isMovie }.count, 1)
        #endif
    }

    @MainActor
    func testPhase7NativeSidebarMetricsAndRefreshTabPreservation() async {
        XCTAssertEqual(AuraDesignMetrics.catalogHeaderTopPadding, 28)
        XCTAssertEqual(AuraDesignMetrics.homeSectionSpacing, 26)
        XCTAssertEqual(AuraDesignMetrics.homeBottomMargin, 72)

        XCTAssertEqual(
            ContentView.AppTab.allCases.map(\.rawValue),
            ["Search", "Home", "Series", "Movies", "Collections", "Settings"]
        )

        // Programmatic focus restoration memory preserves Home target across navigation transitions.
        let memory = AuraNavigationMemory.shared
        memory.activeTabKey = ContentView.AppTab.home.rawValue
        memory.requestProgrammaticFocus(tab: ContentView.AppTab.home.rawValue, itemId: "home_movie_37724", scrollId: "home_row_movies")
        XCTAssertEqual(memory.lastFocusedId(for: ContentView.AppTab.home.rawValue), "home_movie_37724")
        XCTAssertEqual(memory.lastScrollId(for: ContentView.AppTab.home.rawValue), "home_row_movies")
        memory.recordFocus(tab: ContentView.AppTab.home.rawValue, itemId: "home_movie_37724", scrollId: "home_row_movies")
        XCTAssertNil(memory.pendingFocusTarget(for: ContentView.AppTab.home.rawValue))

        // Refresh coordinator & concurrent task-group refresh preserve active tab without needing a 7th sidebar row.
        let coordinator = AuraLibraryRefreshCoordinator.shared
        let initialCount = coordinator.refreshRequestCount
        coordinator.requestRefresh()
        XCTAssertEqual(coordinator.refreshRequestCount, initialCount + 1)

        actor RefreshRecorder {
            var seriesCalled = false
            var moviesCalled = false
            func markSeries() { seriesCalled = true }
            func markMovies() { moviesCalled = true }
        }

        let recorder = RefreshRecorder()
        var refreshedHome = false
        await ContentView.performSidebarRefresh(
            home: { refreshedHome = true },
            series: { await recorder.markSeries() },
            movies: { await recorder.markMovies() }
        )
        let refreshedSeries = await recorder.seriesCalled
        let refreshedMovies = await recorder.moviesCalled
        XCTAssertTrue(refreshedHome && refreshedSeries && refreshedMovies)
        XCTAssertEqual(memory.activeTabKey, ContentView.AppTab.home.rawValue)
    }

    @MainActor
    func testPhase71ApprovedCatalogGeometryExact16By9AndSecondaryPreferences() {
        let exact16x9 = 16.0 / 9.0

        // 1. All Home & Catalog landscape card sizes maintain exact 16:9 ratio.
        let homeSize = AuraDesignMetrics.homeShelfCardSize
        XCTAssertEqual(homeSize.width / homeSize.height, exact16x9, accuracy: 0.001)
        let cwSize = AuraDesignMetrics.continueWatchingCardSize
        XCTAssertEqual(cwSize.width / cwSize.height, exact16x9, accuracy: 0.001)
        let landscapeSize = AuraDesignMetrics.landscapeCardSize
        XCTAssertEqual(landscapeSize.width / landscapeSize.height, exact16x9, accuracy: 0.001)

        // 2. Shared 4-column Catalog grid geometry at 1920pt standard Apple TV width.
        let availableWidth: CGFloat = 1920 - (AuraDesignMetrics.screenHorizontalInset * 2)
        let gridSize = AuraDesignMetrics.catalogGridCardSize(forAvailableWidth: availableWidth)
        XCTAssertEqual(AuraDesignMetrics.catalogGridColumns, 4)
        XCTAssertEqual(gridSize, CGSize(width: 416, height: 234))
        XCTAssertEqual(gridSize.width / gridSize.height, exact16x9, accuracy: 0.001)
        let occupiedGridWidth = (gridSize.width * 4) + (AuraDesignMetrics.catalogGridSpacing * 3) + (AuraDesignMetrics.screenHorizontalInset * 2)
        XCTAssertEqual(occupiedGridWidth, 1920, accuracy: 1)

        // 3. Home horizontal row fits 5 visible cards cleanly across 1920pt viewport.
        let fiveCardsWidth = AuraDesignMetrics.screenHorizontalInset + (homeSize.width * 5) + (AuraDesignMetrics.homeShelfCardSpacing * 4)
        XCTAssertLessThanOrEqual(fiveCardsWidth, 1920)
        XCTAssertGreaterThanOrEqual(fiveCardsWidth, 1800)

        // 4. Neutral metadata formatting matches approved Home lower-left hero and Catalog below-card order.
        XCTAssertEqual(
            AuraMediaMetadataLineView.accessibleText(year: "2026", rating: 7.3, genre: "Sci-Fi, Drama", placement: .trailing),
            "2026 · Sci-Fi, Drama · ★ 7.3"
        )
        XCTAssertEqual(
            AuraMediaMetadataLineView.accessibleText(year: "2008", rating: 9.0, genre: "Drama", placement: .afterYear),
            "2008 · ★ 9.0 · Drama"
        )

        // 5. Secondary catalog category & Collections sort preferences remain intact without visible chip bars.
        let prefs = AuraCatalogPreferences.shared
        let prevMovies = prefs.moviesCategory
        let prevSeries = prefs.seriesCategory
        let prevSort = prefs.collectionsSortOrder
        prefs.moviesCategory = .topRated
        prefs.seriesCategory = .onTheAir
        prefs.collectionsSortOrder = .highestRated
        XCTAssertEqual(prefs.moviesCategory, .topRated)
        XCTAssertEqual(prefs.seriesCategory, .onTheAir)
        XCTAssertEqual(prefs.collectionsSortOrder, .highestRated)
        prefs.moviesCategory = prevMovies
        prefs.seriesCategory = prevSeries
        prefs.collectionsSortOrder = prevSort
    }

    @MainActor
    func testPhase72ImageFallbackStaleGuardAndVerifiedPreviewFixtures() async {
        // 1. Ordered unique image candidates deduplicate while retaining primary-then-fallback priority.
        let primaryURL = URL(string: "https://image.tmdb.org/t/p/w780/broken_backdrop.jpg")!
        let posterFallbackURL = URL(string: "https://image.tmdb.org/t/p/w780/valid_poster.jpg")!
        let catalogFallbackURL = URL(string: "https://image.tmdb.org/t/p/w780/catalog_backup.jpg")!

        let ordered = AuraImageLoadResolver.uniqueCandidates(
            primary: primaryURL,
            fallbacks: [primaryURL, posterFallbackURL, catalogFallbackURL, posterFallbackURL]
        )
        XCTAssertEqual(ordered, [primaryURL, posterFallbackURL, catalogFallbackURL])

        // 2. Async image resolver falls through failing primary URL and resolves first valid fallback.
        let syntheticImage = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 9)).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 9))
        }
        let resolved = await AuraImageLoadResolver.resolveFirstAvailable(candidates: ordered) { url in
            url == posterFallbackURL ? syntheticImage : nil
        }
        XCTAssertEqual(resolved?.url, posterFallbackURL)
        XCTAssertNotNil(resolved?.image)

        // 3. Stale response guard prevents obsolete task results from overwriting active state.
        XCTAssertTrue(AuraImageLoadResolver.shouldApplyAsyncResult(activeKey: "keyB", expectedKey: "keyB", isCancelled: false))
        XCTAssertFalse(AuraImageLoadResolver.shouldApplyAsyncResult(activeKey: "keyC", expectedKey: "keyB", isCancelled: false))
        XCTAssertFalse(AuraImageLoadResolver.shouldApplyAsyncResult(activeKey: "keyB", expectedKey: "keyB", isCancelled: true))

        // 4. Shared catalog hero fallback retains valid poster / last valid hero / alternate item backdrops.
        let brokenCard = AuraCatalogCardModel(
            id: "series_84773",
            tmdbId: 84773,
            mediaType: "series",
            title: "The Rings of Power",
            year: "2022",
            rating: 7.2,
            genre: "Sci-Fi",
            fallbackSubtitle: "TV Series",
            posterPath: "/bMXWXKM9ydUmMTNvDnYo9QtCBRt.jpg",
            backdropPath: "/nonexistent.jpg",
            accessibilityId: "card-series-84773",
            isWatched: false,
            placeholderIcon: "tv"
        )
        let healthyCard = AuraCatalogCardModel(
            id: "series_1396",
            tmdbId: 1396,
            mediaType: "series",
            title: "Breaking Bad",
            year: "2008",
            rating: 9.0,
            genre: "Drama",
            fallbackSubtitle: "TV Series",
            posterPath: "/anFx9aTOOYqgS3v7x3R84Kz67ly.jpg",
            backdropPath: "/tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg",
            accessibilityId: "card-series-1396",
            isWatched: false,
            placeholderIcon: "tv"
        )
        let heroCandidates = AuraCatalogHeroFallback.orderedURLs(
            activeItem: brokenCard,
            displayedBackdropPath: brokenCard.backdropPath,
            items: [healthyCard, brokenCard],
            lastValidHeroURL: catalogFallbackURL,
            imageURLBuilder: { path, size in URL(string: "https://image.tmdb.org/t/p/\(size)\(path)") }
        )
        XCTAssertEqual(heroCandidates.first?.absoluteString, "https://image.tmdb.org/t/p/w780/nonexistent.jpg")
        XCTAssertTrue(heroCandidates.contains { $0.absoluteString.hasSuffix("/bMXWXKM9ydUmMTNvDnYo9QtCBRt.jpg") })
        XCTAssertTrue(heroCandidates.contains(catalogFallbackURL))
        XCTAssertTrue(heroCandidates.contains { $0.absoluteString.hasSuffix("/tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg") })

        // 5. Verified DEBUG fixture artwork paths are populated with live-verified TMDB paths.
        let seriesVM = SeriesViewModel()
        seriesVM.applyDebugCatalogPreviewIfEmpty()
        let rings = seriesVM.popularSeries.first(where: { $0.id == 84773 })
        XCTAssertEqual(rings?.backdropPath, "/uVOcz7JBOuZxsx9IYpx6Ah174LX.jpg")
        XCTAssertTrue(seriesVM.popularSeries.allSatisfy { ($0.backdropPath ?? "").hasSuffix(".jpg") })

        let moviesVM = MoviesViewModel()
        moviesVM.applyDebugCatalogPreviewIfEmpty()
        let dune = moviesVM.popularMovies.first(where: { $0.id == 438631 })
        XCTAssertEqual(dune?.backdropPath, "/xS0g3s4blsiPmtpjjb7chFjI1ip.jpg")
        XCTAssertTrue(moviesVM.popularMovies.allSatisfy { ($0.backdropPath ?? "").hasSuffix(".jpg") })
    }

    @MainActor
    func testPhase8UnifiedDetailSeasonOrderingCachingAndPersonPresentation() async {
        // 1. Season ordering keeps numbered seasons ascending and preserves Specials (0) at the end.
        let unorderedSeasons = [
            TMDBSeason(id: 30, name: "Specials", seasonNumber: 0, episodeCount: 4, posterPath: nil, overview: nil, airDate: nil),
            TMDBSeason(id: 33, name: "Season 3", seasonNumber: 3, episodeCount: 10, posterPath: nil, overview: nil, airDate: nil),
            TMDBSeason(id: 31, name: "Season 1", seasonNumber: 1, episodeCount: 10, posterPath: nil, overview: nil, airDate: nil),
            TMDBSeason(id: 32, name: "", seasonNumber: 2, episodeCount: 10, posterPath: nil, overview: nil, airDate: nil)
        ]
        let ordered = AuraSeasonDisplayOrdering.orderedSeasons(from: unorderedSeasons)
        XCTAssertEqual(ordered.map(\.seasonNumber), [1, 2, 3, 0])
        XCTAssertEqual(AuraSeasonDisplayOrdering.label(for: ordered[1]), "Season 2")
        XCTAssertEqual(AuraSeasonDisplayOrdering.label(for: ordered[3]), "Specials")

        // 2. DetailViewModel season cache avoids redundant fetches when toggling back to an already-loaded season.
        let vm = DetailViewModel()
        let cachedS2 = TMDBSeasonDetail(episodes: [
            TMDBEpisode(id: 901, name: "Cached Ep 1", overview: "Cached", episodeNumber: 1, seasonNumber: 2, stillPath: "/ep1.jpg", airDate: "2024-01-01", voteAverage: 8.2, runtime: 48)
        ])
        vm.seedCachedSeasonForTesting(seriesId: 999999, seasonNumber: 2, detail: cachedS2)
        XCTAssertTrue(vm.isSeasonCached(seriesId: 999999, seasonNumber: 2))
        await vm.loadSeasonDetail(seriesId: 999999, seasonNumber: 2)
        XCTAssertEqual(vm.selectedSeasonNumber, 2)
        XCTAssertEqual(vm.seasonDetail?.episodes?.first?.name, "Cached Ep 1")
        XCTAssertNil(vm.error)

        // 3. Person hero resolver picks landscape (>= 1.25 aspect), proportional portrait fallback, or neutral fallback.
        let portraitOnlyPerson = TMDBPersonDetail(
            id: 1,
            name: "Actor Example",
            birthday: "1980-05-10",
            placeOfBirth: "London, England, UK",
            profilePath: "/portrait_only.jpg",
            knownForDepartment: "Acting",
            images: TMDBPersonImagesResponse(profiles: [
                TMDBImageAsset(filePath: "/portrait_only.jpg", iso6391: nil, aspectRatio: 0.667, width: 1000, height: 1500)
            ]),
            taggedImages: TMDBPersonTaggedImagesResponse(results: [
                TMDBImageAsset(filePath: "/poster_tagged.jpg", iso6391: nil, aspectRatio: 0.667, width: 1000, height: 1500)
            ])
        )
        XCTAssertEqual(
            TMDBPersonPresentationHelper.resolveHeroArtwork(detail: portraitOnlyPerson, initialProfilePath: nil),
            .portrait("/portrait_only.jpg")
        )
        XCTAssertEqual(
            TMDBPersonPresentationHelper.resolveHeroArtwork(detail: portraitOnlyPerson, initialProfilePath: "/portrait_only.jpg", forceFallback: true),
            .fallback
        )

        let landscapePerson = TMDBPersonDetail(
            id: 2,
            name: "Director Example",
            birthday: "1970-01-01",
            deathday: "2020-02-02",
            placeOfBirth: "Dublin, Ireland",
            profilePath: "/portrait.jpg",
            knownForDepartment: "Directing",
            taggedImages: TMDBPersonTaggedImagesResponse(results: [
                TMDBImageAsset(filePath: "/wide_still.jpg", iso6391: nil, aspectRatio: 1.778, width: 1920, height: 1080)
            ])
        )
        XCTAssertEqual(
            TMDBPersonPresentationHelper.resolveHeroArtwork(detail: landscapePerson, initialProfilePath: nil),
            .landscape("/wide_still.jpg")
        )

        let fixedDate = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01 UTC
        let metaLiving = TMDBPersonPresentationHelper.compactMetadataLine(
            detail: portraitOnlyPerson,
            initialKnownFor: nil,
            referenceDate: fixedDate
        )
        XCTAssertEqual(metaLiving, "Actor · UK · 1980 (45)")
        let metaDeceased = TMDBPersonPresentationHelper.compactMetadataLine(
            detail: landscapePerson,
            initialKnownFor: nil,
            referenceDate: fixedDate
        )
        XCTAssertEqual(metaDeceased, "Director · Ireland · 1970–2020")

        // 4. Unified 16:9 detail shelf geometry & 4-column person filmography grid geometry.
        XCTAssertEqual(AuraDesignMetrics.detailShelfCardSize, CGSize(width: 336, height: 189))
        XCTAssertEqual(AuraDesignMetrics.detailShelfCardSize.width / AuraDesignMetrics.detailShelfCardSize.height, 16.0 / 9.0, accuracy: 0.001)
        let personGridCard = AuraDesignMetrics.catalogGridCardSize(forAvailableWidth: 1920 - (AuraDesignMetrics.screenHorizontalInset * 2))
        XCTAssertEqual(personGridCard, CGSize(width: 416, height: 234))

        let mockWorks: [TMDBPersonCredit] = (1...5).map { idx in
            TMDBPersonCredit(
                id: idx, mediaType: idx == 5 ? "tv" : "movie",
                title: idx == 5 ? nil : "Film \(idx)", name: idx == 5 ? "Series \(idx)" : nil,
                character: nil, job: nil, overview: nil, posterPath: "/p\(idx).jpg", backdropPath: "/b\(idx).jpg",
                releaseDate: "2024-01-01", firstAirDate: nil, voteAverage: 8.0, voteCount: 100, popularity: Double(10 - idx), genreIds: [18], originCountry: nil
            )
        }
        let split = TMDBPersonPresentationHelper.splitFilmographySections(from: mockWorks)
        XCTAssertEqual(split.knownFor.count, 4)
        XCTAssertEqual(split.movies.count, 4)
        XCTAssertEqual(split.series.count, 1)
    }

    @MainActor
    func testPhase8_1VisualCorrectionsMetadataNativeFocusAndShelfOrder() {
        // 1. Audited TechnicalMetadataBadgeStrip must not invent unverified capabilities.
        let defaultStrip = TechnicalMetadataBadgeStrip(rating: 7.3)
        XCTAssertTrue(defaultStrip.badges.isEmpty)
        XCTAssertFalse(defaultStrip.badges.contains("4K"))
        XCTAssertFalse(defaultStrip.badges.contains("DOLBY_VISION"))

        // 2. Detail hero inline metadata combines primary tokens and neutral rating at trailing end without season labels.
        let movieMetadata = AuraMediaMetadataLineView.accessibleText(
            year: "2012 · PG-13 · 2h 23m · Action, Adventure",
            rating: 7.3,
            genre: nil,
            placement: .trailing
        )
        XCTAssertEqual(movieMetadata, "2012 · PG-13 · 2h 23m · Action, Adventure · ★ 7.3")
        XCTAssertFalse(movieMetadata.contains("4K"))
        XCTAssertFalse(movieMetadata.contains("Dolby"))
        XCTAssertFalse(movieMetadata.contains("Recently Added"))
        XCTAssertFalse(movieMetadata.contains("Season"))

        // 3. Offline Skyfall fixture seeds real movie recommendations without episode metadata.
        #if DEBUG
        let vm = DetailViewModel()
        vm.applyOfflineMoviePreviewFixture()
        XCTAssertFalse(vm.similarMovies.isEmpty)
        for rec in vm.similarMovies {
            XCTAssertFalse(rec.title.contains("S1, E"))
            XCTAssertFalse(rec.title.contains("Episode"))
        }
        #endif
    }

    @MainActor
    func testPhase9StreamPickerFormattingAndChangeArtworkDraft() {
        // 1. Verified capability formatting never fabricates unverified badges on plain streams.
        let plainStream = makeStream(
            name: "Direct Source",
            title: "Example.Video.mp4",
            url: "https://cdn.example/plain.mp4"
        )
        let plainPresentation = AuraStreamPresentationHelper.cardPresentation(for: plainStream, index: 0)
        XCTAssertEqual(plainPresentation.headline, "Example.Video.mp4")
        XCTAssertFalse(plainPresentation.headline.contains("4K"))
        XCTAssertFalse(plainPresentation.headline.contains("Dolby"))
        XCTAssertFalse(plainPresentation.headline.contains("HDR"))
        XCTAssertNil(plainPresentation.detailLine)
        XCTAssertFalse(plainPresentation.isCached)
        XCTAssertFalse(plainPresentation.sourceLine?.contains("Cached") ?? false)

        // 2. Verified 4K DV cached stream displays concise facts accurately without inventing extras.
        let verifiedStream = makeStream(
            name: "[RD+] Torrentio\n4K DV",
            title: "Skyfall.2012.2160p.UHD.BluRay.DoVi.TrueHD.7.1.HEVC\n💾 42.8 GB · ⚡ Cached",
            url: "https://cdn.example/verified-4k.mkv"
        )
        let verifiedPresentation = AuraStreamPresentationHelper.cardPresentation(for: verifiedStream, index: 0)
        XCTAssertTrue(verifiedPresentation.headline.contains("4K"))
        XCTAssertTrue(verifiedPresentation.headline.contains("Dolby Vision"))
        XCTAssertNotNil(verifiedPresentation.detailLine)
        XCTAssertTrue(verifiedPresentation.isCached)
        XCTAssertTrue(verifiedPresentation.sourceLine?.contains("Cached") == true)

        // 3. Long provider strings & large stream lists preserve ordering and map safely.
        let longProvider = String(repeating: "VeryLongAddonProviderName-", count: 6)
        let largeList = (0..<120).map { idx in
            makeStream(
                name: "\(longProvider)\(idx)\n1080p",
                title: "Movie.2026.1080p.WEB-DL.AAC.2.0.Item.\(idx).mkv",
                url: "https://cdn.example/stream-\(idx).mkv"
            )
        }
        let presentations = largeList.enumerated().map { idx, stream in
            AuraStreamPresentationHelper.cardPresentation(for: stream, index: idx)
        }
        XCTAssertEqual(presentations.count, 120)
        XCTAssertTrue(presentations.allSatisfy { !$0.headline.isEmpty })

        // 4. Play Best delegates identically to StreamAutoSelector without reordering input streams.
        let mixedStreams = [plainStream, verifiedStream]
        XCTAssertEqual(
            AuraStreamPresentationHelper.bestStream(in: mixedStreams)?.url,
            StreamAutoSelector.selectBestStream(from: mixedStreams)?.url
        )
        XCTAssertNil(AuraStreamPresentationHelper.bestStream(in: []))

        // 5. Artwork URL resolution preserves absolute HTTPS links and maps relative TMDB paths with requested size.
        XCTAssertEqual(
            AuraStreamPresentationHelper.resolveArtworkURL(pathOrURL: "https://image.tmdb.org/t/p/original/abc.jpg")?.absoluteString,
            "https://image.tmdb.org/t/p/original/abc.jpg"
        )
        XCTAssertTrue(
            AuraStreamPresentationHelper.resolveArtworkURL(pathOrURL: "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg", size: "w500")?.absoluteString.contains("/w500/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg") == true
        )
        XCTAssertNil(AuraStreamPresentationHelper.resolveArtworkURL(pathOrURL: "   "))

        // 6. ChangeArtwork preview-vs-committed draft never mutates committed selection until Apply.
        var draft = AuraArtworkSelectionDraft()
        draft.syncCommitted(backdrop: "/b1.jpg", poster: "/p1.jpg", logo: "/l1.png")
        XCTAssertEqual(draft.activePreviewPath(for: .backdrops), "/b1.jpg")
        XCTAssertEqual(draft.committedPath(for: .backdrops), "/b1.jpg")
        XCTAssertFalse(draft.hasUncommittedChange(for: .backdrops))

        draft.preview("/b2.jpg", category: .backdrops)
        XCTAssertEqual(draft.activePreviewPath(for: .backdrops), "/b2.jpg")
        XCTAssertEqual(draft.committedPath(for: .backdrops), "/b1.jpg")
        XCTAssertTrue(draft.hasUncommittedChange(for: .backdrops))

        draft.discardUncommitted()
        XCTAssertEqual(draft.activePreviewPath(for: .backdrops), "/b1.jpg")
        XCTAssertFalse(draft.hasUncommittedChange(for: .backdrops))

        draft.preview("/b3.jpg", category: .backdrops)
        draft.markCommitted("/b3.jpg", category: .backdrops)
        XCTAssertEqual(draft.committedPath(for: .backdrops), "/b3.jpg")
        XCTAssertEqual(draft.activePreviewPath(for: .backdrops), "/b3.jpg")
        XCTAssertFalse(draft.hasUncommittedChange(for: .backdrops))
    }

    private actor Phase10MockSearchRecorder {
        var executedQueries: [String] = []
        var failNext = false
        func record(_ q: String) -> Bool {
            executedQueries.append(q)
            if failNext {
                failNext = false
                return true
            }
            return false
        }
        func setFailNext(_ value: Bool) { failNext = value }
        func snapshot() -> [String] { executedQueries }
    }

    @MainActor
    func testPhase10_1SearchConcurrencyCategoriesAndSettingsPolicy() async throws {
        // 1. Real multi-category resolver: networks, franchises, and deduplication.
        XCTAssertEqual(AuraSearchQueryResolver.matchNetwork(for: "HBO")?.id, 49)
        XCTAssertEqual(AuraSearchQueryResolver.matchNetwork(for: "  cbs ")?.id, 16)
        XCTAssertEqual(AuraSearchQueryResolver.matchNetwork(for: "Apple TV+")?.id, 2552)
        XCTAssertEqual(AuraSearchQueryResolver.matchFranchiseAlias(for: "MCU")?.collectionQuery, "Avengers")
        XCTAssertEqual(AuraSearchQueryResolver.matchFranchiseAlias(for: "LOTR")?.displayName, "The Lord of the Rings")
        XCTAssertEqual(AuraSearchQueryResolver.matchFranchiseAlias(for: "ASOIAF")?.fallbackSearchQuery, "Game of Thrones")

        let dupMovie = TMDBSearchResult(id: 37724, mediaType: "movie", title: "Skyfall", name: nil, overview: nil, posterPath: nil, backdropPath: "/b.jpg", releaseDate: "2012-10-25", firstAirDate: nil, voteAverage: 7.3, genreIds: [28])
        let dupSeries = TMDBSearchResult(id: 37724, mediaType: "tv", title: nil, name: "Skyfall Series", overview: nil, posterPath: nil, backdropPath: nil, releaseDate: nil, firstAirDate: "2024-01-01", voteAverage: 8.0, genreIds: [18])
        let deduped = AuraSearchQueryResolver.deduplicate([dupMovie, dupMovie, dupSeries])
        XCTAssertEqual(deduped.count, 2)
        XCTAssertEqual(deduped.map(\.uniqueKey), ["movie_37724", "tv_37724"])

        // 2. SearchViewModel cancellation, stale out-of-order response prevention, and duplicate-request suppression.
        let recorder = Phase10MockSearchRecorder()
        let vm = SearchViewModel(debounceInterval: .milliseconds(20)) { query in
            let shouldFail = await recorder.record(query)
            if query == "SlowOld" {
                try await Task.sleep(for: .milliseconds(160))
            } else {
                try await Task.sleep(for: .milliseconds(10))
            }
            if shouldFail {
                throw URLError(.notConnectedToInternet)
            }
            if query == "EmptyQuery" {
                return AuraSearchResponsePayload(results: [], addonResults: [], contextBanner: nil)
            }
            let result = TMDBSearchResult(
                id: query == "SlowOld" ? 1 : 2,
                mediaType: "movie",
                title: query,
                name: nil,
                overview: nil,
                posterPath: nil,
                backdropPath: "/x.jpg",
                releaseDate: "2026-01-01",
                firstAirDate: nil,
                voteAverage: 7.9,
                genreIds: [28]
            )
            return AuraSearchResponsePayload(results: [result], addonResults: [], contextBanner: nil)
        }

        // Start slower old query, then rapidly supersede with newer query -> old result must NEVER overwrite new.
        vm.query = "SlowOld"
        try await Task.sleep(for: .milliseconds(45))
        vm.query = "FastNew"
        try await Task.sleep(for: .milliseconds(220))
        XCTAssertEqual(vm.searchResults.map(\.displayTitle), ["FastNew"])
        XCTAssertTrue(vm.hasCompletedSearch)
        XCTAssertNil(vm.error)

        // Duplicate query suppression: calling search() again for already-completed "FastNew" does not re-execute.
        let countBeforeDuplicate = await recorder.snapshot().count
        await vm.search(force: false)
        let countAfterDuplicate = await recorder.snapshot().count
        XCTAssertEqual(countAfterDuplicate, countBeforeDuplicate)

        // Empty state verification
        vm.query = "EmptyQuery"
        for _ in 0..<100 where vm.isDebouncePending || vm.isSearching || !vm.hasCompletedSearch {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(vm.hasCompletedSearch)
        XCTAssertTrue(vm.searchResults.isEmpty)
        XCTAssertNil(vm.error)

        // Failure state + retry recovery verification
        await recorder.setFailNext(true)
        vm.query = "BrokenQuery"
        for _ in 0..<100 where vm.isDebouncePending || vm.isSearching || (vm.error == nil && !vm.hasCompletedSearch) {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNotNil(vm.error)
        XCTAssertTrue(vm.searchResults.isEmpty)
        await vm.search(force: true)
        XCTAssertNil(vm.error)
        XCTAssertEqual(vm.searchResults.map(\.displayTitle), ["BrokenQuery"])

        // 3. Single-focus-highlight policy guarantees <= 1 prominent white category highlight across all states.
        for selected in SettingsCategory.allCases {
            // Focus on selected category -> exactly 1 white highlight
            XCTAssertEqual(AuraSettingsHighlightPolicy.prominentWhiteCount(selectedCategory: selected, focusedCategory: selected), 1)
            XCTAssertEqual(AuraSettingsHighlightPolicy.visualState(for: selected, selectedCategory: selected, focusedCategory: selected), .focused)

            // Focus inside right content pane (focusedCategory == nil) -> 0 white category highlights; selected remains distinct
            XCTAssertEqual(AuraSettingsHighlightPolicy.prominentWhiteCount(selectedCategory: selected, focusedCategory: nil), 0)
            XCTAssertEqual(AuraSettingsHighlightPolicy.visualState(for: selected, selectedCategory: selected, focusedCategory: nil), .selectedInactive)

            // Focus on another category -> strictly 1 white highlight (the focused row); selected is .selectedInactive, NEVER white
            for other in SettingsCategory.allCases where other != selected {
                XCTAssertEqual(AuraSettingsHighlightPolicy.prominentWhiteCount(selectedCategory: selected, focusedCategory: other), 1)
                XCTAssertEqual(AuraSettingsHighlightPolicy.visualState(for: other, selectedCategory: selected, focusedCategory: other), .focused)
                XCTAssertEqual(AuraSettingsHighlightPolicy.visualState(for: selected, selectedCategory: selected, focusedCategory: other), .selectedInactive)
            }
        }

        // 4. Settings persistence in isolated in-memory SwiftData container preserves modified & untouched preferences.
        let container = AuraTVApp.makeResilientModelContainer(inMemory: true)
        let context = container.mainContext
        let writer = SettingsViewModel()
        writer.loadSettings(context: context)
        writer.resumePlaybackBehavior = "Resume"
        writer.nextEpisodeBehavior = "On · 5 s"
        writer.playerEngineName = "AVPlayer"
        writer.audioOutputMode = "Stereo"
        writer.subtitleAutoMode = "Always On"
        writer.homeHeroStyle = "Spotlight"
        writer.traktUsername = "aura_tester"
        writer.traktScrobbleEnabled = false
        writer.saveSettings(context: context)

        let reader = SettingsViewModel()
        reader.loadSettings(context: context)
        XCTAssertEqual(reader.resumePlaybackBehavior, "Resume")
        XCTAssertEqual(reader.nextEpisodeBehavior, "On · 5 s")
        XCTAssertEqual(reader.playerEngineName, "AVPlayer")
        XCTAssertEqual(reader.audioOutputMode, "Stereo")
        XCTAssertEqual(reader.subtitleAutoMode, "Always On")
        XCTAssertEqual(reader.homeHeroStyle, "Spotlight")
        XCTAssertEqual(reader.traktUsername, "aura_tester")
        XCTAssertFalse(reader.traktScrobbleEnabled)
        // Untouched defaults preserved intact
        XCTAssertTrue(reader.dolbyVisionEnabled)
        XCTAssertTrue(reader.fixArabicRTL)
        XCTAssertEqual(reader.preferredQuality, "4K")
    }

    private actor Phase10_2UncooperativeSearchMock {
        var calls: [String] = []
        var callIndex: Int = 0
        func nextCall(_ query: String) -> Int {
            calls.append(query)
            callIndex += 1
            return callIndex
        }
        func snapshotCalls() -> [String] { calls }
    }

    @MainActor
    func testPhase10_2SearchPreflightSubmissionCancellationAndResume() async throws {
        // 1. Submitting current query while its request is ALREADY in flight must NOT drop or duplicate the search.
        let inFlightMock = Phase10_2UncooperativeSearchMock()
        let inFlightGate = OSAllocatedUnfairLock<(started: Bool, continuation: CheckedContinuation<Void, Never>?)>(
            initialState: (false, nil)
        )
        let vm1 = SearchViewModel(debounceInterval: .milliseconds(10)) { query in
            let idx = await inFlightMock.nextCall(query)
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                inFlightGate.withLock {
                    $0.started = true
                    $0.continuation = cont
                }
            }
            let result = TMDBSearchResult(id: 100 + idx, mediaType: "movie", title: "\(query)-\(idx)", name: nil, overview: nil, posterPath: nil, backdropPath: nil, releaseDate: "2026-01-01", firstAirDate: nil, voteAverage: 7.5, genreIds: [28])
            return AuraSearchResponsePayload(results: [result])
        }
        vm1.query = "Skyfall"
        for _ in 0..<200 where !inFlightGate.withLock({ $0.started }) {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(inFlightGate.withLock { $0.started }, "In-flight request #1 must have started")
        XCTAssertTrue(vm1.isSearching)
        vm1.submitCurrentQueryImmediately()
        if let cont = inFlightGate.withLock({ state -> CheckedContinuation<Void, Never>? in
            let c = state.continuation
            state.continuation = nil
            return c
        }) {
            cont.resume()
        }
        for _ in 0..<200 where vm1.isSearching {
            try await Task.sleep(for: .milliseconds(10))
        }
        let vm1Calls = await inFlightMock.snapshotCalls()
        XCTAssertEqual(vm1Calls, ["Skyfall"], "Submitting while identical query is already in flight must keep it running without dropping or duplicating")
        XCTAssertEqual(vm1.searchResults.map(\.displayTitle), ["Skyfall-1"])
        XCTAssertFalse(vm1.isSearching)

        // 2. Submitting during a long debounce interval executes immediately without waiting for debounce.
        let debounceMock = Phase10_2UncooperativeSearchMock()
        let vm2 = SearchViewModel(debounceInterval: .seconds(5)) { query in
            _ = await debounceMock.nextCall(query)
            let result = TMDBSearchResult(id: 201, mediaType: "movie", title: query, name: nil, overview: nil, posterPath: nil, backdropPath: nil, releaseDate: "2026-01-01", firstAirDate: nil, voteAverage: 8.0, genreIds: [28])
            return AuraSearchResponsePayload(results: [result])
        }
        vm2.query = "Dune"
        XCTAssertTrue(vm2.isDebouncePending)
        vm2.submitCurrentQueryImmediately()
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(vm2.searchResults.map(\.displayTitle), ["Dune"])
        XCTAssertFalse(vm2.isDebouncePending)
        let vm2Calls = await debounceMock.snapshotCalls()
        XCTAssertEqual(vm2Calls, ["Dune"])

        // 3. Cancelling a query and immediately submitting it again succeeds cleanly.
        let cancelMock = Phase10_2UncooperativeSearchMock()
        let vm3 = SearchViewModel(debounceInterval: .milliseconds(10)) { query in
            let idx = await cancelMock.nextCall(query)
            try await Task.sleep(for: .milliseconds(idx == 1 ? 120 : 20))
            let result = TMDBSearchResult(id: 300 + idx, mediaType: "movie", title: "\(query)-\(idx)", name: nil, overview: nil, posterPath: nil, backdropPath: nil, releaseDate: "2026-01-01", firstAirDate: nil, voteAverage: 8.2, genreIds: [18])
            return AuraSearchResponsePayload(results: [result])
        }
        vm3.query = "Heat"
        try await Task.sleep(for: .milliseconds(35))
        vm3.cancelActiveSearch()
        XCTAssertFalse(vm3.isSearching)
        vm3.submitCurrentQueryImmediately()
        try await Task.sleep(for: .milliseconds(160))
        XCTAssertEqual(vm3.searchResults.map(\.displayTitle), ["Heat-2"], "Immediate resubmission after cancel must not be blocked by stale inFlight state")

        // 4. Leaving (stopPrefetching) and reopening (resumePendingSearchIfNeeded) while a request is pending recovers cleanly.
        let resumeMock = Phase10_2UncooperativeSearchMock()
        let vm4 = SearchViewModel(debounceInterval: .milliseconds(10)) { query in
            let idx = await resumeMock.nextCall(query)
            try await Task.sleep(for: .milliseconds(idx == 1 ? 150 : 15))
            let result = TMDBSearchResult(id: 400 + idx, mediaType: "movie", title: "\(query)-\(idx)", name: nil, overview: nil, posterPath: nil, backdropPath: nil, releaseDate: "2026-01-01", firstAirDate: nil, voteAverage: 7.9, genreIds: [28])
            return AuraSearchResponsePayload(results: [result])
        }
        vm4.query = "Tenet"
        try await Task.sleep(for: .milliseconds(35))
        vm4.stopPrefetching() // simulates leaving Search tab mid-request
        XCTAssertFalse(vm4.isSearching)
        XCTAssertFalse(vm4.hasCompletedSearch)
        vm4.resumePendingSearchIfNeeded() // simulates reopening Search tab
        try await Task.sleep(for: .milliseconds(180))
        XCTAssertEqual(vm4.searchResults.map(\.displayTitle), ["Tenet-2"])
        XCTAssertTrue(vm4.hasCompletedSearch)

        // 5. Out-of-order response from an executor that does NOT cooperate with cancellation must never overwrite newer results.
        let uncoopMock = Phase10_2UncooperativeSearchMock()
        let vm5 = SearchViewModel(debounceInterval: .milliseconds(10)) { query in
            let idx = await uncoopMock.nextCall(query)
            // Deliberately ignore Task cancellation by awaiting a detached sleep
            let delayMs: UInt64 = idx == 1 ? 140 : 15
            await Task.detached {
                try? await Task.sleep(nanoseconds: delayMs * 1_000_000)
            }.value
            let result = TMDBSearchResult(id: 500 + idx, mediaType: "movie", title: "\(query)-call\(idx)", name: nil, overview: nil, posterPath: nil, backdropPath: nil, releaseDate: "2026-01-01", firstAirDate: nil, voteAverage: 8.1, genreIds: [878])
            return AuraSearchResponsePayload(results: [result])
        }
        vm5.query = "Arrival"
        try await Task.sleep(for: .milliseconds(35)) // call #1 running uncooperatively for 140ms
        vm5.cancelActiveSearch()
        vm5.submitCurrentQueryImmediately() // call #2 completes in 15ms
        try await Task.sleep(for: .milliseconds(200)) // wait past call #1's late uncooperative return
        XCTAssertEqual(vm5.searchResults.map(\.displayTitle), ["Arrival-call2"], "Late uncooperative response from call #1 must not overwrite newer call #2")
        XCTAssertFalse(vm5.isSearching)
    }

    // MARK: - Phase 10.2 Player HUD, Audio, Source Info & Progressive Stream Focus Tests

    @MainActor
    func testPhase10_2ProgressiveStreamPickerFocusIdentityReconciliation() {
        let s1 = StremioStream(
            name: "[RD+] Torrentio\n4K DV",
            title: "Skyfall.2012.2160p.REMUX.DV.MKV\n42.8 GB · ⚡ Cached",
            url: "https://cdn.example/stream-1.mkv"
        )
        let s2 = StremioStream(
            name: "[PM+] MediaFusion\n4K HDR10",
            title: "Skyfall.2012.2160p.WEB-DL.HDR10.MKV\n24.6 GB · ⚡ Cached",
            url: "https://cdn.example/stream-2.mkv"
        )
        let s3 = StremioStream(
            name: "Comet\n1080p BluRay",
            title: "Skyfall.2012.1080p.BluRay.MKV\n14.2 GB",
            url: "https://cdn.example/stream-3.mkv"
        )
        let s4 = StremioStream(
            name: "Peerflix\n1080p WEB-DL",
            title: "Skyfall.2012.1080p.WEB-DL.MKV\n6.8 GB",
            url: "https://cdn.example/stream-4.mkv"
        )

        // 1. Initial focus prefers selectedStream; otherwise first playable stream.
        let initialItems = AuraStreamPickerIdentity.identify([s2, s3])
        XCTAssertEqual(
            AuraStreamPickerFocusResolver.initialFocus(in: initialItems, selectedStream: s3, hasError: false, canRetry: true),
            .stream(initialItems[1].stableId)
        )
        let focusedMediaFusionId = initialItems[0].stableId

        // 2. Progressive insertion BEFORE focused stream keeps focus strictly on MediaFusion (now index 1).
        let afterInsert = AuraStreamPickerIdentity.identify([s1, s2, s3, s4])
        XCTAssertEqual(afterInsert[1].stableId, focusedMediaFusionId)
        XCTAssertEqual(
            AuraStreamPickerFocusResolver.reconcileFocus(
                currentFocusedStreamId: focusedMediaFusionId,
                previousItems: initialItems,
                newItems: afterInsert,
                selectedStream: nil,
                hasError: false,
                canRetry: true
            ),
            .stream(focusedMediaFusionId)
        )

        // 3. Reordering streams keeps focus locked on the same stream identity regardless of new index.
        let reordered = AuraStreamPickerIdentity.identify([s4, s3, s1, s2])
        XCTAssertEqual(reordered[3].stableId, focusedMediaFusionId)
        XCTAssertEqual(
            AuraStreamPickerFocusResolver.reconcileFocus(
                currentFocusedStreamId: focusedMediaFusionId,
                previousItems: afterInsert,
                newItems: reordered,
                selectedStream: nil,
                hasError: false,
                canRetry: true
            ),
            .stream(focusedMediaFusionId)
        )

        // 4. Removal of focused stream falls back safely to nearest surviving neighbor.
        let withoutFocused = AuraStreamPickerIdentity.identify([s4, s3, s1])
        XCTAssertEqual(
            AuraStreamPickerFocusResolver.reconcileFocus(
                currentFocusedStreamId: focusedMediaFusionId,
                previousItems: reordered,
                newItems: withoutFocused,
                selectedStream: nil,
                hasError: false,
                canRetry: true
            ),
            .stream(withoutFocused[2].stableId)
        )

        // 5. Removal of ALL streams falls back cleanly to retry or close.
        XCTAssertEqual(
            AuraStreamPickerFocusResolver.reconcileFocus(
                currentFocusedStreamId: focusedMediaFusionId,
                previousItems: reordered,
                newItems: [],
                selectedStream: nil,
                hasError: true,
                canRetry: true
            ),
            .retry
        )
        XCTAssertEqual(
            AuraStreamPickerFocusResolver.reconcileFocus(
                currentFocusedStreamId: focusedMediaFusionId,
                previousItems: reordered,
                newItems: [],
                selectedStream: nil,
                hasError: false,
                canRetry: false
            ),
            .close
        )

        // 6. Duplicate URLs get deterministic disambiguated identities without SwiftUI ForEach collisions.
        let dupes = AuraStreamPickerIdentity.identify([s1, s1])
        XCTAssertEqual(dupes.count, 2)
        XCTAssertNotEqual(dupes[0].stableId, dupes[1].stableId)
        XCTAssertTrue(AuraStreamPickerIdentity.matchesSelected(s2, selected: s2))
        XCTAssertFalse(AuraStreamPickerIdentity.matchesSelected(s1, selected: s2))

        // 7. First streams arriving from an empty loading list assign initial focus cleanly.
        XCTAssertEqual(
            AuraStreamPickerFocusResolver.reconcileFocus(
                currentFocusedStreamId: nil,
                previousItems: [],
                newItems: initialItems,
                selectedStream: nil,
                hasError: false,
                canRetry: false
            ),
            .stream(initialItems[0].stableId)
        )
    }

    @MainActor
    func testPhase10_2SourceInfoSanitizationTruthfulFormattingAndAudioTracks() {
        // 1. Source Information separates runtime media from source metadata and strips secrets/URLs/tokens.
        let secretStream = StremioStream(
            name: "[RD+] Torrentio\n4K DV",
            title: "Skyfall.2012.2160p.UHD.BluRay.REMUX.DV.HEVC https://user:secretpass@rd.private.invalid/dl/file.mkv?apikey=TOPSECRET123&token=eyJhbGciOiJIUzI1NiJ9.payloadpayload.sigvalue\n42.8 GB · ⚡ Cached",
            url: "https://user:secretpass@rd.private.invalid/dl/abcdef0123456789abcdef0123456789/skyfall.mkv?token=SECRET_TOKEN_999&expires=999999"
        )
        var runtimeStats = PlaybackStats()
        runtimeStats.activeEngine = "AetherEngine"
        runtimeStats.resolution = "3840x2160"
        runtimeStats.sourceFrameRate = "23.98 fps"
        runtimeStats.videoCodec = "HEVC"
        runtimeStats.dynamicRange = "Dolby Vision"
        runtimeStats.dolbyVisionStatus = "Profile 8.1"
        runtimeStats.audioCodec = "TrueHD Atmos"
        runtimeStats.audioChannels = "7.1"
        runtimeStats.videoBitrate = "48.4 Mbps"
        runtimeStats.containerFormat = "MKV"

        let snapshot = AuraSourceInfoBuilder.build(
            stream: secretStream,
            stats: runtimeStats,
            activeEngine: "AetherEngine",
            activeAudioTrack: nil
        )
        XCTAssertTrue(snapshot.hasMediaMetadata)
        XCTAssertEqual(snapshot.activeEngine, "AetherEngine")
        XCTAssertEqual(snapshot.headerBadge, "4K")
        XCTAssertEqual(snapshot.runtimeRows.first(where: { $0.label == "Frame Rate" })?.value, "23.98 fps")
        XCTAssertEqual(snapshot.runtimeRows.first(where: { $0.label == "Dolby Vision" })?.value, "Profile 8.1")
        XCTAssertEqual(snapshot.runtimeRows.first(where: { $0.label == "Container" })?.value, "MKV")
        XCTAssertEqual(snapshot.sourceRows.first(where: { $0.label == "Cache Status" })?.value, "Cached (Instant)")

        let allRenderedValues = (snapshot.runtimeRows + snapshot.sourceRows).map(\.value).joined(separator: " ")
        XCTAssertFalse(allRenderedValues.contains("https://"))
        XCTAssertFalse(allRenderedValues.contains("secretpass"))
        XCTAssertFalse(allRenderedValues.contains("TOPSECRET123"))
        XCTAssertFalse(allRenderedValues.contains("SECRET_TOKEN_999"))
        XCTAssertFalse(allRenderedValues.contains("eyJhbGci"))
        XCTAssertFalse(allRenderedValues.contains("rd.private.invalid"))

        // 2. Unavailable metadata state never invents capabilities or statistics.
        let emptyStats = PlaybackStats()
        let unavailable = AuraSourceInfoBuilder.build(
            stream: nil,
            stats: emptyStats,
            activeEngine: "AVPlayer",
            activeAudioTrack: nil
        )
        XCTAssertFalse(unavailable.hasMediaMetadata)
        XCTAssertTrue(unavailable.runtimeRows.isEmpty)
        XCTAssertTrue(unavailable.sourceRows.isEmpty)
        XCTAssertNil(unavailable.headerBadge)

        // 3. Container extraction safely reads allowlisted extensions without exposing query/auth info.
        XCTAssertEqual(AuraSourceInfoBuilder.safeContainerFormat(from: "https://host.invalid/path/movie.m3u8?token=abc"), "HLS")
        XCTAssertEqual(AuraSourceInfoBuilder.safeContainerFormat(from: "Skyfall.2012.2160p.mkv"), "MKV")
        XCTAssertNil(AuraSourceInfoBuilder.safeContainerFormat(from: "https://host.invalid/manifest.json?apikey=123"))

        // 4. Audio track formatter avoids duplicated language prefixes and never fabricates missing codec/channels.
        let atmosTrack = MediaTrack(
            id: 1,
            name: "Dolby TrueHD Atmos",
            language: "en",
            isDefault: true,
            codec: "truehd",
            channels: 8,
            isAtmos: true,
            rawName: "English · Dolby TrueHD Atmos 7.1"
        )
        XCTAssertEqual(AuraAudioTrackFormatter.primaryTitle(for: atmosTrack), "English · Dolby TrueHD Atmos 7.1")
        XCTAssertNil(AuraAudioTrackFormatter.technicalSubtitle(for: atmosTrack), "Should not duplicate codec/channels already present in title")

        let cleanTrack = MediaTrack(
            id: 2,
            name: "Original",
            language: "ar",
            isDefault: false,
            codec: "eac3",
            channels: 6,
            isAtmos: false,
            rawName: "Arabic · Original"
        )
        XCTAssertEqual(AuraAudioTrackFormatter.primaryTitle(for: cleanTrack), "Arabic · Original")
        XCTAssertEqual(AuraAudioTrackFormatter.technicalSubtitle(for: cleanTrack), "Dolby Digital Plus · 5.1")

        let minimalTrack = MediaTrack(id: 3, name: "Commentary", language: nil, isDefault: false)
        XCTAssertEqual(AuraAudioTrackFormatter.primaryTitle(for: minimalTrack), "Commentary")
        XCTAssertNil(AuraAudioTrackFormatter.technicalSubtitle(for: minimalTrack), "Must never fabricate codec or channels")
        XCTAssertNil(AuraAudioTrackFormatter.localizedLanguageName(for: "und"))
    }

    @MainActor
    func testPhase10_2PlayerControlsTimelineLiveHandlingAndFocusRestoration() {
        let vm = PlayerViewModel()
        vm.configure(
            url: URL(string: "https://example.com/skyfall.mkv")!,
            title: "Skyfall",
            backdropPath: nil,
            posterPath: nil,
            tmdbId: 37724,
            mediaType: "movie",
            resumeFrom: 1200
        )
        vm.playerEngineName = "AVPlayer"
        vm.availableAudioTracks = [
            MediaTrack(id: 0, name: "English", language: "en", isDefault: true, codec: "eac3", channels: 6),
            MediaTrack(id: 1, name: "Arabic", language: "ar", isDefault: false, codec: "aac", channels: 2)
        ]
        vm.selectedAudioTrackId = 0
        vm.onTransportPlaying(duration: 8589, hasFirstFrame: true)
        vm.onTimeUpdate(current: 1200, total: 8589, bufferedTime: 1320)

        // Play / Pause toggle preserves timeline position
        XCTAssertTrue(vm.isPlaying)
        vm.togglePlayPause()
        XCTAssertFalse(vm.isPlaying)
        XCTAssertEqual(vm.currentTime, 1200, accuracy: 0.5)
        vm.togglePlayPause()
        XCTAssertTrue(vm.isPlaying)

        // Seek forward / backward updates timeline deterministically without reset
        vm.seekForward(seconds: 30)
        XCTAssertEqual(vm.currentTime, 1230, accuracy: 0.5)
        vm.seekBackward(seconds: 15)
        XCTAssertEqual(vm.currentTime, 1215, accuracy: 0.5)

        // Audio track selection preserves currentTime and active playback engine
        let positionBeforeAudioSwitch = vm.currentTime
        vm.selectAudioTrack(1)
        XCTAssertEqual(vm.selectedAudioTrackId, 1)
        XCTAssertEqual(vm.currentTime, positionBeforeAudioSwitch, accuracy: 0.01)
        XCTAssertEqual(vm.playerEngineName, "AVPlayer")

        // Chapter navigation updates playback position
        let ch = AuraMediaChapter(id: 2, title: "Skyfall Estate", startSeconds: 5840, endSeconds: 8589)
        vm.updateMediaChapters([
            AuraMediaChapter(id: 0, title: "Istanbul", startSeconds: 0, endSeconds: 1420),
            AuraMediaChapter(id: 1, title: "MI6", startSeconds: 1420, endSeconds: 5840),
            ch
        ], duration: 8589)
        XCTAssertEqual(vm.availableChapters.count, 3)
        vm.seekToChapter(ch)
        XCTAssertEqual(vm.currentTime, 5840, accuracy: 0.5)
        XCTAssertEqual(vm.activeChapterId, 2)

        // Popover dismissal restores focus strictly to originating HUD control
        vm.lastOpenedModalControl = .audio
        vm.showAudioPicker = true
        vm.dismissHUDPopover(defaultControl: .audio)
        XCTAssertFalse(vm.showAudioPicker)
        XCTAssertEqual(vm.requestedHUDFocusControl, .audio)

        vm.lastOpenedModalControl = .info
        vm.showInfoPanel = true
        vm.dismissHUDPopover(defaultControl: .info)
        XCTAssertFalse(vm.showInfoPanel)
        XCTAssertEqual(vm.requestedHUDFocusControl, .info)

        // Live / indefinite stream duration handled cleanly without fabricated remaining countdown
        let liveTimeline = TimelineState()
        liveTimeline.update(currentTime: 420, totalDuration: 0, bufferedTime: 0, isSeekingActive: false, seekTargetTime: nil, isLiveStream: true)
        XCTAssertTrue(liveTimeline.isLiveStream)
        XCTAssertFalse(liveTimeline.hasKnownDuration)
        XCTAssertEqual(liveTimeline.displayRemainingTimeFormatted, "LIVE")
        XCTAssertEqual(liveTimeline.totalTimeFormatted, "LIVE")

        let unknownTimeline = TimelineState()
        unknownTimeline.update(currentTime: 0, totalDuration: 0, bufferedTime: 0, isSeekingActive: false, seekTargetTime: nil, isLiveStream: false)
        XCTAssertFalse(unknownTimeline.hasKnownDuration)
        XCTAssertEqual(unknownTimeline.displayRemainingTimeFormatted, "--:--")
    }

    // MARK: - Phase 11 Performance, Concurrency, Persistence & Lifecycle Stress Tests

    private actor Phase11SearchBackendRecorder {
        var counts: [String: Int] = [:]
        var activeConcurrent: Int = 0
        var maxConcurrent: Int = 0

        func begin(_ endpoint: String) {
            counts[endpoint, default: 0] += 1
            activeConcurrent += 1
            if activeConcurrent > maxConcurrent { maxConcurrent = activeConcurrent }
        }

        func end() {
            activeConcurrent = max(0, activeConcurrent - 1)
        }

        func snapshot() -> (counts: [String: Int], maxConcurrent: Int) {
            (counts, maxConcurrent)
        }

        func reset() {
            counts.removeAll()
            activeConcurrent = 0
            maxConcurrent = 0
        }
    }

    @MainActor
    func testPhase11SearchParallelismRequestCountsCachingAndCancellation() async throws {
        let recorder = Phase11SearchBackendRecorder()
        let backend = SearchViewModel.SearchBackend(
            searchMulti: { _ in
                await recorder.begin("multi")
                defer { Task { await recorder.end() } }
                try await Task.sleep(for: .milliseconds(45))
                return TMDBSearchResponse(
                    page: 1,
                    results: [
                        TMDBSearchResult(
                            id: 37724, mediaType: "movie", title: "Skyfall", name: nil,
                            overview: nil, posterPath: nil, backdropPath: "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg",
                            releaseDate: "2012-10-25", firstAirDate: nil, voteAverage: 7.3, genreIds: [28]
                        )
                    ],
                    totalPages: 1,
                    totalResults: 1
                )
            },
            discoverNetworkSeries: { _ in
                await recorder.begin("network")
                defer { Task { await recorder.end() } }
                try await Task.sleep(for: .milliseconds(45))
                return TMDBResponse(
                    page: 1,
                    results: [
                        TMDBSeries(
                            id: 100088, name: "The Last of Us", overview: nil, posterPath: nil,
                            backdropPath: "/lY2DhbA7Hy44fAKddr06UrXWWaQ.jpg", firstAirDate: "2023-01-15",
                            voteAverage: 8.6, genreIds: [18], popularity: 95, originCountry: ["US"]
                        )
                    ],
                    totalPages: 1,
                    totalResults: 1
                )
            },
            searchCollections: { _ in
                await recorder.begin("collections")
                defer { Task { await recorder.end() } }
                try await Task.sleep(for: .milliseconds(45))
                return TMDBResponse(
                    page: 1,
                    results: [TMDBCollectionSummary(id: 119, name: "The Lord of the Rings Collection", posterPath: nil, backdropPath: nil)],
                    totalPages: 1,
                    totalResults: 1
                )
            },
            fetchCollection: { _ in
                await recorder.begin("collectionDetail")
                defer { Task { await recorder.end() } }
                try await Task.sleep(for: .milliseconds(35))
                return TMDBCollectionDetail(
                    id: 119, name: "The Lord of the Rings Collection", overview: nil, posterPath: nil, backdropPath: nil,
                    parts: [
                        TMDBMovie(
                            id: 120, title: "The Fellowship of the Ring", overview: nil, posterPath: nil,
                            backdropPath: "/lotr.jpg", releaseDate: "2001-12-18", voteAverage: 8.4,
                            genreIds: [12], adult: false, popularity: 99
                        )
                    ]
                )
            },
            searchCompanies: { _ in
                await recorder.begin("companies")
                defer { Task { await recorder.end() } }
                try await Task.sleep(for: .milliseconds(45))
                return TMDBResponse(
                    page: 1,
                    results: [TMDBCompany(id: 3, name: "Pixar", logoPath: nil, originCountry: "US")],
                    totalPages: 1,
                    totalResults: 1
                )
            },
            discoverCompanyMovies: { _ in
                await recorder.begin("companyMovies")
                defer { Task { await recorder.end() } }
                try await Task.sleep(for: .milliseconds(40))
                return TMDBResponse(
                    page: 1,
                    results: [
                        TMDBMovie(
                            id: 862, title: "Toy Story", overview: nil, posterPath: nil,
                            backdropPath: "/ts.jpg", releaseDate: "1995-10-30", voteAverage: 8.0,
                            genreIds: [16], adult: false, popularity: 90
                        )
                    ],
                    totalPages: 1,
                    totalResults: 1
                )
            },
            discoverCompanySeries: { _ in
                await recorder.begin("companySeries")
                defer { Task { await recorder.end() } }
                try await Task.sleep(for: .milliseconds(40))
                return TMDBResponse(page: 1, results: [], totalPages: 1, totalResults: 0)
            },
            searchAddonCatalogs: { _ in
                await recorder.begin("addons")
                defer { Task { await recorder.end() } }
                try? await Task.sleep(for: .milliseconds(45))
                return []
            }
        )

        // 1. Network query ("HBO") skips collections/companies and runs multi+network+addons in parallel
        let netStart = CFAbsoluteTimeGetCurrent()
        let hboPayload = try await SearchViewModel.executeLiveSearch(query: "HBO", backend: backend)
        let netElapsedMs = (CFAbsoluteTimeGetCurrent() - netStart) * 1000.0
        let hboStats = await recorder.snapshot()
        XCTAssertEqual(hboPayload.contextBanner, "HBO · Network")
        XCTAssertEqual(hboStats.counts["multi"], 1)
        XCTAssertEqual(hboStats.counts["network"], 1)
        XCTAssertEqual(hboStats.counts["addons"], 1)
        XCTAssertEqual(hboStats.counts["collections"] ?? 0, 0, "Network match must skip unnecessary collections request")
        XCTAssertEqual(hboStats.counts["companies"] ?? 0, 0, "Network match must skip unnecessary companies request")
        XCTAssertGreaterThanOrEqual(hboStats.maxConcurrent, 2, "Stage 1 independent search calls must run concurrently")

        // 2. Franchise alias query ("LOTR") skips companies and resolves collection cleanly
        await recorder.reset()
        let lotrPayload = try await SearchViewModel.executeLiveSearch(query: "LOTR", backend: backend)
        let lotrStats = await recorder.snapshot()
        XCTAssertEqual(lotrPayload.contextBanner, "The Lord of the Rings · Franchise")
        XCTAssertEqual(lotrStats.counts["companies"] ?? 0, 0, "Franchise alias must skip unnecessary companies request")
        XCTAssertEqual(lotrStats.counts["collectionDetail"], 1)

        // 3. Studio query ("Pixar") discovers company movies + series concurrently when collections returns empty
        await recorder.reset()
        var studioBackend = backend
        studioBackend.searchCollections = { _ in
            await recorder.begin("collections")
            defer { Task { await recorder.end() } }
            return TMDBResponse(page: 1, results: [], totalPages: 1, totalResults: 0)
        }
        let pixarPayload = try await SearchViewModel.executeLiveSearch(query: "Pixar", backend: studioBackend)
        let pixarStats = await recorder.snapshot()
        XCTAssertEqual(pixarPayload.contextBanner, "Pixar · Studio")
        XCTAssertEqual(pixarStats.counts["companyMovies"], 1)
        XCTAssertEqual(pixarStats.counts["companySeries"], 1)

        // 4. Short-TTL query cache eliminates duplicate backend calls on repeat search, bypassed by retrySearch()
        let execCount = OSAllocatedUnfairLock(initialState: 0)
        let vm = SearchViewModel(debounceInterval: .milliseconds(25)) { q in
            execCount.withLock { $0 += 1 }
            return try await SearchViewModel.executeLiveSearch(query: q, backend: backend)
        }
        vm.query = "HBO"
        await vm.search()
        XCTAssertEqual(execCount.withLock { $0 }, 1)

        // Switch away and back to "HBO" -> served from short-TTL cache with 0 additional requests
        vm.query = "LOTR"
        await vm.search()
        XCTAssertEqual(execCount.withLock { $0 }, 2)

        let cacheStart = CFAbsoluteTimeGetCurrent()
        vm.query = "HBO"
        await vm.search()
        let cacheHitMs = (CFAbsoluteTimeGetCurrent() - cacheStart) * 1000.0
        XCTAssertEqual(execCount.withLock { $0 }, 2, "Repeat query within TTL must hit cache with 0 duplicate backend calls")
        XCTAssertEqual(vm.matchedContextBanner, "HBO · Network")

        // Force retry bypasses cache
        await vm.search(force: true)
        XCTAssertEqual(execCount.withLock { $0 }, 3, "Forced search / retry must bypass query cache")

        // 5. Rapid 20-keystroke stress test cancels intermediate queries cleanly
        for i in 1...20 {
            vm.query = "Query\(i)"
        }
        try await Task.sleep(for: .milliseconds(160))
        XCTAssertEqual(vm.query, "Query20")
        print(String(format: "[Phase11Metric] SearchParallelHBO=%.1fms(reqs=3,maxConc=%d) CacheHit=%.2fms", netElapsedMs, hboStats.maxConcurrent, cacheHitMs))
    }

    @MainActor
    func testPhase11SwiftDataChangeArtworkSaveFailureRecoveryAndRotationDrafts() throws {
        enum SimulatedPersistenceError: LocalizedError {
            case diskFull
            var errorDescription: String? { "Simulated storage write failure." }
        }

        let container = AuraTVApp.makeResilientModelContainer(inMemory: true)
        let context = container.mainContext

        // 1. Rotation edits remain strictly staged in draft until Apply and discard cleanly on Back/Menu
        var draft = AuraArtworkSelectionDraft()
        draft.syncCommitted(backdrop: "/b1.jpg", poster: "/p1.jpg", logo: "/l1.png")
        draft.syncCommittedRotation(enabled: false, posters: [], backdrops: [])
        XCTAssertFalse(draft.hasAnyUncommittedChange)

        draft.togglePendingRotationEnabled()
        draft.togglePendingRotationAsset("/b2.jpg", category: .backdrops)
        draft.togglePendingRotationAsset("/b3.jpg", category: .backdrops)
        XCTAssertTrue(draft.hasUncommittedRotationChange)
        XCTAssertTrue(draft.hasAnyUncommittedChange)
        XCTAssertFalse(draft.committedRotationEnabled, "Rotation toggle must stay staged until Apply")

        draft.discardUncommitted()
        XCTAssertFalse(draft.hasUncommittedRotationChange)
        XCTAssertFalse(draft.pendingRotationEnabled)
        XCTAssertTrue(draft.pendingRotationBackdrops.isEmpty)

        // 2. Controlled save failure rolls back SwiftData context and preserves pending draft without marking committed
        draft.preview("/b2.jpg", category: .backdrops)
        draft.togglePendingRotationEnabled()
        draft.togglePendingRotationAsset("/b2.jpg", category: .backdrops)

        var didRollback = false
        let recordKey = CustomArtwork.makeKey(tmdbId: 37724, mediaType: "movie")
        let makeRecord: () -> CustomArtwork = {
            let rec = CustomArtwork(key: recordKey, tmdbId: 37724, mediaType: "movie")
            context.insert(rec)
            return rec
        }

        let failedResult = AuraArtworkPersistenceCoordinator.commit(
            draft: &draft,
            selectedTab: .backdrops,
            activePath: "/b2.jpg",
            recordProvider: makeRecord,
            save: { throw SimulatedPersistenceError.diskFull },
            rollback: {
                didRollback = true
                context.rollback()
            }
        )
        if case .success = failedResult {
            XCTFail("Simulated save failure must return .failure")
        }
        XCTAssertTrue(didRollback, "Failed save must roll back uncommitted SwiftData context edits")
        let storedAfterFailedSave = try context.fetch(FetchDescriptor<CustomArtwork>(predicate: #Predicate { $0.key == recordKey }))
        XCTAssertTrue(storedAfterFailedSave.isEmpty, "Rolled-back save must leave zero persisted CustomArtwork records")
        XCTAssertEqual(draft.committedBackdropPath, "/b1.jpg", "Failed save must NOT mark previewed artwork committed")
        XCTAssertEqual(draft.previewedBackdropPath, "/b2.jpg", "Failed save must preserve user's pending preview for retry")
        XCTAssertTrue(draft.pendingRotationEnabled, "Failed save must preserve user's pending rotation toggle for retry")
        XCTAssertTrue(draft.hasAnyUncommittedChange)

        // 3. Retry save succeeds, persists artwork + rotation atomically, and marks draft committed
        let retryResult = AuraArtworkPersistenceCoordinator.commit(
            draft: &draft,
            selectedTab: .backdrops,
            activePath: "/b2.jpg",
            recordProvider: makeRecord,
            save: { try context.save() },
            rollback: { context.rollback() }
        )
        if case .failure(let err) = retryResult {
            XCTFail("Retry save should succeed, got error: \(err)")
        }
        XCTAssertEqual(draft.committedBackdropPath, "/b2.jpg")
        XCTAssertTrue(draft.committedRotationEnabled)
        XCTAssertEqual(draft.committedRotationBackdrops, ["/b2.jpg"])
        XCTAssertFalse(draft.hasAnyUncommittedChange)

        let stored = try context.fetch(FetchDescriptor<CustomArtwork>(predicate: #Predicate { $0.key == recordKey })).first
        XCTAssertEqual(stored?.customBackdropPath, "/b2.jpg")
        XCTAssertEqual(stored?.multipleArtworkEnabled, true)
        XCTAssertEqual(stored?.rotationBackdrops, ["/b2.jpg"])

        // 4. Restore Default failure rolls back deletion; subsequent success deletes cleanly
        var restoreRolledBack = false
        let failedRestore = AuraArtworkPersistenceCoordinator.restoreDefault(
            existingRecord: stored,
            defaultBackdropPath: "/b1.jpg",
            defaultPosterPath: "/p1.jpg",
            defaultLogoPath: "/l1.png",
            draft: &draft,
            deleteRecord: { context.delete($0) },
            save: { throw SimulatedPersistenceError.diskFull },
            rollback: {
                restoreRolledBack = true
                context.rollback()
            }
        )
        if case .success = failedRestore {
            XCTFail("Simulated restore failure must return .failure")
        }
        XCTAssertTrue(restoreRolledBack)
        XCTAssertEqual(draft.committedBackdropPath, "/b2.jpg")

        let storedAfterRollback = try context.fetch(FetchDescriptor<CustomArtwork>(predicate: #Predicate { $0.key == recordKey })).first
        let okRestore = AuraArtworkPersistenceCoordinator.restoreDefault(
            existingRecord: storedAfterRollback,
            defaultBackdropPath: "/b1.jpg",
            defaultPosterPath: "/p1.jpg",
            defaultLogoPath: "/l1.png",
            draft: &draft,
            deleteRecord: { context.delete($0) },
            save: { try context.save() },
            rollback: { context.rollback() }
        )
        if case .failure(let err) = okRestore {
            XCTFail("Restore default should succeed, got: \(err)")
        }
        XCTAssertEqual(draft.committedBackdropPath, "/b1.jpg")
        XCTAssertFalse(draft.committedRotationEnabled)
    }

    @MainActor
    func testPhase11PlayerLifecycleStressAndRepeatedTeardown() async throws {
        let container = AuraTVApp.makeResilientModelContainer(inMemory: true)
        let context = container.mainContext
        let iterations = 25
        let start = CFAbsoluteTimeGetCurrent()

        for i in 1...iterations {
            let vm = PlayerViewModel()
            let url = URL(string: "https://example.com/stress_\(i).mkv")!
            vm.configure(
                url: url,
                title: "Stress Title \(i)",
                backdropPath: "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg",
                posterPath: nil,
                tmdbId: 37724 + i,
                mediaType: "movie",
                resumeFrom: Double(i * 30)
            )
            vm.startPeriodicSave(context: context)
            vm.availableAudioTracks = [
                MediaTrack(id: 0, name: "English", language: "en", isDefault: true, codec: "eac3", channels: 6),
                MediaTrack(id: 1, name: "Arabic", language: "ar", isDefault: false, codec: "aac", channels: 2)
            ]
            vm.onTransportPlaying(duration: 7200, hasFirstFrame: true)
            vm.onTimeUpdate(current: Double(i * 30 + 15), total: 7200, bufferedTime: Double(i * 30 + 60))
            vm.selectAudioTrack(i % 2)
            vm.seekForward(seconds: 10)
            vm.adjustManualSubtitleOffset(by: 0.1)
            vm.turnSubtitlesOff(userInitiated: true)
            vm.cleanup()

            XCTAssertFalse(vm.isPlaying)
            XCTAssertFalse(vm.isSyncingSubtitles)
            XCTAssertNil(vm.streamURL)
            XCTAssertNil(vm.subtitleState.currentCue)
            XCTAssertTrue(vm.syncableCueCandidates.isEmpty)
            XCTAssertTrue(vm.availableAudioTracks.isEmpty)
            XCTAssertTrue(vm.availableStreams.isEmpty)
        }

        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        let savedHistories = try context.fetch(FetchDescriptor<WatchHistory>())
        XCTAssertEqual(savedHistories.count, iterations, "Every completed player session must persist WatchHistory cleanly")
        print(String(format: "[Phase11Metric] PlayerLifecycle25Cycles=%.1fms", elapsedMs))
    }

    @MainActor
    func testPhase11BoundedCacheTrimmingAndMemoryPressureEviction() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraPhase11Trim_\(UUID().uuidString)", isDirectory: true)
        let protectedDir = tempDir.appendingPathComponent("SubtitleFonts", isDirectory: true)
        try FileManager.default.createDirectory(at: protectedDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = Date()
        for idx in 0..<6 {
            let fileURL = tempDir.appendingPathComponent("tile_\(idx).img")
            try Data(repeating: UInt8(idx), count: 40_000).write(to: fileURL)
            try FileManager.default.setAttributes(
                [.modificationDate: now.addingTimeInterval(Double(idx * 60))],
                ofItemAtPath: fileURL.path
            )
        }
        let protectedFont = protectedDir.appendingPathComponent("custom.font")
        try Data(repeating: 0x55, count: 10_000).write(to: protectedFont)

        let reclaimed = CacheMaintenanceService.trimDirectoryToSizeLimit(at: tempDir, maxBytes: 100_000)
        XCTAssertGreaterThanOrEqual(reclaimed, 140_000, "Oldest files must be evicted to honor 100 KB budget")
        let remainingBytes = CacheMaintenanceService.directorySizeBytes(at: tempDir)
        XCTAssertLessThanOrEqual(remainingBytes, 100_000)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("tile_0.img").path), "Oldest file should be evicted first")
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("tile_5.img").path), "Newest file should be retained")
        XCTAssertTrue(FileManager.default.fileExists(atPath: protectedFont.path), "Protected SubtitleFonts folder must never be evicted")

        // Memory pressure handler & logo cache reset execute cleanly
        AuraImageCache.shared.handleMemoryPressure()
        TMDBService.shared.clearLogoCache()
    }

    // MARK: - Phase 12: Scoped SwiftData Transactions, Coalesced Cleanup & Security Boundaries

    @MainActor
    func testPhase12ScopedArtworkTransactionsPreserveUnrelatedPendingEdits() throws {
        enum SimulatedTxFailure: LocalizedError {
            case diskFull
            var errorDescription: String? { "Simulated disk full error" }
        }

        let container = AuraTVApp.makeResilientModelContainer(inMemory: true)
        let mainContext = container.mainContext
        mainContext.autosaveEnabled = false

        // Stage an unrelated unsaved WatchlistItem in the shared mainContext
        let pendingWatchlistA = WatchlistItem(
            tmdbId: 999001,
            mediaType: "movie",
            title: "Unrelated Pending Watchlist A",
            posterPath: "/pA.jpg",
            backdropPath: "/bA.jpg"
        )
        mainContext.insert(pendingWatchlistA)
        XCTAssertTrue(mainContext.hasChanges)

        let recordKey = CustomArtwork.makeKey(tmdbId: 37724, mediaType: "movie")
        var draft = AuraArtworkSelectionDraft()
        draft.syncCommitted(backdrop: "/b1.jpg", poster: "/p1.jpg", logo: nil)
        draft.preview("/b2.jpg", category: .backdrops)
        draft.togglePendingRotationEnabled()
        draft.togglePendingRotationAsset("/b2.jpg", category: .backdrops)

        // 1. Failing artwork commit rolls back ONLY its isolated transaction context — NEVER mainContext
        let failedCommit = AuraArtworkPersistenceCoordinator.commitInContainer(
            container: container,
            recordKey: recordKey,
            tmdbId: 37724,
            mediaType: "movie",
            draft: &draft,
            selectedTab: .backdrops,
            activePath: "/b2.jpg",
            saveOverride: { _ in throw SimulatedTxFailure.diskFull }
        )
        if case .success = failedCommit {
            XCTFail("Simulated artwork commit failure must return .failure")
        }
        XCTAssertEqual(draft.committedBackdropPath, "/b1.jpg", "Failed save must keep committed draft unchanged")
        XCTAssertEqual(draft.previewedBackdropPath, "/b2.jpg", "Failed save must keep preview staged for retry")
        XCTAssertTrue(draft.pendingRotationEnabled, "Failed save must keep pending rotation staged for retry")

        // Verify unrelated pending edit in shared mainContext survived untouched!
        XCTAssertTrue(mainContext.hasChanges, "Failed artwork transaction must NOT clear unrelated pending mainContext edits")
        let pendingInMain = try mainContext.fetch(
            FetchDescriptor<WatchlistItem>(predicate: #Predicate { $0.tmdbId == 999001 })
        )
        XCTAssertEqual(pendingInMain.count, 1, "Unrelated pending WatchlistItem in mainContext must survive failed artwork commit")

        let verifyCtx1 = ModelContext(container)
        let persistedArtworkAfterFail = try verifyCtx1.fetch(
            FetchDescriptor<CustomArtwork>(predicate: #Predicate { $0.key == recordKey })
        )
        XCTAssertTrue(persistedArtworkAfterFail.isEmpty, "Failed artwork transaction must leave zero persisted CustomArtwork rows")

        // 2. Retry commit persists CustomArtwork cleanly without losing or prematurely flushing mainContext edits
        let retryCommit = AuraArtworkPersistenceCoordinator.commitInContainer(
            container: container,
            recordKey: recordKey,
            tmdbId: 37724,
            mediaType: "movie",
            draft: &draft,
            selectedTab: .backdrops,
            activePath: "/b2.jpg"
        )
        if case .failure(let err) = retryCommit {
            XCTFail("Retry artwork commit should succeed, got: \(err)")
        }
        XCTAssertEqual(draft.committedBackdropPath, "/b2.jpg")
        XCTAssertTrue(draft.committedRotationEnabled)
        XCTAssertEqual(draft.committedRotationBackdrops, ["/b2.jpg"])
        XCTAssertFalse(draft.hasAnyUncommittedChange)

        let verifyCtx2 = ModelContext(container)
        let persistedArtworkAfterRetry = try verifyCtx2.fetch(
            FetchDescriptor<CustomArtwork>(predicate: #Predicate { $0.key == recordKey })
        ).first
        XCTAssertEqual(persistedArtworkAfterRetry?.customBackdropPath, "/b2.jpg")
        XCTAssertEqual(persistedArtworkAfterRetry?.multipleArtworkEnabled, true)

        // Pending watchlist item in mainContext is still intact and saves cleanly afterwards
        XCTAssertTrue(mainContext.hasChanges)
        try mainContext.save()
        let verifyCtx3 = ModelContext(container)
        let persistedWatchlistA = try verifyCtx3.fetch(
            FetchDescriptor<WatchlistItem>(predicate: #Predicate { $0.tmdbId == 999001 })
        )
        XCTAssertEqual(persistedWatchlistA.count, 1, "Unrelated WatchlistItem in mainContext must persist cleanly after artwork save")

        // 3. Stage a second unrelated pending WatchlistItem and verify failed & succeeded restoreDefault never disturb mainContext
        let pendingWatchlistB = WatchlistItem(
            tmdbId: 999002,
            mediaType: "series",
            title: "Unrelated Pending Watchlist B",
            posterPath: "/pB.jpg",
            backdropPath: "/bB.jpg"
        )
        mainContext.insert(pendingWatchlistB)
        XCTAssertTrue(mainContext.hasChanges)

        let failedRestore = AuraArtworkPersistenceCoordinator.restoreDefaultInContainer(
            container: container,
            recordKey: recordKey,
            defaultBackdropPath: "/b1.jpg",
            defaultPosterPath: "/p1.jpg",
            defaultLogoPath: nil,
            draft: &draft,
            saveOverride: { _ in throw SimulatedTxFailure.diskFull }
        )
        if case .success = failedRestore {
            XCTFail("Simulated restoreDefault failure must return .failure")
        }
        XCTAssertEqual(draft.committedBackdropPath, "/b2.jpg")
        XCTAssertTrue(mainContext.hasChanges, "Failed restoreDefault must NOT discard unrelated pending mainContext edits")
        let pendingBInMain = try mainContext.fetch(
            FetchDescriptor<WatchlistItem>(predicate: #Predicate { $0.tmdbId == 999002 })
        )
        XCTAssertEqual(pendingBInMain.count, 1)

        let verifyCtx4 = ModelContext(container)
        let stillPresent = try verifyCtx4.fetch(
            FetchDescriptor<CustomArtwork>(predicate: #Predicate { $0.key == recordKey })
        )
        XCTAssertEqual(stillPresent.count, 1, "Rolled-back restoreDefault must preserve persisted CustomArtwork record")

        let okRestore = AuraArtworkPersistenceCoordinator.restoreDefaultInContainer(
            container: container,
            recordKey: recordKey,
            defaultBackdropPath: "/b1.jpg",
            defaultPosterPath: "/p1.jpg",
            defaultLogoPath: nil,
            draft: &draft
        )
        if case .failure(let err) = okRestore {
            XCTFail("restoreDefaultInContainer should succeed, got: \(err)")
        }
        XCTAssertEqual(draft.committedBackdropPath, "/b1.jpg")
        XCTAssertFalse(draft.committedRotationEnabled)
        XCTAssertTrue(mainContext.hasChanges, "Successful restoreDefault in child context must leave unrelated pending mainContext edits untouched")

        let verifyCtx5 = ModelContext(container)
        let deletedAfterRestore = try verifyCtx5.fetch(
            FetchDescriptor<CustomArtwork>(predicate: #Predicate { $0.key == recordKey })
        )
        XCTAssertTrue(deletedAfterRestore.isEmpty, "Successful restoreDefaultInContainer must delete CustomArtwork from store")
    }

    @MainActor
    func testPhase12OrphanCleanupCoalescingAndSecurityBoundaries() async throws {
        // 1. Overlapping orphan cache cleanup requests must serialize (maxConcurrency == 1) and coalesce
        struct CleanupTelemetry: Sendable {
            var active = 0
            var maxConcurrent = 0
            var totalRuns = 0
        }
        let telemetry = OSAllocatedUnfairLock(initialState: CleanupTelemetry())

        await CacheMaintenanceService.waitForPendingOrphanCleanup()
        let firstPassStarted = OSAllocatedUnfairLock(initialState: false)
        let cleanupBody: @Sendable () -> Void = {
            telemetry.withLock {
                $0.active += 1
                $0.maxConcurrent = max($0.maxConcurrent, $0.active)
                $0.totalRuns += 1
            }
            firstPassStarted.withLock { $0 = true }
            Thread.sleep(forTimeInterval: 0.06)
            telemetry.withLock { $0.active -= 1 }
        }
        CacheMaintenanceService.scheduleOrphanCacheCleanup(work: cleanupBody)
        for _ in 0..<50 where !firstPassStarted.withLock({ $0 }) {
            try await Task.sleep(for: .milliseconds(5))
        }
        for _ in 0..<4 {
            CacheMaintenanceService.scheduleOrphanCacheCleanup(work: cleanupBody)
        }
        await CacheMaintenanceService.waitForPendingOrphanCleanup()

        let stats = telemetry.withLock { $0 }
        XCTAssertEqual(stats.maxConcurrent, 1, "Orphan cache cleanup must never overlap concurrently")
        XCTAssertEqual(stats.totalRuns, 2, "4 rapid requests during an active pass must coalesce into initial pass + 1 follow-up pass")

        // 2. ExternalPlayerService handoffURL permits http/https only and rejects unsafe schemes
        let safeStream = URL(string: "https://cdn.example.com/video/movie.mkv")!
        XCTAssertNotNil(ExternalPlayerService.handoffURL(for: "Infuse", streamURL: safeStream))
        XCTAssertNotNil(ExternalPlayerService.handoffURL(for: "VidHub", streamURL: safeStream))
        XCTAssertNotNil(ExternalPlayerService.handoffURL(for: "VLC", streamURL: safeStream, title: "Skyfall"))
        XCTAssertNotNil(ExternalPlayerService.handoffURL(for: "SenPlayer", streamURL: safeStream))
        XCTAssertNil(ExternalPlayerService.handoffURL(for: "Built-in AetherEngine", streamURL: safeStream))

        let unsafeFileURL = URL(string: "file:///etc/passwd")!
        let unsafeCustomScheme = URL(string: "javascript:alert(1)")!
        XCTAssertNil(ExternalPlayerService.handoffURL(for: "Infuse", streamURL: unsafeFileURL))
        XCTAssertNil(ExternalPlayerService.handoffURL(for: "VLC", streamURL: unsafeCustomScheme))

        // 3. AuraBackupService rejects oversized payloads prior to JSON decoding
        let oversizedBackup = Data(repeating: 0x7B, count: AuraBackupService.maxBackupBytes + 64)
        XCTAssertThrowsError(try AuraBackupService.decodeAndValidate(oversizedBackup)) { error in
            guard case AuraBackupError.downloadFailed = error else {
                XCTFail("Expected AuraBackupError.downloadFailed for oversized backup, got \(error)")
                return
            }
        }
    }

    @MainActor
    func testPhase12_1A_ControlLaboratoryTelemetryAndLaunchRouting() {
        #if DEBUG
        // 1. Exact shallow-header vertical crop telemetry matches Section 16 equations
        let shallow = LabDiagnosticImageDecoder.computeTelemetry(
            sourceSize: CGSize(width: 1920, height: 1080),
            decodedSize: CGSize(width: 780, height: 200),
            destinationSize: CGSize(width: 1920, height: 492),
            preCroppedToDestinationAspect: true
        )
        XCTAssertEqual(shallow.verticalCropPercent, 54.44, accuracy: 0.25)
        XCTAssertEqual(shallow.visibleAreaPercent, 45.56, accuracy: 0.25)
        XCTAssertGreaterThan(shallow.effective4KUpscale, 4.8)

        let full16x9 = LabDiagnosticImageDecoder.computeTelemetry(
            sourceSize: CGSize(width: 1920, height: 1080),
            decodedSize: CGSize(width: 1920, height: 1080),
            destinationSize: CGSize(width: 1920, height: 1080),
            preCroppedToDestinationAspect: false
        )
        XCTAssertEqual(full16x9.verticalCropPercent, 0.0, accuracy: 0.01)
        XCTAssertEqual(full16x9.visibleAreaPercent, 100.0, accuracy: 0.01)
        XCTAssertEqual(full16x9.effective4KUpscale, 2.0, accuracy: 0.05)

        // 2. Diagnostic portrait decode proves 1x center-crop discards upper crown while 2x non-destructive preserves aspect & density
        let portrait = LabArtworkStore.shared.calibratedFixture(for: .portraitCast)
        XCTAssertFalse(portrait.jpegData.isEmpty)
        let baseline1x = LabDiagnosticImageDecoder.decodeDiagnosticVariant(
            jpegData: portrait.jpegData,
            sourceLogicalSize: portrait.sourceSize,
            targetSize: CGSize(width: 150, height: 150),
            decodeScale: 1.0,
            centerPreCrop: true
        )
        let native2x = LabDiagnosticImageDecoder.decodeDiagnosticVariant(
            jpegData: portrait.jpegData,
            sourceLogicalSize: portrait.sourceSize,
            targetSize: CGSize(width: 150, height: 150),
            decodeScale: 2.0,
            centerPreCrop: false
        )
        XCTAssertNotNil(baseline1x.image)
        XCTAssertNotNil(native2x.image)
        XCTAssertLessThanOrEqual(baseline1x.telemetry.decodedWidth, 150)
        XCTAssertEqual(baseline1x.telemetry.decodedWidth, baseline1x.telemetry.decodedHeight, accuracy: 2)
        XCTAssertGreaterThanOrEqual(native2x.telemetry.decodedWidth, 290)
        XCTAssertGreaterThanOrEqual(native2x.telemetry.decodedHeight, 430)

        // 3. Isolated diagnostic launch argument parsing & preview-fixture containment
        XCTAssertEqual(LabExperimentID.initialFromProcessArguments(arguments: ["AuraTV", "-labExperiment", "A7"]), .a7ArtworkComposition)
        XCTAssertEqual(LabExperimentID.initialFromProcessArguments(arguments: ["AuraTV"]), .a1CircularHUD)
        XCTAssertEqual(LabBackdropEnvironment.initialFromProcessArguments(arguments: ["AuraTV", "-labBackdrop", "saturated"]), .saturatedArtwork)
        XCTAssertEqual(LabBackdropEnvironment.initialFromProcessArguments(arguments: ["AuraTV"]), .darkCinematic)
        XCTAssertTrue(AuraTVApp.isPreviewFixtureArgument("nativecontrollab"))
        #endif

        #if AURATV_CONTROL_LAB
        XCTFail("Standard unit test host must never compile with AURATV_CONTROL_LAB enabled")
        #endif
    }

    @MainActor
    func testPhase12_1A1_ClearanceGeometryAndRealisticFixtures() {
        #if DEBUG
        let stage = CGSize(width: 1800, height: 840)
        let timeline = CGRect(x: 52, y: 756, width: 1696, height: 52)
        let hud = CGRect(x: 52, y: 682, width: 1696, height: 56)

        // 1. Overlapping baseline placement must fail collision checks with negative gaps & collides=1
        let collidingPopover = CGRect(x: 1268, y: 380, width: 480, height: 318) // maxY = 698 > hud.minY (682)
        let collidingSubtitle = CGRect(x: 680, y: 700, width: 440, height: 46)  // inside HUD band
        let baselineReport = LabClearanceGeometry.evaluate(
            stageSize: stage,
            popoverRect: collidingPopover,
            hudButtonsRect: hud,
            subtitleRect: collidingSubtitle,
            timelineRect: timeline,
            focusVerticalExpansionPadding: 4
        )
        XCTAssertTrue(baselineReport.popoverVsHUD.horizontalOverlap)
        XCTAssertTrue(baselineReport.popoverVsHUD.verticalOverlap)
        XCTAssertTrue(baselineReport.popoverVsHUD.collides)
        XCTAssertLessThan(baselineReport.popoverVsHUD.verticalGap, 0)
        XCTAssertLessThan(baselineReport.subtitleVsHUD.verticalGap, 0)
        XCTAssertFalse(baselineReport.isCollisionFree)
        XCTAssertTrue(baselineReport.encodedKeyValues.contains("collides=1"))

        // 2. Dynamic clearance placement must pass all pairwise checks with >= 12pt gaps & zero menu∩sub area
        let clearPopover = CGRect(x: 1268, y: 310, width: 480, height: 348) // maxY = 658 -> gap to expandedHUD(678) = +20pt
        let clearSubtitle = CGRect(x: 64, y: 590, width: 640, height: 66)   // maxY = 656 -> gap = +22pt, horizontally clear of popover (704 < 1268)
        let proposedReport = LabClearanceGeometry.evaluate(
            stageSize: stage,
            popoverRect: clearPopover,
            hudButtonsRect: hud,
            subtitleRect: clearSubtitle,
            timelineRect: timeline,
            focusVerticalExpansionPadding: 4
        )
        XCTAssertFalse(proposedReport.popoverVsHUD.collides)
        XCTAssertEqual(proposedReport.popoverVsHUD.verticalGap, 20.0, accuracy: 0.1)
        XCTAssertFalse(proposedReport.popoverVsSubtitle.horizontalOverlap)
        XCTAssertFalse(proposedReport.popoverVsSubtitle.collides)
        XCTAssertEqual(proposedReport.popoverVsSubtitle.intersectionArea, 0.0, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(proposedReport.subtitleVsHUD.verticalGap, 20.0)
        XCTAssertGreaterThan(proposedReport.subtitleVsTimeline.verticalGap, 80.0)
        XCTAssertGreaterThanOrEqual(proposedReport.popoverTopSafeClearance, 16.0)
        XCTAssertTrue(proposedReport.isCollisionFree)
        XCTAssertTrue(proposedReport.encodedKeyValues.contains("collides=0"))

        // 3. Focus expansion padding strictly reduces vertical clearance by the exact focus padding
        let unexpanded = LabClearanceGeometry.evaluate(
            stageSize: stage,
            popoverRect: clearPopover,
            hudButtonsRect: hud,
            subtitleRect: clearSubtitle,
            timelineRect: timeline,
            focusVerticalExpansionPadding: 0
        )
        XCTAssertEqual(unexpanded.popoverVsHUD.verticalGap - proposedReport.popoverVsHUD.verticalGap, 4.0, accuracy: 0.01)

        // 4. Realistic Subtitle & Audio fixtures match Subtitle_Selection.png edge cases & separate audio evaluation
        let subTracks = LabSharedFixtures.realisticSubtitleTracks
        XCTAssertEqual(subTracks.count, 12)
        XCTAssertTrue(subTracks.contains { $0.isOff })
        XCTAssertEqual(subTracks.filter { $0.title == "English · PGS" }.count, 2, "Duplicate similarly-named track edge case must be preserved")
        XCTAssertTrue(subTracks.contains { $0.title.contains("العربية") && $0.title.contains("BluRay") }, "Mixed Arabic/English track must be present")

        let audioTracks = LabSharedFixtures.realisticAudioTracks
        XCTAssertEqual(audioTracks.count, 5)
        XCTAssertTrue(audioTracks.contains { $0.channelBadge == "7.1" && $0.title.contains("Atmos") })
        XCTAssertTrue(audioTracks.contains { $0.channelBadge == "2.0" })

        // 5. Bundled repo texture fixture generates valid 1920x1080 image + JPEG data
        let bundled = LabArtworkStore.shared.calibratedFixture(for: .localBundledEmblem)
        XCTAssertEqual(bundled.sourceSize, CGSize(width: 1920, height: 1080))
        XCTAssertFalse(bundled.jpegData.isEmpty)
        #endif
    }
}

// MARK: - Stage B Production Artwork Pipeline, Adaptive Decoding, Cache & Concurrency Tests

private actor StageBFetchCounter {
    private var counts: [String: Int] = [:]

    func increment(for url: URL) -> Int {
        let next = (counts[url.absoluteString] ?? 0) + 1
        counts[url.absoluteString] = next
        return next
    }

    func count(for url: URL) -> Int {
        counts[url.absoluteString] ?? 0
    }

    func total() -> Int {
        counts.values.reduce(0, +)
    }
}

private actor StageBControlledFetcher {
    private var startedWaiters: [String: CheckedContinuation<Void, Never>] = [:]
    private var startedKeys: Set<String> = []
    private var releaseContinuations: [String: CheckedContinuation<Data, Error>] = [:]
    private var cancelledKeys: Set<String> = []
    private var fetchCounts: [String: Int] = [:]

    func fetch(url: URL) async throws -> Data {
        let key = url.absoluteString
        fetchCounts[key, default: 0] += 1
        startedKeys.insert(key)
        if let waiter = startedWaiters.removeValue(forKey: key) {
            waiter.resume()
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
                if Task.isCancelled {
                    cancelledKeys.insert(key)
                    continuation.resume(throwing: CancellationError())
                    return
                }
                releaseContinuations[key] = continuation
            }
        } onCancel: {
            Task { await self.handleCancel(key: key) }
        }
    }

    private func handleCancel(key: String) {
        cancelledKeys.insert(key)
        if let cont = releaseContinuations.removeValue(forKey: key) {
            cont.resume(throwing: CancellationError())
        }
    }

    func waitUntilStarted(url: URL) async {
        let key = url.absoluteString
        if startedKeys.contains(key) { return }
        await withCheckedContinuation { continuation in
            if startedKeys.contains(key) {
                continuation.resume()
            } else {
                startedWaiters[key] = continuation
            }
        }
    }

    func complete(url: URL, with data: Data) {
        let key = url.absoluteString
        if let cont = releaseContinuations.removeValue(forKey: key) {
            cont.resume(returning: data)
        }
    }

    func didCancel(url: URL) -> Bool {
        cancelledKeys.contains(url.absoluteString)
    }

    func count(for url: URL) -> Int {
        fetchCounts[url.absoluteString] ?? 0
    }
}

final class StageBArtworkPipelineTests: XCTestCase {

    // MARK: - Deterministic Encoded Image Fixture Builders

    private func makeEncodedImageData(
        width: Int,
        height: Int,
        format: UTType,
        exifOrientation: Int? = nil,
        draw: (CGContext, Int, Int) -> Void
    ) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw NSError(domain: "StageBTests", code: 1)
        }
        draw(ctx, width, height)
        guard let cgImage = ctx.makeImage(),
              let mutableData = CFDataCreateMutable(nil, 0),
              let dest = CGImageDestinationCreateWithData(mutableData, format.identifier as CFString, 1, nil) else {
            throw NSError(domain: "StageBTests", code: 2)
        }
        var props: [CFString: Any] = [:]
        if format == .jpeg {
            props[kCGImageDestinationLossyCompressionQuality] = 0.85
        }
        if let exifOrientation {
            props[kCGImagePropertyOrientation] = exifOrientation
        }
        CGImageDestinationAddImage(dest, cgImage, props.isEmpty ? nil : (props as CFDictionary))
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "StageBTests", code: 3)
        }
        return mutableData as Data
    }

    private func sampleRGBA(from cgImage: CGImage, x: Int, yFromTop: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8)? {
        let w = cgImage.width
        let h = cgImage.height
        guard x >= 0, x < w, yFromTop >= 0, yFromTop < h else { return nil }
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        // CGContext draws origin bottom-left; row 0 in buffer corresponds to top of image on Apple platforms.
        let offset = (yFromTop * w + x) * 4
        return (pixels[offset], pixels[offset + 1], pixels[offset + 2], pixels[offset + 3])
    }

    private func makeTempDiskDir(name: String) -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraStageB_\(name)_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }

    // MARK: - 1. Adaptive Pixel-Density Policy & URL Integrity (Section 26.1)

    func testStageBAdaptivePixelPolicyAndNoForced2x() {
        let url = URL(string: "https://image.tmdb.org/t/p/w1280/sample.jpg")!

        // 1. Scale-responsive roles scale cleanly between 1x (1080p) and 2x (4K), never forcing 4K everywhere.
        let hero1x = AuraArtworkRequest.make(url: url, role: .detailBackdrop, displayScale: 1.0)
        let hero2x = AuraArtworkRequest.make(url: url, role: .detailBackdrop, displayScale: 2.0)
        XCTAssertEqual(hero1x.targetPixelSize, CGSize(width: 1920, height: 1080))
        XCTAssertEqual(hero2x.targetPixelSize, CGSize(width: 2560, height: 1440), "4K hero must cap cleanly to 2560x1440 (~14.1 MiB) instead of raw 31.6 MiB 4K")

        let catalogCard1x = AuraArtworkRequest.make(url: url, role: .catalogCard, displayScale: 1.0)
        let catalogCard2x = AuraArtworkRequest.make(url: url, role: .catalogCard, displayScale: 2.0)
        XCTAssertEqual(catalogCard1x.targetPixelSize, CGSize(width: 480, height: 270))
        XCTAssertEqual(catalogCard2x.targetPixelSize, CGSize(width: 960, height: 540))

        let shelfCard2x = AuraArtworkRequest.make(url: url, role: .shelfCard, displayScale: 2.0)
        XCTAssertEqual(shelfCard2x.targetPixelSize, CGSize(width: 768, height: 432))

        // 2. Non-2x roles (blurred ambient layers, glow color sampling, Now Playing) stay strictly 1x even on 4K displays.
        let ambient2x = AuraArtworkRequest.make(url: url, role: .ambientThemeBackdrop, logicalSize: CGSize(width: 240, height: 135), displayScale: 2.0)
        let glow2x = AuraArtworkRequest.make(url: url, role: .glowColorSample, displayScale: 2.0)
        XCTAssertEqual(ambient2x.effectiveScale, 1.0)
        XCTAssertLessThanOrEqual(ambient2x.targetPixelWidth, 256)
        XCTAssertEqual(glow2x.effectiveScale, 1.0)
        XCTAssertEqual(glow2x.targetPixelSize, CGSize(width: 96, height: 96))

        // 3. Fractional layout fluctuations normalize to stable bucketed keys (zero cache fragmentation).
        let exactCard = AuraArtworkRequest.make(url: url, role: .catalogCard, logicalSize: CGSize(width: 416, height: 234), displayScale: 2.0)
        let fractionalCard = AuraArtworkRequest.make(url: url, role: .catalogCard, logicalSize: CGSize(width: 415.6, height: 233.77), displayScale: 2.0)
        XCTAssertEqual(exactCard.memoryCacheKey, fractionalCard.memoryCacheKey)

        // 4. Signed / authenticated third-party URLs preserve query tokens untouched; TMDB paths select role-appropriate tiers.
        let signed = "https://cdn.example.com/art/poster.jpg?token=secret123&expires=99999"
        let signedCandidates = AuraArtworkURLBuilder.candidateURLs(paths: [signed], role: .detailBackdrop)
        XCTAssertEqual(signedCandidates.map(\.absoluteString), [signed])

        let heroTMDB = AuraArtworkURLBuilder.candidateURLs(paths: ["/skyfall.jpg"], role: .detailBackdrop)
        XCTAssertEqual(heroTMDB.map(\.absoluteString), [
            "https://image.tmdb.org/t/p/original/skyfall.jpg",
            "https://image.tmdb.org/t/p/w1280/skyfall.jpg"
        ])
        let castTMDB = AuraArtworkURLBuilder.candidateURLs(paths: ["/actor.jpg"], role: .castAvatar)
        XCTAssertEqual(castTMDB.map(\.absoluteString), [
            "https://image.tmdb.org/t/p/h632/actor.jpg",
            "https://image.tmdb.org/t/p/w342/actor.jpg"
        ])
        let catalogHeroTMDB = AuraArtworkURLBuilder.candidateURLs(paths: ["/rings.jpg"], role: .catalogBackdrop)
        XCTAssertEqual(catalogHeroTMDB.map(\.absoluteString), [
            "https://image.tmdb.org/t/p/original/rings.jpg",
            "https://image.tmdb.org/t/p/w1280/rings.jpg",
            "https://image.tmdb.org/t/p/w780/rings.jpg"
        ])

        // 5. Clamp-after-bucket-rounding invariant across ALL roles at 1x and 2x (including Up Next 176x99 and legacy paths).
        for scale in [CGFloat(1.0), CGFloat(2.0)] {
            for role in AuraArtworkRole.allCases {
                let cap = role.maxPixelDimensions(forDisplayScale: scale)
                let req = AuraArtworkRequest.make(url: url, role: role, displayScale: scale)
                XCTAssertLessThanOrEqual(req.targetPixelWidth, Int(cap.width), "\(role) @\(scale)x width exceeded cap")
                XCTAssertLessThanOrEqual(req.targetPixelHeight, Int(cap.height), "\(role) @\(scale)x height exceeded cap")

                let extremeReq = AuraArtworkRequest.make(
                    url: url,
                    role: role,
                    logicalSize: CGSize(width: 9999, height: 9999),
                    displayScale: scale
                )
                XCTAssertLessThanOrEqual(extremeReq.targetPixelWidth, Int(cap.width), "\(role) extreme width exceeded cap")
                XCTAssertLessThanOrEqual(extremeReq.targetPixelHeight, Int(cap.height), "\(role) extreme height exceeded cap")
            }
        }
        let upNext1x = AuraArtworkRequest.make(url: url, role: .upNextThumbnail, logicalSize: CGSize(width: 176, height: 99), displayScale: 1.0)
        let upNext2x = AuraArtworkRequest.make(url: url, role: .upNextThumbnail, logicalSize: CGSize(width: 176, height: 99), displayScale: 2.0)
        XCTAssertLessThanOrEqual(upNext1x.targetPixelHeight, 108, "Up Next 1x height must clamp after rounding (<= 108, not 128)")
        XCTAssertLessThanOrEqual(upNext2x.targetPixelHeight, 216, "Up Next 2x height must clamp after rounding (<= 216, not 224)")
        let legacyUpNext1x = AuraArtworkRequest.legacy(url: url, targetSize: CGSize(width: 176, height: 99), displayScale: 1.0)
        let legacyUpNext2x = AuraArtworkRequest.legacy(url: url, targetSize: CGSize(width: 176, height: 99), displayScale: 2.0)
        XCTAssertLessThanOrEqual(legacyUpNext1x.targetPixelHeight, 108)
        XCTAssertLessThanOrEqual(legacyUpNext2x.targetPixelHeight, 216)
    }

    // MARK: - 2. Image I/O Downsampling, EXIF Orientation, Alpha, Crown Preservation & No Upscale (Section 26.1)

    func testStageBImageIODownsamplingOrientationAlphaAndNoUpscale() throws {
        let baseURL = URL(string: "https://fixture.local/art.jpg")!

        // A. 4K landscape (3840x2160) downsampled for 4K hero (capped to 2560x1440) and shelf card (768x432)
        let data4K = try makeEncodedImageData(width: 3840, height: 2160, format: .jpeg) { ctx, w, h in
            ctx.setFillColor(UIColor(red: 0.15, green: 0.35, blue: 0.65, alpha: 1.0).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        let heroDecoded = try XCTUnwrap(AuraArtworkDecoder.decode(
            data: data4K,
            request: AuraArtworkRequest.make(url: baseURL, role: .detailBackdrop, displayScale: 2.0)
        ))
        XCTAssertEqual(Int(heroDecoded.sourcePixelSize.width), 3840)
        XCTAssertEqual(Int(heroDecoded.decodedPixelSize.width), 2560, accuracy: 2)
        XCTAssertEqual(Int(heroDecoded.decodedPixelSize.height), 1440, accuracy: 2)
        XCTAssertLessThan(heroDecoded.estimatedBitmapBytes, 16 * 1024 * 1024, "Capped hero decode must avoid 31.6 MiB raw 4K allocation")

        let shelfDecoded = try XCTUnwrap(AuraArtworkDecoder.decode(
            data: data4K,
            request: AuraArtworkRequest.make(url: baseURL, role: .shelfCard, displayScale: 2.0)
        ))
        XCTAssertEqual(Int(shelfDecoded.decodedPixelSize.width), 768, accuracy: 2)
        XCTAssertEqual(Int(shelfDecoded.decodedPixelSize.height), 432, accuracy: 2)

        // B. 2:3 Portrait (421x632) for Circular Cast Avatar (150x150pt @ 2x) preserves FULL aspect ratio & top red crown band!
        //    (Historical bug produced 100x100px center-cropped image slicing off the red crown.)
        let portraitData = try makeEncodedImageData(width: 421, height: 632, format: .jpeg) { ctx, w, h in
            // In CGContext (origin bottom-left), top 15% of visual image is y = 0.85*h .. h.
            ctx.setFillColor(UIColor.blue.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.setFillColor(UIColor.red.cgColor)
            ctx.fill(CGRect(x: 0, y: Int(Double(h) * 0.85), width: w, height: Int(Double(h) * 0.15)))
        }
        let castDecoded = try XCTUnwrap(AuraArtworkDecoder.decode(
            data: portraitData,
            request: AuraArtworkRequest.make(url: baseURL, role: .castAvatar, logicalSize: CGSize(width: 150, height: 150), displayScale: 2.0)
        ))
        XCTAssertGreaterThanOrEqual(Int(castDecoded.decodedPixelSize.width), 348, "Cast portrait width must support 2x 150pt focus expansion (no 100px crush)")
        XCTAssertGreaterThan(castDecoded.decodedPixelSize.height, castDecoded.decodedPixelSize.width * 1.4, "Cast portrait must NOT be center pre-cropped to a square")
        let castCG = try XCTUnwrap(castDecoded.image.cgImage)
        let topCrownPixel = try XCTUnwrap(sampleRGBA(from: castCG, x: castCG.width / 2, yFromTop: 8))
        XCTAssertGreaterThan(topCrownPixel.r, 180, "Top crown band must remain intact for SwiftUI .top portrait framing")
        XCTAssertLessThan(topCrownPixel.b, 80)

        // C. EXIF Orientation 6 (raw 1500x1000 landscape rotated 90° CW -> visually 1000x1500 upright portrait)
        let rotatedData = try makeEncodedImageData(width: 1500, height: 1000, format: .jpeg, exifOrientation: 6) { ctx, w, h in
            ctx.setFillColor(UIColor.green.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        let rotatedDecoded = try XCTUnwrap(AuraArtworkDecoder.decode(
            data: rotatedData,
            request: AuraArtworkRequest.make(url: baseURL, role: .castAvatar, logicalSize: CGSize(width: 150, height: 150), displayScale: 2.0)
        ))
        XCTAssertEqual(rotatedDecoded.sourcePixelSize, CGSize(width: 1000, height: 1500), "Orientation must be applied before aspect geometry math")
        XCTAssertGreaterThan(rotatedDecoded.decodedPixelSize.height, rotatedDecoded.decodedPixelSize.width, "Decoded bitmap must be upright portrait")
        XCTAssertGreaterThanOrEqual(Int(rotatedDecoded.decodedPixelSize.width), 348)

        // D. Transparent ClearLogo PNG (2000x500) preserves aspect-fit proportions AND alpha transparency
        let logoData = try makeEncodedImageData(width: 2000, height: 500, format: .png) { ctx, w, h in
            ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fill(CGRect(x: w / 4, y: h / 4, width: w / 2, height: h / 2))
        }
        let logoDecoded = try XCTUnwrap(AuraArtworkDecoder.decode(
            data: logoData,
            request: AuraArtworkRequest.make(url: URL(string: "https://fixture.local/logo.png")!, role: .titleLogo, displayScale: 2.0)
        ))
        XCTAssertLessThanOrEqual(Int(logoDecoded.decodedPixelSize.width), 1088)
        XCTAssertLessThanOrEqual(Int(logoDecoded.decodedPixelSize.height), 288)
        let logoCG = try XCTUnwrap(logoDecoded.image.cgImage)
        let cornerPixel = try XCTUnwrap(sampleRGBA(from: logoCG, x: 2, yFromTop: 2))
        let centerPixel = try XCTUnwrap(sampleRGBA(from: logoCG, x: logoCG.width / 2, yFromTop: logoCG.height / 2))
        XCTAssertEqual(cornerPixel.a, 0, "Transparent PNG ClearLogo corners must NOT be flattened to opaque black")
        XCTAssertGreaterThan(centerPixel.a, 240)

        // E. Small source (160x90) in large destination (960x540) must NEVER upscale beyond native source pixels
        let smallData = try makeEncodedImageData(width: 160, height: 90, format: .jpeg) { ctx, w, h in
            ctx.setFillColor(UIColor.orange.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        let smallDecoded = try XCTUnwrap(AuraArtworkDecoder.decode(
            data: smallData,
            request: AuraArtworkRequest.make(url: baseURL, role: .catalogCard, displayScale: 2.0)
        ))
        XCTAssertEqual(smallDecoded.decodedPixelSize, CGSize(width: 160, height: 90), "Small source must never be wastefully upscaled")

        // F. Square source (800x800) scales cleanly to 384x384 for castAvatar @ 2x (matching measured 382px focused diameter).
        let squareData = try makeEncodedImageData(width: 800, height: 800, format: .jpeg) { ctx, w, h in
            ctx.setFillColor(UIColor.purple.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        let squareDecoded = try XCTUnwrap(AuraArtworkDecoder.decode(
            data: squareData,
            request: AuraArtworkRequest.make(url: baseURL, role: .castAvatar, logicalSize: CGSize(width: 150, height: 150), displayScale: 2.0)
        ))
        XCTAssertEqual(Int(squareDecoded.decodedPixelSize.width), 384, accuracy: 2)
        XCTAssertEqual(Int(squareDecoded.decodedPixelSize.height), 384, accuracy: 2)

        // G. Multi-format support (GIF + TIFF in addition to JPEG + PNG above).
        for fmt in [UTType.gif, UTType.tiff] {
            let fmtData = try makeEncodedImageData(width: 320, height: 180, format: fmt) { ctx, w, h in
                ctx.setFillColor(UIColor.systemTeal.cgColor)
                ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            }
            let decoded = try XCTUnwrap(AuraArtworkDecoder.decode(
                data: fmtData,
                request: AuraArtworkRequest.make(url: baseURL, role: .shelfCard, displayScale: 2.0)
            ))
            XCTAssertEqual(Int(decoded.decodedPixelSize.width), 320, accuracy: 2)
            XCTAssertEqual(Int(decoded.decodedPixelSize.height), 180, accuracy: 2)
        }

        // H. Extreme aspect ratio (2560x16000 math + real tall 400x4000 PNG) stays strictly within decoded byte budget!
        let extremeHeroReq = AuraArtworkRequest.make(url: baseURL, role: .detailBackdrop, displayScale: 2.0)
        let extremeMaxDim = AuraArtworkDecoder.requiredThumbnailMaxPixelSize(
            sourcePixelSize: CGSize(width: 2560, height: 16_000),
            targetPixelSize: extremeHeroReq.targetPixelSize,
            contentMode: .aspectFill,
            maxDecodedBitmapBytes: extremeHeroReq.maxDecodedBitmapBytes
        )
        let extremeScale = CGFloat(extremeMaxDim) / 16_000.0
        let estBytes = Int((2560.0 * extremeScale).rounded(.up)) * Int((16_000.0 * extremeScale).rounded(.up)) * 4
        XCTAssertLessThanOrEqual(estBytes, extremeHeroReq.maxDecodedBitmapBytes, "Extreme 2560x16000 decode must never blow past 20 MiB hero budget")

        let tallData = try makeEncodedImageData(width: 400, height: 4000, format: .png) { ctx, w, h in
            ctx.setFillColor(UIColor.yellow.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        let tallReq = AuraArtworkRequest.make(url: baseURL, role: .shelfCard, displayScale: 2.0)
        let tallOutcome = AuraArtworkDecoder.decodeDetailed(data: tallData, request: tallReq)
        let tallDecoded = try XCTUnwrap(tallOutcome.result)
        XCTAssertLessThanOrEqual(tallDecoded.estimatedBitmapBytes, tallReq.maxDecodedBitmapBytes)
        XCTAssertGreaterThan(tallDecoded.decodedPixelSize.height, tallDecoded.decodedPixelSize.width * 8)

        // I. Hard safety rejections: empty data, corrupt bytes, and oversized encoded payload.
        if case .failure(.emptyData) = AuraArtworkDecoder.decodeDetailed(data: Data(), request: tallReq) {} else {
            XCTFail("Expected .emptyData rejection")
        }
        if case .failure(let corruptReason) = AuraArtworkDecoder.decodeDetailed(data: Data([0xDE, 0xAD, 0xBE, 0xEF]), request: tallReq) {
            XCTAssertTrue(corruptReason.isHardPayloadRejection, "Corrupt non-image bytes must be hard-rejected without fallback")
            XCTAssertEqual(corruptReason, .unsupportedFormat)
        } else {
            XCTFail("Expected hard payload rejection (.unsupportedFormat) for corrupt non-image bytes")
        }
        if case .failure(.exceededEncodedByteLimit) = AuraArtworkDecoder.decodeDetailed(data: smallData, request: tallReq, maxEncodedBytes: 64) {} else {
            XCTFail("Expected .exceededEncodedByteLimit rejection")
        }

        // J. Production bounded same-bytes compatibility fallback (exercised via forcePrimaryThumbnailFailureForTesting):
        //    Preserves EXIF orientation, preserves alpha, enforces decoded byte budget, and avoids any second download.
        let smallRotated = try makeEncodedImageData(width: 240, height: 160, format: .jpeg, exifOrientation: 6) { ctx, w, h in
            ctx.setFillColor(UIColor.green.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        let fallbackOriented = try XCTUnwrap(AuraArtworkDecoder.decodeDetailed(
            data: smallRotated,
            request: AuraArtworkRequest.make(url: baseURL, role: .shelfCard, displayScale: 2.0),
            forcePrimaryThumbnailFailureForTesting: true
        ).result)
        XCTAssertTrue(fallbackOriented.usedCompatibilityFallback)
        XCTAssertEqual(fallbackOriented.image.imageOrientation, .right)

        let smallAlphaPNG = try makeEncodedImageData(width: 120, height: 60, format: .png) { ctx, w, h in
            ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fill(CGRect(x: 30, y: 15, width: 60, height: 30))
        }
        let fallbackAlpha = try XCTUnwrap(AuraArtworkDecoder.decodeDetailed(
            data: smallAlphaPNG,
            request: AuraArtworkRequest.make(url: baseURL, role: .titleLogo, displayScale: 2.0),
            forcePrimaryThumbnailFailureForTesting: true
        ).result)
        XCTAssertTrue(fallbackAlpha.usedCompatibilityFallback)
        let fbCorner = try XCTUnwrap(sampleRGBA(from: try XCTUnwrap(fallbackAlpha.image.cgImage), x: 2, yFromTop: 2))
        XCTAssertEqual(fbCorner.a, 0)

        // Full-frame 4K (31.6 MiB RGBA) MUST be refused by compatibility fallback when budget is 4 MiB (never unbounded decode!).
        let refused4KFallback = AuraArtworkDecoder.decodeDetailed(
            data: data4K,
            request: AuraArtworkRequest.make(url: baseURL, role: .shelfCard, displayScale: 2.0),
            forcePrimaryThumbnailFailureForTesting: true
        )
        if case .failure(.thumbnailDecodeFailed) = refused4KFallback {} else {
            XCTFail("Compatibility fallback must refuse full-frame 4K payload exceeding 4 MiB shelfCard byte budget")
        }
    }

    // MARK: - 3. Cache Identity Compatibility, Historical 6-Site Reconciliation & Collision Protection (Section 26.2)

    func testStageBCacheIdentityCompatibilityAndCollisionProtection() {
        let heroURL = AuraArtworkURLBuilder.primaryURL(path: "/skyfall_backdrop.jpg", role: .detailBackdrop)!

        // 1. Priority changes must NOT create a new cache identity.
        let prefetchHero = AuraArtworkRequest.make(url: heroURL, role: .detailBackdrop, displayScale: 2.0, priority: .low)
        let visibleHero = AuraArtworkRequest.make(url: heroURL, role: .detailBackdrop, displayScale: 2.0, priority: .critical)
        XCTAssertEqual(prefetchHero.memoryCacheKey, visibleHero.memoryCacheKey)
        XCTAssertEqual(prefetchHero.sourceCacheKey, visibleHero.sourceCacheKey)

        // 2. Detail <-> StreamPicker <-> ChangeArtworkPreview <-> HomeBackdrop share ONE canonical hero bitmap in memory!
        let streamPickerHero = AuraArtworkRequest.make(url: heroURL, role: .streamPickerBackdrop, displayScale: 2.0)
        let changeArtworkHero = AuraArtworkRequest.make(url: heroURL, role: .changeArtworkPreview, displayScale: 2.0)
        let homeHero = AuraArtworkRequest.make(url: heroURL, role: .homeBackdrop, displayScale: 2.0)
        let homeHeroExplicit = AuraArtworkRequest.make(
            url: heroURL,
            role: .homeBackdrop,
            logicalSize: CGSize(width: 1920, height: 1080),
            displayScale: 2.0
        )
        XCTAssertEqual(AuraArtworkRole.homeBackdrop.defaultLogicalSize, CGSize(width: 1920, height: 1080))
        XCTAssertEqual(homeHero.memoryCacheKey, homeHeroExplicit.memoryCacheKey)
        XCTAssertEqual(visibleHero.memoryCacheKey, streamPickerHero.memoryCacheKey)
        XCTAssertEqual(visibleHero.memoryCacheKey, changeArtworkHero.memoryCacheKey)
        XCTAssertEqual(visibleHero.memoryCacheKey, homeHero.memoryCacheKey)

        // Verify native UIImageView parallax card renderer crops 2:3 source to exact 16:9 @2x with transparent rounded corners
        let portraitRenderer = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 300))
        let portraitSource = portraitRenderer.image { ctx in
            UIColor(red: 0.1, green: 0.7, blue: 0.9, alpha: 1.0).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 150))
            UIColor(red: 0.9, green: 0.2, blue: 0.1, alpha: 1.0).setFill()
            ctx.fill(CGRect(x: 0, y: 150, width: 200, height: 150))
        }
        let cardTarget = CGSize(width: 336, height: 189)
        let pKey = AuraParallaxCardImageCache.shared.cacheKey(
            sourceIdentity: "unit-test-portrait-parallax",
            size: cardTarget,
            cornerRadius: 14,
            alignment: .top,
            displayScale: 2.0
        )
        let roundedCard = AuraParallaxCardImageCache.shared.renderAndCache(
            source: portraitSource,
            cacheKey: pKey,
            size: cardTarget,
            cornerRadius: 14,
            alignment: .top,
            displayScale: 2.0
        )
        XCTAssertEqual(roundedCard.size.width, 336, accuracy: 1.0)
        XCTAssertEqual(roundedCard.size.height, 189, accuracy: 1.0)
        XCTAssertEqual(roundedCard.cgImage?.width, 672)
        XCTAssertEqual(roundedCard.cgImage?.height, 378)
        XCTAssertNotNil(AuraParallaxCardImageCache.shared.cachedImage(for: pKey))

        // 3. Reconcile ALL 6 historical cache/prefetch mismatch sites by verifying identical canonical keys:
        let cardPath = "/rings_of_power.jpg"
        let posterPath = "/dune_poster.jpg"
        let stillPath = "/ep01_still.jpg"

        // Site 1: Home shelves & Continue Watching (was 415x233 vs 336x189)
        let homePrefetch = AuraArtworkRequest.make(
            url: AuraArtworkURLBuilder.primaryURL(path: cardPath, role: .shelfCard)!,
            role: .shelfCard, displayScale: 2.0, priority: .low
        )
        let homeView = AuraArtworkRequest.make(
            url: AuraArtworkURLBuilder.primaryURL(path: cardPath, role: .shelfCard)!,
            role: .shelfCard, logicalSize: AuraDesignMetrics.homeShelfCardSize, displayScale: 2.0, priority: .normal
        )
        XCTAssertEqual(homePrefetch.memoryCacheKey, homeView.memoryCacheKey)

        // Site 2: Series Episode Stills (was 400x225 vs 336x189)
        let epPrefetch = AuraArtworkRequest.make(
            url: AuraArtworkURLBuilder.primaryURL(path: stillPath, role: .episodeStill)!,
            role: .episodeStill, displayScale: 2.0, priority: .low
        )
        let epView = AuraArtworkRequest.make(
            url: AuraArtworkURLBuilder.primaryURL(path: stillPath, role: .episodeStill)!,
            role: .episodeStill, logicalSize: AuraDesignMetrics.detailShelfCardSize, displayScale: 2.0, priority: .normal
        )
        XCTAssertEqual(epPrefetch.memoryCacheKey, epView.memoryCacheKey)

        // Site 3: Detail Collection & Similar Cards (was 415x233 vs 336x189)
        let similarPrefetch = AuraArtworkRequest.make(
            url: AuraArtworkURLBuilder.primaryURL(path: cardPath, role: .shelfCard)!,
            role: .shelfCard, displayScale: 2.0, priority: .low
        )
        let similarView = AuraArtworkRequest.make(
            url: AuraArtworkURLBuilder.primaryURL(path: cardPath, role: .shelfCard)!,
            role: .shelfCard, logicalSize: AuraDesignMetrics.detailShelfCardSize, displayScale: 2.0, priority: .normal
        )
        XCTAssertEqual(similarPrefetch.memoryCacheKey, similarView.memoryCacheKey)

        // Site 4 & 5: Movies & Series 4-Column Catalog Grid (was w500 268x402 / w780 400x225 vs 416x234)
        let catalogPrefetch = AuraArtworkRequest.make(
            url: AuraArtworkURLBuilder.primaryURL(path: cardPath, role: .catalogCard)!,
            role: .catalogCard, displayScale: 2.0, priority: .low
        )
        let catalogView = AuraArtworkRequest.make(
            url: AuraArtworkURLBuilder.primaryURL(path: cardPath, role: .catalogCard)!,
            role: .catalogCard, logicalSize: CGSize(width: 416, height: 234), displayScale: 2.0, priority: .normal
        )
        XCTAssertEqual(catalogPrefetch.memoryCacheKey, catalogView.memoryCacheKey)

        // Site 6: Movies List Mode (was w500 prefetch vs w342 presentation)
        let listPrefetch = AuraArtworkRequest.make(
            url: AuraArtworkURLBuilder.primaryURL(path: posterPath, role: .listRowPoster)!,
            role: .listRowPoster, logicalSize: CGSize(width: 96, height: 144), displayScale: 2.0, priority: .low
        )
        let listView = AuraArtworkRequest.make(
            url: AuraArtworkURLBuilder.primaryURL(path: posterPath, role: .listRowPoster)!,
            role: .listRowPoster, logicalSize: CGSize(width: 96, height: 144), displayScale: 2.0, priority: .normal
        )
        XCTAssertEqual(listPrefetch.url, listView.url)
        XCTAssertEqual(listPrefetch.memoryCacheKey, listView.memoryCacheKey)

        // 4. Collision protection: distinct URLs, distinct processed sizes, distinct revisions MUST NOT collide.
        let otherURL = AuraArtworkURLBuilder.primaryURL(path: "/other_backdrop.jpg", role: .detailBackdrop)!
        let revB = AuraArtworkRequest.make(url: heroURL, role: .detailBackdrop, displayScale: 2.0, revisionToken: "rev-2")
        XCTAssertNotEqual(visibleHero.memoryCacheKey, AuraArtworkRequest.make(url: otherURL, role: .detailBackdrop, displayScale: 2.0).memoryCacheKey)
        XCTAssertNotEqual(visibleHero.memoryCacheKey, revB.memoryCacheKey)
        XCTAssertNotEqual(catalogView.memoryCacheKey, homeView.memoryCacheKey)

        // 5. Catalog Card (w1280) matches Catalog Backdrop's provisional fallback URL (w1280) for instant warm display,
        //    while settled Catalog Backdrop upgrades to original (1920x1080) with a distinct memoryCacheKey!
        let catalogHeroCandidates = AuraArtworkURLBuilder.candidateURLs(paths: [cardPath], role: .catalogBackdrop)
        XCTAssertEqual(catalogHeroCandidates.count, 3)
        let catalogHeroProvisional = AuraArtworkRequest.make(
            url: catalogHeroCandidates[1],
            role: .catalogBackdrop, displayScale: 2.0
        )
        let catalogHeroPrimary = AuraArtworkRequest.make(
            url: catalogHeroCandidates[0],
            role: .catalogBackdrop, displayScale: 2.0
        )
        XCTAssertEqual(catalogView.sourceCacheKey, catalogHeroProvisional.sourceCacheKey, "Catalog Card and Catalog Hero provisional fallback must share the w1280 disk entry")
        XCTAssertNotEqual(catalogView.memoryCacheKey, catalogHeroProvisional.memoryCacheKey, "Card thumbnail and full Hero must not share the same decoded memory bitmap")
        XCTAssertEqual(catalogHeroPrimary.targetPixelSize, CGSize(width: 1920, height: 1080))
    }

    // MARK: - 4. Prefetch Reuse, Coalescing & Cross-Role Disk Sharing (Section 26.3)

    @MainActor
    func testStageBPrefetchReuseCoalescingAndCrossRoleDiskSharing() async throws {
        let counter = StageBFetchCounter()
        let fixture1280 = try makeEncodedImageData(width: 1280, height: 720, format: .jpeg) { ctx, w, h in
            ctx.setFillColor(UIColor.cyan.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        let diskDir = makeTempDiskDir(name: "PrefetchAndDisk")
        let cache = AuraImageCache(
            memoryCostLimit: 64 * 1024 * 1024,
            memoryCountLimit: 64,
            diskCacheDirectory: diskDir,
            diskSizeLimit: 32 * 1024 * 1024,
            dataFetcher: { url in
                _ = await counter.increment(for: url)
                try? await Task.sleep(for: .milliseconds(25))
                return fixture1280
            }
        )
        cache.updateDisplayScale(2.0)

        // A. 4 simultaneous consumers for URL A -> EXACTLY 1 network fetch (zero duplicate downloads).
        let urlA = URL(string: "https://fixture.local/t/p/w780/coalesceA.jpg")!
        let reqA = cache.makeRequest(url: urlA, role: .shelfCard)
        async let r1 = cache.loadUIImage(for: reqA)
        async let r2 = cache.loadUIImage(for: reqA)
        async let r3 = cache.loadUIImage(for: reqA)
        async let r4 = cache.loadUIImage(for: reqA)
        let imgs = await [r1, r2, r3, r4]
        XCTAssertEqual(imgs.compactMap { $0 }.count, 4)
        let fetchesA = await counter.count(for: urlA)
        XCTAssertEqual(fetchesA, 1, "Simultaneous identical requests must coalesce into exactly 1 network download")
        XCTAssertGreaterThanOrEqual(cache.metricsSnapshot().coalescedRequests, 3)

        // B. Prefetch URL B -> visible presentation reuses prefetched memory entry with ZERO second download.
        let urlB = URL(string: "https://fixture.local/t/p/w780/prefetchB.jpg")!
        let prefetchReqB = cache.makeRequest(url: urlB, role: .shelfCard, priority: .low)
        let prefetchedImg = await cache.loadUIImage(for: prefetchReqB, isPrefetch: true)
        XCTAssertNotNil(prefetchedImg)
        let fetchesBeforePresentB = await counter.count(for: urlB)
        XCTAssertEqual(fetchesBeforePresentB, 1)

        let presentReqB = cache.makeRequest(url: urlB, role: .shelfCard, priority: .critical)
        let presentedImg = await cache.loadUIImage(for: presentReqB, isPrefetch: false)
        XCTAssertNotNil(presentedImg)
        let fetchesAfterPresentB = await counter.count(for: urlB)
        XCTAssertEqual(fetchesAfterPresentB, 1, "Warm presentation after prefetch must trigger zero additional network downloads")
        XCTAssertEqual(cache.metricsSnapshot().prefetchReusedByPresentation, 1)

        // C. Cross-role disk sharing: load URL C as `.catalogCard` (960x540), then `.catalogBackdrop` (1280x720) -> 1 fetch, >= 1 disk hit!
        let urlC = URL(string: "https://fixture.local/t/p/w1280/sharedDiskC.jpg")!
        let cardReqC = cache.makeRequest(url: urlC, role: .catalogCard)
        let cardImgC = await cache.loadUIImage(for: cardReqC)
        XCTAssertNotNil(cardImgC)
        // Flush Nuke DataCache deterministically off-MainActor before cross-role disk lookup.
        await cache.flushDiskCache()
        let heroReqC = cache.makeRequest(url: urlC, role: .catalogBackdrop)
        let heroImgC = await cache.loadUIImage(for: heroReqC)
        XCTAssertNotNil(heroImgC)
        let fetchesC = await counter.count(for: urlC)
        XCTAssertEqual(fetchesC, 1, "Catalog Hero must reuse encoded w1280 bytes already cached on disk by Catalog Card")
        XCTAssertGreaterThanOrEqual(cache.metricsSnapshot().diskHits, 1)
        XCTAssertEqual(heroImgC?.cgImage?.width, 1280)
        XCTAssertEqual(cardImgC?.cgImage?.width, 960)
    }

    // MARK: - 5. Cancellation, Shared Request Preservation & Out-of-Order Stale Response Protection (Section 26.4)

    @MainActor
    func testStageBCancellationSharedConsumerPreservationAndStaleResponseGuard() async throws {
        let controller = StageBControlledFetcher()
        let imgDataA = try makeEncodedImageData(width: 640, height: 360, format: .jpeg) { ctx, w, h in
            ctx.setFillColor(UIColor.red.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        let imgDataB = try makeEncodedImageData(width: 640, height: 360, format: .jpeg) { ctx, w, h in
            ctx.setFillColor(UIColor.blue.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        let cache = AuraImageCache(
            memoryCostLimit: 32 * 1024 * 1024,
            memoryCountLimit: 32,
            diskCacheDirectory: nil,
            dataFetcher: { url in
                try await controller.fetch(url: url)
            }
        )

        // A. Out-of-order response race: A starts first, B supersedes A and finishes first, A finishes late -> A cannot overwrite B.
        let urlA = URL(string: "https://fixture.local/raceA.jpg")!
        let urlB = URL(string: "https://fixture.local/raceB.jpg")!
        let reqA = cache.makeRequest(url: urlA, role: .shelfCard)
        let reqB = cache.makeRequest(url: urlB, role: .shelfCard)

        @MainActor
        final class RaceState {
            var activeKey: String?
            var displayedURL: URL?
            init(activeKey: String?) { self.activeKey = activeKey }
        }
        let raceState = RaceState(activeKey: reqA.memoryCacheKey)

        let taskA = Task { @MainActor in
            if let _ = await cache.loadUIImage(for: reqA),
               AuraImageLoadResolver.shouldApplyAsyncResult(activeKey: raceState.activeKey, expectedKey: reqA.memoryCacheKey, isCancelled: Task.isCancelled) {
                raceState.displayedURL = urlA
            }
        }
        await controller.waitUntilStarted(url: urlA)

        // B supersedes A
        raceState.activeKey = reqB.memoryCacheKey
        let taskB = Task { @MainActor in
            if let _ = await cache.loadUIImage(for: reqB),
               AuraImageLoadResolver.shouldApplyAsyncResult(activeKey: raceState.activeKey, expectedKey: reqB.memoryCacheKey, isCancelled: Task.isCancelled) {
                raceState.displayedURL = urlB
            }
        }
        await controller.waitUntilStarted(url: urlB)

        // B finishes FIRST, then stale A finishes LATER
        await controller.complete(url: urlB, with: imgDataB)
        await taskB.value
        XCTAssertEqual(raceState.displayedURL, urlB)

        await controller.complete(url: urlA, with: imgDataA)
        await taskA.value
        XCTAssertEqual(raceState.displayedURL, urlB, "Late-arriving superseded request A must never overwrite active result B")

        // B. Shared consumer cancellation: cancelling Consumer 1 preserves shared fetch for Consumer 2!
        let urlShared = URL(string: "https://fixture.local/sharedCancel.jpg")!
        let reqShared = cache.makeRequest(url: urlShared, role: .shelfCard)
        let c1 = Task { @MainActor in await cache.loadUIImage(for: reqShared) }
        await controller.waitUntilStarted(url: urlShared)
        let c2 = Task { @MainActor in await cache.loadUIImage(for: reqShared) }
        await Task.yield()

        c1.cancel()
        await Task.yield()
        await controller.complete(url: urlShared, with: imgDataB)
        let resultC2 = await c2.value
        XCTAssertNotNil(resultC2, "Cancelling one consumer must not abort a shared request needed by another active consumer")

        // C. Orphaned consumer cancellation: cancelling the sole consumer cancels the underlying fetch cleanly!
        let urlOrphan = URL(string: "https://fixture.local/orphanCancel.jpg")!
        let reqOrphan = cache.makeRequest(url: urlOrphan, role: .shelfCard)
        let c3 = Task { @MainActor in await cache.loadUIImage(for: reqOrphan) }
        await controller.waitUntilStarted(url: urlOrphan)
        c3.cancel()
        _ = await c3.value
        try? await Task.sleep(for: .milliseconds(30))
        let orphanWasCancelled = await controller.didCancel(url: urlOrphan)
        XCTAssertTrue(orphanWasCancelled, "When all consumers disappear, the underlying download must cancel promptly")
    }

    // MARK: - 6. Bounded Memory LRU Eviction, Surgical Invalidation & Failure Resilience (Sections 18, 24, 25, 26.5)

    @MainActor
    func testStageBBoundedMemoryLRUEvictionSurgicalInvalidationAndFailureResilience() async throws {
        let fixture = try makeEncodedImageData(width: 1280, height: 720, format: .jpeg) { ctx, w, h in
            ctx.setFillColor(UIColor.magenta.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        let diskDir = makeTempDiskDir(name: "LRUAndResilience")
        let failCounter = StageBFetchCounter()
        let shouldFailTransient = OSAllocatedUnfairLock(initialState: true)

        let cache = AuraImageCache(
            memoryCostLimit: 6 * 1024 * 1024, // Tight 6 MiB budget (~3 catalog cards @ 1.98 MiB each)
            memoryCountLimit: 8,
            diskCacheDirectory: diskDir,
            diskSizeLimit: 32 * 1024 * 1024,
            dataFetcher: { url in
                _ = await failCounter.increment(for: url)
                if url.lastPathComponent == "corrupt.jpg" {
                    return Data([0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0x01])
                }
                if url.lastPathComponent == "transient.jpg" {
                    let failing = shouldFailTransient.withLock { $0 }
                    if failing {
                        throw URLError(.timedOut)
                    }
                }
                return fixture
            }
        )
        cache.updateDisplayScale(2.0)

        // A. Repeated navigation over 15 distinct catalog cards stays strictly within 6 MiB memory ceiling.
        for idx in 0..<15 {
            let url = URL(string: "https://fixture.local/card_\(idx).jpg")!
            let img = await cache.loadUIImage(for: cache.makeRequest(url: url, role: .catalogCard))
            XCTAssertNotNil(img)
        }
        let snap = cache.metricsSnapshot()
        XCTAssertLessThanOrEqual(snap.currentMemoryCostBytes, 6 * 1024 * 1024, "Memory cache must stay strictly bounded by costLimit")
        XCTAssertLessThanOrEqual(snap.cachedImageCount, 8)
        XCTAssertGreaterThanOrEqual(snap.evictionCount, 10, "LRU eviction must reclaim old cards during prolonged navigation")

        // B. Surgical single-artwork invalidation removes replaced artwork WITHOUT purging unrelated titles.
        let replacedURL = URL(string: "https://fixture.local/card_14.jpg")!
        let preservedURL = URL(string: "https://fixture.local/card_13.jpg")!
        XCTAssertNotNil(cache.cachedUIImage(for: cache.makeRequest(url: replacedURL, role: .catalogCard)))
        XCTAssertNotNil(cache.cachedUIImage(for: cache.makeRequest(url: preservedURL, role: .catalogCard)))

        cache.invalidateArtwork(urls: [replacedURL], includeDisk: true)
        XCTAssertNil(cache.cachedUIImage(for: cache.makeRequest(url: replacedURL, role: .catalogCard)), "Invalidated artwork must be evicted immediately")
        XCTAssertNotNil(cache.cachedUIImage(for: cache.makeRequest(url: preservedURL, role: .catalogCard)), "Unrelated titles must remain warm in cache")

        // C. Corrupted image data returns nil cleanly without crashing and enters failure cooldown.
        let corruptURL = URL(string: "https://fixture.local/corrupt.jpg")!
        let corruptResult = await cache.loadUIImage(for: cache.makeRequest(url: corruptURL, role: .shelfCard))
        XCTAssertNil(corruptResult)
        let corruptRetry = await cache.loadUIImage(for: cache.makeRequest(url: corruptURL, role: .shelfCard))
        XCTAssertNil(corruptRetry)
        let corruptAttempts = await failCounter.count(for: corruptURL)
        XCTAssertEqual(corruptAttempts, 1, "Failure cooldown must stop immediate re-hammering of broken assets")

        // D. Transient failure recovers cleanly once invalidated (e.g. explicit retry or cooldown expiry).
        let transientURL = URL(string: "https://fixture.local/transient.jpg")!
        let firstAttempt = await cache.loadUIImage(for: cache.makeRequest(url: transientURL, role: .shelfCard))
        XCTAssertNil(firstAttempt)
        shouldFailTransient.withLock { $0 = false }
        cache.invalidateArtwork(urls: [transientURL], includeDisk: true)
        let recovered = await cache.loadUIImage(for: cache.makeRequest(url: transientURL, role: .shelfCard))
        XCTAssertNotNil(recovered, "Transient failure must recover cleanly after invalidation")

        // E. Memory pressure clears retained decoded images cleanly.
        cache.handleMemoryPressure()
        XCTAssertEqual(cache.metricsSnapshot().currentMemoryCostBytes, 0)
        XCTAssertEqual(cache.metricsSnapshot().cachedImageCount, 0)
    }

    // MARK: - 7. Stage B Decode & Warm-Cache Performance Benchmark (Section 29)

    @MainActor
    func testStageBPerformanceDecodeAndWarmCacheBenchmark() async throws {
        let data4K = try makeEncodedImageData(width: 3840, height: 2160, format: .jpeg) { ctx, w, h in
            ctx.setFillColor(UIColor(red: 0.12, green: 0.24, blue: 0.36, alpha: 1.0).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.setFillColor(UIColor(red: 0.85, green: 0.65, blue: 0.25, alpha: 1.0).cgColor)
            ctx.fill(CGRect(x: 400, y: 400, width: 1200, height: 900))
        }
        let data1280 = try makeEncodedImageData(width: 1280, height: 720, format: .jpeg) { ctx, w, h in
            ctx.setFillColor(UIColor(red: 0.20, green: 0.30, blue: 0.40, alpha: 1.0).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }

        let heroReq = AuraArtworkRequest.make(url: URL(string: "https://bench.local/hero4k.jpg")!, role: .detailBackdrop, displayScale: 2.0)
        let catalogHeroReq = AuraArtworkRequest.make(url: URL(string: "https://bench.local/catalog4k.jpg")!, role: .catalogBackdrop, displayScale: 2.0)
        let cardReq = AuraArtworkRequest.make(url: URL(string: "https://bench.local/card1280.jpg")!, role: .catalogCard, displayScale: 2.0)

        func nearestRankPercentile(_ sorted: [Double], p: Double) -> Double {
            guard !sorted.isEmpty else { return 0 }
            let idx = min(sorted.count - 1, max(0, Int(ceil(p * Double(sorted.count))) - 1))
            return sorted[idx]
        }

        let sampleCount = 11
        var heroSamplesMs: [Double] = []
        var catalogHeroSamplesMs: [Double] = []
        var cardSamplesMs: [Double] = []
        var prepareSamplesMs: [Double] = []
        var heroBytes = 0
        var catalogHeroBytes = 0
        var cardBytes = 0

        for _ in 0..<sampleCount {
            let hRes = try XCTUnwrap(AuraArtworkDecoder.decode(data: data4K, request: heroReq))
            heroSamplesMs.append(hRes.decodeDurationMs)
            heroBytes = hRes.estimatedBitmapBytes

            let chRes = try XCTUnwrap(AuraArtworkDecoder.decode(data: data4K, request: catalogHeroReq))
            catalogHeroSamplesMs.append(chRes.decodeDurationMs)
            catalogHeroBytes = chRes.estimatedBitmapBytes

            let cRes = try XCTUnwrap(AuraArtworkDecoder.decode(data: data1280, request: cardReq))
            cardSamplesMs.append(cRes.decodeDurationMs)
            cardBytes = cRes.estimatedBitmapBytes

            let prepStart = ContinuousClock.now
            _ = await cRes.image.byPreparingForDisplay()
            let prepDur = ContinuousClock.now - prepStart
            prepareSamplesMs.append(Double(prepDur.components.seconds) * 1000.0 + Double(prepDur.components.attoseconds) / 1e15)
        }

        heroSamplesMs.sort()
        catalogHeroSamplesMs.sort()
        cardSamplesMs.sort()
        prepareSamplesMs.sort()

        let heroMedianMs = nearestRankPercentile(heroSamplesMs, p: 0.50)
        let heroP95Ms = nearestRankPercentile(heroSamplesMs, p: 0.95)
        let catalogHeroMedianMs = nearestRankPercentile(catalogHeroSamplesMs, p: 0.50)
        let cardMedianMs = nearestRankPercentile(cardSamplesMs, p: 0.50)
        let prepMedianMs = nearestRankPercentile(prepareSamplesMs, p: 0.50)

        // Separate warm memory hit vs warm disk read + decode measurements + accurate resetMetrics() check.
        let diskDir = makeTempDiskDir(name: "BenchDisk")
        let cache = AuraImageCache(
            memoryCostLimit: 32 * 1024 * 1024,
            memoryCountLimit: 32,
            diskCacheDirectory: diskDir,
            diskSizeLimit: 32 * 1024 * 1024,
            dataFetcher: { _ in data1280 }
        )
        cache.updateDisplayScale(2.0)
        _ = await cache.loadUIImage(for: cardReq)
        await cache.flushDiskCache()

        // Verify customFetcherReads vs networkFetches separation & resetMetrics().
        let initialSnap = cache.metricsSnapshot()
        XCTAssertEqual(initialSnap.customFetcherReads, 1)
        XCTAssertEqual(initialSnap.networkFetches, 0)
        cache.resetMetrics()
        let resetSnap = cache.metricsSnapshot()
        XCTAssertEqual(resetSnap.customFetcherReads, 0)
        XCTAssertEqual(resetSnap.evictionCount, 0)
        XCTAssertEqual(resetSnap.peakMemoryCostBytes, resetSnap.currentMemoryCostBytes)

        let warmStart = ContinuousClock.now
        for _ in 0..<200 {
            _ = cache.cachedUIImage(for: cardReq, markPresentationAccess: true)
        }
        let warmElapsed = ContinuousClock.now - warmStart
        let warmAvgUs = (Double(warmElapsed.components.seconds) * 1_000_000.0 + Double(warmElapsed.components.attoseconds) / 1e12) / 200.0

        var diskReadSamplesMs: [Double] = []
        for _ in 0..<sampleCount {
            cache.handleMemoryPressure()
            let t0 = ContinuousClock.now
            let img = await cache.loadUIImage(for: cardReq)
            XCTAssertNotNil(img)
            let dt = ContinuousClock.now - t0
            diskReadSamplesMs.append(Double(dt.components.seconds) * 1000.0 + Double(dt.components.attoseconds) / 1e15)
        }
        diskReadSamplesMs.sort()
        let diskReadMedianMs = nearestRankPercentile(diskReadSamplesMs, p: 0.50)

        XCTAssertLessThan(heroBytes, 16 * 1024 * 1024)
        XCTAssertLessThan(catalogHeroBytes, 10 * 1024 * 1024)
        XCTAssertLessThan(cardBytes, 3 * 1024 * 1024)
        let finalSnap = cache.metricsSnapshot()
        XCTAssertEqual(finalSnap.memoryHits, 200)
        XCTAssertEqual(finalSnap.diskHits, sampleCount)
        XCTAssertEqual(finalSnap.customFetcherReads, 0, "Disk reads after flush must not re-fetch from source")

        let heroMiB = Double(heroBytes) / (1024.0 * 1024.0)
        let catalogHeroMiB = Double(catalogHeroBytes) / (1024.0 * 1024.0)
        let cardMiB = Double(cardBytes) / (1024.0 * 1024.0)
        print(String(format: "[StageB1Metric] n=%d(nearestRank) Decode4KTo2560=%.2fms(p95=%.2fms,%.2fMiB) Decode4KTo1920=%.2fms(%.2fMiB) Decode1280To960=%.2fms(%.2fMiB) Prepare=%.2fms WarmMemHit(n=200)=%.2fus WarmDiskReadAndDecode=%.2fms",
                     sampleCount, heroMedianMs, heroP95Ms, heroMiB, catalogHeroMedianMs, catalogHeroMiB, cardMedianMs, cardMiB, prepMedianMs, warmAvgUs, diskReadMedianMs))
    }

    // MARK: - 8. Stage B1: Owner-Guarded Cancellation, Replacement, Coalescing & Surface-Scoped Batches

    @MainActor
    func testStageB1OwnerGuardedCancellationReplacementAndCoalescing() async throws {
        let imgV1 = try makeEncodedImageData(width: 320, height: 180, format: .jpeg) { ctx, w, h in
            ctx.setFillColor(UIColor.red.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        let imgV2 = try makeEncodedImageData(width: 320, height: 180, format: .jpeg) { ctx, w, h in
            ctx.setFillColor(UIColor.green.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }

        // Per-invocation barrier actor that intentionally ignores cancellation on invocation 1
        // so we can deterministically complete late T1 AFTER T2 has replaced it!
        actor InvocationBarrierFetcher {
            private var invocationCount: Int = 0
            private var startWaiters: [Int: CheckedContinuation<Void, Never>] = [:]
            private var releaseContinuations: [Int: CheckedContinuation<Data, Error>] = [:]
            private var startedInvocations: Set<Int> = []
            private var perURLCount: [String: Int] = [:]

            func fetch(url: URL, nonCooperativeOnFirst: Bool = true) async throws -> Data {
                invocationCount += 1
                let id = invocationCount
                perURLCount[url.absoluteString, default: 0] += 1
                startedInvocations.insert(id)
                if let waiter = startWaiters.removeValue(forKey: id) {
                    waiter.resume()
                }
                if nonCooperativeOnFirst && id == 1 {
                    return try await withCheckedThrowingContinuation { cont in
                        releaseContinuations[id] = cont
                    }
                }
                return try await withTaskCancellationHandler {
                    try await withCheckedThrowingContinuation { cont in
                        if Task.isCancelled {
                            cont.resume(throwing: CancellationError())
                        } else {
                            releaseContinuations[id] = cont
                        }
                    }
                } onCancel: {
                    Task { await self.cancelInvocation(id) }
                }
            }

            private func cancelInvocation(_ id: Int) {
                if let cont = releaseContinuations.removeValue(forKey: id) {
                    cont.resume(throwing: CancellationError())
                }
            }

            func waitForInvocation(_ id: Int) async {
                if startedInvocations.contains(id) { return }
                await withCheckedContinuation { cont in
                    if startedInvocations.contains(id) {
                        cont.resume()
                    } else {
                        startWaiters[id] = cont
                    }
                }
            }

            func release(_ id: Int, data: Data) {
                if let cont = releaseContinuations.removeValue(forKey: id) {
                    cont.resume(returning: data)
                }
            }

            func count(for url: URL) -> Int {
                perURLCount[url.absoluteString] ?? 0
            }
        }

        let barrier = InvocationBarrierFetcher()
        let cache = AuraImageCache(
            memoryCostLimit: 32 * 1024 * 1024,
            memoryCountLimit: 32,
            diskCacheDirectory: nil,
            dataFetcher: { url in
                try await barrier.fetch(url: url, nonCooperativeOnFirst: true)
            }
        )
        cache.updateDisplayScale(2.0)

        let url = URL(string: "https://fixture.local/owner_race.jpg")!
        let req = cache.makeRequest(url: url, role: .shelfCard)

        // 1. Start T1 -> enters invocation 1 (non-cooperative).
        let t1 = Task { @MainActor in await cache.loadUIImage(for: req) }
        await barrier.waitForInvocation(1)

        // 2. Cancel T1 -> onCancel detaches T1 and clears the active slots IMMEDIATELY even though
        //    non-cooperative invocation 1 is still blocked inside the fetcher!
        //    Do NOT await t1.value before releasing invocation 1 (invocation 1 is intentionally non-cooperative).
        t1.cancel()
        for _ in 0..<200 {
            if cache.debugActiveDecodeCount == 0 && cache.debugActiveSourceLoadCount == 0 {
                break
            }
            try? await Task.sleep(for: .milliseconds(2))
        }
        XCTAssertEqual(cache.debugActiveDecodeCount, 0)
        XCTAssertEqual(cache.debugActiveSourceLoadCount, 0)

        // 3. Start replacement T2 for the exact same key -> enters invocation 2.
        let t2 = Task { @MainActor in await cache.loadUIImage(for: req) }
        await barrier.waitForInvocation(2)

        // 4. Complete LATE cancelled T1 (invocation 1) while T2 is in flight!
        //    Owner-guarded defer MUST NOT remove T2 from inFlightDecodes or inFlightSourceLoads.
        await barrier.release(1, data: imgV1)
        _ = await t1.value
        XCTAssertEqual(cache.debugActiveDecodeCount, 1, "Late T1 defer must not remove replacement T2 decode registration")
        XCTAssertEqual(cache.debugActiveSourceLoadCount, 1, "Late T1 defer must not remove replacement T2 source registration")

        // 5. T3 joins the SAME key -> MUST coalesce onto T2 (zero 3rd invocation!).
        let t3 = Task { @MainActor in await cache.loadUIImage(for: req) }
        await Task.yield()
        let countBeforeT2Completes = await barrier.count(for: url)
        XCTAssertEqual(countBeforeT2Completes, 2, "Late T1 cleanup must never evict replacement T2; T3 must coalesce onto T2")

        // 6. Release T2 -> both T2 and T3 receive green V2 image!
        await barrier.release(2, data: imgV2)
        let rawImg2 = await t2.value
        let rawImg3 = await t3.value
        let img2 = try XCTUnwrap(rawImg2)
        let img3 = try XCTUnwrap(rawImg3)
        let pixel2 = try XCTUnwrap(sampleRGBA(from: try XCTUnwrap(img2.cgImage), x: 16, yFromTop: 16))
        XCTAssertGreaterThan(pixel2.g, 180)
        XCTAssertNotNil(img3.cgImage)
        XCTAssertEqual(cache.debugActiveDecodeCount, 0)
        XCTAssertEqual(cache.debugActiveSourceLoadCount, 0)

        // 7. Delayed disk-lookup coalescing across DIFFERENT roles sharing the same URL:
        let diskDir = makeTempDiskDir(name: "DiskCoalesce")
        let crossCounter = StageBFetchCounter()
        let crossBarrier = StageBControlledFetcher()
        let diskCache = AuraImageCache(
            memoryCostLimit: 32 * 1024 * 1024,
            memoryCountLimit: 32,
            diskCacheDirectory: diskDir,
            diskSizeLimit: 32 * 1024 * 1024,
            dataFetcher: { url in
                _ = await crossCounter.increment(for: url)
                return try await crossBarrier.fetch(url: url)
            }
        )
        let sharedURL = URL(string: "https://fixture.local/t/p/w1280/disk_coalesce.jpg")!
        let roleA = diskCache.makeRequest(url: sharedURL, role: .catalogCard)
        let roleB = diskCache.makeRequest(url: sharedURL, role: .shelfCard)
        let loadA = Task { @MainActor in await diskCache.loadUIImage(for: roleA) }
        let loadB = Task { @MainActor in await diskCache.loadUIImage(for: roleB) }
        await crossBarrier.waitUntilStarted(url: sharedURL)
        await Task.yield()
        await crossBarrier.complete(url: sharedURL, with: imgV2)
        let resA = await loadA.value
        let resB = await loadB.value
        XCTAssertNotNil(resA)
        XCTAssertNotNil(resB)
        let crossFetches = await crossCounter.count(for: sharedURL)
        XCTAssertEqual(crossFetches, 1, "Two concurrent different-role consumers must coalesce disk check + fetch into 1 source read")

        // 8. Batch replacement cleanup, stable signature deduplication & surface-scoped cancellation isolation:
        let batchBarrier = StageBControlledFetcher()
        let batchCache = AuraImageCache(
            memoryCostLimit: 32 * 1024 * 1024,
            memoryCountLimit: 32,
            diskCacheDirectory: nil,
            dataFetcher: { url in try await batchBarrier.fetch(url: url) }
        )
        let uHome1 = URL(string: "https://fixture.local/home_batch_1.jpg")!
        let uHome2 = URL(string: "https://fixture.local/home_batch_2.jpg")!
        let uSearch = URL(string: "https://fixture.local/search_batch_1.jpg")!

        batchCache.prefetchBatch(scope: "home", key: "row_1", urls: [uHome1], role: .shelfCard)
        batchCache.prefetchBatch(scope: "search", key: "search_results", urls: [uSearch], role: .catalogCard)
        await batchBarrier.waitUntilStarted(url: uHome1)
        await batchBarrier.waitUntilStarted(url: uSearch)

        // Identical signature does NOT cancel or restart an already-running stable batch.
        batchCache.prefetchBatch(scope: "home", key: "row_1", urls: [uHome1], role: .shelfCard)
        let home1CancelledOnSameSig = await batchBarrier.didCancel(url: uHome1)
        XCTAssertFalse(home1CancelledOnSameSig)

        // Replacing same key with new URLs cancels old batch cleanly and keeps new registration active.
        batchCache.prefetchBatch(scope: "home", key: "row_1", urls: [uHome2], role: .shelfCard)
        await batchBarrier.waitUntilStarted(url: uHome2)
        let home1CancelledOnReplace = await batchBarrier.didCancel(url: uHome1)
        XCTAssertTrue(home1CancelledOnReplace)
        XCTAssertTrue(batchCache.debugActiveBatchKeys.contains("home::row_1"))

        // Home scope cleanup MUST NOT cancel Search scope batch!
        batchCache.cancelPrefetchBatches(scope: "home", except: [])
        XCTAssertFalse(batchCache.debugActiveBatchKeys.contains("home::row_1"))
        XCTAssertTrue(batchCache.debugActiveBatchKeys.contains("search::search_results"))
        let searchCancelledByHome = await batchBarrier.didCancel(url: uSearch)
        XCTAssertFalse(searchCancelledByHome, "Home batch cleanup must never cancel Search batches")
        batchCache.cancelPrefetchBatch(scope: "search", key: "search_results")
        XCTAssertTrue(batchCache.debugActiveBatchKeys.isEmpty)
    }

    // MARK: - 9. Stage B1: Invalidation During Display Preparation, Failure Race, Memory Pressure & External Revision Reload

    @MainActor
    func testStageB1InvalidationDisplayPreparationMemoryPressureAndRevisionReload() async throws {
        let redData = try makeEncodedImageData(width: 320, height: 180, format: .jpeg) { ctx, w, h in
            ctx.setFillColor(UIColor.red.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        let greenData = try makeEncodedImageData(width: 320, height: 180, format: .jpeg) { ctx, w, h in
            ctx.setFillColor(UIColor.green.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }

        // A. Invalidation DURING byPreparingForDisplay() must prevent stale decoded image from repopulating RAM!
        actor PrepareBarrier {
            private var entered = false
            private var enterWaiter: CheckedContinuation<Void, Never>?
            private var releaseWaiter: CheckedContinuation<Void, Never>?

            func pauseForPrepare() async {
                entered = true
                enterWaiter?.resume()
                enterWaiter = nil
                await withCheckedContinuation { cont in
                    releaseWaiter = cont
                }
            }

            func waitUntilEntered() async {
                if entered { return }
                await withCheckedContinuation { cont in
                    if entered { cont.resume() } else { enterWaiter = cont }
                }
            }

            func release() {
                releaseWaiter?.resume()
                releaseWaiter = nil
            }
        }

        let prepBarrier = PrepareBarrier()
        let revStore = AuraArtworkRevisionStore()
        let diskDir = makeTempDiskDir(name: "InvalidatePrep")
        let payloadLock = OSAllocatedUnfairLock<Data>(initialState: redData)
        let prepCache = AuraImageCache(
            memoryCostLimit: 32 * 1024 * 1024,
            memoryCountLimit: 32,
            diskCacheDirectory: diskDir,
            diskSizeLimit: 32 * 1024 * 1024,
            dataFetcher: { _ in payloadLock.withLock { $0 } },
            displayPreparer: { image in
                await prepBarrier.pauseForPrepare()
                return image
            },
            revisionStore: revStore
        )
        let extURL = URL(string: "https://custom.example.com/user_backdrop.jpg")!
        let reqV1 = prepCache.makeRequest(url: extURL, role: .shelfCard)
        let loadV1 = Task { @MainActor in await prepCache.loadUIImage(for: reqV1) }
        await prepBarrier.waitUntilEntered()

        // Invalidate while V1 is suspended inside display preparation!
        prepCache.invalidateArtwork(urls: [extURL], includeDisk: true)
        await prepCache.flushDiskCache()
        await prepBarrier.release()
        let resultV1 = await loadV1.value
        XCTAssertNil(resultV1, "Invalidated load suspended in display preparation must discard result")
        XCTAssertNil(prepCache.cachedUIImage(for: reqV1), "Invalidated image must never repopulate memory cache")

        // A2. Invalidation DURING failure (including late non-cooperative corrupt/throwing failure AFTER a newer reload succeeded)
        //     must NEVER poison failure cooldown or delete newer disk bytes!
        actor LateFailureBarrier {
            private var invocation = 0
            private var startedFirst = false
            private var firstStartWaiter: CheckedContinuation<Void, Never>?
            private var firstRelease: CheckedContinuation<Data, Error>?

            func fetch(url: URL, freshData: Data) async throws -> Data {
                invocation += 1
                if invocation == 1 {
                    startedFirst = true
                    firstStartWaiter?.resume()
                    firstStartWaiter = nil
                    return try await withCheckedThrowingContinuation { cont in
                        firstRelease = cont
                    }
                }
                return freshData
            }

            func waitForFirstStart() async {
                if startedFirst { return }
                await withCheckedContinuation { cont in
                    if startedFirst { cont.resume() } else { firstStartWaiter = cont }
                }
            }

            func finishFirstWithCorruptBytes() {
                firstRelease?.resume(returning: Data([0xDE, 0xAD, 0xBE, 0xEF]))
                firstRelease = nil
            }
        }

        let lateFailBarrier = LateFailureBarrier()
        let failRaceDisk = makeTempDiskDir(name: "InvalidateDuringFailure")
        let failRaceCache = AuraImageCache(
            memoryCostLimit: 16 * 1024 * 1024,
            memoryCountLimit: 16,
            diskCacheDirectory: failRaceDisk,
            diskSizeLimit: 16 * 1024 * 1024,
            dataFetcher: { url in try await lateFailBarrier.fetch(url: url, freshData: greenData) }
        )
        let failRaceURL = URL(string: "https://fixture.local/invalidate_during_fail.jpg")!
        let failRaceReq1 = failRaceCache.makeRequest(url: failRaceURL, role: .shelfCard)
        let failTask1 = Task { @MainActor in await failRaceCache.loadUIImage(for: failRaceReq1) }
        await lateFailBarrier.waitForFirstStart()

        // Invalidate while attempt 1 is in flight, then load fresh greenData at the SAME URL!
        failRaceCache.invalidateArtwork(urls: [failRaceURL], includeDisk: true)
        let failRaceReq2 = failRaceCache.makeRequest(url: failRaceURL, role: .shelfCard)
        let okImg2 = await failRaceCache.loadUIImage(for: failRaceReq2)
        XCTAssertNotNil(okImg2)
        await failRaceCache.flushDiskCache()

        // Now complete late attempt 1 with corrupt bytes AFTER req2 succeeded and persisted to disk!
        await lateFailBarrier.finishFirstWithCorruptBytes()
        let resFail1 = await failTask1.value
        XCTAssertNil(resFail1)
        XCTAssertEqual(failRaceCache.debugFailureCooldownCount, 0, "Late invalidated failure must never enter failure cooldown")
        XCTAssertTrue(failRaceCache.debugHasDiskData(forKey: failRaceReq2.sourceCacheKey), "Late invalidated failure must never delete newer disk bytes")
        XCTAssertNotNil(failRaceCache.cachedUIImage(for: failRaceReq2), "Late invalidated failure must never evict newer RAM entry")

        // B. External URL content update via revision store reloads fresh green bytes with a new revision token!
        payloadLock.withLock { $0 = greenData }
        let fastCache = AuraImageCache(
            memoryCostLimit: 32 * 1024 * 1024,
            memoryCountLimit: 32,
            diskCacheDirectory: diskDir,
            diskSizeLimit: 32 * 1024 * 1024,
            dataFetcher: { _ in payloadLock.withLock { $0 } },
            revisionStore: revStore
        )
        let reqV2 = fastCache.makeRequest(url: extURL, role: .shelfCard)
        XCTAssertNotEqual(reqV1.revisionToken, reqV2.revisionToken, "Invalidation must bump content revision for stable external URLs")
        let rawImgV2 = await fastCache.loadUIImage(for: reqV2)
        let imgV2 = try XCTUnwrap(rawImgV2)
        let greenPx = try XCTUnwrap(sampleRGBA(from: try XCTUnwrap(imgV2.cgImage), x: 16, yFromTop: 16))
        XCTAssertGreaterThan(greenPx.g, 180)

        // C. Memory pressure vs clearAllCaches:
        //    handleMemoryPressure() clears RAM + cancels prefetches while PRESERVING active visible load and disk cache!
        let mpFetcher = StageBControlledFetcher()
        let mpDiskDir = makeTempDiskDir(name: "MemoryPressure")
        let mpCache = AuraImageCache(
            memoryCostLimit: 32 * 1024 * 1024,
            memoryCountLimit: 32,
            diskCacheDirectory: mpDiskDir,
            diskSizeLimit: 32 * 1024 * 1024,
            dataFetcher: { url in try await mpFetcher.fetch(url: url) }
        )
        let cachedURL = URL(string: "https://fixture.local/mp_cached.jpg")!
        let visibleURL = URL(string: "https://fixture.local/mp_visible.jpg")!
        let prefetchURL = URL(string: "https://fixture.local/mp_prefetch.jpg")!

        let preloadTask = Task { @MainActor in await mpCache.loadUIImage(for: mpCache.makeRequest(url: cachedURL, role: .shelfCard)) }
        await mpFetcher.waitUntilStarted(url: cachedURL)
        await mpFetcher.complete(url: cachedURL, with: redData)
        _ = await preloadTask.value
        await mpCache.flushDiskCache()

        let visibleTask = Task { @MainActor in
            await mpCache.loadUIImage(for: mpCache.makeRequest(url: visibleURL, role: .detailBackdrop, priority: .critical), isPrefetch: false)
        }
        mpCache.prefetch(urls: [prefetchURL], role: .shelfCard, limit: 1)
        await mpFetcher.waitUntilStarted(url: visibleURL)
        await mpFetcher.waitUntilStarted(url: prefetchURL)

        mpCache.handleMemoryPressure()
        XCTAssertEqual(mpCache.metricsSnapshot().cachedImageCount, 0, "Memory pressure must clear RAM")
        XCTAssertTrue(mpCache.debugActivePrefetchKeys.isEmpty, "Memory pressure must cancel speculative prefetches")
        XCTAssertTrue(mpCache.debugHasDiskData(forKey: mpCache.makeRequest(url: cachedURL, role: .shelfCard).sourceCacheKey), "Memory pressure must preserve disk cache")

        await mpFetcher.complete(url: visibleURL, with: greenData)
        let visibleRes = await visibleTask.value
        XCTAssertNotNil(visibleRes, "Memory pressure must NOT abort active visible foreground loads")

        // clearAllCaches() DOES clear disk cache too.
        mpCache.clearAllCaches()
        await mpCache.flushDiskCache()
        XCTAssertFalse(mpCache.debugHasDiskData(forKey: mpCache.makeRequest(url: cachedURL, role: .shelfCard).sourceCacheKey))

        // D. Compatibility fallback via AuraImageCache performs zero second downloads!
        let fallbackCounter = StageBFetchCounter()
        let fallbackCache = AuraImageCache(
            memoryCostLimit: 32 * 1024 * 1024,
            memoryCountLimit: 32,
            diskCacheDirectory: nil,
            dataFetcher: { url in
                _ = await fallbackCounter.increment(for: url)
                return greenData
            },
            forcePrimaryThumbnailFailureForTesting: true
        )
        let fbURL = URL(string: "https://fixture.local/fallback_only.jpg")!
        let fbImg = await fallbackCache.loadUIImage(for: fallbackCache.makeRequest(url: fbURL, role: .shelfCard))
        XCTAssertNotNil(fbImg)
        let fbFetches = await fallbackCounter.count(for: fbURL)
        XCTAssertEqual(fbFetches, 1, "Same-bytes compatibility fallback must never perform a second download")
        XCTAssertEqual(fallbackCache.metricsSnapshot().compatibilityFallbackDecodes, 1)
    }

    // MARK: - 10. Stage B1: Priority Promotion, Monotonic Cooldown Expiry & Disk Reopen + Bounded Sweep

    @MainActor
    func testStageB1PriorityPromotionMonotonicCooldownAndDiskReopenSweep() async throws {
        let sampleData = try makeEncodedImageData(width: 640, height: 360, format: .jpeg) { ctx, w, h in
            ctx.setFillColor(UIColor.systemIndigo.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }

        // A. Priority promotion on a saturated prefetch network gate (maxConcurrentPrefetchDownloads = 1):
        actor OrderRecorder {
            var startedOrder: [String] = []
            func record(_ name: String) { startedOrder.append(name) }
            func order() -> [String] { startedOrder }
        }
        let orderRecorder = OrderRecorder()
        let gateFetcher = StageBControlledFetcher()
        let promoCache = AuraImageCache(
            memoryCostLimit: 32 * 1024 * 1024,
            memoryCountLimit: 32,
            diskCacheDirectory: nil,
            maxConcurrentDecodes: 1,
            maxConcurrentPrefetchDownloads: 1,
            dataFetcher: { url in
                await orderRecorder.record(url.lastPathComponent)
                return try await gateFetcher.fetch(url: url)
            }
        )

        let blockerURL = URL(string: "https://fixture.local/blocker.jpg")!
        let otherPrefetchURL = URL(string: "https://fixture.local/other_prefetch.jpg")!
        let targetPrefetchURL = URL(string: "https://fixture.local/promoted_target.jpg")!

        // Saturate the single prefetch download slot with blocker.
        let tBlocker = Task { @MainActor in
            await promoCache.loadUIImage(for: promoCache.makeRequest(url: blockerURL, role: .shelfCard, priority: .low), isPrefetch: true)
        }
        await gateFetcher.waitUntilStarted(url: blockerURL)

        // Queue other_prefetch FIRST, wait deterministically until it is queued behind blocker,
        // then queue promoted_target SECOND and wait until both waiters are queued!
        let tOther = Task { @MainActor in
            await promoCache.loadUIImage(for: promoCache.makeRequest(url: otherPrefetchURL, role: .shelfCard, priority: .low), isPrefetch: true)
        }
        for _ in 0..<200 {
            let snap = await promoCache.debugPrefetchGateSnapshot()
            if snap.waiting >= 1 { break }
            try? await Task.sleep(for: .milliseconds(2))
        }
        let tTargetPrefetch = Task { @MainActor in
            await promoCache.loadUIImage(for: promoCache.makeRequest(url: targetPrefetchURL, role: .shelfCard, priority: .low), isPrefetch: true)
        }
        for _ in 0..<200 {
            let snap = await promoCache.debugPrefetchGateSnapshot()
            if snap.waiting >= 2 { break }
            try? await Task.sleep(for: .milliseconds(2))
        }

        // Visible .critical consumer joins promoted_target -> wait deterministically until promoted_target reaches front of gate!
        let tVisible = Task { @MainActor in
            await promoCache.loadUIImage(for: promoCache.makeRequest(url: targetPrefetchURL, role: .shelfCard, priority: .critical), isPrefetch: false)
        }
        for _ in 0..<200 {
            let snap = await promoCache.debugPrefetchGateSnapshot()
            if snap.topPriority == .critical { break }
            try? await Task.sleep(for: .milliseconds(2))
        }
        XCTAssertGreaterThanOrEqual(promoCache.metricsSnapshot().priorityPromotions, 1)

        // Release blocker -> promoted_target must enter BEFORE other_prefetch!
        await gateFetcher.complete(url: blockerURL, with: sampleData)
        await gateFetcher.waitUntilStarted(url: targetPrefetchURL)
        await gateFetcher.complete(url: targetPrefetchURL, with: sampleData)
        await gateFetcher.waitUntilStarted(url: otherPrefetchURL)
        await gateFetcher.complete(url: otherPrefetchURL, with: sampleData)
        _ = await (tBlocker.value, tOther.value, tTargetPrefetch.value, tVisible.value)

        let started = await orderRecorder.order()
        XCTAssertEqual(started, ["blocker.jpg", "promoted_target.jpg", "other_prefetch.jpg"])

        // B. Monotonic clock cooldown expiry WITHOUT manual invalidation + bounded cooldown table + cancellation exemption:
        let virtualClock = OSAllocatedUnfairLock<ContinuousClock.Instant>(initialState: ContinuousClock.now)
        let shouldFail = OSAllocatedUnfairLock<Bool>(initialState: true)
        let cooldownCounter = StageBFetchCounter()
        let cooldownCache = AuraImageCache(
            memoryCostLimit: 16 * 1024 * 1024,
            memoryCountLimit: 32,
            diskCacheDirectory: nil,
            failureCooldownDuration: .seconds(15),
            dataFetcher: { url in
                _ = await cooldownCounter.increment(for: url)
                if url.lastPathComponent.hasPrefix("bulk_fail_") || shouldFail.withLock({ $0 }) {
                    throw URLError(.cannotConnectToHost)
                }
                return sampleData
            },
            clock: { virtualClock.withLock { $0 } }
        )

        let retryURL = URL(string: "https://fixture.local/cooldown_expiry.jpg")!
        let retryReq = cooldownCache.makeRequest(url: retryURL, role: .shelfCard)
        let attempt1 = await cooldownCache.loadUIImage(for: retryReq)
        XCTAssertNil(attempt1)
        let attempt2 = await cooldownCache.loadUIImage(for: retryReq)
        XCTAssertNil(attempt2)
        let countDuringCooldown = await cooldownCounter.count(for: retryURL)
        XCTAssertEqual(countDuringCooldown, 1)

        // Advance virtual monotonic clock past 15s WITHOUT calling invalidateArtwork!
        shouldFail.withLock { $0 = false }
        virtualClock.withLock { $0 = $0.advanced(by: .seconds(16)) }
        let attempt3 = await cooldownCache.loadUIImage(for: retryReq)
        XCTAssertNotNil(attempt3, "Cooldown must expire automatically via monotonic clock without manual invalidation")
        let countAfterExpiry = await cooldownCounter.count(for: retryURL)
        XCTAssertEqual(countAfterExpiry, 2)

        // Bounded cooldown table cap (<= 256 entries even after 270 distinct failures).
        for idx in 0..<270 {
            let u = URL(string: "https://fixture.local/bulk_fail_\(idx).jpg")!
            _ = await cooldownCache.loadUIImage(for: cooldownCache.makeRequest(url: u, role: .shelfCard))
        }
        XCTAssertLessThanOrEqual(cooldownCache.debugFailureCooldownCount, 256)

        // Cancelled loads NEVER poison failure cooldown!
        let cancelFetcher = StageBControlledFetcher()
        let cancelCache = AuraImageCache(
            memoryCostLimit: 16 * 1024 * 1024,
            memoryCountLimit: 16,
            diskCacheDirectory: nil,
            dataFetcher: { url in try await cancelFetcher.fetch(url: url) }
        )
        let cancelURL = URL(string: "https://fixture.local/cancel_no_cooldown.jpg")!
        let cTask = Task { @MainActor in await cancelCache.loadUIImage(for: cancelCache.makeRequest(url: cancelURL, role: .shelfCard)) }
        await cancelFetcher.waitUntilStarted(url: cancelURL)
        cTask.cancel()
        _ = await cTask.value
        XCTAssertEqual(cancelCache.debugFailureCooldownCount, 0, "Cancellation must never enter failure cooldown")

        // C. Real disk persistence across reopened DataCache + bounded post-sweep disk behavior:
        let reopenDir = makeTempDiskDir(name: "DiskReopenAndSweep")
        let cacheWriter = AuraImageCache(
            memoryCostLimit: 16 * 1024 * 1024,
            memoryCountLimit: 16,
            diskCacheDirectory: reopenDir,
            diskSizeLimit: 32 * 1024 * 1024,
            dataFetcher: { _ in sampleData }
        )
        let persistURL = URL(string: "https://fixture.local/persist_reopen.jpg")!
        let written = await cacheWriter.loadUIImage(for: cacheWriter.makeRequest(url: persistURL, role: .shelfCard))
        XCTAssertNotNil(written)
        await cacheWriter.flushDiskCache()

        // Reopen fresh cache instance pointing at the SAME directory with a failing network fetcher -> MUST hit disk!
        let reopenCounter = StageBFetchCounter()
        let cacheReader = AuraImageCache(
            memoryCostLimit: 16 * 1024 * 1024,
            memoryCountLimit: 16,
            diskCacheDirectory: reopenDir,
            diskSizeLimit: 32 * 1024 * 1024,
            dataFetcher: { url in
                _ = await reopenCounter.increment(for: url)
                throw URLError(.notConnectedToInternet)
            }
        )
        let reopenedImg = await cacheReader.loadUIImage(for: cacheReader.makeRequest(url: persistURL, role: .shelfCard))
        XCTAssertNotNil(reopenedImg, "Reopened DataCache must serve persisted artwork from disk")
        let reopenedFetches = await reopenCounter.count(for: persistURL)
        XCTAssertEqual(reopenedFetches, 0)
        XCTAssertGreaterThanOrEqual(cacheReader.metricsSnapshot().diskHits, 1)

        // Tight disk limit sweep verification: draw high-frequency pattern so encoded JPEG is substantial (> 60 KB),
        // then write 10 distinct entries (> 4x diskSizeLimit) and verify explicit sweep reduces disk footprint!
        let sweepDir = makeTempDiskDir(name: "DiskSweepBound")
        let bigPayload = try makeEncodedImageData(width: 1280, height: 720, format: .jpeg) { ctx, w, h in
            for row in stride(from: 0, to: h, by: 12) {
                for col in stride(from: 0, to: w, by: 12) {
                    let seed = (row * 73 + col * 137) % 256
                    let r = CGFloat((seed * 53) % 255) / 255.0
                    let g = CGFloat((seed * 97) % 255) / 255.0
                    let b = CGFloat((seed * 193) % 255) / 255.0
                    ctx.setFillColor(UIColor(red: r, green: g, blue: b, alpha: 1.0).cgColor)
                    ctx.fill(CGRect(x: col, y: row, width: 12, height: 12))
                }
            }
        }
        let sweepLimit = max(bigPayload.count * 2, 16 * 1024)
        let sweepCache = AuraImageCache(
            memoryCostLimit: 16 * 1024 * 1024,
            memoryCountLimit: 16,
            diskCacheDirectory: sweepDir,
            diskSizeLimit: sweepLimit,
            dataFetcher: { _ in bigPayload }
        )
        for idx in 0..<10 {
            let u = URL(string: "https://fixture.local/sweep_\(idx).jpg")!
            _ = await sweepCache.loadUIImage(for: sweepCache.makeRequest(url: u, role: .shelfCard))
        }
        await sweepCache.flushDiskCache()
        let dirSizeBefore = directoryAllocatedBytes(at: sweepDir)
        XCTAssertGreaterThan(dirSizeBefore, sweepLimit, "Pre-sweep disk directory must exceed diskSizeLimit so sweep must evict")
        await sweepCache.flushAndSweepDiskCache()
        let dirSizeAfter = directoryAllocatedBytes(at: sweepDir)
        XCTAssertGreaterThanOrEqual(sweepCache.metricsSnapshot().diskSweepCount, 1)
        XCTAssertLessThan(dirSizeAfter, dirSizeBefore, "Explicit DataCache sweep must evict excess entries beyond diskSizeLimit")
    }

    private func directoryAllocatedBytes(at dir: URL) -> Int {
        guard let enumerator = FileManager.default.enumerator(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total = 0
        for case let fileURL as URL in enumerator {
            if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += size
            }
        }
        return total
    }

    // MARK: - 11. Stage B1: Presentation Identity, Provisional Upgrade, Theme A->B->A Race, TitleLogo & Real ViewModel Prefetch Ownership

    @MainActor
    func testStageB1PresentationIdentityThemeRaceTitleLogoAndViewModelPrefetch() async throws {
        // A. Catalog Hero Candidate Plan strictly scopes to the active item (NEVER leaks previous/neighbor items!).
        let skyfall = AuraCatalogCardModel(
            id: "movie_37724", tmdbId: 37724, mediaType: "movie", title: "Skyfall",
            year: "2012", rating: 7.3, genre: "Action", fallbackSubtitle: "Movie",
            posterPath: "/d0IVecFQvsGdSbnMAHqiYsNYaJT.jpg",
            backdropPath: "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg",
            accessibilityId: "card-movie-37724", isWatched: false, placeholderIcon: "film"
        )
        let bladeRunner = AuraCatalogCardModel(
            id: "movie_335984", tmdbId: 335984, mediaType: "movie", title: "Blade Runner 2049",
            year: "2017", rating: 7.6, genre: "Sci-Fi", fallbackSubtitle: "Movie",
            posterPath: "/gajva2L0rPYkEWjzgFlBXCAVBE5.jpg",
            backdropPath: "/gNdLJU9TxrpGx4dkZidjys3fyy0.jpg",
            accessibilityId: "card-movie-335984", isWatched: false, placeholderIcon: "film"
        )
        let skyfallHeroURL = AuraArtworkURLBuilder.primaryURL(path: skyfall.backdropPath, role: .catalogBackdrop)!
        let focusedPlan = AuraCatalogHeroFallback.candidatePlan(
            activeItem: bladeRunner,
            items: [skyfall, bladeRunner],
            lastValidHeroURL: skyfallHeroURL
        )
        XCTAssertFalse(focusedPlan.isNoSelectionRecovery)
        XCTAssertTrue(focusedPlan.urls.allSatisfy { !$0.absoluteString.contains("wkA622CCN2X0uwpgqYEOnUYEDf5") },
                      "Focused Blade Runner hero plan must NEVER contain unrelated Skyfall backdrop or lastValidHeroURL")
        XCTAssertTrue(focusedPlan.urls.contains(where: { $0.absoluteString.contains("gNdLJU9TxrpGx4dkZidjys3fyy0") }))
        XCTAssertTrue(focusedPlan.urls.contains(where: { $0.absoluteString.contains("gajva2L0rPYkEWjzgFlBXCAVBE5") }))

        let noSelectionPlan = AuraCatalogHeroFallback.candidatePlan(
            activeItem: nil,
            items: [skyfall, bladeRunner],
            lastValidHeroURL: skyfallHeroURL
        )
        XCTAssertTrue(noSelectionPlan.isNoSelectionRecovery)
        XCTAssertFalse(noSelectionPlan.urls.isEmpty)

        // B. AuraImageLoadResolver.resolveOrderedWithProvisional:
        //    Warm fallback renders provisionally while primary upgrades; failed primary commits warm fallback; all-fail returns nil.
        let primaryURL = URL(string: "https://image.tmdb.org/t/p/original/br2049.jpg")!
        let warmFallbackURL = URL(string: "https://image.tmdb.org/t/p/w1280/br2049.jpg")!
        var provisionalEvents: [URL] = []
        var asyncAttempts: [URL] = []
        let upgraded = await AuraImageLoadResolver.resolveOrderedWithProvisional(
            candidates: [primaryURL, warmFallbackURL],
            warmLookup: { candidate in
                XCTAssertTrue(Thread.isMainThread, "warmLookup must execute strictly on MainActor")
                return candidate == warmFallbackURL ? "WARM_W1280" : nil
            },
            asyncLoader: { url in
                XCTAssertTrue(Thread.isMainThread, "asyncLoader must execute strictly on MainActor")
                asyncAttempts.append(url)
                return url == primaryURL ? "FINAL_ORIGINAL" : nil
            },
            onProvisional: { url, _, _ in
                XCTAssertTrue(Thread.isMainThread, "onProvisional must execute strictly on MainActor")
                provisionalEvents.append(url)
            }
        )
        XCTAssertEqual(provisionalEvents, [warmFallbackURL], "Warm same-title w1280 should display provisionally")
        XCTAssertEqual(asyncAttempts, [primaryURL], "Cold primary original must still be fetched")
        XCTAssertEqual(upgraded?.url, primaryURL)
        XCTAssertEqual(upgraded?.image, "FINAL_ORIGINAL")

        provisionalEvents.removeAll()
        let committedFallback = await AuraImageLoadResolver.resolveOrderedWithProvisional(
            candidates: [primaryURL, warmFallbackURL],
            warmLookup: { $0 == warmFallbackURL ? "WARM_W1280" : nil },
            asyncLoader: { _ in nil },
            onProvisional: { url, _, _ in provisionalEvents.append(url) }
        )
        XCTAssertEqual(committedFallback?.url, warmFallbackURL)
        XCTAssertEqual(committedFallback?.image, "WARM_W1280")

        let exhausted = await AuraImageLoadResolver.resolveOrderedWithProvisional(
            candidates: [primaryURL, warmFallbackURL],
            warmLookup: { _ in nil as String? },
            asyncLoader: { _ in nil as String? },
            onProvisional: { _, _, _ in }
        )
        XCTAssertNil(exhausted, "Total candidate exhaustion must return nil so stale unrelated titles never persist")

        // C. AppThemeCoordinator A -> B -> A race before debounce expires cancels B and keeps A (and uses w1280, never original).
        let themeData = try makeEncodedImageData(width: 160, height: 90, format: .jpeg) { ctx, w, h in
            ctx.setFillColor(UIColor.systemBlue.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        let themeCache = AuraImageCache(memoryCostLimit: 8 * 1024 * 1024, memoryCountLimit: 8, diskCacheDirectory: nil, dataFetcher: { _ in themeData })
        let coordinator = AppThemeCoordinator(imageCache: themeCache)
        coordinator.updateFocusedArtwork(posterPath: "/posterA.jpg", backdropPath: "/backdropA.jpg", debounceNanoseconds: 0)
        try? await Task.sleep(for: .milliseconds(25))
        XCTAssertEqual(coordinator.focusedBackdropURL?.absoluteString, "https://image.tmdb.org/t/p/w1280/backdropA.jpg")

        // Focus B with a debounce window, then return to A before B fires!
        coordinator.updateFocusedArtwork(posterPath: "/posterB.jpg", backdropPath: "/backdropB.jpg", debounceNanoseconds: 60_000_000)
        coordinator.updateFocusedArtwork(posterPath: "/posterA.jpg", backdropPath: "/backdropA.jpg", debounceNanoseconds: 60_000_000)
        try? await Task.sleep(for: .milliseconds(90))
        XCTAssertEqual(coordinator.focusedBackdropURL?.absoluteString, "https://image.tmdb.org/t/p/w1280/backdropA.jpg",
                       "Returning A -> B -> A before debounce must cancel B and never overwrite A")

        // D. TitleLogoIdentity separates identical numeric TMDB IDs across movie vs tv and guards preloaded overrides.
        XCTAssertNotEqual(
            AuraTitleLogoIdentity.mediaKey(mediaType: "movie", tmdbId: 550),
            AuraTitleLogoIdentity.mediaKey(mediaType: "tv", tmdbId: 550)
        )
        XCTAssertNil(
            AuraTitleLogoIdentity.resolvedLogoPath(
                mediaType: "tv",
                tmdbId: 550,
                preloadedLogoPath: nil,
                fetchedPath: "/fight_club_logo.png",
                fetchedMediaKey: "movie:550"
            ),
            "Fetched movie logo must never leak onto TV series with identical numeric TMDB ID"
        )
        XCTAssertEqual(
            AuraTitleLogoIdentity.resolvedLogoPath(
                mediaType: "movie",
                tmdbId: 550,
                preloadedLogoPath: "/custom_logo.png",
                fetchedPath: "/old_logo.png",
                fetchedMediaKey: "movie:550"
            ),
            "/custom_logo.png"
        )

        // E. Sparse prefetchWindow(items:...) slices BEFORE compactMap so missing artwork never shifts lookahead!
        let sparseFetcher = StageBControlledFetcher()
        let sparseCache = AuraImageCache(
            memoryCostLimit: 16 * 1024 * 1024,
            memoryCountLimit: 16,
            diskCacheDirectory: nil,
            dataFetcher: { url in try await sparseFetcher.fetch(url: url) }
        )
        let sparseItems: [String?] = [nil, "/itemA.jpg", "/itemB.jpg", "/itemC.jpg"]
        let startedSparse = sparseCache.prefetchWindow(
            items: sparseItems,
            currentIndex: 1,
            lookahead: 2,
            role: .shelfCard
        ) { path in
            AuraArtworkURLBuilder.primaryURL(path: path, role: .shelfCard)
        }
        XCTAssertEqual(startedSparse.map(\.url.lastPathComponent), ["itemB.jpg", "itemC.jpg"],
                       "Sparse list with leading nil must slice original indices [2..<4] and never skip itemB")
        sparseCache.stopPrefetchRequests(startedSparse)
        XCTAssertTrue(sparseCache.debugActivePrefetchKeys.isEmpty)

        // F. Real ViewModel prefetch/stop key matching across Movies (grid + list), Series, Detail (override mismatch) & Home/Search scopes!
        let vmFetcher = StageBControlledFetcher()
        let vmCache = AuraImageCache(
            memoryCostLimit: 16 * 1024 * 1024,
            memoryCountLimit: 16,
            diskCacheDirectory: nil,
            dataFetcher: { url in try await vmFetcher.fetch(url: url) }
        )
        let sampleMovie = TMDBMovie(
            id: 37724, title: "Skyfall", overview: "", posterPath: "/sky_poster.jpg",
            backdropPath: "/sky_backdrop.jpg", releaseDate: "2012-10-25", voteAverage: 7.3,
            genreIds: [28], adult: false, popularity: 80.0
        )
        let moviesVM = MoviesViewModel(imageCache: vmCache)
        moviesVM.prefetchMovies([sampleMovie], useListMode: true, customPosters: [37724: "/custom_sky_poster.jpg"])
        XCTAssertEqual(vmCache.debugActivePrefetchKeys.count, 1)
        moviesVM.stopPrefetchingCurrent()
        XCTAssertTrue(vmCache.debugActivePrefetchKeys.isEmpty, "MoviesViewModel list-mode stop must cancel the exact custom-override listRowPoster prefetch")

        let sampleShow = TMDBSeries(
            id: 1396, name: "Breaking Bad", overview: "", posterPath: "/bb_poster.jpg",
            backdropPath: "/bb_backdrop.jpg", firstAirDate: "2008-01-20", voteAverage: 9.0,
            genreIds: [18], popularity: 95.0, originCountry: ["US"]
        )
        let seriesVM = SeriesViewModel(imageCache: vmCache)
        seriesVM.prefetchSeries([sampleShow], customBackdrops: [1396: "/custom_bb_backdrop.jpg"])
        XCTAssertEqual(vmCache.debugActivePrefetchKeys.count, 1)
        seriesVM.stopPrefetchingCurrent()
        XCTAssertTrue(vmCache.debugActivePrefetchKeys.isEmpty)

        let detailVM = DetailViewModel(imageCache: vmCache)
        detailVM.prefetchDetailAssets(backdropPath: "/tmdb_default_bg.jpg", similarMovieParts: [sampleMovie])
        XCTAssertGreaterThanOrEqual(vmCache.debugActivePrefetchKeys.count, 2)
        // Even when the View passes a DIFFERENT custom override backdrop path on disappear, tracked requests are cancelled!
        detailVM.stopPrefetchingDetailAssets(backdropPath: "/custom_override_bg.jpg")
        XCTAssertTrue(vmCache.debugActivePrefetchKeys.isEmpty, "DetailViewModel stop must cancel all tracked requests regardless of custom override path")

        let homeVM = HomeViewModel(hydrateFromDiskSnapshot: false, imageCache: vmCache)
        let searchVM = SearchViewModel(imageCache: vmCache)
        homeVM.trendingMovies = [sampleMovie]
        searchVM.prefetchResults([
            TMDBSearchResult(id: 37724, mediaType: "movie", title: "Skyfall", name: nil, overview: nil, posterPath: "/sky_poster.jpg", backdropPath: "/sky_backdrop.jpg", releaseDate: "2012-10-25", firstAirDate: nil, voteAverage: 7.3, genreIds: [28])
        ])
        homeVM.prefetchVerticalRowsAhead(
            currentRowIndex: 0,
            visibleRows: [HomeCatalogRowConfig(id: HomeCatalogRowConfig.moviesID, kind: .builtIn, defaultTitle: "Movies", isVisible: true)],
            catalogsByConfigID: [:],
            customMovieBackdrops: [:],
            customSeriesBackdrops: [:]
        )
        XCTAssertTrue(vmCache.debugActiveBatchKeys.contains("search::search_results"))
        XCTAssertTrue(vmCache.debugActiveBatchKeys.contains("home::home_row_\(HomeCatalogRowConfig.moviesID)"))
        homeVM.stopPrefetchingHomeImages()
        XCTAssertFalse(vmCache.debugActiveBatchKeys.contains("home::home_row_\(HomeCatalogRowConfig.moviesID)"))
        XCTAssertTrue(vmCache.debugActiveBatchKeys.contains("search::search_results"), "HomeViewModel.stopPrefetchingHomeImages must not cancel SearchViewModel batches")
        searchVM.stopPrefetching()
        XCTAssertTrue(vmCache.debugActiveBatchKeys.isEmpty)
    }

    // MARK: - 12. Stage B1 Final: Pre-Allocation Encoded Byte Budget (HTTP Unknown-Length, Shared Consumers, File/Disk, Cancel & Invalidation)

    @MainActor
    func testStageB1PreAllocationEncodedBudgetAcrossHTTPDiskFileSharedConsumersCancelAndInvalidation() async throws {
        // Produce a nontrivial valid JPEG payload with 2D variation so byte accounting is clearly observable.
        let sampleData = try makeEncodedImageData(width: 640, height: 360, format: .jpeg) { ctx, w, h in
            let cols = 16
            let rows = 12
            let cw = w / cols
            let ch = h / rows
            for r in 0..<rows {
                for c in 0..<cols {
                    let red = CGFloat((r * 7 + c * 13) % 17) / 16.0
                    let green = CGFloat((r * 11 + c * 5) % 19) / 18.0
                    let blue = CGFloat((r * 3 + c * 17) % 23) / 22.0
                    ctx.setFillColor(UIColor(red: red, green: green, blue: blue, alpha: 1.0).cgColor)
                    ctx.fill(CGRect(x: c * cw, y: r * ch, width: cw + 1, height: ch + 1))
                }
            }
        }
        let payloadSize = sampleData.count
        XCTAssertGreaterThan(payloadSize, 1024)

        // A. Real URLSession + AuraBoundedHTTPDownloader with UNKNOWN Content-Length (-1) under saturated budget,
        //    cancellation while waiting, and visible .critical request progress ahead of queued .low prefetches.
        let perRequestCeiling = max(64 * 1024, payloadSize * 2)
        let httpBudgetLimit = perRequestCeiling * 2 // Allows at most 2 concurrent unknown-length transfers.

        actor HTTPChunkBarrier {
            private var heldURLs: Set<URL> = []
            private var releasedURLs: Set<URL> = []
            private var waiters: [URL: CheckedContinuation<Void, Never>] = [:]
            private var stoppedURLs: Set<URL> = []

            func markHeld(_ urls: [URL]) {
                for u in urls { heldURLs.insert(u) }
            }

            func waitIfHeld(url: URL) async {
                guard heldURLs.contains(url), !releasedURLs.contains(url), !stoppedURLs.contains(url) else { return }
                await withCheckedContinuation { cont in
                    if releasedURLs.contains(url) || stoppedURLs.contains(url) {
                        cont.resume()
                    } else {
                        waiters[url] = cont
                    }
                }
            }

            func release(url: URL) {
                releasedURLs.insert(url)
                waiters.removeValue(forKey: url)?.resume()
            }

            func markStopped(url: URL) {
                stoppedURLs.insert(url)
                waiters.removeValue(forKey: url)?.resume()
            }
        }

        let httpBarrier = HTTPChunkBarrier()
        let u1 = URL(string: "https://stageb1-http.local/unknown_1.jpg")!
        let u2 = URL(string: "https://stageb1-http.local/unknown_2.jpg")!
        let u3Low = URL(string: "https://stageb1-http.local/unknown_3_low.jpg")!
        let u4Cancel = URL(string: "https://stageb1-http.local/unknown_4_cancel.jpg")!
        let u5Visible = URL(string: "https://stageb1-http.local/unknown_5_visible.jpg")!
        await httpBarrier.markHeld([u1, u2, u3Low, u4Cancel])

        let splitPoint = payloadSize / 2
        let chunk1 = Data(sampleData.prefix(splitPoint))
        let chunk2 = Data(sampleData.suffix(payloadSize - splitPoint))

        StageB1StubURLProtocol.install(
            handler: { url in
                // Omit Content-Length so HTTPURLResponse.expectedContentLength == -1 (unknown response length).
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "image/jpeg"]
                )!
                return (response, [chunk1, chunk2], { await httpBarrier.waitIfHeld(url: url) })
            },
            onStop: { url in
                Task { await httpBarrier.markStopped(url: url) }
            }
        )
        defer { StageB1StubURLProtocol.uninstall() }

        let stubConfig = URLSessionConfiguration.ephemeral
        stubConfig.urlCache = nil
        stubConfig.requestCachePolicy = .reloadIgnoringLocalCacheData
        stubConfig.protocolClasses = [StageB1StubURLProtocol.self]

        let httpCache = AuraImageCache(
            memoryCostLimit: 32 * 1024 * 1024,
            memoryCountLimit: 32,
            diskCacheDirectory: nil,
            maxConcurrentDecodes: 4,
            maxConcurrentPrefetchDownloads: 6,
            encodedByteBudgetBytes: httpBudgetLimit,
            maxEncodedImageBytes: perRequestCeiling,
            dataFetcher: nil,
            urlSessionConfiguration: stubConfig
        )

        // Start 2 unknown-length requests to saturate 100% of the encoded budget (2 × perRequestCeiling).
        let t1 = Task { @MainActor in await httpCache.loadUIImage(for: httpCache.makeRequest(url: u1, role: .shelfCard, priority: .low), isPrefetch: true) }
        let t2 = Task { @MainActor in await httpCache.loadUIImage(for: httpCache.makeRequest(url: u2, role: .shelfCard, priority: .low), isPrefetch: true) }
        for _ in 0..<300 {
            let snap = httpCache.debugEncodedBudgetSnapshot()
            if snap.activeLeases == 2
                && snap.reservedBytes == httpBudgetLimit
                && httpCache.debugActiveHTTPTransferBytes == 2 * chunk1.count {
                break
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        let satSnap = httpCache.debugEncodedBudgetSnapshot()
        XCTAssertEqual(satSnap.activeLeases, 2)
        XCTAssertEqual(satSnap.reservedBytes, httpBudgetLimit)
        XCTAssertEqual(httpCache.debugActiveHTTPTransferBytes, 2 * chunk1.count)
        XCTAssertLessThanOrEqual(satSnap.peakReservedBytes, httpBudgetLimit)

        // Queue 2 low-priority prefetches (u3Low, u4Cancel) — both must block BEFORE completionHandler(.allow).
        let t3Low = Task { @MainActor in await httpCache.loadUIImage(for: httpCache.makeRequest(url: u3Low, role: .shelfCard, priority: .low), isPrefetch: true) }
        let t4Cancel = Task { @MainActor in await httpCache.loadUIImage(for: httpCache.makeRequest(url: u4Cancel, role: .shelfCard, priority: .low), isPrefetch: true) }
        for _ in 0..<300 {
            if httpCache.debugEncodedBudgetSnapshot().waitingCount == 2 { break }
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(httpCache.debugEncodedBudgetSnapshot().waitingCount, 2)
        XCTAssertEqual(httpCache.debugActiveHTTPTransferBytes, 2 * chunk1.count, "Unadmitted transfers must accumulate 0 bytes in downloader")

        // Queue a visible .critical request (u5Visible) whose chunks are immediately ready once admitted.
        let t5Visible = Task { @MainActor in await httpCache.loadUIImage(for: httpCache.makeRequest(url: u5Visible, role: .detailBackdrop, priority: .critical), isPrefetch: false) }
        for _ in 0..<300 {
            let snap = httpCache.debugEncodedBudgetSnapshot()
            if snap.waitingCount == 3 && snap.topWaiterPriority == .critical { break }
            try? await Task.sleep(for: .milliseconds(5))
        }
        let queuedSnap = httpCache.debugEncodedBudgetSnapshot()
        XCTAssertEqual(queuedSnap.waitingCount, 3)
        XCTAssertEqual(queuedSnap.topWaiterPriority, .critical)
        XCTAssertEqual(httpCache.debugActiveHTTPTransferBytes, 2 * chunk1.count, "Queued unknown-length transfers must not accumulate bytes before admission")
        XCTAssertLessThanOrEqual(queuedSnap.peakReservedBytes, httpBudgetLimit, "Unadmitted unknown-length HTTP payloads must never exceed budget")

        // Cancel u4Cancel while waiting for budget admission -> waiter count drops cleanly without double-release.
        t4Cancel.cancel()
        let res4 = await t4Cancel.value
        XCTAssertNil(res4)
        for _ in 0..<200 {
            if httpCache.debugEncodedBudgetSnapshot().waitingCount == 2 { break }
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(httpCache.debugEncodedBudgetSnapshot().activeLeases, 2)
        XCTAssertEqual(httpCache.debugEncodedBudgetSnapshot().reservedBytes, httpBudgetLimit)

        // Release ONLY u1 while u2 and u3Low remain held. Because u5Visible (.critical) has higher priority
        // than u3Low (.low), u5Visible MUST be admitted into the freed slot and complete while u3Low is still held!
        await httpBarrier.release(url: u1)
        let res1 = await t1.value
        XCTAssertNotNil(res1)
        let res5 = await t5Visible.value
        XCTAssertNotNil(res5, "Visible .critical request must jump ahead of queued .low prefetch when budget frees")

        // Release remaining held transfers and verify exact zero-leak budget release.
        await httpBarrier.release(url: u2)
        await httpBarrier.release(url: u3Low)
        let res2 = await t2.value
        let res3 = await t3Low.value
        XCTAssertNotNil(res2)
        XCTAssertNotNil(res3)

        let httpFinalSnap = httpCache.debugEncodedBudgetSnapshot()
        XCTAssertEqual(httpFinalSnap.reservedBytes, 0)
        XCTAssertEqual(httpFinalSnap.activeLeases, 0)
        XCTAssertEqual(httpFinalSnap.waitingCount, 0)
        XCTAssertLessThanOrEqual(httpFinalSnap.peakReservedBytes, httpBudgetLimit)

        // B. Shared encoded payload across 2 decode roles (no double-charging; released ONLY when last consumer finishes decoding).
        actor OrderedPrepGate {
            private var enteredCount = 0
            private var enterWaiters: [(Int, CheckedContinuation<Void, Never>)] = []
            private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

            func pauseInPrepare() async {
                enteredCount += 1
                let current = enteredCount
                var remaining: [(Int, CheckedContinuation<Void, Never>)] = []
                for (target, cont) in enterWaiters {
                    if current >= target { cont.resume() } else { remaining.append((target, cont)) }
                }
                enterWaiters = remaining
                await withCheckedContinuation { cont in
                    releaseWaiters.append(cont)
                }
            }

            func waitUntilEntered(_ count: Int) async {
                if enteredCount >= count { return }
                await withCheckedContinuation { cont in
                    if enteredCount >= count { cont.resume() } else { enterWaiters.append((count, cont)) }
                }
            }

            func releaseNext() {
                if !releaseWaiters.isEmpty {
                    releaseWaiters.removeFirst().resume()
                }
            }
        }

        let sharedFetcher = StageBControlledFetcher()
        let sharedCounter = StageBFetchCounter()
        let sharedPrepGate = OrderedPrepGate()
        let sharedCache = AuraImageCache(
            memoryCostLimit: 32 * 1024 * 1024,
            memoryCountLimit: 32,
            diskCacheDirectory: nil,
            maxConcurrentDecodes: 1,
            encodedByteBudgetBytes: perRequestCeiling * 2,
            maxEncodedImageBytes: perRequestCeiling,
            dataFetcher: { url in
                _ = await sharedCounter.increment(for: url)
                return try await sharedFetcher.fetch(url: url)
            },
            displayPreparer: { image in
                await sharedPrepGate.pauseInPrepare()
                return image
            }
        )

        let sharedURL = URL(string: "https://stageb1-shared.local/dual_role.jpg")!
        let reqCard = sharedCache.makeRequest(url: sharedURL, role: .catalogCard)
        let reqHero = sharedCache.makeRequest(url: sharedURL, role: .detailBackdrop)
        let tRoleA = Task { @MainActor in await sharedCache.loadUIImage(for: reqCard) }
        await sharedFetcher.waitUntilStarted(url: sharedURL)
        let tRoleB = Task { @MainActor in await sharedCache.loadUIImage(for: reqHero) }
        for _ in 0..<200 {
            if sharedCache.metricsSnapshot().coalescedRequests >= 1 { break }
            try? await Task.sleep(for: .milliseconds(2))
        }

        await sharedFetcher.complete(url: sharedURL, with: sampleData)
        await sharedPrepGate.waitUntilEntered(1)
        for _ in 0..<200 {
            if (await sharedCache.debugDecodeGateSnapshot()).waiting == 1 { break }
            try? await Task.sleep(for: .milliseconds(2))
        }

        // Role 1 finished decoding and is in displayPreparer holding decodeGate=1; Role 2 still waits on decodeGate
        // holding the SAME AuraRetainedEncodedPayload -> exactly 1 lease of `payloadSize` (zero double-charging!).
        let midSharedBudget = sharedCache.debugEncodedBudgetSnapshot()
        XCTAssertEqual(midSharedBudget.activeLeases, 1, "Two roles sharing one source must hold exactly 1 budget lease")
        XCTAssertEqual(midSharedBudget.reservedBytes, payloadSize, "Shared encoded payload must not be double-charged")
        let midSharedDecode = await sharedCache.debugDecodeGateSnapshot()
        XCTAssertEqual(midSharedDecode.active, 1)
        XCTAssertEqual(midSharedDecode.waiting, 1)

        // Release Role 1 -> Role 2 decodes, drops the LAST encoded payload reference BEFORE entering displayPreparer!
        await sharedPrepGate.releaseNext()
        await sharedPrepGate.waitUntilEntered(2)
        let afterSecondDecodeBudget = sharedCache.debugEncodedBudgetSnapshot()
        XCTAssertEqual(afterSecondDecodeBudget.activeLeases, 0, "Last decode consumer must release shared encoded lease before display prep")
        XCTAssertEqual(afterSecondDecodeBudget.reservedBytes, 0)

        await sharedPrepGate.releaseNext()
        let imgRoleA = await tRoleA.value
        let imgRoleB = await tRoleB.value
        XCTAssertNotNil(imgRoleA)
        XCTAssertNotNil(imgRoleB)
        let sharedFetchCount = await sharedCounter.count(for: sharedURL)
        XCTAssertEqual(sharedFetchCount, 1)

        // C. Local file:// and flushed Nuke DataCache disk-hit paths enforce pre-allocation admission + invalidation release.
        let ioDir = makeTempDiskDir(name: "StageB1FileDiskBudget")
        let file0URL = ioDir.appendingPathComponent("local_0_prep_blocker.jpg")
        let file1URL = ioDir.appendingPathComponent("local_1_invalidate.jpg")
        let file2URL = ioDir.appendingPathComponent("local_2_waiter.jpg")
        try sampleData.write(to: file0URL)
        try sampleData.write(to: file1URL)
        try sampleData.write(to: file2URL)

        let diskCacheDir = makeTempDiskDir(name: "StageB1DiskAdmission")
        let diskSeedURL = URL(string: "https://stageb1-disk.local/cached_disk_item.jpg")!
        let seeder = AuraImageCache(
            memoryCostLimit: 16 * 1024 * 1024,
            memoryCountLimit: 16,
            diskCacheDirectory: diskCacheDir,
            diskSizeLimit: 32 * 1024 * 1024,
            dataFetcher: { _ in sampleData }
        )
        let seededImg = await seeder.loadUIImage(for: seeder.makeRequest(url: diskSeedURL, role: .shelfCard))
        XCTAssertNotNil(seededImg)
        await seeder.flushDiskCache()

        // Configure tight budget == EXACTLY 1 × payloadSize so at most 1 encoded payload can be read at a time.
        let ioPrepGate = OrderedPrepGate()
        let ioCache = AuraImageCache(
            memoryCostLimit: 32 * 1024 * 1024,
            memoryCountLimit: 32,
            diskCacheDirectory: diskCacheDir,
            diskSizeLimit: 32 * 1024 * 1024,
            maxConcurrentDecodes: 1,
            encodedByteBudgetBytes: payloadSize,
            maxEncodedImageBytes: payloadSize,
            dataFetcher: nil,
            displayPreparer: { image in
                await ioPrepGate.pauseInPrepare()
                return image
            }
        )

        // Load file0 so it finishes decoding (releasing budget back to 0) and holds decodeGate=1 inside displayPreparer.
        let tFile0 = Task { @MainActor in await ioCache.loadUIImage(for: ioCache.makeRequest(url: file0URL, role: .shelfCard)) }
        await ioPrepGate.waitUntilEntered(1)
        XCTAssertEqual(ioCache.debugEncodedBudgetSnapshot().reservedBytes, 0)

        // Load file1 (local file): reserves 100% of budget (payloadSize/payloadSize), reads file1, and blocks on decodeGate.
        let tFile1 = Task { @MainActor in await ioCache.loadUIImage(for: ioCache.makeRequest(url: file1URL, role: .shelfCard)) }
        for _ in 0..<200 {
            let dSnap = await ioCache.debugDecodeGateSnapshot()
            if dSnap.waiting == 1 && ioCache.debugEncodedBudgetSnapshot().reservedBytes == payloadSize { break }
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(ioCache.debugEncodedBudgetSnapshot().reservedBytes, payloadSize)
        XCTAssertEqual(ioCache.metricsSnapshot().localFileReads, 2)

        // Start file2 (local file) and diskSeedURL (flushed DataCache disk hit) while budget is 100% saturated:
        // NEITHER may read bytes into RAM until budget frees!
        let tFile2 = Task { @MainActor in await ioCache.loadUIImage(for: ioCache.makeRequest(url: file2URL, role: .shelfCard)) }
        let tDiskHit = Task { @MainActor in await ioCache.loadUIImage(for: ioCache.makeRequest(url: diskSeedURL, role: .shelfCard)) }
        for _ in 0..<200 {
            if ioCache.debugEncodedBudgetSnapshot().waitingCount == 2 { break }
            try? await Task.sleep(for: .milliseconds(5))
        }
        let blockedIOSnap = ioCache.debugEncodedBudgetSnapshot()
        XCTAssertEqual(blockedIOSnap.waitingCount, 2)
        XCTAssertEqual(blockedIOSnap.peakReservedBytes, payloadSize, "Local file and disk cache reads must never exceed budget")
        XCTAssertEqual(ioCache.metricsSnapshot().localFileReads, 2, "file2 must NOT read from disk before budget admission")
        XCTAssertEqual(ioCache.metricsSnapshot().diskHits, 0, "DataCache hit must NOT read cached bytes before budget admission")

        // Invalidate file1 while it holds the sole budget lease waiting on decodeGate -> lease must release cleanly
        // and admit one of the waiting file2 / diskSeedURL requests!
        ioCache.invalidateArtwork(urls: [file1URL], includeDisk: false)
        let resFile1 = await tFile1.value
        XCTAssertNil(resFile1)
        for _ in 0..<200 {
            if ioCache.debugEncodedBudgetSnapshot().waitingCount == 1 { break }
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(ioCache.debugEncodedBudgetSnapshot().waitingCount, 1)

        // Release file0, then each subsequent preparation in order.
        await ioPrepGate.releaseNext()
        await ioPrepGate.waitUntilEntered(2)
        await ioPrepGate.releaseNext()
        await ioPrepGate.waitUntilEntered(3)
        await ioPrepGate.releaseNext()

        let resFile0 = await tFile0.value
        let resFile2 = await tFile2.value
        let resDisk = await tDiskHit.value
        XCTAssertNotNil(resFile0)
        XCTAssertNotNil(resFile2)
        XCTAssertNotNil(resDisk)
        XCTAssertEqual(ioCache.metricsSnapshot().localFileReads, 3)
        XCTAssertEqual(ioCache.metricsSnapshot().diskHits, 1)

        let ioFinalBudget = ioCache.debugEncodedBudgetSnapshot()
        XCTAssertEqual(ioFinalBudget.reservedBytes, 0)
        XCTAssertEqual(ioFinalBudget.activeLeases, 0)
        XCTAssertEqual(ioFinalBudget.waitingCount, 0)
        XCTAssertEqual(ioFinalBudget.peakReservedBytes, payloadSize)
        let ioFinalDecode = await ioCache.debugDecodeGateSnapshot()
        XCTAssertEqual(ioFinalDecode.active, 0)
        XCTAssertEqual(ioFinalDecode.waiting, 0)
    }

    // MARK: - 13. Stage B1 Final: Bounded Concurrent Decode & Display Preparation Concurrency + Visible Progress

    @MainActor
    func testStageB1BoundedDecodeAndDisplayPreparationConcurrencyAndVisibleProgress() async throws {
        // Use distinct solid colors per image so each prepared UIImage can be unambiguously identified inside displayPreparer.
        func makeColoredData(_ color: UIColor) throws -> Data {
            try makeEncodedImageData(width: 320, height: 180, format: .jpeg) { ctx, w, h in
                ctx.setFillColor(color.cgColor)
                ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            }
        }
        let payloads: [String: Data] = [
            "prep_0.jpg": try makeColoredData(.red),
            "prep_1.jpg": try makeColoredData(.green),
            "prep_2_low.jpg": try makeColoredData(.blue),
            "prep_3_cancel.jpg": try makeColoredData(.yellow),
            "prep_4_visible.jpg": try makeColoredData(.cyan)
        ]

        actor PreparationConcurrencyTracker {
            private var active = 0
            private var peak = 0
            private var enteredOrder: [Int] = []
            private var enterWaiters: [(Int, CheckedContinuation<Void, Never>)] = []
            private var slotReleaseWaiters: [Int: CheckedContinuation<Void, Never>] = [:]

            func enterAndPause() async {
                let slot = enteredOrder.count
                enteredOrder.append(slot)
                active += 1
                if active > peak { peak = active }

                let total = enteredOrder.count
                var remaining: [(Int, CheckedContinuation<Void, Never>)] = []
                for (target, cont) in enterWaiters {
                    if total >= target { cont.resume() } else { remaining.append((target, cont)) }
                }
                enterWaiters = remaining

                await withCheckedContinuation { cont in
                    slotReleaseWaiters[slot] = cont
                }
                active -= 1
            }

            func waitUntilEnteredCount(_ target: Int) async {
                if enteredOrder.count >= target { return }
                await withCheckedContinuation { cont in
                    if enteredOrder.count >= target { cont.resume() } else { enterWaiters.append((target, cont)) }
                }
            }

            func release(slot: Int) {
                slotReleaseWaiters.removeValue(forKey: slot)?.resume()
            }

            func stats() -> (active: Int, peak: Int, totalEntered: Int) {
                (active, peak, enteredOrder.count)
            }
        }

        let tracker = PreparationConcurrencyTracker()
        let cache = AuraImageCache(
            memoryCostLimit: 32 * 1024 * 1024,
            memoryCountLimit: 32,
            diskCacheDirectory: nil,
            maxConcurrentDecodes: 2,
            maxConcurrentPrefetchDownloads: 6,
            encodedByteBudgetBytes: 16 * 1024 * 1024,
            maxEncodedImageBytes: 2 * 1024 * 1024,
            dataFetcher: { url in
                guard let data = payloads[url.lastPathComponent] else {
                    throw URLError(.fileDoesNotExist)
                }
                return data
            },
            displayPreparer: { image in
                await tracker.enterAndPause()
                return image
            }
        )

        let u0 = URL(string: "https://stageb1-prep.local/prep_0.jpg")!
        let u1 = URL(string: "https://stageb1-prep.local/prep_1.jpg")!
        let u2Low = URL(string: "https://stageb1-prep.local/prep_2_low.jpg")!
        let u3Cancel = URL(string: "https://stageb1-prep.local/prep_3_cancel.jpg")!
        let u4Visible = URL(string: "https://stageb1-prep.local/prep_4_visible.jpg")!

        // Saturate both decode/preparation slots deterministically (slot 0 = u0, slot 1 = u1).
        let t0 = Task { @MainActor in await cache.loadUIImage(for: cache.makeRequest(url: u0, role: .shelfCard, priority: .normal)) }
        await tracker.waitUntilEnteredCount(1)
        let t1 = Task { @MainActor in await cache.loadUIImage(for: cache.makeRequest(url: u1, role: .shelfCard, priority: .normal)) }
        await tracker.waitUntilEnteredCount(2)

        // Decode gate MUST stay held while u0 and u1 are suspended inside asynchronous displayPreparer!
        let gateWhilePrepping = await cache.debugDecodeGateSnapshot()
        XCTAssertEqual(gateWhilePrepping.active, 2, "Decode gate permit must remain held through display preparation")
        let statsAtSaturation = await tracker.stats()
        XCTAssertEqual(statsAtSaturation.active, 2)
        XCTAssertEqual(statsAtSaturation.peak, 2)

        // Enqueue 2 low-priority prefetches (u2Low, u3Cancel) followed by 1 critical visible load (u4Visible).
        let t2Low = Task { @MainActor in await cache.loadUIImage(for: cache.makeRequest(url: u2Low, role: .shelfCard, priority: .low), isPrefetch: true) }
        let t3Cancel = Task { @MainActor in await cache.loadUIImage(for: cache.makeRequest(url: u3Cancel, role: .shelfCard, priority: .low), isPrefetch: true) }
        for _ in 0..<200 {
            if (await cache.debugDecodeGateSnapshot()).waiting == 2 { break }
            try? await Task.sleep(for: .milliseconds(5))
        }
        let t4Visible = Task { @MainActor in await cache.loadUIImage(for: cache.makeRequest(url: u4Visible, role: .detailBackdrop, priority: .critical), isPrefetch: false) }
        for _ in 0..<200 {
            let snap = await cache.debugDecodeGateSnapshot()
            if snap.waiting == 3 && snap.topPriority == .critical { break }
            try? await Task.sleep(for: .milliseconds(5))
        }

        // Neither decode nor display preparation may exceed maxConcurrentDecodes == 2!
        let statsWhileQueued = await tracker.stats()
        XCTAssertEqual(statsWhileQueued.peak, 2, "Display preparation concurrency must never exceed maxConcurrentDecodes")
        XCTAssertEqual(statsWhileQueued.totalEntered, 2)

        // Cancel queued u3Cancel -> waiting count drops cleanly without disturbing permits.
        t3Cancel.cancel()
        let res3 = await t3Cancel.value
        XCTAssertNil(res3)
        for _ in 0..<200 {
            if (await cache.debugDecodeGateSnapshot()).waiting == 2 { break }
            try? await Task.sleep(for: .milliseconds(5))
        }

        // Release slot 0 -> visible u4Visible (.critical) MUST take the freed slot ahead of u2Low (.low)!
        await tracker.release(slot: 0)
        let res0 = await t0.value
        XCTAssertNotNil(res0)
        await tracker.waitUntilEnteredCount(3)

        // Release slot 2 (which must be u4Visible!) while slot 1 is still paused and u2Low is still waiting.
        // If u2Low had entered slot 2 instead of u4Visible, t4Visible would stay blocked!
        await tracker.release(slot: 2)
        let res4 = await t4Visible.value
        XCTAssertNotNil(res4, "Visible .critical request must enter decode/preparation ahead of queued .low prefetch")

        // Cancel t1 while IN-FLIGHT inside displayPreparer, then release slot 1 -> result discarded, permit freed.
        t1.cancel()
        await tracker.release(slot: 1)
        let res1 = await t1.value
        XCTAssertNil(res1)

        // Slot 3 (u2Low) now enters and completes cleanly.
        await tracker.waitUntilEnteredCount(4)
        await tracker.release(slot: 3)
        let res2 = await t2Low.value
        XCTAssertNotNil(res2)

        let finalStats = await tracker.stats()
        XCTAssertEqual(finalStats.active, 0)
        XCTAssertEqual(finalStats.peak, 2, "Peak concurrent decode/preparation must stay strictly <= maxConcurrentDecodes (2)")
        XCTAssertEqual(finalStats.totalEntered, 4)

        let finalDecodeGate = await cache.debugDecodeGateSnapshot()
        XCTAssertEqual(finalDecodeGate.active, 0)
        XCTAssertEqual(finalDecodeGate.waiting, 0)
        let finalBudget = cache.debugEncodedBudgetSnapshot()
        XCTAssertEqual(finalBudget.reservedBytes, 0)
        XCTAssertEqual(finalBudget.activeLeases, 0)
        XCTAssertEqual(finalBudget.waitingCount, 0)
    }
}

/// Deterministic `URLProtocol` stub used by `StageBArtworkPipelineTests` to verify real
/// `URLSession` + `AuraBoundedHTTPDownloader` unknown-length pre-allocation admission.
private final class StageB1StubURLProtocol: URLProtocol {
    typealias StubHandler = @Sendable (URL) -> (HTTPURLResponse, [Data], @Sendable () async -> Void)
    typealias StopHandler = @Sendable (URL) -> Void

    private struct Registry: @unchecked Sendable {
        var handler: StubHandler?
        var onStop: StopHandler?
    }

    private struct WeakProtocolBox: @unchecked Sendable {
        weak var proto: StageB1StubURLProtocol?
    }

    private static let registryLock = OSAllocatedUnfairLock<Registry>(initialState: Registry())
    private let stoppedLock = OSAllocatedUnfairLock<Bool>(initialState: false)
    private let taskLock = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)

    static func install(handler: @escaping StubHandler, onStop: @escaping StopHandler) {
        registryLock.withLock { reg in
            reg.handler = handler
            reg.onStop = onStop
        }
    }

    static func uninstall() {
        registryLock.withLock { reg in
            reg.handler = nil
            reg.onStop = nil
        }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "stageb1-http.local"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url,
              let handler = Self.registryLock.withLock({ $0.handler }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let (response, chunks, waitHook) = handler(url)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        // Emit the first chunk so CFNetwork dispatches `didReceive:completionHandler:` to
        // URLSessionDataDelegate immediately (URLSession holds `didReceive data` until `.allow`),
        // then pause before delivering remaining chunks + finish.
        if let firstChunk = chunks.first {
            client?.urlProtocol(self, didLoad: firstChunk)
        }
        let remainingChunks = Array(chunks.dropFirst())
        let box = WeakProtocolBox(proto: self)

        let deliveryTask = Task<Void, Never> {
            await waitHook()
            guard let proto = box.proto,
                  !proto.stoppedLock.withLock({ $0 }),
                  !Task.isCancelled else {
                return
            }
            for chunk in remainingChunks {
                guard !proto.stoppedLock.withLock({ $0 }), !Task.isCancelled else { return }
                proto.client?.urlProtocol(proto, didLoad: chunk)
            }
            guard !proto.stoppedLock.withLock({ $0 }), !Task.isCancelled else { return }
            proto.client?.urlProtocolDidFinishLoading(proto)
        }
        taskLock.withLock { $0 = deliveryTask }
    }

    override func stopLoading() {
        stoppedLock.withLock { $0 = true }
        let existing = taskLock.withLock { t -> Task<Void, Never>? in
            let current = t
            t = nil
            return current
        }
        existing?.cancel()
        if let url = request.url,
           let onStop = Self.registryLock.withLock({ $0.onStop }) {
            onStop(url)
        }
    }
}

// MARK: - Phase 3: Letterboxd /5 Scale, OMDb 7-Day Episode Ratings & Seek Thumbnail / Chapter Marker Tests

final class Phase3RatingsAndScrubberTests: XCTestCase {

    func testLetterboxdFivePointScaleNormalizationAndFormatting() {
        XCTAssertEqual(MDBListService.normalizeLetterboxdScore(value: 4.2, score: nil), 4.2)
        XCTAssertEqual(MDBListService.normalizeLetterboxdScore(value: 8.4, score: nil), 4.2)
        XCTAssertEqual(MDBListService.normalizeLetterboxdScore(value: nil, score: 84), 4.2)
        XCTAssertEqual(MDBListService.normalizeLetterboxdScore(value: 5.0, score: 100), 5.0)
        XCTAssertNil(MDBListService.normalizeLetterboxdScore(value: 0, score: 0))
        XCTAssertNil(MDBListService.normalizeLetterboxdScore(value: -1.5, score: nil))
        XCTAssertNil(MDBListService.normalizeLetterboxdScore(value: nil, score: nil))

        let letterboxd = AuraResolvedRating(value: 4.2, scale: .five)
        XCTAssertEqual(letterboxd.formattedScore, "4.2/5")
        XCTAssertEqual(letterboxd.accessibleScore, "★ 4.2/5")

        let imdb = AuraResolvedRating(value: 8.9, scale: .ten)
        XCTAssertEqual(imdb.formattedScore, "8.9")
        XCTAssertEqual(imdb.accessibleScore, "★ 8.9")

        let metadataAccessible = AuraMediaMetadataLineView.accessibleText(
            year: "2017",
            rating: 4.2,
            ratingScale: .five,
            genre: "Sci-Fi"
        )
        XCTAssertTrue(metadataAccessible.contains("★ 4.2/5"))
        XCTAssertFalse(metadataAccessible.contains("PG-13"))

        let json = """
        {
          "ratings": [
            { "source": "imdb", "value": 8.0, "score": 80 },
            { "source": "letterboxd", "value": 4.1, "score": 82 },
            { "source": "tomatoes", "value": 88, "score": 88 },
            { "source": "metacritic", "value": 81, "score": 81 }
          ]
        }
        """
        let parsed = MDBListService.parseRatings(from: Data(json.utf8))
        XCTAssertEqual(parsed?.imdb, 8.0)
        XCTAssertEqual(parsed?.letterboxd, 4.1)
        XCTAssertEqual(parsed?.rottenTomatoes, 88)
        XCTAssertEqual(parsed?.metacritic, 81)
    }

    func testOMDbSeasonRatingsParsingAndSevenDayCache() async throws {
        let sampleJSON = """
        {
          "Title": "Breaking Bad",
          "Season": "1",
          "Response": "True",
          "Episodes": [
            { "Title": "Pilot", "Episode": "1", "imdbRating": "9.0" },
            { "Title": "Cat's in the Bag...", "Episode": "2", "imdbRating": "8.6" },
            { "Title": "Upcoming", "Episode": "3", "imdbRating": "N/A" },
            { "Title": "Malformed", "Episode": "4", "imdbRating": "14.2" },
            { "Title": "Zero", "Episode": "5", "imdbRating": "0.0" }
          ]
        }
        """
        let payload = Data(sampleJSON.utf8)

        let parsed = OMDbSeasonRatingsService.parseSeasonRatings(from: payload)
        XCTAssertEqual(parsed?[1], 9.0)
        XCTAssertEqual(parsed?[2], 8.6)
        XCTAssertNil(parsed?[3], "N/A episode rating must be omitted gracefully")
        XCTAssertNil(parsed?[4], "Out-of-range rating > 10 must be rejected")
        XCTAssertNil(parsed?[5], "Zero rating must be omitted")

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuraOMDbTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fetchCounter = OSAllocatedUnfairLock(initialState: 0)
        let service = OMDbSeasonRatingsService(
            cacheDirectory: tempDir,
            cacheTTL: 7 * 24 * 60 * 60,
            fetchData: { _ in
                fetchCounter.withLock { $0 += 1 }
                return (payload, 200)
            }
        )

        // Missing API key must never make a network request
        let emptyWithoutKey = await service.fetchSeasonRatings(imdbId: "tt0903747", seasonNumber: 1)
        XCTAssertTrue(emptyWithoutKey.isEmpty)
        XCTAssertEqual(fetchCounter.withLock { $0 }, 0)

        service.apiKey = "test-omdb-key"
        let baseDate = Date(timeIntervalSince1970: 1_750_000_000)

        // First call performs exactly 1 season request
        let first = await service.fetchSeasonRatings(imdbId: "tt0903747", seasonNumber: 1, now: baseDate)
        XCTAssertEqual(first[1], 9.0)
        XCTAssertEqual(first[2], 8.6)
        XCTAssertEqual(fetchCounter.withLock { $0 }, 1)

        // Repeated call within 7 days hits in-memory cache with 0 additional network calls
        let second = await service.fetchSeasonRatings(
            imdbId: "tt0903747",
            seasonNumber: 1,
            now: baseDate.addingTimeInterval(3 * 24 * 60 * 60)
        )
        XCTAssertEqual(second, first)
        XCTAssertEqual(fetchCounter.withLock { $0 }, 1)

        // Fresh service instance pointing to the same cache directory loads from 7-day disk cache
        let coldService = OMDbSeasonRatingsService(
            cacheDirectory: tempDir,
            cacheTTL: 7 * 24 * 60 * 60,
            fetchData: { _ in
                fetchCounter.withLock { $0 += 1 }
                return (payload, 200)
            }
        )
        coldService.apiKey = "test-omdb-key"
        let fromDisk = await coldService.fetchSeasonRatings(
            imdbId: "tt0903747",
            seasonNumber: 1,
            now: baseDate.addingTimeInterval(6 * 24 * 60 * 60)
        )
        XCTAssertEqual(fromDisk, first)
        XCTAssertEqual(fetchCounter.withLock { $0 }, 1, "Cold instance within 7-day TTL must use disk cache")

        // After 7-day TTL expires, exactly 1 fresh season request is issued
        let refreshed = await coldService.fetchSeasonRatings(
            imdbId: "tt0903747",
            seasonNumber: 1,
            now: baseDate.addingTimeInterval(8 * 24 * 60 * 60)
        )
        XCTAssertEqual(refreshed[1], 9.0)
        XCTAssertEqual(fetchCounter.withLock { $0 }, 2, "Expired 7-day cache must refresh once")
    }

    @MainActor
    func testSeekThumbnailBucketsChapterMarkersAndScrubState() {
        XCTAssertEqual(SeekThumbnailService.bucketInterval(for: 7200), 10.0)
        XCTAssertEqual(SeekThumbnailService.bucketInterval(for: 120), 2.0)
        XCTAssertEqual(SeekThumbnailService.bucketTime(for: 14.2, duration: 7200), 10.0)
        XCTAssertEqual(SeekThumbnailService.bucketTime(for: 16.0, duration: 7200), 20.0)
        XCTAssertEqual(SeekThumbnailService.bucketTime(for: -5.0, duration: 7200), 0.0)
        XCTAssertEqual(SeekThumbnailService.bucketTime(for: 9999.0, duration: 7200), 7200.0)

        let chapters: [AuraMediaChapter] = [
            AuraMediaChapter(id: 0, title: "Opening", startSeconds: 0, endSeconds: 600),
            AuraMediaChapter(id: 1, title: "Act I", startSeconds: 600, endSeconds: 1800),
            AuraMediaChapter(id: 2, title: "Too Close", startSeconds: 610, endSeconds: 1800),
            AuraMediaChapter(id: 3, title: "Act II", startSeconds: 1800, endSeconds: 3200),
            AuraMediaChapter(id: 4, title: "End Credits", startSeconds: 3580, endSeconds: 3600)
        ]

        let markers = SeekThumbnailService.chapterMarkers(from: chapters, totalDuration: 3600)
        XCTAssertEqual(markers.map(\.id), [1, 3], "Should omit 0s/end-edge ticks and coalesce overlapping ticks")
        XCTAssertEqual(markers[0].normalizedPosition, 600.0 / 3600.0, accuracy: 0.0001)
        XCTAssertEqual(markers[1].normalizedPosition, 1800.0 / 3600.0, accuracy: 0.0001)

        XCTAssertEqual(SeekThumbnailService.chapterTitle(at: 120, in: chapters), "Opening")
        XCTAssertEqual(SeekThumbnailService.chapterTitle(at: 1850, in: chapters), "Act II")
        XCTAssertNil(SeekThumbnailService.chapterTitle(at: 100, in: []))

        let vm = PlayerViewModel()
        vm.updateMediaChapters(chapters, duration: 3600)
        vm.beginScrubbing()
        vm.updateScrubPreview(to: 1850)
        XCTAssertTrue(vm.timeline.isScrubbing)
        XCTAssertEqual(vm.timeline.scrubChapterTitle, "Act II")

        vm.cancelScrubbing()
        XCTAssertFalse(vm.timeline.isScrubbing)
        XCTAssertNil(vm.timeline.scrubChapterTitle)
        XCTAssertNil(vm.timeline.scrubPreviewImage)
    }
}
