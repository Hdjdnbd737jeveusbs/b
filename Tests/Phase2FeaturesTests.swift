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

        let sourceCredentialStore = InMemoryAuraCredentialStorage()
        let settings = AppSettings()
        settings.aioStreamsUrl = "https://stremio.example/manifest.json"
        settings.subtitleLanguage = "ar"
        settings.homeHeroStyle = "compact"
        settings.preferredArtworkLanguage = "ar"
        try AuraKeychainStore.saveCredentials(
            AuraStoredCredentials(tmdbApiKey: "test-tmdb-key"),
            clearing: settings,
            store: sourceCredentialStore
        )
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

        // 1. Default export MUST redact sensitive API keys and addon manifest URLs.
        let redactedData = try AuraBackupService.exportJSONData(
            context: sourceContext,
            defaults: isolatedDefaults,
            credentialStore: sourceCredentialStore
        )
        let decodedRedacted = try AuraBackupService.decodeAndValidate(redactedData)
        XCTAssertEqual(decodedRedacted.schemaVersion, AuraBackupSnapshot.currentSchemaVersion)
        XCTAssertEqual(decodedRedacted.settings?.tmdbApiKey, "")
        XCTAssertEqual(decodedRedacted.settings?.aioStreamsUrl, "")
        XCTAssertTrue(decodedRedacted.installedAddons.isEmpty)
        XCTAssertEqual(decodedRedacted.settings?.preferredArtworkLanguage, "ar")
        XCTAssertEqual(decodedRedacted.homeCatalogLayout, [customRow])

        // 2. Explicit credential-included export round-trips secrets via Keychain without storing plaintext in SwiftData.
        let exportedData = try AuraBackupService.exportJSONData(
            context: sourceContext,
            defaults: isolatedDefaults,
            includeCredentials: true,
            credentialStore: sourceCredentialStore
        )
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

        // Restore into a completely separate clean destination container, UserDefaults suite & credential store
        let destSuite = "com.auratv.tests.phase2.dest.\(UUID().uuidString)"
        let destDefaults = UserDefaults(suiteName: destSuite)!
        destDefaults.removePersistentDomain(forName: destSuite)
        defer { destDefaults.removePersistentDomain(forName: destSuite) }

        let destConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let destContainer = try ModelContainer(for: schema, configurations: [destConfig])
        let destContext = destContainer.mainContext
        let destCredentialStore = InMemoryAuraCredentialStorage()

        let summary = try AuraBackupService.restoreSnapshot(
            decoded,
            context: destContext,
            defaults: destDefaults,
            syncRuntimeSingletons: false,
            credentialStore: destCredentialStore
        )

        XCTAssertEqual(summary.historyCount, 1)
        XCTAssertEqual(summary.watchlistCount, 1)
        XCTAssertEqual(summary.artworkCount, 1)
        XCTAssertEqual(summary.addonCount, 1)
        XCTAssertEqual(summary.layoutRowCount, 1)

        let restoredSettings = try destContext.fetch(FetchDescriptor<AppSettings>())
        XCTAssertEqual(restoredSettings.first?.tmdbApiKey, "", "Plaintext SwiftData tmdbApiKey must stay empty after Keychain restore")
        XCTAssertEqual(destCredentialStore.string(for: .tmdbApiKey), "test-tmdb-key")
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
        let excludingCollection = TMDBService.filterRecommendedMovies(
            candidates, excludingMovieId: 10, excludingCollectionIDs: [30], limit: 2
        )
        XCTAssertEqual(excludingCollection.map(\.id), [40, 50])
    }
}

// MARK: - SEC-01 Open Source Release Readiness Regression Tests

final class SEC01SecurityReadinessTests: XCTestCase {

    private final class MutableClock: @unchecked Sendable {
        private var current: Date
        init(_ start: Date) { self.current = start }
        func now() -> Date { current }
        func advance(by seconds: TimeInterval) { current = current.addingTimeInterval(seconds) }
    }

    @MainActor
    private func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([
            AppSettings.self,
            WatchHistory.self,
            WatchlistItem.self,
            CustomArtwork.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [config])
    }

    private func makeIsolatedDefaults() -> (suite: String, defaults: UserDefaults) {
        let suite = "com.auratv.tests.sec01.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (suite, defaults)
    }

