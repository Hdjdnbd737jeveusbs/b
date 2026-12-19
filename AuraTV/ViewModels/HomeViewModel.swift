import Foundation
import SwiftData
import Observation
import os

@Observable
@MainActor
final class HomeViewModel {

    // MARK: - Published State

    var spotlightItems: [TMDBMovie] = []
    var spotlightLogos: [Int: String] = [:]
    var spotlightRuntimes: [Int: Int] = [:]
    var spotlightCertifications: [Int: String] = [:]
    var spotlightRatings: [Int: Double] = [:]
    var rowLogos: [String: String] = [:]

    var continueWatching: [WatchHistory] = []
    var trendingMovies: [TMDBMovie] = []
    var trendingSeries: [TMDBSeries] = []
    var addonCatalogs: [LoadedAddonCatalog] = []

    var watchedMovieIds: Set<Int> = []
    var watchedSeriesIds: Set<Int> = []
    var newEpisodeSeriesIds: Set<Int> = []

    var isLoading: Bool = false
    var error: String?

    // MARK: - Dependencies

    private let service = TMDBService.shared
    private let imageCache: AuraImageCache
    private var startedPrefetchRequests: [AuraArtworkRequest] = []
    private var activeLoadTask: Task<Void, Never>?
    private var newEpisodeCheckTask: Task<Void, Never>?
    private var snapshotSaveTask: Task<Void, Never>?
    private var topShelfSaveTask: Task<Void, Never>?
    private var cachedSnapshotMovies: [TMDBMovie] = []
    private var cachedSnapshotSeries: [TMDBSeries] = []
    private var lastNewEpisodeCheckDate: Date = .distantPast
    private var didHydrateSnapshot: Bool = false
    private var lastLiveRefreshDate: Date = .distantPast
    private static let logger = Logger(subsystem: "com.auratv.AuraTV", category: "Home")

    var hasAnyHomeContent: Bool {
        !spotlightItems.isEmpty
            || !trendingMovies.isEmpty
            || !trendingSeries.isEmpty
            || !addonCatalogs.isEmpty
            || !continueWatching.isEmpty
    }

    init(
        hydrateFromDiskSnapshot: Bool = true,
        imageCache: AuraImageCache? = nil
    ) {
        self.imageCache = imageCache ?? .shared
        if hydrateFromDiskSnapshot {
            hydrateFromDiskSnapshotIfNeeded()
        }
    }

    func hydrateFromDiskSnapshotIfNeeded(
        layoutRows: [HomeCatalogRowConfig]? = nil,
        cachesDirectory: URL? = nil,
        defaults: UserDefaults = .standard,
        force: Bool = false
    ) {
        guard force || !didHydrateSnapshot else { return }
        didHydrateSnapshot = true
        guard let snapshot = AuraHomeSnapshotStore.load(cachesDirectory: cachesDirectory) else { return }

        let resolvedRows: [HomeCatalogRowConfig] = {
            if let layoutRows { return layoutRows }
            let saved = HomeCatalogRowConfig.load(from: defaults)
            let addonDescs = snapshot.addonCatalogs.map {
                HomeCatalogRowDescriptor(
                    id: $0.homeConfigID,
                    kind: .addon,
                    defaultTitle: $0.catalogName,
                    addonName: $0.addonName,
                    mediaType: $0.mediaType
                )
            }
            return HomeCatalogRowConfig.reconcile(
                saved: saved,
                available: HomeCatalogRowConfig.builtInDescriptors + addonDescs
            )
        }()

        let hydrated = snapshot.hydratedContent(for: resolvedRows)
        if !snapshot.trendingMovies.isEmpty { cachedSnapshotMovies = snapshot.trendingMovies }
        if !snapshot.trendingSeries.isEmpty { cachedSnapshotSeries = snapshot.trendingSeries }
        if spotlightItems.isEmpty { spotlightItems = snapshot.spotlightItems }
        if spotlightLogos.isEmpty { spotlightLogos = snapshot.spotlightLogos }
        if spotlightRuntimes.isEmpty { spotlightRuntimes = snapshot.spotlightRuntimes }
        if spotlightCertifications.isEmpty { spotlightCertifications = snapshot.spotlightCertifications }
        if spotlightRatings.isEmpty { spotlightRatings = snapshot.spotlightRatings }
        if rowLogos.isEmpty { rowLogos = snapshot.rowLogos }
        if trendingMovies.isEmpty { trendingMovies = hydrated.trendingMovies }
        if trendingSeries.isEmpty { trendingSeries = hydrated.trendingSeries }
        if addonCatalogs.isEmpty { addonCatalogs = hydrated.addonCatalogs }
    }

    @MainActor
    func pruneHiddenBuiltInRows(showTVShows: Bool, showMovies: Bool) {
        if !showTVShows && !trendingSeries.isEmpty {
            trendingSeries = []
        }
        if !showMovies && !trendingMovies.isEmpty {
            trendingMovies = []
        }
    }

    @MainActor
    private func persistHomeSnapshot() {
        guard hasAnyHomeContent else { return }
        if !trendingMovies.isEmpty { cachedSnapshotMovies = trendingMovies }
        if !trendingSeries.isEmpty { cachedSnapshotSeries = trendingSeries }
        let savedMovies = trendingMovies.isEmpty ? cachedSnapshotMovies : trendingMovies
        let savedSeries = trendingSeries.isEmpty ? cachedSnapshotSeries : trendingSeries
        let snapshot = AuraHomeSnapshot(
            spotlightItems: spotlightItems,
            spotlightLogos: spotlightLogos,
            spotlightRuntimes: spotlightRuntimes,
            spotlightCertifications: spotlightCertifications,
            spotlightRatings: spotlightRatings,
            rowLogos: rowLogos,
            trendingMovies: savedMovies,
            trendingSeries: savedSeries,
            addonCatalogs: addonCatalogs
        )
        let previousSave = snapshotSaveTask
        snapshotSaveTask = Task.detached(priority: .utility) {
            _ = await previousSave?.value
            AuraHomeSnapshotStore.save(snapshot)
        }
    }

