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

    var isLoading: Bool = false
    var error: String?

    // MARK: - Dependencies

    private let service = TMDBService.shared
    private var activeLoadTask: Task<Void, Never>?
    private static let logger = Logger(subsystem: "com.auratv.AuraTV", category: "Home")

    // MARK: - Load All

    @MainActor
    func loadAll(context: ModelContext, force: Bool = false) async {
        loadContinueWatching(context: context)
        loadWatchedState(context: context)

        if !force && !trendingMovies.isEmpty && !trendingSeries.isEmpty {
            await refreshAddonCatalogs(force: false)
            return
        }

        if let activeLoadTask {
            await activeLoadTask.value
            return
        }

        isLoading = trendingMovies.isEmpty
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

                    self.trendingMovies = movies.results
                    self.trendingSeries = series.results

                    // Top 6 trending movies for the hero carousel
                    let topSix = Array(movies.results.prefix(6))
                    self.spotlightItems = topSix

                    self.prefetchHomeImages()
                    self.syncTopShelfSnapshot()

                    Self.logger.notice("Loaded \(movies.results.count) trending movies and \(series.results.count) trending series")
                    print("[HomeViewModel] Loaded \(movies.results.count) trending movies and \(series.results.count) trending series")

                    // Enrich top hero items & visible row logos off MainActor in parallel via Task handles
                    let spotlightTask = Task { @MainActor [weak self] in
                        await self?.enrichSpotlightItems(topSix)
                    }
                    let rowLogoTask = Task { @MainActor [weak self] in
                        await self?.enrichRowLogos(
                            movies: Array(movies.results.prefix(10)),
                            series: Array(series.results.prefix(10))
                        )
                    }
                    await spotlightTask.value
                    await rowLogoTask.value
                } catch {
                    moviesTask.cancel()
                    seriesTask.cancel()
                    throw error
                }
            } catch {
                self.error = error.localizedDescription
                Self.logger.error("TMDB fetch failed: \(error.localizedDescription, privacy: .public)")
                print("[HomeViewModel] TMDB fetch failed: \(error)")
            }
            await addonCatalogsTask.value
        }

        activeLoadTask = task
        await task.value
    }

    @MainActor
    func refreshAddonCatalogs(force: Bool = false) async {
        let fetched = await AIOStreamsService.shared.fetchAllEnabledCatalogs(forceRefresh: force)
        self.addonCatalogs = fetched
        let urls = fetched.flatMap { catalog in
            catalog.items.prefix(10).compactMap { URL(string: $0.background ?? $0.poster ?? "") }
        }
        AuraImageCache.shared.prefetch(urls: urls, targetSize: CGSize(width: 415, height: 233))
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
    private func enrichRowLogos(movies: [TMDBMovie], series: [TMDBSeries]) async {
        let tmdbService = self.service
        let movieIds = movies.map(\.id)
        let seriesIds = series.map(\.id)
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
            continueWatching = try context.fetch(descriptor)
            prefetchContinueWatchingImages()
            syncTopShelfSnapshot()
        } catch {
            self.error = error.localizedDescription
        }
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
