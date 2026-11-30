import Foundation
import SwiftData
import XCTest
@testable import AuraTV

final class Phase2FeaturesTests: XCTestCase {

    private func makeIsolatedDefaults() -> (suiteName: String, defaults: UserDefaults) {
        let suite = "com.auratv.tests.phase2.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (suite, defaults)
    }

    // MARK: - 1. Home Catalog Layout Tests

    func testHomeCatalogReconcileDefaultFallbackAndAddonOrder() {
        let addon1 = HomeCatalogRowDescriptor(
            id: HomeCatalogRowConfig.addonCatalogID(
                addonId: "com.example.trakt",
                addonURL: "https://example.com/manifest.json",
                mediaType: "movie",
                catalogId: "trakt_trending"
            ),
            kind: .addon,
            defaultTitle: "Trakt Trending",
            addonName: "Trakt",
            mediaType: "movie"
        )
        let addon2 = HomeCatalogRowDescriptor(
            id: HomeCatalogRowConfig.addonCatalogID(
                addonId: "com.example.trakt",
                addonURL: "https://example.com/manifest.json",
                mediaType: "series",
                catalogId: "trakt_popular"
            ),
            kind: .addon,
            defaultTitle: "Trakt Popular",
            addonName: "Trakt",
            mediaType: "series"
        )

        let available = HomeCatalogRowConfig.builtInDescriptors + [addon1, addon2]
        let rows = HomeCatalogRowConfig.defaultRows(from: available)

        XCTAssertEqual(rows.map(\.id), [
            HomeCatalogRowConfig.tvShowsID,
            HomeCatalogRowConfig.moviesID,
            addon1.id,
            addon2.id
        ])
        XCTAssertEqual(rows.map(\.effectiveTitle), [
            "TV Shows",
            "Movies",
            "Trakt Trending",
            "Trakt Popular"
        ])
        XCTAssertTrue(rows.allSatisfy { $0.isVisible && !$0.hasCustomTitle })
    }

    func testHomeCatalogReorderArabicRenameHideResetAndPersistence() {
        let addonDesc = HomeCatalogRowDescriptor(
            id: HomeCatalogRowConfig.addonCatalogID(
                addonId: "com.example.cinemeta",
                addonURL: "https://cinemeta.example/manifest.json",
                mediaType: "movie",
                catalogId: "top"
            ),
            kind: .addon,
            defaultTitle: "Top Picks",
            addonName: "Cinemeta",
            mediaType: "movie"
        )

        var rows = HomeCatalogRowConfig.defaultRows(from: HomeCatalogRowConfig.builtInDescriptors + [addonDesc])
        rows = HomeCatalogRowConfig.moveUp(id: addonDesc.id, in: rows)
        rows = HomeCatalogRowConfig.moveUp(id: addonDesc.id, in: rows)
        XCTAssertEqual(rows.map(\.id), [addonDesc.id, HomeCatalogRowConfig.tvShowsID, HomeCatalogRowConfig.moviesID])

        // Move back down one slot
        rows = HomeCatalogRowConfig.moveDown(id: addonDesc.id, in: rows)
        XCTAssertEqual(rows.map(\.id), [HomeCatalogRowConfig.tvShowsID, addonDesc.id, HomeCatalogRowConfig.moviesID])

        // Rename with Arabic & English titles and hide one row
        rows = HomeCatalogRowConfig.rename(id: HomeCatalogRowConfig.tvShowsID, to: "  مسلسلاتي المفضلة  ", in: rows)
        rows = HomeCatalogRowConfig.rename(id: addonDesc.id, to: "Curated Movies", in: rows)
        rows = HomeCatalogRowConfig.setVisible(id: HomeCatalogRowConfig.moviesID, isVisible: false, in: rows)

        let (suite, isolatedDefaults) = makeIsolatedDefaults()
        defer { isolatedDefaults.removePersistentDomain(forName: suite) }

        HomeCatalogRowConfig.save(rows, to: isolatedDefaults)
        let loaded = HomeCatalogRowConfig.load(from: isolatedDefaults)
        XCTAssertEqual(loaded.count, 3)

        // Reconcile against an updated descriptor title + newly installed second addon
        let updatedAddon = HomeCatalogRowDescriptor(
            id: addonDesc.id,
            kind: .addon,
            defaultTitle: "Top Picks (Updated)",
            addonName: "Cinemeta",
            mediaType: "movie"
        )
        let newAddon = HomeCatalogRowDescriptor(
            id: HomeCatalogRowConfig.addonCatalogID(
                addonId: "com.example.anime",
                addonURL: "https://anime.example/manifest.json",
                mediaType: "series",
                catalogId: "airing"
            ),
            kind: .addon,
            defaultTitle: "Anime Airing",
            addonName: "Anime",
            mediaType: "series"
        )

        let reconciled = HomeCatalogRowConfig.reconcile(
            saved: loaded,
            available: HomeCatalogRowConfig.builtInDescriptors + [updatedAddon, newAddon]
        )

        XCTAssertEqual(reconciled.map(\.id), [
            HomeCatalogRowConfig.tvShowsID,
            addonDesc.id,
            HomeCatalogRowConfig.moviesID,
            newAddon.id
        ])
        XCTAssertEqual(reconciled[0].effectiveTitle, "مسلسلاتي المفضلة")
        XCTAssertTrue(reconciled[0].hasCustomTitle)
        XCTAssertEqual(reconciled[1].defaultTitle, "Top Picks (Updated)")
        XCTAssertEqual(reconciled[1].effectiveTitle, "Curated Movies")
        XCTAssertFalse(reconciled[2].isVisible)
        XCTAssertTrue(reconciled[3].isVisible)

        // Reset name restores defaultTitle cleanly
        var tvRow = reconciled[0]
        tvRow.resetName()
        XCTAssertEqual(tvRow.effectiveTitle, "TV Shows")
        XCTAssertFalse(tvRow.hasCustomTitle)
    }