    // MARK: - Load All

    @MainActor
    func loadAll(context: ModelContext, force: Bool = false) async {
        let savedRows = HomeCatalogRowConfig.reconcile(
            saved: HomeCatalogRowConfig.load(from: .standard),
            available: HomeCatalogRowConfig.builtInDescriptors
        )
        let showTVShows = HomeCatalogRowConfig.isBuiltInRowVisible(HomeCatalogRowConfig.tvShowsID, in: savedRows)
        let showMovies = HomeCatalogRowConfig.isBuiltInRowVisible(HomeCatalogRowConfig.moviesID, in: savedRows)

        hydrateFromDiskSnapshotIfNeeded(layoutRows: savedRows)
        loadContinueWatching(context: context)
        loadWatchedState(context: context)

        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-previewCatalogSeed"), !force, hasAnyHomeContent {
            return
        }
        #endif

        let recentlyRefreshed = Date().timeIntervalSince(lastLiveRefreshDate) < 300
        let needsTVData = showTVShows && trendingSeries.isEmpty
        let needsMoviesData = showMovies && trendingMovies.isEmpty
        if !force && !needsTVData && !needsMoviesData && hasAnyHomeContent && recentlyRefreshed {
            await refreshAddonCatalogs(force: false)
            await checkNewEpisodesForTrackedSeriesIfNeeded(context: context, force: false)
            return
        }

        if let activeLoadTask {
            await activeLoadTask.value
            return
        }

        // Only show loading spinner when zero cached content exists on disk
        isLoading = !hasAnyHomeContent
        error = nil