    private func extractSessionCookie(from setCookieHeader: String?) -> String? {
        guard let setCookieHeader else { return nil }
        return setCookieHeader.split(separator: ";").first.map(String.init)
    }

    // MARK: 1. Missing TMDB Credentials & Log Redaction

    func testMissingTMDBCredentialsFailGracefullyWithoutCrashAndRedactSecrets() async {
        let originalKey = TMDBService.shared.apiKey
        defer { TMDBService.shared.apiKey = originalKey }

        TMDBService.shared.apiKey = "   "
        XCTAssertEqual(TMDBService.shared.apiKey, "")

        do {
            _ = try await TMDBService.shared.fetchTrendingMovies(page: 1)
            XCTFail("Expected TMDBError.missingAPIKey when API key is unset")
        } catch TMDBError.missingAPIKey {
            // Expected
        } catch {
            XCTFail("Expected TMDBError.missingAPIKey, got \(error)")
        }

        do {
            _ = try await TMDBService.shared.fetchSimilarMovies(id: 550)
            XCTFail("Expected TMDBError.missingAPIKey for fetchSimilarMovies")
        } catch TMDBError.missingAPIKey {
            // Expected without redundant fallback calls
        } catch {
            XCTFail("Expected TMDBError.missingAPIKey, got \(error)")
        }

        let leakedMessage = "Request failed for https://api.themoviedb.org/3/movie/550?api_key=secret12345&page=1"
        let redacted = TMDBService.redactSecrets(in: leakedMessage)
        XCTAssertFalse(redacted.contains("secret12345"))
        XCTAssertTrue(redacted.contains("api_key=<redacted>"))
    }

    // MARK: 2. Keychain Migration, Safe Backup Redaction & HTTPS URL Enforcement
    private struct FailingStore: AuraCredentialStorage {
        func string(for key: AuraCredentialKey) -> String? {
            key == .mdblistApiKey ? "authoritative" : nil
        }
        func set(_ value: String, for key: AuraCredentialKey) -> Bool { false }
        func remove(for key: AuraCredentialKey) -> Bool { false }
    }

    @MainActor
    func testCredentialFailuresPreserveLegacyAndThrowOnSaveAndRestore() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let (suite, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(tmdbApiKey: "legacy", mdblistApiKey: "obsolete")
        context.insert(settings)
        try context.save()
        let store = FailingStore()
        XCTAssertTrue(AuraKeychainStore.migrateLegacyCredentials(from: settings, store: store))
        XCTAssertEqual(settings.mdblistApiKey, "")
        XCTAssertFalse(AuraKeychainStore.migrateLegacyCredentials(from: settings, store: store))
        XCTAssertEqual(settings.tmdbApiKey, "legacy")
        XCTAssertThrowsError(try AuraKeychainStore.saveCredentials(
            AuraStoredCredentials(tmdbApiKey: "replacement"), clearing: settings, store: store
        ))
        XCTAssertEqual(settings.tmdbApiKey, "legacy")
        let full = AuraBackupService.createSnapshot(
            context: context, defaults: defaults, includeCredentials: true, credentialStore: store
        )
        XCTAssertThrowsError(try AuraBackupService.restoreSnapshot(
            full, context: context, defaults: defaults, syncRuntimeSingletons: false, credentialStore: store
        ))
        let redacted = AuraBackupService.createSnapshot(context: context, defaults: defaults)
        _ = try AuraBackupService.restoreSnapshot(
            redacted, context: context, defaults: defaults, syncRuntimeSingletons: false, credentialStore: store
        )
        XCTAssertEqual(settings.tmdbApiKey, "legacy")
    }