    // MARK: - 2. Sideload-Safe Backup & Restore Tests

    @MainActor
    func testBackupExportValidateAndRestoreInMemoryRoundTrip() throws {
        let (sourceSuite, isolatedDefaults) = makeIsolatedDefaults()
        defer { isolatedDefaults.removePersistentDomain(forName: sourceSuite) }

        let schema = Schema([
            AppSettings.self,
            WatchHistory.self,
            WatchlistItem.self,
            CustomArtwork.self
        ])
        let sourceConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let sourceContainer = try ModelContainer(for: schema, configurations: [sourceConfig])
        let sourceContext = sourceContainer.mainContext

        let settings = AppSettings()
        settings.tmdbApiKey = "test-tmdb-key"
        settings.aioStreamsUrl = "https://stremio.example/manifest.json"
        settings.subtitleLanguage = "ar"
        settings.homeHeroStyle = "compact"
        settings.preferredArtworkLanguage = "ar"
        sourceContext.insert(settings)

        let fixedDate = Date(timeIntervalSince1970: 1_760_000_000)
        sourceContext.insert(
            WatchHistory(
                tmdbId: 27205,
                mediaType: "movie",
                title: "Inception",
                posterPath: "/inception_p.jpg",
                backdropPath: "/inception_b.jpg",
                currentTime: 3420,
                totalDuration: 8880,
                seasonNumber: nil,
                episodeNumber: nil,
                episodeTitle: nil,
                episodeStillPath: nil,
                lastWatched: fixedDate,
                isCompleted: false
            )
        )
        sourceContext.insert(
            WatchlistItem(
                tmdbId: 1399,
                mediaType: "series",
                title: "Game of Thrones",
                posterPath: "/got_p.jpg",
                backdropPath: "/got_b.jpg",
                addedDate: fixedDate
            )
        )
        let artwork = CustomArtwork(
            key: "movie_27205",
            tmdbId: 27205,
            mediaType: "movie",
            customPosterPath: "/custom_p.jpg",
            customBackdropPath: "/custom_b.jpg",
            customLogoPath: "/custom_l.png",
            updatedAt: fixedDate
        )
        artwork.multipleArtworkEnabled = true
        artwork.rotationPosters = ["/custom_p.jpg", "/alt_p.jpg"]
        artwork.rotationBackdrops = ["/custom_b.jpg"]
        sourceContext.insert(artwork)
        try sourceContext.save()

        let addon = InstalledJSONAddon(
            url: "https://catalog.example/manifest.json",
            name: "Arabia Catalog",
            addonId: "org.auratv.arabia",
            version: "1.2.0",
            description: "Arabic curated movies",
            capabilities: [.catalog, .subtitles],
            catalogs: [StremioCatalog(type: "movie", id: "arabic_top", name: "Arabic Top")],
            types: ["movie"],
            idPrefixes: ["tt"],
            isDirectFeed: false,
            isEnabled: true,
            addedAt: fixedDate
        )
        isolatedDefaults.set(true, forKey: AIOStreamsService.managedAddonsFlagKey)
        isolatedDefaults.set(try JSONEncoder().encode([addon]), forKey: AIOStreamsService.installedAddonsDefaultsKey)

        let customRow = HomeCatalogRowConfig(
            id: HomeCatalogRowConfig.moviesID,
            kind: .builtIn,
            defaultTitle: "Movies",
            customTitle: "الأفلام",
            isVisible: true,
            addonName: "TMDB",
            mediaType: "movie"
        )
        HomeCatalogRowConfig.save([customRow], to: isolatedDefaults)

        let offsets: [String: StoredSyncOffsetEntry] = [
            "fileKey||subKey": StoredSyncOffsetEntry(offset: 1.75, updatedAt: 1_760_000_000)
        ]
        isolatedDefaults.set(try JSONEncoder().encode(offsets), forKey: SubtitleSyncOffsetStore.defaultsKey)
        isolatedDefaults.set("jpn", forKey: SeriesPlaybackPreferencesStore.globalAudioKey)
        isolatedDefaults.set(["Dune", "Dark"], forKey: RecentSearchStore.storageKey)
        isolatedDefaults.set(["S01E01", "S01E02"], forKey: "\(EpisodeWatchedStore.keyPrefix)1399")
        let seriesPref = SeriesPlaybackPreference(
            audioLanguage: "eng",
            audioTrackNameHint: "Atmos",
            preferredProvider: "Torrentio",
            preferredResolution: "4K",
            subtitleLanguage: "ara",
            updatedAt: fixedDate
        )
        isolatedDefaults.set(try JSONEncoder().encode(seriesPref), forKey: "\(SeriesPlaybackPreferencesStore.seriesKeyPrefix)1399")

        // Export JSON data
        let exportedData = try AuraBackupService.exportJSONData(context: sourceContext, defaults: isolatedDefaults)
        let decoded = try AuraBackupService.decodeAndValidate(exportedData)

        XCTAssertEqual(decoded.schemaVersion, AuraBackupSnapshot.currentSchemaVersion)
        XCTAssertEqual(decoded.settings?.tmdbApiKey, "test-tmdb-key")
        XCTAssertEqual(decoded.settings?.preferredArtworkLanguage, "ar")
        XCTAssertEqual(decoded.installedAddons.count, 1)
        XCTAssertEqual(decoded.installedAddons.first?.name, "Arabia Catalog")
        XCTAssertEqual(decoded.homeCatalogLayout, [customRow])
        XCTAssertEqual(decoded.recentSearches, ["Dune", "Dark"])
        XCTAssertEqual(decoded.watchedEpisodesBySeries["1399"], ["S01E01", "S01E02"])
        XCTAssertEqual(decoded.seriesPreferencesBySeries["1399"]?.preferredResolution, "4K")

        // Restore into a completely separate clean destination container & UserDefaults suite
        let destSuite = "com.auratv.tests.phase2.dest.\(UUID().uuidString)"
        let destDefaults = UserDefaults(suiteName: destSuite)!
        destDefaults.removePersistentDomain(forName: destSuite)
        defer { destDefaults.removePersistentDomain(forName: destSuite) }

        let destConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let destContainer = try ModelContainer(for: schema, configurations: [destConfig])
        let destContext = destContainer.mainContext

        let summary = try AuraBackupService.restoreSnapshot(
            decoded,
            context: destContext,
            defaults: destDefaults,
            syncRuntimeSingletons: false
        )

        XCTAssertEqual(summary.historyCount, 1)
        XCTAssertEqual(summary.watchlistCount, 1)
        XCTAssertEqual(summary.artworkCount, 1)
        XCTAssertEqual(summary.addonCount, 1)
        XCTAssertEqual(summary.layoutRowCount, 1)

        let restoredSettings = try destContext.fetch(FetchDescriptor<AppSettings>())
        XCTAssertEqual(restoredSettings.first?.tmdbApiKey, "test-tmdb-key")
        XCTAssertEqual(restoredSettings.first?.subtitleLanguage, "ar")
        XCTAssertEqual(restoredSettings.first?.homeHeroStyle, "compact")

        let restoredHistory = try destContext.fetch(FetchDescriptor<WatchHistory>())
        XCTAssertEqual(restoredHistory.count, 1)
        XCTAssertEqual(restoredHistory.first?.title, "Inception")
        XCTAssertEqual(restoredHistory.first?.currentTime, 3420)

        let restoredWatchlist = try destContext.fetch(FetchDescriptor<WatchlistItem>())
        XCTAssertEqual(restoredWatchlist.first?.tmdbId, 1399)

        let restoredArtwork = try destContext.fetch(FetchDescriptor<CustomArtwork>())
        XCTAssertEqual(restoredArtwork.first?.rotationPosters, ["/custom_p.jpg", "/alt_p.jpg"])
        XCTAssertEqual(destDefaults.string(forKey: SeriesPlaybackPreferencesStore.globalAudioKey), "jpn")
        XCTAssertEqual(destDefaults.stringArray(forKey: RecentSearchStore.storageKey), ["Dune", "Dark"])
        XCTAssertEqual(destDefaults.stringArray(forKey: "\(EpisodeWatchedStore.keyPrefix)1399"), ["S01E01", "S01E02"])
        XCTAssertEqual(HomeCatalogRowConfig.load(from: destDefaults), [customRow])
    }