        // Run inside an unstructured Task so SwiftUI .task cancellation
        // (e.g. during TabView / NavigationStack layout updates) does not cancel
        // the in-flight TMDB requests with NSURLErrorCancelled (-999).
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.isLoading = false
                self.activeLoadTask = nil
            }

            Self.logger.notice("Fetching TMDB trending movies and series...")
            let addonCatalogTask = Task { @MainActor [weak self] in
                await self?.refreshAddonCatalogs(force: force, persistAfterUpdate: false)
            }

            do {
                let (movies, series) = try await Self.fetchTrendingPair(service: self.service)
                try Task.checkCancellation()

                self.cachedSnapshotMovies = movies.results
                self.cachedSnapshotSeries = series.results

                let currentRows = HomeCatalogRowConfig.reconcile(
                    saved: HomeCatalogRowConfig.load(from: .standard),
                    available: HomeCatalogRowConfig.builtInDescriptors
                )
                let currentShowTV = HomeCatalogRowConfig.isBuiltInRowVisible(HomeCatalogRowConfig.tvShowsID, in: currentRows)
                let currentShowMovies = HomeCatalogRowConfig.isBuiltInRowVisible(HomeCatalogRowConfig.moviesID, in: currentRows)

                if currentShowMovies {
                    if self.trendingMovies != movies.results {
                        self.trendingMovies = movies.results
                    }
                } else if !self.trendingMovies.isEmpty {
                    self.trendingMovies = []
                }

                if currentShowTV {
                    if self.trendingSeries != series.results {
                        self.trendingSeries = series.results
                    }
                } else if !self.trendingSeries.isEmpty {
                    self.trendingSeries = []
                }

                // Top 6 trending movies for the hero carousel
                let topSix = Array(movies.results.prefix(6))
                if self.spotlightItems != topSix {
                    self.spotlightItems = topSix
                }

                self.lastLiveRefreshDate = Date()
                self.prefetchHomeImages()
                self.syncTopShelfSnapshot()

                Self.logger.notice("Loaded \(movies.results.count) trending movies and \(series.results.count) trending series")

                let cwSlice = Array(self.continueWatching.prefix(12))
                let cwMovieIds = Set(cwSlice.filter { $0.mediaType != "series" }.map(\.tmdbId))
                let cwSeriesIds = Set(cwSlice.filter { $0.mediaType == "series" }.map(\.tmdbId))
                let moviesForLogos = currentShowMovies ? Array(movies.results.prefix(10)) : []
                let seriesForLogos = currentShowTV ? Array(series.results.prefix(10)) : []

                // Structured task group replaces nested @MainActor async let to avoid task slab dealloc crashes.
                await withTaskGroup(of: Void.self) { group in
                    group.addTask { @MainActor [weak self] in
                        await self?.enrichSpotlightItems(topSix)
                    }
                    group.addTask { @MainActor [weak self] in
                        await self?.enrichRowLogos(
                            movies: moviesForLogos,
                            series: seriesForLogos,
                            continueWatchingMovieIds: cwMovieIds,
                            continueWatchingSeriesIds: cwSeriesIds
                        )
                    }
                    await group.waitForAll()
                }
            } catch {
                if !DetailViewModel.isCancellationError(error), !Task.isCancelled, !self.hasAnyHomeContent {
                    self.error = error.localizedDescription
                }
                if !DetailViewModel.isCancellationError(error) && !Task.isCancelled {
                    Self.logger.error("TMDB fetch failed: \(error.localizedDescription, privacy: .public)")
                }
            }
            await addonCatalogTask.value
            self.persistHomeSnapshot()
        }

        activeLoadTask = task
        await task.value
        await checkNewEpisodesForTrackedSeriesIfNeeded(context: context, force: force)
    }

    private enum TrendingPairPart: Sendable {
        case movies(TMDBResponse<TMDBMovie>)
        case series(TMDBResponse<TMDBSeries>)
    }

    private nonisolated static func fetchTrendingPair(
        service: TMDBService
    ) async throws -> (TMDBResponse<TMDBMovie>, TMDBResponse<TMDBSeries>) {
        try await withThrowingTaskGroup(of: TrendingPairPart.self) { group in
            defer { group.cancelAll() }
            group.addTask { .movies(try await service.fetchTrendingMovies(page: 1)) }
            group.addTask { .series(try await service.fetchTrendingSeries(page: 1)) }

            var movies: TMDBResponse<TMDBMovie>?
            var series: TMDBResponse<TMDBSeries>?
            for try await part in group {
                switch part {
                case .movies(let res): movies = res
                case .series(let res): series = res
                }
            }
            guard let movies, let series else {
                throw CancellationError()
            }
            return (movies, series)
        }
    }

    @MainActor
    func refreshAddonCatalogs(force: Bool = false, persistAfterUpdate: Bool = true) async {
        let fetched = await AIOStreamsService.shared.fetchAllEnabledCatalogs(forceRefresh: force)
        let savedRows = HomeCatalogRowConfig.reconcile(
            saved: HomeCatalogRowConfig.load(from: .standard),
            available: HomeCatalogRowConfig.builtInDescriptors
                + fetched.map {
                    HomeCatalogRowDescriptor(
                        id: $0.homeConfigID,
                        kind: .addon,
                        defaultTitle: $0.catalogName,
                        addonName: $0.addonName,
                        mediaType: $0.mediaType
                    )
                }
        )
        let ordered = HomeCatalogRowConfig.orderedAddonCatalogs(fetched, using: savedRows, includeHidden: true)
        if self.addonCatalogs != ordered {
            self.addonCatalogs = ordered
            if persistAfterUpdate {
                self.persistHomeSnapshot()
            }
        }
        let visibleCatalogs = HomeCatalogRowConfig.orderedAddonCatalogs(ordered, using: savedRows, includeHidden: false)
        let urls = visibleCatalogs.prefix(2).flatMap { catalog in
            catalog.items.prefix(6).compactMap { AuraArtworkURLBuilder.primaryURL(path: $0.background ?? $0.poster, role: .shelfCard) }
        }
        imageCache.prefetchBatch(
            scope: "home",
            key: "home_startup_addons",
            urls: Array(urls.prefix(8)),
            role: .shelfCard
        )
    }

    @MainActor
    func prefetchVerticalRowsAhead(
        currentRowIndex: Int,
        visibleRows: [HomeCatalogRowConfig],
        catalogsByConfigID: [String: LoadedAddonCatalog],
        customMovieBackdrops: [Int: String],
        customSeriesBackdrops: [Int: String]
    ) {
        let upperBound = min(visibleRows.count - 1, currentRowIndex + 2)
        guard currentRowIndex >= 0, currentRowIndex <= upperBound else { return }

        var activeKeys: Set<String> = []
        for rowIdx in currentRowIndex...upperBound {
            let row = visibleRows[rowIdx]
            let batchKey = "home_row_\(row.id)"
            activeKeys.insert(batchKey)

            let urls: [URL]
            if row.id == HomeCatalogRowConfig.tvShowsID {
                urls = trendingSeries.prefix(6).compactMap { show in
                    let path = customSeriesBackdrops[show.id] ?? show.backdropPath ?? show.posterPath
                    return AuraArtworkURLBuilder.primaryURL(path: path, role: .shelfCard)
                }
            } else if row.id == HomeCatalogRowConfig.moviesID {
                urls = trendingMovies.prefix(6).compactMap { movie in
                    let path = customMovieBackdrops[movie.id] ?? movie.backdropPath ?? movie.posterPath
                    return AuraArtworkURLBuilder.primaryURL(path: path, role: .shelfCard)
                }
            } else if let catalog = catalogsByConfigID[row.id] {
                urls = catalog.items.prefix(6).compactMap {
                    AuraArtworkURLBuilder.primaryURL(path: $0.background ?? $0.poster, role: .shelfCard)
                }
            } else {
                urls = []
            }
            imageCache.prefetchBatch(scope: "home", key: batchKey, urls: urls, role: .shelfCard)
        }
        imageCache.cancelPrefetchBatches(scope: "home", except: activeKeys)
    }

    // MARK: - Spotlight Enrichment (Off-MainActor + Single Batch Commit)

    private struct SpotlightBatch: Sendable {
        let logos: [Int: String]
        let runtimes: [Int: Int]
        let certs: [Int: String]
        let ratings: [Int: Double]
    }

    private enum SpotlightItemPart: Sendable {
        case logo(String?)
        case detail(TMDBMovieDetail?)
        case ratings(MDBListRatingsSummary?)
    }

    private nonisolated static func fetchSpotlightEnrichmentBatch(
        items: [TMDBMovie],
        service: TMDBService
    ) async -> SpotlightBatch {
        var logos: [Int: String] = [:]
        var runtimes: [Int: Int] = [:]
        var certs: [Int: String] = [:]
        var ratings: [Int: Double] = [:]

        await withTaskGroup(of: (Int, String?, Int?, String?, Double?).self) { group in
            for item in items {
                group.addTask {
                    var logo: String?
                    var detail: TMDBMovieDetail?
                    var mdblist: MDBListRatingsSummary?

                    await withTaskGroup(of: SpotlightItemPart.self) { itemGroup in
                        itemGroup.addTask { .logo(await service.fetchBestLogoPath(mediaType: "movie", id: item.id)) }
                        itemGroup.addTask { .detail(try? await service.fetchMovieDetails(id: item.id)) }
                        itemGroup.addTask { .ratings(await MDBListService.shared.fetchRatings(tmdbId: item.id, mediaType: "movie")) }
                        for await part in itemGroup {
                            switch part {
                            case .logo(let val): logo = val
                            case .detail(let val): detail = val
                            case .ratings(let val): mdblist = val
                            }
                        }
                    }

                    let runtime = detail?.runtime
                    let cert = Self.extractUSCertification(from: detail)
                    // Keep spotlightRatings strictly on the 10-point scale so /5 Letterboxd scores
                    // are never rendered as misleading low /10 numbers; Letterboxd /5 is surfaced via MDBListService.
                    let movieRating: Double? = {
                        if let imdb = mdblist?.imdb, imdb > 0 { return imdb }
                        if let lb = mdblist?.letterboxd, lb > 0 { return min(10.0, (lb * 2.0 * 10.0).rounded() / 10.0) }
                        return nil
                    }()
                    return (item.id, logo, runtime, cert, movieRating)
                }
            }

            for await (id, logo, runtime, cert, movieRating) in group {
                if let logo { logos[id] = logo }
                if let runtime, runtime > 0 { runtimes[id] = runtime }
                if let cert, !cert.isEmpty { certs[id] = cert }
                if let movieRating { ratings[id] = movieRating }
            }
        }
        return SpotlightBatch(logos: logos, runtimes: runtimes, certs: certs, ratings: ratings)
    }

    @MainActor
    private func enrichSpotlightItems(_ items: [TMDBMovie]) async {
        let batch = await Self.fetchSpotlightEnrichmentBatch(items: items, service: service)
        guard !Task.isCancelled else { return }

        if !batch.logos.isEmpty { spotlightLogos.merge(batch.logos) { _, new in new } }
        if !batch.runtimes.isEmpty { spotlightRuntimes.merge(batch.runtimes) { _, new in new } }
        if !batch.certs.isEmpty { spotlightCertifications.merge(batch.certs) { _, new in new } }
        if !batch.ratings.isEmpty { spotlightRatings.merge(batch.ratings) { _, new in new } }
    }

    private nonisolated static func fetchRowLogoMap(
        movieIds: Set<Int>,
        seriesIds: Set<Int>,
        service: TMDBService
    ) async -> [String: String] {
        var map: [String: String] = [:]
        await withTaskGroup(of: (String, String?).self) { group in
            for id in movieIds {
                group.addTask {
                    let path = await service.fetchBestLogoPath(mediaType: "movie", id: id)
                    return ("movie_\(id)", path)
                }
            }
            for id in seriesIds {
                group.addTask {
                    let path = await service.fetchBestLogoPath(mediaType: "tv", id: id)
                    return ("series_\(id)", path)
                }
            }
            for await (key, path) in group {
                if let path { map[key] = path }
            }
        }
        return map
    }

    @MainActor
    private func enrichRowLogos(
        movies: [TMDBMovie],
        series: [TMDBSeries],
        continueWatchingMovieIds: Set<Int> = [],
        continueWatchingSeriesIds: Set<Int> = []
    ) async {
        let movieIds = Set(movies.map(\.id)).union(continueWatchingMovieIds)
        let seriesIds = Set(series.map(\.id)).union(continueWatchingSeriesIds)
        let resolved = await Self.fetchRowLogoMap(movieIds: movieIds, seriesIds: seriesIds, service: service)
        guard !Task.isCancelled else { return }

        if !resolved.isEmpty {
            rowLogos.merge(resolved) { _, new in new }
        }
    }

    private nonisolated static func extractUSCertification(from detail: TMDBMovieDetail?) -> String? {
        guard let results = detail?.releaseDates?.results else { return nil }
        if let usRelease = results.first(where: { $0.iso31661 == "US" }) {
            let sortedDates = usRelease.releaseDates?.sorted { ($0.type ?? 0) < ($1.type ?? 0) } ?? []
            if let theatrical = sortedDates.first(where: { $0.type == 3 && !($0.certification?.isEmpty ?? true) }) {
                return theatrical.certification
            }
            if let anyCert = sortedDates.first(where: { !($0.certification?.isEmpty ?? true) }) {
                return anyCert.certification
            }
        }
        return nil
    }

    // MARK: - SwiftData Queries

    @MainActor
    func loadContinueWatching(context: ModelContext) {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-emptyContinueWatching") {
            continueWatching = []
            return
        }
        #endif
        let descriptor = FetchDescriptor<WatchHistory>(
            predicate: #Predicate<WatchHistory> { item in
                !item.isCompleted && (item.currentTime > 0 || (item.mediaType == "series" && item.episodeNumber != nil))
            },
            sortBy: [SortDescriptor(\.lastWatched, order: .reverse)]
        )

        do {
            let fetched = try context.fetch(descriptor)
            continueWatching = ContinueWatchingEpisodeTracker.sortContinueWatching(
                fetched,
                newEpisodeSeriesIds: newEpisodeSeriesIds
            )
            prefetchContinueWatchingImages()
            syncTopShelfSnapshot()
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor
    func removeFromContinueWatching(_ item: WatchHistory, context: ModelContext) {
        let targetId = item.tmdbId
        let targetType = item.mediaType
        if targetType == "series",
           let s = item.seasonNumber,
           let e = item.episodeNumber,
           item.currentTime <= 0 {
            ContinueWatchingEpisodeTracker.dismissNewEpisode(tmdbId: targetId, season: s, episode: e)
        }
        newEpisodeSeriesIds.remove(targetId)

        let descriptor = FetchDescriptor<WatchHistory>(
            predicate: #Predicate<WatchHistory> { row in
                row.tmdbId == targetId && row.mediaType == targetType && !row.isCompleted
            }
        )
        if let matches = try? context.fetch(descriptor), !matches.isEmpty {
            for match in matches {
                context.delete(match)
            }
        } else {
            context.delete(item)
        }
        try? context.save()
        loadContinueWatching(context: context)
        loadWatchedState(context: context)
    }

    @MainActor
    func markContinueWatchingAsWatched(_ item: WatchHistory, context: ModelContext) {
        let targetId = item.tmdbId
        let targetType = item.mediaType
        newEpisodeSeriesIds.remove(targetId)

        item.isCompleted = true
        item.lastWatched = Date()
        if item.totalDuration > 0 {
            item.currentTime = item.totalDuration
        }

        if targetType == "series", let s = item.seasonNumber, let e = item.episodeNumber {
            EpisodeWatchedStore.markWatched(tmdbId: targetId, season: s, episode: e, watched: true)
            ContinueWatchingEpisodeTracker.dismissNewEpisode(tmdbId: targetId, season: s, episode: e)
        }

        try? context.save()
        loadContinueWatching(context: context)
        loadWatchedState(context: context)
    }

    @MainActor
    func checkNewEpisodesForTrackedSeriesIfNeeded(context: ModelContext, force: Bool = false) async {
        guard !service.apiKey.isEmpty else { return }
        if !force, Date().timeIntervalSince(lastNewEpisodeCheckDate) < 300 {
            return
        }
        if let existing = newEpisodeCheckTask {
            await existing.value
            return
        }

        let descriptor = FetchDescriptor<WatchHistory>(
            predicate: #Predicate<WatchHistory> { row in
                row.mediaType == "series"
            },
            sortBy: [SortDescriptor(\.lastWatched, order: .reverse)]
        )
        guard let allSeriesRows = try? context.fetch(descriptor), !allSeriesRows.isEmpty else {
            return
        }

        var rowsBySeries: [Int: [WatchHistory]] = [:]
        var orderedSeriesIds: [Int] = []
        for row in allSeriesRows {
            if rowsBySeries[row.tmdbId] == nil {
                orderedSeriesIds.append(row.tmdbId)
            }
            rowsBySeries[row.tmdbId, default: []].append(row)
        }

        let trackedInputs: [ContinueWatchingEpisodeTracker.SeriesCheckInput] = orderedSeriesIds.prefix(12).compactMap { tmdbId in
            guard let rows = rowsBySeries[tmdbId], let latest = rows.first else { return nil }
            // Skip shows with an active mid-episode in-progress timestamp already queued unless episode is complete
            let hasUnfinishedMidEpisode = rows.contains { !$0.isCompleted && $0.currentTime > 0 && $0.progress < 0.90 }
            guard !hasUnfinishedMidEpisode else { return nil }

            let maxWatched = ContinueWatchingEpisodeTracker.highestWatchedEpisode(
                for: tmdbId,
                historyRows: rows,
                watchedTokens: EpisodeWatchedStore.watchedTokens(tmdbId: tmdbId)
            )
            guard let maxWatched else { return nil }
            let dismissedTokens = ContinueWatchingEpisodeTracker.dismissedTokens(tmdbId: tmdbId)
            return ContinueWatchingEpisodeTracker.SeriesCheckInput(
                tmdbId: tmdbId,
                title: latest.title,
                lastWatched: latest.lastWatched,
                highestWatched: maxWatched,
                dismissedTokens: dismissedTokens
            )
        }

        guard !trackedInputs.isEmpty else {
            lastNewEpisodeCheckDate = Date()
            return
        }

        let tmdbService = self.service
        let checkTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.newEpisodeCheckTask = nil }
            let todayString = ContinueWatchingEpisodeTracker.todayDateString()
            let discovered = await Self.discoverNewEpisodesBatch(
                trackedInputs: trackedInputs,
                todayString: todayString,
                service: tmdbService
            )

            guard !Task.isCancelled else { return }
            self.lastNewEpisodeCheckDate = Date()
            self.newEpisodeSeriesIds = Set(discovered.keys)

            var didMutateContext = false
            for (seriesId, nextEp) in discovered {
                guard let rows = rowsBySeries[seriesId], let representative = rows.first else { continue }
                let epDuration = max(1800.0, Double((nextEp.runtime ?? 45) * 60))
                if let reusable = rows.first(where: { !$0.isCompleted }) ?? rows.first {
                    let needsEpisodeUpdate = reusable.seasonNumber != nextEp.seasonNumber
                        || reusable.episodeNumber != nextEp.episodeNumber
                        || reusable.isCompleted
                    if needsEpisodeUpdate {
                        reusable.seasonNumber = nextEp.seasonNumber
                        reusable.episodeNumber = nextEp.episodeNumber
                        reusable.episodeTitle = nextEp.name
                        reusable.episodeStillPath = nextEp.stillPath
                        reusable.currentTime = 0
                        reusable.totalDuration = epDuration
                        reusable.isCompleted = false
                        didMutateContext = true
                    }
                } else {
                    let entry = WatchHistory(
                        tmdbId: seriesId,
                        mediaType: "series",
                        title: representative.title,
                        posterPath: representative.posterPath,
                        backdropPath: representative.backdropPath,
                        currentTime: 0,
                        totalDuration: epDuration,
                        seasonNumber: nextEp.seasonNumber,
                        episodeNumber: nextEp.episodeNumber,
                        episodeTitle: nextEp.name,
                        episodeStillPath: nextEp.stillPath,
                        lastWatched: representative.lastWatched,
                        isCompleted: false
                    )
                    context.insert(entry)
                    didMutateContext = true
                }
            }

            if didMutateContext {
                try? context.save()
            }
            self.loadContinueWatching(context: context)
        }

        newEpisodeCheckTask = checkTask
        await checkTask.value
    }

    private nonisolated static func discoverNewEpisodesBatch(
        trackedInputs: [ContinueWatchingEpisodeTracker.SeriesCheckInput],
        todayString: String,
        service: TMDBService
    ) async -> [Int: TMDBEpisode] {
        var results: [Int: TMDBEpisode] = [:]
        await withTaskGroup(of: (Int, TMDBEpisode?).self) { group in
            for input in trackedInputs {
                group.addTask {
                    guard !Task.isCancelled,
                          let detail = try? await service.fetchSeriesDetails(id: input.tmdbId) else {
                        return (input.tmdbId, nil)
                    }
                    var candidateSeasons: [Int] = [input.highestWatched.season, input.highestWatched.season + 1]
                    if let lastAiredSeason = detail.lastEpisodeToAir?.seasonNumber,
                       !candidateSeasons.contains(lastAiredSeason) {
                        candidateSeasons.append(lastAiredSeason)
                    }
                    var loadedEpisodes: [TMDBEpisode] = []
                    for seasonNum in candidateSeasons where seasonNum > 0 {
                        if Task.isCancelled { break }
                        if let seasonDetail = try? await service.fetchSeasonDetails(seriesId: input.tmdbId, seasonNumber: seasonNum),
                           let eps = seasonDetail.episodes {
                            loadedEpisodes.append(contentsOf: eps)
                        }
                    }
                    guard !Task.isCancelled else { return (input.tmdbId, nil) }
                    let nextEp = ContinueWatchingEpisodeTracker.findNewlyAiredNextEpisode(
                        highestWatched: input.highestWatched,
                        lastEpisodeToAir: detail.lastEpisodeToAir,
                        loadedEpisodes: loadedEpisodes,
                        dismissedTokens: input.dismissedTokens,
                        todayDateString: todayString
                    )
                    return (input.tmdbId, nextEp)
                }
            }
            for await (seriesId, episode) in group {
                if let episode {
                    results[seriesId] = episode
                }
            }
        }
        return results
    }

    @MainActor
    private func prefetchContinueWatchingImages() {
        let urls: [URL] = continueWatching.prefix(8).compactMap { item in
            let path = item.episodeStillPath ?? item.backdropPath ?? item.posterPath
            return AuraArtworkURLBuilder.primaryURL(path: path, role: .shelfCard)
        }
        recordStartedPrefetchRequests(
            imageCache.prefetch(urls: urls, role: .shelfCard, limit: 8)
        )
    }

    @MainActor
    func prefetchHomeImages() {
        let heroURLs = spotlightItems.prefix(3).compactMap {
            AuraArtworkURLBuilder.primaryURL(path: $0.backdropPath ?? $0.posterPath, role: .homeBackdrop)
        }
        recordStartedPrefetchRequests(
            imageCache.prefetch(urls: heroURLs, role: .homeBackdrop, limit: 3)
        )

        var cardURLs: [URL] = []
        cardURLs.reserveCapacity(12)
        for movie in trendingMovies.prefix(6) {
            if let url = AuraArtworkURLBuilder.primaryURL(path: movie.backdropPath ?? movie.posterPath, role: .shelfCard) {
                cardURLs.append(url)
            }
        }
        for show in trendingSeries.prefix(6) {
            if let url = AuraArtworkURLBuilder.primaryURL(path: show.backdropPath ?? show.posterPath, role: .shelfCard) {
                cardURLs.append(url)
            }
        }
        recordStartedPrefetchRequests(
            imageCache.prefetch(urls: cardURLs, role: .shelfCard, limit: 10)
        )
    }

    @MainActor
    private func recordStartedPrefetchRequests(_ requests: [AuraArtworkRequest]) {
        guard !requests.isEmpty else { return }
        var seen = Set(startedPrefetchRequests.map(\.memoryCacheKey))
        for req in requests where seen.insert(req.memoryCacheKey).inserted {
            startedPrefetchRequests.append(req)
        }
    }

    @MainActor
    func stopPrefetchingHomeImages() {
        if !startedPrefetchRequests.isEmpty {
            imageCache.stopPrefetchRequests(startedPrefetchRequests)
            startedPrefetchRequests.removeAll()
        }
        imageCache.cancelPrefetchBatches(scope: "home", except: [])
    }

    @MainActor
    func syncTopShelfSnapshot() {
        let cwEntries: [TopShelfEntry] = continueWatching.prefix(10).map { item in
            let subtitle: String
            if item.mediaType == "series", let s = item.seasonNumber, let e = item.episodeNumber {
                if let epTitle = item.episodeTitle, !epTitle.isEmpty {
                    subtitle = "S\(s) E\(e) · \(epTitle)"
                } else {
                    subtitle = "S\(s) E\(e) · \(item.remainingTimeFormatted) left"
                }
            } else {
                subtitle = "\(item.remainingTimeFormatted) left"
            }

            return TopShelfEntry(
                tmdbId: item.tmdbId,
                mediaType: item.mediaType,
                title: item.title,
                subtitle: subtitle,
                imagePath: item.episodeStillPath ?? item.backdropPath ?? item.posterPath,
                isContinueWatching: true
            )
        }

        var featuredEntries: [TopShelfEntry] = []
        let maxPairs = max(trendingMovies.prefix(6).count, trendingSeries.prefix(6).count)
        for idx in 0..<maxPairs {
            if idx < trendingMovies.count {
                let movie = trendingMovies[idx]
                featuredEntries.append(TopShelfEntry(
                    tmdbId: movie.id,
                    mediaType: "movie",
                    title: movie.title,
                    subtitle: movie.releaseDate.map { String($0.prefix(4)) },
                    imagePath: movie.posterPath ?? movie.backdropPath,
                    isContinueWatching: false
                ))
            }
            if idx < trendingSeries.count {
                let show = trendingSeries[idx]
                featuredEntries.append(TopShelfEntry(
                    tmdbId: show.id,
                    mediaType: "series",
                    title: show.name,
                    subtitle: show.firstAirDate.map { String($0.prefix(4)) },
                    imagePath: show.posterPath ?? show.backdropPath,
                    isContinueWatching: false
                ))
            }
        }

        let snapshot = TopShelfSnapshot(
            tmdbApiKey: "",
            updatedAt: Date(),
            continueWatching: cwEntries,
            featured: featuredEntries
        )
        let previousTopShelf = topShelfSaveTask
        topShelfSaveTask = Task.detached(priority: .background) {
            _ = await previousTopShelf?.value
            TopShelfSharedStore.save(snapshot)
        }
    }

    @MainActor
    func loadWatchedState(context: ModelContext) {
        let descriptor = FetchDescriptor<WatchHistory>(
            predicate: #Predicate<WatchHistory> { item in
                item.isCompleted
            }
        )

        do {
            let completed = try context.fetch(descriptor)
            watchedMovieIds = Set(completed.filter { $0.mediaType == "movie" }.map(\.tmdbId))
            watchedSeriesIds = Set(completed.filter { $0.mediaType == "series" }.map(\.tmdbId))
        } catch {
            watchedMovieIds = []
            watchedSeriesIds = []
        }
    }

    // MARK: - Refresh

    @MainActor
    func refresh(context: ModelContext) async {
        await loadAll(context: context, force: true)
    }
}