    @MainActor
    func testRestoreApprovalRequiresExactBodyCurrentSessionAndFreshNonce() async throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let (suite, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(subtitleLanguage: "ar")
        context.insert(settings)
        try context.save()
        let body = try AuraBackupService.exportJSONData(context: context, defaults: defaults) + Data([0x20])
        settings.subtitleLanguage = "en"
        try context.save()
        let other = Data(body.dropLast()) + Data([0x0A])
        let server = LocalConfigServer()
        let clock = MutableClock(Date())
        let code = server.startForTesting(context: context, defaults: defaults, now: { clock.now() })
        let headers = ["host": "127.0.0.1:8089", "origin": "http://127.0.0.1:8089"]
        let pair = LocalConfigHTTPRequest(
            method: "POST", path: "/pair", headers: headers, body: Data("pairing_code=\(code)".utf8)
        )
        var session = await server.handleHTTPRequest(pair)
        @MainActor
        func restore(_ data: Data, after response: LocalConfigHTTPResponse) async throws -> LocalConfigHTTPResponse {
            var fields = headers
            fields["cookie"] = try XCTUnwrap(extractSessionCookie(from: session.headers["Set-Cookie"]))
            fields["x-auratv-nonce"] = try XCTUnwrap(response.headers["X-AuraTV-Next-Nonce"])
            return await server.handleHTTPRequest(
                LocalConfigHTTPRequest(method: "POST", path: "/restore", headers: fields, body: data)
            )
        }

        let prompt = try await restore(other, after: session)
        XCTAssertEqual(prompt.status, 403)
        server.approvePendingAction(id: try XCTUnwrap(server.pendingApproval?.id))
        let substituted = try await restore(body, after: prompt)
        XCTAssertEqual(substituted.status, 403)
        server.approvePendingAction(id: try XCTUnwrap(server.pendingApproval?.id))
        session = await server.handleHTTPRequest(pair)
        let replaced = try await restore(body, after: session)
        XCTAssertEqual(replaced.status, 403)
        server.approvePendingAction(id: try XCTUnwrap(server.pendingApproval?.id))
        clock.advance(by: LocalConfigServer.approvalLifetimeSeconds + 1)
        let expired = try await restore(body, after: replaced)
        XCTAssertEqual(expired.status, 403)
        XCTAssertEqual(settings.subtitleLanguage, "en")
        XCTAssertEqual(server.savedSubmissionsCount, 0)
        server.approvePendingAction(id: try XCTUnwrap(server.pendingApproval?.id))
        let accepted = try await restore(body, after: expired)
        XCTAssertEqual(accepted.status, 200)
        XCTAssertEqual(settings.subtitleLanguage, "ar")
        let replay = try await restore(body, after: expired)
        XCTAssertEqual(replay.status, 403)
        let reused = try await restore(body, after: accepted)
        XCTAssertEqual(reused.status, 403)
        XCTAssertEqual(server.savedSubmissionsCount, 1)
    }


    @MainActor
    func testLegacySwiftDataCredentialsMigrateToKeychainAndStayRedactedInBackups() async throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let (suite, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = InMemoryAuraCredentialStorage()
        let legacySettings = AppSettings(
            tmdbApiKey: "legacy-tmdb",
            mdblistApiKey: "legacy-mdblist",
            subdlApiKey: "legacy-subdl",
            openSubtitlesApiKey: "legacy-opensub",
            subtitleFontName: "The Year of The Camel",
            aiTranslationApiKey: "legacy-ai"
        )
        context.insert(legacySettings)
        try context.save()

        let migrated = AuraKeychainStore.migrateLegacyCredentials(from: legacySettings, store: store)
        XCTAssertTrue(migrated)
        XCTAssertEqual(legacySettings.tmdbApiKey, "")
        XCTAssertEqual(legacySettings.mdblistApiKey, "")
        XCTAssertEqual(legacySettings.subdlApiKey, "")
        XCTAssertEqual(legacySettings.openSubtitlesApiKey, "")
        XCTAssertEqual(legacySettings.aiTranslationApiKey, "")

        let loaded = AuraKeychainStore.loadCredentials(for: legacySettings, store: store)
        XCTAssertEqual(loaded.tmdbApiKey, "legacy-tmdb")
        XCTAssertEqual(loaded.mdblistApiKey, "legacy-mdblist")
        XCTAssertEqual(loaded.subdlApiKey, "legacy-subdl")
        XCTAssertEqual(loaded.openSubtitlesApiKey, "legacy-opensub")
        XCTAssertEqual(loaded.aiTranslationApiKey, "legacy-ai")

        // Default export must not leak any Keychain credential.
        let exported = try AuraBackupService.exportJSONData(
            context: context,
            defaults: defaults,
            credentialStore: store
        )
        let exportedString = String(decoding: exported, as: UTF8.self)
        XCTAssertFalse(exportedString.contains("legacy-tmdb"))
        XCTAssertFalse(exportedString.contains("legacy-mdblist"))
        XCTAssertFalse(exportedString.contains("legacy-subdl"))
        XCTAssertFalse(exportedString.contains("legacy-opensub"))
        XCTAssertFalse(exportedString.contains("legacy-ai"))

        // Restoring a redacted backup must preserve existing Keychain credentials and normalize retired fonts.
        let decoded = try AuraBackupService.decodeAndValidate(exported)
        XCTAssertEqual(decoded.settings?.subtitleFontName, "IBM Plex Sans Arabic")
        try AuraBackupService.restoreSnapshot(
            decoded,
            context: context,
            defaults: defaults,
            syncRuntimeSingletons: false,
            credentialStore: store
        )
        XCTAssertEqual(store.string(for: .tmdbApiKey), "legacy-tmdb")
        XCTAssertEqual(legacySettings.subtitleFontName, "IBM Plex Sans Arabic")

        // Remote backup restore URL must reject plaintext http:// URLs.
        do {
            _ = try await AuraBackupService.restoreFromBackupURL(
                "http://example.com/auratv-backup.json",
                context: context,
                defaults: defaults
            )
            XCTFail("Expected invalidBackupURL for plaintext http:// backup URL")
        } catch AuraBackupError.invalidBackupURL {
            // Expected
        }
    }

