import Foundation
import SwiftData
import Observation
import os

@Observable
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
    private var activeLoadTask: Task<Void, Never>?
    private var newEpisodeCheckTask: Task<Void, Never>?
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

    init(hydrateFromDiskSnapshot: Bool = true) {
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
        let existingSnapshot = AuraHomeSnapshotStore.load()
        let savedMovies = trendingMovies.isEmpty ? (existingSnapshot?.trendingMovies ?? []) : trendingMovies
        let savedSeries = trendingSeries.isEmpty ? (existingSnapshot?.trendingSeries ?? []) : trendingSeries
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
        Task.detached(priority: .utility) {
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
            let addonCatalogsTask = Task { @MainActor [weak self] in
                await self?.refreshAddonCatalogs(force: force)
            }
            defer { addonCatalogsTask.cancel() }

            do {
                let svc = self.service
                let moviesTask = Task.detached(priority: .userInitiated) {
                    try await svc.fetchTrendingMovies(page: 1)
                }
                let seriesTask = Task.detached(priority: .userInitiated) {
                    try await svc.fetchTrendingSeries(page: 1)
                }

                do {
                    let movies = try await moviesTask.value
                    let series = try await seriesTask.value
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
                    print("[HomeViewModel] Loaded \(movies.results.count) trending movies and \(series.results.count) trending series")

                    // Enrich top hero items & visible row logos off MainActor in parallel via Task handles
                    let spotlightTask = Task { @MainActor [weak self] in
                        await self?.enrichSpotlightItems(topSix)
                    }
                    let cwSnapshot = Array(self.continueWatching.prefix(12))
                    let moviesForLogos = currentShowMovies ? Array(movies.results.prefix(10)) : []
                    let seriesForLogos = currentShowTV ? Array(series.results.prefix(10)) : []
                    let rowLogoTask = Task { @MainActor [weak self] in
                        await self?.enrichRowLogos(
                            movies: moviesForLogos,
                            series: seriesForLogos,
                            continueWatchingItems: cwSnapshot
                        )
                    }
                    await spotlightTask.value
                    await rowLogoTask.value
                    self.persistHomeSnapshot()
                } catch {
                    moviesTask.cancel()
                    seriesTask.cancel()
                    throw error
                }
            } catch {
                if !self.hasAnyHomeContent {
                    self.error = error.localizedDescription
                }
                Self.logger.error("TMDB fetch failed: \(error.localizedDescription, privacy: .public)")
                print("[HomeViewModel] TMDB fetch failed: \(error)")
            }
            await addonCatalogsTask.value
            self.persistHomeSnapshot()
        }

        activeLoadTask = task
        await task.value
        await checkNewEpisodesForTrackedSeriesIfNeeded(context: context, force: force)
    }

    @MainActor
    func refreshAddonCatalogs(force: Bool = false) async {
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
            self.persistHomeSnapshot()
        }
        let visibleCatalogs = HomeCatalogRowConfig.orderedAddonCatalogs(ordered, using: savedRows, includeHidden: false)
        let urls = visibleCatalogs.flatMap { catalog in
            catalog.items.prefix(6).compactMap { URL(string: $0.background ?? $0.poster ?? "") }
        }
        AuraImageCache.shared.prefetch(urls: urls, targetSize: CGSize(width: 415, height: 233))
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
        let targetSize = CGSize(width: 415, height: 233)
        for rowIdx in currentRowIndex...upperBound {
            let row = visibleRows[rowIdx]
            let batchKey = "home_row_\(row.id)"
            activeKeys.insert(batchKey)

            let urls: [URL]
            if row.id == HomeCatalogRowConfig.tvShowsID {
                urls = trendingSeries.prefix(6).compactMap { show in
                    let path = customSeriesBackdrops[show.id] ?? show.backdropPath ?? show.posterPath
                    return service.imageURL(path: path, size: "w780")
                }
            } else if row.id == HomeCatalogRowConfig.moviesID {
                urls = trendingMovies.prefix(6).compactMap { movie in
                    let path = customMovieBackdrops[movie.id] ?? movie.backdropPath ?? movie.posterPath
                    return service.imageURL(path: path, size: "w780")
                }
            } else if let catalog = catalogsByConfigID[row.id] {
                urls = catalog.items.prefix(6).compactMap {
                    URL(string: $0.background ?? $0.poster ?? "")
                }
            } else {
                urls = []
            }
            AuraImageCache.shared.prefetchBatch(key: batchKey, urls: urls, targetSize: targetSize)
        }
        AuraImageCache.shared.cancelPrefetchBatches(except: activeKeys)
    }

    // MARK: - Spotlight Enrichment (Off-MainActor + Single Batch Commit)

    @MainActor
    private func enrichSpotlightItems(_ items: [TMDBMovie]) async {
        let tmdbService = self.service
        let batch = await Task.detached(priority: .utility) {
            var logos: [Int: String] = [:]
            var runtimes: [Int: Int] = [:]
            var certs: [Int: String] = [:]
            var ratings: [Int: Double] = [:]

            await withTaskGroup(of: (Int, String?, Int?, String?, Double?).self) { group in
                for item in items {
                    group.addTask {
                        let logoTask = Task { await tmdbService.fetchBestLogoPath(mediaType: "movie", id: item.id) }
                        let detailTask = Task { try? await tmdbService.fetchMovieDetails(id: item.id) }
                        let mdblistTask = Task { await MDBListService.shared.fetchRatings(tmdbId: item.id, mediaType: "movie") }

                        let resolvedLogo = await logoTask.value
                        let resolvedDetail = await detailTask.value
                        let resolvedRatings = await mdblistTask.value
                        let runtime = resolvedDetail?.runtime
                        let cert = Self.extractUSCertification(from: resolvedDetail)
                        let movieRating: Double? = {
                            if let lb = resolvedRatings?.letterboxd, lb > 0 { return lb }
                            if let imdb = resolvedRatings?.imdb, imdb > 0 { return imdb }
                            return nil
                        }()
                        return (item.id, resolvedLogo, runtime, cert, movieRating)
                    }
                }

                for await (id, logo, runtime, cert, movieRating) in group {
                    if let logo { logos[id] = logo }
                    if let runtime, runtime > 0 { runtimes[id] = runtime }
                    if let cert, !cert.isEmpty { certs[id] = cert }
                    if let movieRating { ratings[id] = movieRating }
                }
            }
            return (logos, runtimes, certs, ratings)
        }.value

        if !batch.0.isEmpty { spotlightLogos.merge(batch.0) { _, new in new } }
        if !batch.1.isEmpty { spotlightRuntimes.merge(batch.1) { _, new in new } }
        if !batch.2.isEmpty { spotlightCertifications.merge(batch.2) { _, new in new } }
        if !batch.3.isEmpty { spotlightRatings.merge(batch.3) { _, new in new } }
    }

    @MainActor
    private func enrichRowLogos(
        movies: [TMDBMovie],
        series: [TMDBSeries],
        continueWatchingItems: [WatchHistory] = []
    ) async {
        let tmdbService = self.service
        let movieIds = Set(movies.map(\.id) + continueWatchingItems.filter { $0.mediaType != "series" }.map(\.tmdbId))
        let seriesIds = Set(series.map(\.id) + continueWatchingItems.filter { $0.mediaType == "series" }.map(\.tmdbId))
        let resolved = await Task.detached(priority: .utility) {
            var map: [String: String] = [:]
            await withTaskGroup(of: (String, String?).self) { group in
                for id in movieIds {
                    group.addTask {
                        let path = await tmdbService.fetchBestLogoPath(mediaType: "movie", id: id)
                        return ("movie_\(id)", path)
                    }
                }
                for id in seriesIds {
                    group.addTask {
                        let path = await tmdbService.fetchBestLogoPath(mediaType: "tv", id: id)
                        return ("series_\(id)", path)
                    }
                }
                for await (key, path) in group {
                    if let path { map[key] = path }
                }
            }
            return map
        }.value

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
            let todayString = ContinueWatchingEpisodeTracker.todayDateString()
            let discovered = await Task.detached(priority: .utility) {
                var results: [Int: TMDBEpisode] = [:]
                await withTaskGroup(of: (Int, TMDBEpisode?).self) { group in
                    for input in trackedInputs {
                        group.addTask {
                            guard let detail = try? await tmdbService.fetchSeriesDetails(id: input.tmdbId) else {
                                return (input.tmdbId, nil)
                            }
                            var candidateSeasons: [Int] = [input.highestWatched.season, input.highestWatched.season + 1]
                            if let lastAiredSeason = detail.lastEpisodeToAir?.seasonNumber,
                               !candidateSeasons.contains(lastAiredSeason) {
                                candidateSeasons.append(lastAiredSeason)
                            }
                            var loadedEpisodes: [TMDBEpisode] = []
                            for seasonNum in candidateSeasons where seasonNum > 0 {
                                if let seasonDetail = try? await tmdbService.fetchSeasonDetails(seriesId: input.tmdbId, seasonNumber: seasonNum),
                                   let eps = seasonDetail.episodes {
                                    loadedEpisodes.append(contentsOf: eps)
                                }
                            }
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
            }.value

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
            self.newEpisodeCheckTask = nil
        }

        newEpisodeCheckTask = checkTask
        await checkTask.value
    }

    @MainActor
    private func prefetchContinueWatchingImages() {
        let urls: [URL] = continueWatching.prefix(12).compactMap { item in
            let path = item.episodeStillPath ?? item.backdropPath ?? item.posterPath
            return service.imageURL(path: path, size: "w780")
        }
        AuraImageCache.shared.prefetch(urls: urls, targetSize: CGSize(width: 415, height: 233))
    }

    @MainActor
    private func prefetchHomeImages() {
        let heroURLs = spotlightItems.compactMap {
            service.imageURL(path: $0.backdropPath ?? $0.posterPath, size: "w1280")
        }
        AuraImageCache.shared.prefetch(urls: heroURLs, targetSize: CGSize(width: 1920, height: 690))

        var cardURLs: [URL] = []
        cardURLs.reserveCapacity(40)
        for movie in trendingMovies.prefix(20) {
            if let url = service.imageURL(path: movie.backdropPath ?? movie.posterPath, size: "w780") {
                cardURLs.append(url)
            }
        }
        for show in trendingSeries.prefix(20) {
            if let url = service.imageURL(path: show.backdropPath ?? show.posterPath, size: "w780") {
                cardURLs.append(url)
            }
        }
        AuraImageCache.shared.prefetch(urls: cardURLs, targetSize: CGSize(width: 415, height: 233))
    }

    @MainActor
    func stopPrefetchingHomeImages() {
        let heroURLs = spotlightItems.compactMap {
            service.imageURL(path: $0.backdropPath ?? $0.posterPath, size: "w1280")
        }
        AuraImageCache.shared.stopPrefetching(urls: heroURLs, targetSize: CGSize(width: 1920, height: 690))

        var cardURLs: [URL] = []
        for movie in trendingMovies.prefix(20) {
            if let url = service.imageURL(path: movie.backdropPath ?? movie.posterPath, size: "w780") {
                cardURLs.append(url)
            }
        }
        for show in trendingSeries.prefix(20) {
            if let url = service.imageURL(path: show.backdropPath ?? show.posterPath, size: "w780") {
                cardURLs.append(url)
            }
        }
        AuraImageCache.shared.stopPrefetching(urls: cardURLs, targetSize: CGSize(width: 415, height: 233))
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
            tmdbApiKey: service.apiKey,
            updatedAt: Date(),
            continueWatching: cwEntries,
            featured: featuredEntries
        )
        Task.detached(priority: .background) {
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