// MARK: - Pure Continue Watching Sorting & New Episode Resolution Helpers

enum ContinueWatchingEpisodeTracker {
    struct EpisodePosition: Comparable, Sendable, Equatable {
        let season: Int
        let episode: Int

        static func < (lhs: EpisodePosition, rhs: EpisodePosition) -> Bool {
            if lhs.season != rhs.season {
                return lhs.season < rhs.season
            }
            return lhs.episode < rhs.episode
        }

        var token: String { "S\(season)E\(episode)" }
    }

    struct SeriesCheckInput: Sendable {
        let tmdbId: Int
        let title: String
        let lastWatched: Date
        let highestWatched: EpisodePosition
        let dismissedTokens: Set<String>
    }

    private static let dismissedPrefix = "auratv.dismissedNewEpisodes."

    nonisolated static func dismissedTokens(tmdbId: Int, defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: "\(dismissedPrefix)\(tmdbId)") ?? [])
    }

    nonisolated static func dismissNewEpisode(tmdbId: Int, season: Int, episode: Int, defaults: UserDefaults = .standard) {
        guard tmdbId > 0, season > 0, episode > 0 else { return }
        var set = dismissedTokens(tmdbId: tmdbId, defaults: defaults)
        set.insert("S\(season)E\(episode)")
        defaults.set(Array(set), forKey: "\(dismissedPrefix)\(tmdbId)")
    }

    nonisolated static func todayDateString(referenceDate: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: referenceDate)
    }

    nonisolated static func highestWatchedEpisode(
        for tmdbId: Int,
        historyRows: [WatchHistory],
        watchedTokens: Set<String>
    ) -> EpisodePosition? {
        var best: EpisodePosition?
        for token in watchedTokens {
            if let pos = parseToken(token), (best == nil || pos > best!) {
                best = pos
            }
        }
        for row in historyRows where row.tmdbId == tmdbId && row.mediaType == "series" {
            guard let s = row.seasonNumber, let e = row.episodeNumber, s > 0, e > 0 else { continue }
            if row.isCompleted || row.progress >= 0.90 {
                let pos = EpisodePosition(season: s, episode: e)
                if best == nil || pos > best! {
                    best = pos
                }
            }
        }
        return best
    }

    nonisolated static func findNewlyAiredNextEpisode(
        highestWatched: EpisodePosition,
        lastEpisodeToAir: TMDBEpisode?,
        loadedEpisodes: [TMDBEpisode],
        dismissedTokens: Set<String>,
        todayDateString: String
    ) -> TMDBEpisode? {
        let airedCandidates = loadedEpisodes.filter { ep in
            ep.seasonNumber > 0 && ep.episodeNumber > 0
                && EpisodePosition(season: ep.seasonNumber, episode: ep.episodeNumber) > highestWatched
                && isAired(ep.airDate, todayDateString: todayDateString)
                && !dismissedTokens.contains("S\(ep.seasonNumber)E\(ep.episodeNumber)")
        }

        if let earliestNext = airedCandidates.min(by: { lhs, rhs in
            EpisodePosition(season: lhs.seasonNumber, episode: lhs.episodeNumber)
                < EpisodePosition(season: rhs.seasonNumber, episode: rhs.episodeNumber)
        }) {
            return earliestNext
        }

        if let lastAired = lastEpisodeToAir,
           lastAired.seasonNumber > 0,
           lastAired.episodeNumber > 0,
           EpisodePosition(season: lastAired.seasonNumber, episode: lastAired.episodeNumber) > highestWatched,
           isAired(lastAired.airDate, todayDateString: todayDateString),
           !dismissedTokens.contains("S\(lastAired.seasonNumber)E\(lastAired.episodeNumber)") {
            return lastAired
        }

        return nil
    }

    @MainActor
    static func sortContinueWatching(_ items: [WatchHistory], newEpisodeSeriesIds: Set<Int>) -> [WatchHistory] {
        guard !newEpisodeSeriesIds.isEmpty else { return items }
        var prioritized: [WatchHistory] = []
        var regular: [WatchHistory] = []
        prioritized.reserveCapacity(items.count)
        regular.reserveCapacity(items.count)
        for item in items {
            if item.mediaType == "series" && newEpisodeSeriesIds.contains(item.tmdbId) {
                prioritized.append(item)
            } else {
                regular.append(item)
            }
        }
        return prioritized + regular
    }

    nonisolated static func parseToken(_ token: String) -> EpisodePosition? {
        let upper = token.uppercased()
        guard upper.hasPrefix("S"), let eIndex = upper.firstIndex(of: "E") else { return nil }
        let sStr = upper[upper.index(after: upper.startIndex)..<eIndex]
        let eStr = upper[upper.index(after: eIndex)...]
        guard let s = Int(sStr), let e = Int(eStr), s > 0, e > 0 else { return nil }
        return EpisodePosition(season: s, episode: e)
    }

    nonisolated private static func isAired(_ airDate: String?, todayDateString: String) -> Bool {
        guard let airDate, airDate.count >= 10 else { return false }
        let clean = String(airDate.prefix(10))
        return clean <= todayDateString
    }
}