    // MARK: 3. LocalConfigServer Authentication, Lockout, Expiration & Shutdown

    @MainActor
    func testLocalConfigServerEnforcesPairingLockoutExpirationAndShutdown() async throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let (suite, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let clock = MutableClock(Date(timeIntervalSince1970: 1_760_000_000))
        let server = LocalConfigServer()
        let code = server.startForTesting(context: context, defaults: defaults, now: { clock.now() })
        XCTAssertEqual(code.count, 8)

        let baseHeaders = [
            "host": "127.0.0.1:8089",
            "origin": "http://127.0.0.1:8089",
            "content-type": "application/x-www-form-urlencoded"
        ]

        // Unauthenticated protected requests must fail closed.
        let unauthBackup = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(method: "POST", path: "/backup/download", headers: baseHeaders, body: Data())
        )
        XCTAssertEqual(unauthBackup.status, 401)

        let unauthRestore = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(method: "POST", path: "/restore", headers: baseHeaders, body: Data("{}".utf8))
        )
        XCTAssertEqual(unauthRestore.status, 401)

        let unauthSave = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(method: "POST", path: "/save", headers: baseHeaders, body: Data("tmdb_key=abc".utf8))
        )
        XCTAssertEqual(unauthSave.status, 401)

        // Pairing page HTML must never leak the pairing code.
        let rootPage = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(method: "GET", path: "/", headers: ["host": "127.0.0.1:8089"], body: Data())
        )
        XCTAssertEqual(rootPage.status, 200)
        XCTAssertFalse(String(decoding: rootPage.body, as: UTF8.self).contains(code))

        // Five invalid attempts must lock out pairing (429).
        for attempt in 1...LocalConfigServer.maxFailedPairAttempts {
            let badPair = await server.handleHTTPRequest(
                LocalConfigHTTPRequest(
                    method: "POST",
                    path: "/pair",
                    headers: baseHeaders,
                    body: Data("pairing_code=00000000".utf8)
                )
            )
            XCTAssertEqual(badPair.status, attempt < LocalConfigServer.maxFailedPairAttempts ? 401 : 429)
        }
        XCTAssertTrue(server.isLockedOut)

        // Even the correct code is rejected while locked out.
        let blockedCorrect = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(
                method: "POST",
                path: "/pair",
                headers: baseHeaders,
                body: Data("pairing_code=\(code)".utf8)
            )
        )
        XCTAssertEqual(blockedCorrect.status, 429)

        // Rotating the pairing code clears lockout and issues a fresh session.
        let freshCode = server.startForTesting(context: context, defaults: defaults, now: { clock.now() })
        let pairResp = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(
                method: "POST",
                path: "/pair",
                headers: baseHeaders,
                body: Data("pairing_code=\(freshCode)".utf8)
            )
        )
        XCTAssertEqual(pairResp.status, 200)
        let sessionCookie = try XCTUnwrap(extractSessionCookie(from: pairResp.headers["Set-Cookie"]))

        // Advance clock past TTL -> session expires cleanly.
        clock.advance(by: LocalConfigServer.sessionLifetimeSeconds + 1)
        let expiredResp = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(
                method: "POST",
                path: "/backup/download",
                headers: [
                    "host": "127.0.0.1:8089",
                    "origin": "http://127.0.0.1:8089",
                    "cookie": sessionCookie
                ],
                body: Data()
            )
        )
        XCTAssertEqual(expiredResp.status, 401)
        XCTAssertFalse(server.isPaired)

        // Explicit shutdown invalidates server immediately.
        server.stop()
        XCTAssertFalse(server.isRunning)
        XCTAssertNil(server.pairingCodeDisplay)
        let stoppedResp = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(method: "GET", path: "/", headers: ["host": "127.0.0.1:8089"], body: Data())
        )
        XCTAssertEqual(stoppedResp.status, 503)
    }

    // MARK: 4. Replay Protection, Explicit TV Approval, Plaintext Credential Blocking & Origin/Method Validation

    @MainActor
    func testLocalConfigServerEnforcesReplayProtectionTVApprovalOriginAndNoPlaintextSecrets() async throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext
        let (suite, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = AppSettings(subtitleLanguage: "ar", homeHeroStyle: "compact")
        context.insert(settings)
        try context.save()

        let clock = MutableClock(Date(timeIntervalSince1970: 1_760_000_000))
        let server = LocalConfigServer()
        let code = server.startForTesting(context: context, defaults: defaults, now: { clock.now() })

        // Pair cleanly.
        let pairResp = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(
                method: "POST",
                path: "/pair",
                headers: [
                    "host": "127.0.0.1:8089",
                    "origin": "http://127.0.0.1:8089",
                    "content-type": "application/x-www-form-urlencoded"
                ],
                body: Data("pairing_code=\(code)".utf8)
            )
        )
        XCTAssertEqual(pairResp.status, 200)
        let cookie = try XCTUnwrap(extractSessionCookie(from: pairResp.headers["Set-Cookie"]))
        var nonce = try XCTUnwrap(pairResp.headers["X-AuraTV-Next-Nonce"])

        // Plaintext HTTP credential submission (/save) is explicitly forbidden even when authenticated.
        let saveResp = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(
                method: "POST",
                path: "/save",
                headers: [
                    "host": "127.0.0.1:8089",
                    "origin": "http://127.0.0.1:8089",
                    "cookie": cookie,
                    "x-auratv-nonce": nonce
                ],
                body: Data("tmdb_key=plaintext-secret".utf8)
            )
        )
        XCTAssertEqual(saveResp.status, 403)

        // Cross-origin POST, wrong Host header, and wrong HTTP methods are rejected.
        let crossOrigin = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(
                method: "POST",
                path: "/backup/download",
                headers: [
                    "host": "127.0.0.1:8089",
                    "origin": "https://attacker.example",
                    "cookie": cookie,
                    "x-auratv-nonce": nonce
                ],
                body: Data()
            )
        )
        XCTAssertEqual(crossOrigin.status, 403)

        let badHost = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(
                method: "GET",
                path: "/",
                headers: ["host": "evil.rebind.example:8089"],
                body: Data()
            )
        )
        XCTAssertEqual(badHost.status, 403)

        let legacyGetBackup = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(
                method: "GET",
                path: "/backup.json",
                headers: ["host": "127.0.0.1:8089", "cookie": cookie],
                body: Data()
            )
        )
        XCTAssertEqual(legacyGetBackup.status, 405)

        let wrongMethodRestore = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(
                method: "GET",
                path: "/restore",
                headers: ["host": "127.0.0.1:8089", "cookie": cookie],
                body: Data()
            )
        )
        XCTAssertEqual(wrongMethodRestore.status, 405)

        // Authenticated backup download requires explicit TV approval first.
        let firstDownloadAttempt = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(
                method: "POST",
                path: "/backup/download",
                headers: [
                    "host": "127.0.0.1:8089",
                    "origin": "http://127.0.0.1:8089",
                    "cookie": cookie,
                    "x-auratv-nonce": nonce
                ],
                body: Data()
            )
        )
        XCTAssertEqual(firstDownloadAttempt.status, 403)
        XCTAssertEqual(server.pendingApproval?.action, .backupExport)

        // Replaying the consumed nonce MUST fail with 403 even after approval.
        server.approvePendingAction(id: try XCTUnwrap(server.pendingApproval?.id))
        let replayAttempt = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(
                method: "POST",
                path: "/backup/download",
                headers: [
                    "host": "127.0.0.1:8089",
                    "origin": "http://127.0.0.1:8089",
                    "cookie": cookie,
                    "x-auratv-nonce": nonce
                ],
                body: Data()
            )
        )
        XCTAssertEqual(replayAttempt.status, 403)

        // Using the fresh nonce succeeds once and returns a credential-redacted JSON snapshot.
        nonce = try XCTUnwrap(firstDownloadAttempt.headers["X-AuraTV-Next-Nonce"])
        let approvedDownload = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(
                method: "POST",
                path: "/backup/download",
                headers: [
                    "host": "127.0.0.1:8089",
                    "origin": "http://127.0.0.1:8089",
                    "cookie": cookie,
                    "x-auratv-nonce": nonce
                ],
                body: Data()
            )
        )
        XCTAssertEqual(approvedDownload.status, 200)
        let downloadedSnapshot = try AuraBackupService.decodeAndValidate(approvedDownload.body)
        XCTAssertEqual(downloadedSnapshot.settings?.tmdbApiKey, "")
        XCTAssertEqual(downloadedSnapshot.settings?.homeHeroStyle, "compact")

        // Single-use TV approval was consumed; a second download requires approval again.
        nonce = try XCTUnwrap(approvedDownload.headers["X-AuraTV-Next-Nonce"])
        let secondDownload = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(
                method: "POST",
                path: "/backup/download",
                headers: [
                    "host": "127.0.0.1:8089",
                    "origin": "http://127.0.0.1:8089",
                    "cookie": cookie,
                    "x-auratv-nonce": nonce
                ],
                body: Data()
            )
        )
        XCTAssertEqual(secondDownload.status, 403)

        // Restore over plaintext HTTP rejects any payload containing embedded API keys.
        var secretSnapshot = downloadedSnapshot
        if var s = secretSnapshot.settings {
            s.tmdbApiKey = "forbidden-plaintext-key"
            secretSnapshot = AuraBackupSnapshot(
                schemaVersion: secretSnapshot.schemaVersion,
                exportedAt: secretSnapshot.exportedAt,
                appVersion: secretSnapshot.appVersion,
                settings: s,
                watchHistory: secretSnapshot.watchHistory,
                watchlist: secretSnapshot.watchlist,
                customArtwork: secretSnapshot.customArtwork,
                installedAddons: secretSnapshot.installedAddons,
                hasManagedAddons: secretSnapshot.hasManagedAddons,
                homeCatalogLayout: secretSnapshot.homeCatalogLayout,
                subtitleSyncOffsets: secretSnapshot.subtitleSyncOffsets,
                globalPreferredAudioLanguage: secretSnapshot.globalPreferredAudioLanguage,
                recentSearches: secretSnapshot.recentSearches,
                watchedEpisodesBySeries: secretSnapshot.watchedEpisodesBySeries,
                seriesPreferencesBySeries: secretSnapshot.seriesPreferencesBySeries
            )
        }
        let secretPayload = try AuraBackupService.encodeSnapshot(secretSnapshot)
        nonce = try XCTUnwrap(secondDownload.headers["X-AuraTV-Next-Nonce"])
        let restorePrompt = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(
                method: "POST",
                path: "/restore",
                headers: [
                    "host": "127.0.0.1:8089",
                    "origin": "http://127.0.0.1:8089",
                    "cookie": cookie,
                    "x-auratv-nonce": nonce
                ],
                body: secretPayload
            )
        )
        XCTAssertEqual(restorePrompt.status, 403)
        XCTAssertEqual(server.pendingApproval?.action, .backupRestore)
        server.approvePendingAction(id: try XCTUnwrap(server.pendingApproval?.id))

        nonce = try XCTUnwrap(restorePrompt.headers["X-AuraTV-Next-Nonce"])
        let rejectedSecretRestore = await server.handleHTTPRequest(
            LocalConfigHTTPRequest(
                method: "POST",
                path: "/restore",
                headers: [
                    "host": "127.0.0.1:8089",
                    "origin": "http://127.0.0.1:8089",
                    "cookie": cookie,
                    "x-auratv-nonce": nonce
                ],
                body: secretPayload
            )
        )
        XCTAssertEqual(rejectedSecretRestore.status, 400)
    }

    // MARK: 5. Bounded HTTP Parser (Oversized & Malformed Requests)

    func testRawHTTPParserRejectsOversizedHeadersBodiesAndMalformedRequests() {
        let hugeHeader = Data(("GET / HTTP/1.1\r\nX-Pad: " + String(repeating: "a", count: 9000) + "\r\n\r\n").utf8)
        if case .headerTooLarge = LocalConfigServer.parseRawHTTPRequest(hugeHeader, isEOF: true) {
            // Expected
        } else {
            XCTFail("Expected .headerTooLarge")
        }

        let hugeBodyHeader = Data("POST /restore HTTP/1.1\r\nHost: 127.0.0.1:8089\r\nContent-Length: 99999999\r\n\r\n".utf8)
        if case .payloadTooLarge = LocalConfigServer.parseRawHTTPRequest(hugeBodyHeader, isEOF: false) {
            // Expected
        } else {
            XCTFail("Expected .payloadTooLarge")
        }

        let duplicateCL = Data("POST /pair HTTP/1.1\r\nHost: 127.0.0.1:8089\r\nContent-Length: 4\r\nContent-Length: 4\r\n\r\ntest".utf8)
        if case .malformed = LocalConfigServer.parseRawHTTPRequest(duplicateCL, isEOF: true) {
            // Expected
        } else {
            XCTFail("Expected .malformed for duplicate Content-Length")
        }

        let chunked = Data("POST /pair HTTP/1.1\r\nHost: 127.0.0.1:8089\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n".utf8)
        if case .malformed = LocalConfigServer.parseRawHTTPRequest(chunked, isEOF: true) {
            // Expected
        } else {
            XCTFail("Expected .malformed for Transfer-Encoding: chunked")
        }
    }

    // MARK: 6. Bundled Arabic Font Compliance & Legacy Fallback

    func testRetiredPersonalUseFontRemovedAndMigratesSafelyToIBMPlexSansArabic() throws {
        XCTAssertEqual(SubtitleStyle.defaultFontName, "IBM Plex Sans Arabic")
        XCTAssertEqual(SubtitleStyle().fontName, "IBM Plex Sans Arabic")
        XCTAssertEqual(SubtitleStyle.normalizedFontName("The Year of The Camel"), "IBM Plex Sans Arabic")
        XCTAssertEqual(SubtitleStyle.normalizedFontName("TheYearofTheCamel-Medium"), "IBM Plex Sans Arabic")
        XCTAssertEqual(SubtitleStyle.normalizedFontName(""), "IBM Plex Sans Arabic")

        let legacyJSON = Data(#"{"fontName":"The Year of The Camel","fontSize":58}"#.utf8)
        let decodedStyle = try JSONDecoder().decode(SubtitleStyle.self, from: legacyJSON)
        XCTAssertEqual(decodedStyle.fontName, "IBM Plex Sans Arabic")

        let fonts = SubtitleProcessor.availableFonts
        XCTAssertFalse(fonts.contains("The Year of The Camel"))
        XCTAssertTrue(fonts.contains("IBM Plex Sans Arabic"))
        XCTAssertTrue(fonts.contains("Tajawal"))

        let appFonts = Bundle.main.infoDictionary?["UIAppFonts"] as? [String] ?? []
        XCTAssertFalse(appFonts.contains { $0.localizedCaseInsensitiveContains("TheYearofTheCamel") })
        XCTAssertTrue(appFonts.contains("IBMPlexSansArabic-Medium.ttf"))
        XCTAssertTrue(appFonts.contains("Tajawal-Medium.ttf"))

        let licenseURL = try XCTUnwrap(Bundle.main.url(forResource: "THIRD_PARTY_FONT_LICENSES", withExtension: "txt"))
        let licenseText = try String(contentsOf: licenseURL, encoding: .utf8)
        XCTAssertTrue(licenseText.contains("SIL OPEN FONT LICENSE Version 1.1"))
        XCTAssertTrue(licenseText.contains("IBM Plex Sans Arabic"))
        XCTAssertTrue(licenseText.contains("Tajawal"))
    }
}