    func testBackupDecodeAndValidateRejectsInvalidPayloads() {
        XCTAssertThrowsError(try AuraBackupService.decodeAndValidate(Data())) { error in
            guard case AuraBackupError.emptyPayload = error else {
                return XCTFail("Expected emptyPayload, got \(error)")
            }
        }

        XCTAssertThrowsError(try AuraBackupService.decodeAndValidate(Data("not json".utf8))) { error in
            guard case AuraBackupError.invalidJSON = error else {
                return XCTFail("Expected invalidJSON, got \(error)")
            }
        }

        XCTAssertThrowsError(try AuraBackupService.decodeAndValidate(Data(#"{"watchHistory":[]}"#.utf8))) { error in
            guard case AuraBackupError.missingSchemaVersion = error else {
                return XCTFail("Expected missingSchemaVersion, got \(error)")
            }
        }

        for unsupportedVersion in [0, 99] {
            let payload = Data(#"{"schemaVersion":\#(unsupportedVersion),"watchHistory":[]}"#.utf8)
            XCTAssertThrowsError(try AuraBackupService.decodeAndValidate(payload)) { error in
                guard case AuraBackupError.unsupportedSchemaVersion(let version) = error else {
                    return XCTFail("Expected unsupportedSchemaVersion, got \(error)")
                }
                XCTAssertEqual(version, unsupportedVersion)
            }
        }

        XCTAssertThrowsError(try AuraBackupService.decodeAndValidate(Data(#"{"schemaVersion":1,"foo":"bar"}"#.utf8))) { error in
            guard case AuraBackupError.missingBackupSections = error else {
                return XCTFail("Expected missingBackupSections, got \(error)")
            }
        }
    }

    // MARK: - 3. TMDB Collection & Recommendation Tests

    func testDecodeMovieDetailBelongsToCollectionAndCollectionPartsSortChronologically() throws {
        let movieJSON = """
        {
          "id": 157336,
          "title": "Dune: Part One",
          "release_date": "2021-09-15",
          "belongs_to_collection": {
            "id": 726871,
            "name": "Dune Collection",
            "poster_path": "/dune_col_p.jpg",
            "backdrop_path": "/dune_col_b.jpg"
          }
        }
        """

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        let movieDetail = try decoder.decode(TMDBMovieDetail.self, from: Data(movieJSON.utf8))
        XCTAssertEqual(movieDetail.belongsToCollection?.id, 726871)
        XCTAssertEqual(movieDetail.belongsToCollection?.name, "Dune Collection")
        XCTAssertEqual(movieDetail.belongsToCollection?.backdropPath, "/dune_col_b.jpg")

        let collectionJSON = """
        {
          "id": 726871,
          "name": "Dune Collection",
          "overview": "Epic sci-fi saga.",
          "poster_path": "/dune_col_p.jpg",
          "backdrop_path": "/dune_col_b.jpg",
          "parts": [
            { "id": 1200, "title": "Dune: Part Three", "release_date": null, "poster_path": "/p3.jpg" },
            { "id": 693134, "title": "Dune: Part Two", "release_date": "2024-02-27", "backdrop_path": "/b2.jpg" },
            { "id": 438631, "title": "Dune", "release_date": "2021-09-15", "backdrop_path": "/b1.jpg" }
          ]
        }
        """

        let collectionDetail = try decoder.decode(TMDBCollectionDetail.self, from: Data(collectionJSON.utf8))
        let sorted = DetailViewModel.chronologicalCollectionParts(collectionDetail.parts ?? [])
        XCTAssertEqual(sorted.map(\.id), [438631, 693134, 1200])
    }

    func testFilterRecommendedMoviesDeduplicatesRequiresArtworkExcludesCurrentAndCaps() {
        let candidates = [
            TMDBMovie(id: 10, title: "Current Movie", overview: nil, posterPath: "/self.jpg", backdropPath: nil, releaseDate: nil, voteAverage: nil, genreIds: nil, adult: nil, popularity: nil),
            TMDBMovie(id: 20, title: "No Artwork", overview: nil, posterPath: nil, backdropPath: nil, releaseDate: nil, voteAverage: nil, genreIds: nil, adult: nil, popularity: nil),
            TMDBMovie(id: 21, title: "", overview: nil, posterPath: "/empty_title.jpg", backdropPath: nil, releaseDate: nil, voteAverage: nil, genreIds: nil, adult: nil, popularity: nil),
            TMDBMovie(id: 30, title: "Blade Runner 2049", overview: nil, posterPath: nil, backdropPath: "/br2049.jpg", releaseDate: "2017-10-04", voteAverage: 8.0, genreIds: nil, adult: nil, popularity: nil),
            TMDBMovie(id: 30, title: "Blade Runner 2049 Duplicate", overview: nil, posterPath: "/dup.jpg", backdropPath: nil, releaseDate: "2017-10-04", voteAverage: 8.0, genreIds: nil, adult: nil, popularity: nil),
            TMDBMovie(id: 40, title: "Arrival", overview: nil, posterPath: "/arrival.jpg", backdropPath: nil, releaseDate: "2016-11-10", voteAverage: 7.9, genreIds: nil, adult: nil, popularity: nil),
            TMDBMovie(id: 50, title: "Ex Machina", overview: nil, posterPath: "/ex.jpg", backdropPath: nil, releaseDate: "2015-01-21", voteAverage: 7.7, genreIds: nil, adult: nil, popularity: nil)
        ]

        let filtered = TMDBService.filterRecommendedMovies(candidates, excludingMovieId: 10, limit: 2)
        XCTAssertEqual(filtered.map(\.id), [30, 40])
    }
}