#if DEBUG
extension HomeViewModel {
    @MainActor
    func applyDebugCatalogPreviewIfEmpty(context: ModelContext) {
        if trendingMovies.isEmpty {
            trendingMovies = [
                TMDBMovie(id: 37724, title: "Skyfall", overview: "James Bond investigates an attack on MI6.", posterPath: "/d0IVecFQvsGdSbnMAHqiYsNYaJT.jpg", backdropPath: "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg", releaseDate: "2012-10-25", voteAverage: 7.3, genreIds: [28, 12], adult: false, popularity: 80.0),
                TMDBMovie(id: 335984, title: "Blade Runner 2049", overview: "A young blade runner discovers a long-buried secret.", posterPath: "/gajva2L0rPYkEWjzgFlBXCAVBE5.jpg", backdropPath: "/gNdLJU9TxrpGx4dkZidjys3fyy0.jpg", releaseDate: "2017-10-04", voteAverage: 7.6, genreIds: [878, 18], adult: false, popularity: 75.0),
                TMDBMovie(id: 157336, title: "Interstellar", overview: "Explorers travel through a wormhole in space.", posterPath: "/yQvGrMoipbRoddT0ZR8tPoR7NfX.jpg", backdropPath: "/8sNiAPPYU14PUepFNeSNGUTiHW.jpg", releaseDate: "2014-11-05", voteAverage: 8.4, genreIds: [12, 18, 878], adult: false, popularity: 90.0),
                TMDBMovie(id: 438631, title: "Dune", overview: "Paul Atreides travels to the most dangerous planet.", posterPath: "/v1tRXZ4JtD2Iv6fjkPvT4GiwslV.jpg", backdropPath: "/xS0g3s4blsiPmtpjjb7chFjI1ip.jpg", releaseDate: "2021-09-15", voteAverage: 7.8, genreIds: [878, 12], adult: false, popularity: 85.0),
                TMDBMovie(id: 693134, title: "Dune: Part Two", overview: "Paul Atreides unites with Chani and the Fremen.", posterPath: "/6izwz7rsy95ARzTR3poZ8H6c5pp.jpg", backdropPath: "/eZ239CUp1d6OryZEBPnO2n87gMG.jpg", releaseDate: "2024-02-27", voteAverage: 8.2, genreIds: [878, 12], adult: false, popularity: 94.0),
                TMDBMovie(id: 361743, title: "Top Gun: Maverick", overview: "Maverick confronts ghosts of his past while training graduates.", posterPath: "/n0YuM4f5lvGAP6MAW2kBIzugXnc.jpg", backdropPath: "/AaV1YIdWKnjAIAOe8UUKBFm327v.jpg", releaseDate: "2022-05-24", voteAverage: 8.2, genreIds: [28, 18], adult: false, popularity: 88.0)
            ]
        }
        if trendingSeries.isEmpty {
            trendingSeries = [
                TMDBSeries(id: 1396, name: "Breaking Bad", overview: "A chemistry teacher turns to manufacturing.", posterPath: "/anFx9aTOOYqgS3v7x3R84Kz67ly.jpg", backdropPath: "/tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg", firstAirDate: "2008-01-20", voteAverage: 9.0, genreIds: [18, 80], popularity: 95.0, originCountry: ["US"]),
                TMDBSeries(id: 95396, name: "Severance", overview: "Employees undergo a surgical separation of memories.", posterPath: "/pPHpeI2X1qEd1CS1SeyrdhZ4qnT.jpg", backdropPath: "/ixgFmf1X59PUZam2qbAfskx2gQr.jpg", firstAirDate: "2022-02-18", voteAverage: 8.7, genreIds: [18, 9648], popularity: 86.0, originCountry: ["US"]),
                TMDBSeries(id: 100088, name: "The Last of Us", overview: "Twenty years after modern civilization was destroyed.", posterPath: "/dmo6TYuuJgaYinXBPjrgG9mB5od.jpg", backdropPath: "/lY2DhbA7Hy44fAKddr06UrXWWaQ.jpg", firstAirDate: "2023-01-15", voteAverage: 8.8, genreIds: [10765, 18], popularity: 88.0, originCountry: ["US"]),
                TMDBSeries(id: 60059, name: "Better Call Saul", overview: "The trials and tribulations of criminal lawyer Jimmy McGill.", posterPath: "/fC2HDm5t0kHl7mTm7jxMR31b7by.jpg", backdropPath: "/rfxryDIv8huejujg4JueDJx8zCz.jpg", firstAirDate: "2015-02-08", voteAverage: 8.7, genreIds: [80, 18], popularity: 82.0, originCountry: ["US"]),
                TMDBSeries(id: 94997, name: "House of the Dragon", overview: "The Targaryen dynasty is at the absolute apex of its power.", posterPath: "/7V0Ebks0GgpKvQ7QbLAIdX5dos4.jpg", backdropPath: "/577eXC8wFQT0eUrJcgznSiFPRmk.jpg", firstAirDate: "2022-08-21", voteAverage: 8.4, genreIds: [10765, 18], popularity: 91.0, originCountry: ["US"])
            ]
        }
        if spotlightItems.isEmpty {
            spotlightItems = Array(trendingMovies.prefix(3))
        }
        if continueWatching.isEmpty {
            loadContinueWatching(context: context)
        }
    }
}
#endif
