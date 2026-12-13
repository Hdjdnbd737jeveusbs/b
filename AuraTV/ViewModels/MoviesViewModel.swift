import Foundation
import Observation
import os

enum MovieCategory: String, CaseIterable, Identifiable {
    case popular = "Popular"
    case topRated = "Top Rated"
    case nowPlaying = "Now Playing"
    case upcoming = "Upcoming"

    var id: String { rawValue }
}

@Observable
@MainActor
final class MoviesViewModel {

    // MARK: - Published State

    var popularMovies: [TMDBMovie] = []
    var topRatedMovies: [TMDBMovie] = []
    var nowPlayingMovies: [TMDBMovie] = []
    var upcomingMovies: [TMDBMovie] = []
    var addonMovieCatalogs: [LoadedAddonCatalog] = []
    var selectedCategory: MovieCategory = .popular
    var isLoading: Bool = false
    var error: String?

    // MARK: - Pagination

    private var popularPage: Int = 1
    private var topRatedPage: Int = 1
    private var nowPlayingPage: Int = 1
    private var upcomingPage: Int = 1

    private var popularTotalPages: Int = 1
    private var topRatedTotalPages: Int = 1
    private var nowPlayingTotalPages: Int = 1
    private var upcomingTotalPages: Int = 1

    private var isLoadingMore: Bool = false

    // MARK: - Dependencies

    private let service = TMDBService.shared
    private let imageCache: AuraImageCache
    private var startedPrefetchRequests: [AuraArtworkRequest] = []
    private var activeLoadTask: Task<Void, Never>?
    private var loadGeneration: UInt64 = 0
    private static let logger = Logger(subsystem: "com.auratv.AuraTV", category: "Movies")

    init(imageCache: AuraImageCache? = nil) {
        self.imageCache = imageCache ?? .shared
    }

    private enum InitialMovieCategoryPart: Sendable {
        case popular(TMDBResponse<TMDBMovie>)
        case topRated(TMDBResponse<TMDBMovie>)
        case nowPlaying(TMDBResponse<TMDBMovie>)
        case upcoming(TMDBResponse<TMDBMovie>)
    }

    private nonisolated static func fetchInitialCategories(
        service: TMDBService
    ) async throws -> (TMDBResponse<TMDBMovie>, TMDBResponse<TMDBMovie>, TMDBResponse<TMDBMovie>, TMDBResponse<TMDBMovie>) {
        try await withThrowingTaskGroup(of: InitialMovieCategoryPart.self) { group in
            defer { group.cancelAll() }
            group.addTask { .popular(try await service.fetchPopularMovies(page: 1)) }
            group.addTask { .topRated(try await service.fetchTopRatedMovies(page: 1)) }
            group.addTask { .nowPlaying(try await service.fetchNowPlayingMovies(page: 1)) }
            group.addTask { .upcoming(try await service.fetchUpcomingMovies(page: 1)) }

            var popular: TMDBResponse<TMDBMovie>?
            var topRated: TMDBResponse<TMDBMovie>?
            var nowPlaying: TMDBResponse<TMDBMovie>?
            var upcoming: TMDBResponse<TMDBMovie>?
            for try await part in group {
                switch part {
                case .popular(let res): popular = res
                case .topRated(let res): topRated = res
                case .nowPlaying(let res): nowPlaying = res
                case .upcoming(let res): upcoming = res
                }
            }
            guard let popular, let topRated, let nowPlaying, let upcoming else {
                throw CancellationError()
            }
            return (popular, topRated, nowPlaying, upcoming)
        }
    }

    @MainActor
    func cancelPendingLoad() {
        loadGeneration &+= 1
        activeLoadTask?.cancel()
        activeLoadTask = nil
        isLoading = false
    }

    // MARK: - Initial Load

    /// Loads the first page of all categories.
    @MainActor
    func loadMovies(force: Bool = false) async {
        if !force && !popularMovies.isEmpty {
            await refreshAddonCatalogs(force: false)
            return
        }

        if let activeLoadTask {
            await withTaskCancellationHandler {
                await activeLoadTask.value
            } onCancel: {
                activeLoadTask.cancel()
            }
            return
        }

        loadGeneration &+= 1
        let gen = loadGeneration
        isLoading = popularMovies.isEmpty
        error = nil

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.loadGeneration == gen {
                    self.isLoading = false
                    self.activeLoadTask = nil
                }
            }

            Self.logger.notice("Fetching TMDB movies categories...")
            let addonCatalogTask = Task { @MainActor [weak self] in
                await self?.refreshAddonCatalogs(force: force)
            }
            defer { addonCatalogTask.cancel() }
            do {
                let (popularRes, topRatedRes, nowPlayingRes, upcomingRes) = try await Self.fetchInitialCategories(service: self.service)
                try Task.checkCancellation()
                guard self.loadGeneration == gen else {
                    addonCatalogTask.cancel()
                    return
                }

                self.popularMovies = popularRes.results
                self.popularPage = popularRes.page
                self.popularTotalPages = popularRes.totalPages

                self.topRatedMovies = topRatedRes.results
                self.topRatedPage = topRatedRes.page
                self.topRatedTotalPages = topRatedRes.totalPages

                self.nowPlayingMovies = nowPlayingRes.results
                self.nowPlayingPage = nowPlayingRes.page
                self.nowPlayingTotalPages = nowPlayingRes.totalPages

                self.upcomingMovies = upcomingRes.results
                self.upcomingPage = upcomingRes.page
                self.upcomingTotalPages = upcomingRes.totalPages

                self.prefetchMovies(Array(self.movies(for: self.selectedCategory).prefix(20)))

                Self.logger.notice("Loaded \(popularRes.results.count) popular, \(topRatedRes.results.count) topRated, \(nowPlayingRes.results.count) nowPlaying, \(upcomingRes.results.count) upcoming movies")
            } catch {
                if !DetailViewModel.isCancellationError(error), !Task.isCancelled, self.loadGeneration == gen {
                    self.error = error.localizedDescription
                    Self.logger.error("TMDB movies fetch failed: \(error.localizedDescription, privacy: .public)")
                }
            }
            await addonCatalogTask.value
        }

        activeLoadTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    // MARK: - Load More (Pagination)

    /// Loads the next page for the given category.
    @MainActor
    func loadCategory(category: MovieCategory) async {
        guard !isLoadingMore else { return }

        switch category {
        case .popular:
            guard popularPage < popularTotalPages else { return }
            isLoadingMore = true
            do {
                let response = try await service.fetchPopularMovies(page: popularPage + 1)
                popularMovies.append(contentsOf: response.results)
                popularPage = response.page
                popularTotalPages = response.totalPages
            } catch {
                self.error = error.localizedDescription
            }

        case .topRated:
            guard topRatedPage < topRatedTotalPages else { return }
            isLoadingMore = true
            do {
                let response = try await service.fetchTopRatedMovies(page: topRatedPage + 1)
                topRatedMovies.append(contentsOf: response.results)
                topRatedPage = response.page
                topRatedTotalPages = response.totalPages
            } catch {
                self.error = error.localizedDescription
            }

        case .nowPlaying:
            guard nowPlayingPage < nowPlayingTotalPages else { return }
            isLoadingMore = true
            do {
                let response = try await service.fetchNowPlayingMovies(page: nowPlayingPage + 1)
                nowPlayingMovies.append(contentsOf: response.results)
                nowPlayingPage = response.page
                nowPlayingTotalPages = response.totalPages
            } catch {
                self.error = error.localizedDescription
            }

        case .upcoming:
            guard upcomingPage < upcomingTotalPages else { return }
            isLoadingMore = true
            do {
                let response = try await service.fetchUpcomingMovies(page: upcomingPage + 1)
                upcomingMovies.append(contentsOf: response.results)
                upcomingPage = response.page
                upcomingTotalPages = response.totalPages
            } catch {
                self.error = error.localizedDescription
            }
        }

        isLoadingMore = false
    }

    @MainActor
    func refreshAddonCatalogs(force: Bool = false) async {
        let all = await AIOStreamsService.shared.fetchAllEnabledCatalogs(forceRefresh: force)
        self.addonMovieCatalogs = all.filter { $0.mediaType.lowercased() == "movie" }
    }

    @MainActor
    func prefetchMovies(
        _ items: [TMDBMovie],
        useListMode: Bool = false,
        customPosters: [Int: String] = [:],
        customBackdrops: [Int: String] = [:]
    ) {
        stopPrefetchingCurrent()
        if useListMode {
            let posterURLs = items.prefix(12).compactMap { movie in
                let path = customPosters[movie.id] ?? movie.posterPath ?? movie.backdropPath
                return AuraArtworkURLBuilder.primaryURL(path: path, role: .listRowPoster)
            }
            startedPrefetchRequests = imageCache.prefetch(
                urls: posterURLs,
                role: .listRowPoster,
                logicalSize: CGSize(width: 96, height: 144),
                limit: 8
            )
        } else {
            let cardURLs = items.prefix(12).compactMap { movie in
                let path = customBackdrops[movie.id] ?? movie.backdropPath ?? movie.posterPath
                return AuraArtworkURLBuilder.primaryURL(path: path, role: .catalogCard)
            }
            startedPrefetchRequests = imageCache.prefetch(
                urls: cardURLs,
                role: .catalogCard,
                limit: 8
            )
        }
    }

    @MainActor
    func stopPrefetchingCurrent() {
        guard !startedPrefetchRequests.isEmpty else { return }
        imageCache.stopPrefetchRequests(startedPrefetchRequests)
        startedPrefetchRequests.removeAll()
    }

    // MARK: - Helpers

    /// Returns the movies array for a given category.
    func movies(for category: MovieCategory) -> [TMDBMovie] {
        switch category {
        case .popular: return popularMovies
        case .topRated: return topRatedMovies
        case .nowPlaying: return nowPlayingMovies
        case .upcoming: return upcomingMovies
        }
    }

    /// Whether more pages are available for the given category.
    func hasMorePages(for category: MovieCategory) -> Bool {
        switch category {
        case .popular: return popularPage < popularTotalPages
        case .topRated: return topRatedPage < topRatedTotalPages
        case .nowPlaying: return nowPlayingPage < nowPlayingTotalPages
        case .upcoming: return upcomingPage < upcomingTotalPages
        }
    }
}

#if DEBUG
extension MoviesViewModel {
    @MainActor
    func applyDebugCatalogPreviewIfEmpty() {
        guard popularMovies.isEmpty else { return }
        let seed = [
            TMDBMovie(id: 37724, title: "Skyfall", overview: "James Bond investigates an attack on MI6.", posterPath: "/d0IVecFQvsGdSbnMAHqiYsNYaJT.jpg", backdropPath: "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg", releaseDate: "2012-10-25", voteAverage: 7.3, genreIds: [28, 12], adult: false, popularity: 80.0),
            TMDBMovie(id: 335984, title: "Blade Runner 2049", overview: "A young blade runner discovers a long-buried secret.", posterPath: "/gajva2L0rPYkEWjzgFlBXCAVBE5.jpg", backdropPath: "/gNdLJU9TxrpGx4dkZidjys3fyy0.jpg", releaseDate: "2017-10-04", voteAverage: 7.6, genreIds: [878, 18], adult: false, popularity: 75.0),
            TMDBMovie(id: 157336, title: "Interstellar", overview: "Explorers travel through a wormhole in space.", posterPath: "/yQvGrMoipbRoddT0ZR8tPoR7NfX.jpg", backdropPath: "/8sNiAPPYU14PUepFNeSNGUTiHW.jpg", releaseDate: "2014-11-05", voteAverage: 8.4, genreIds: [12, 18, 878], adult: false, popularity: 90.0),
            TMDBMovie(id: 438631, title: "Dune", overview: "Paul Atreides travels to the most dangerous planet.", posterPath: "/v1tRXZ4JtD2Iv6fjkPvT4GiwslV.jpg", backdropPath: "/xS0g3s4blsiPmtpjjb7chFjI1ip.jpg", releaseDate: "2021-09-15", voteAverage: 7.8, genreIds: [878, 12], adult: false, popularity: 85.0),
            TMDBMovie(id: 693134, title: "Dune: Part Two", overview: "Paul Atreides unites with Chani and the Fremen.", posterPath: "/6izwz7rsy95ARzTR3poZ8H6c5pp.jpg", backdropPath: "/eZ239CUp1d6OryZEBPnO2n87gMG.jpg", releaseDate: "2024-02-27", voteAverage: 8.2, genreIds: [878, 12], adult: false, popularity: 94.0),
            TMDBMovie(id: 361743, title: "Top Gun: Maverick", overview: "Maverick confronts ghosts of his past while training graduates.", posterPath: "/n0YuM4f5lvGAP6MAW2kBIzugXnc.jpg", backdropPath: "/AaV1YIdWKnjAIAOe8UUKBFm327v.jpg", releaseDate: "2022-05-24", voteAverage: 8.2, genreIds: [28, 18], adult: false, popularity: 88.0),
            TMDBMovie(id: 872585, title: "Oppenheimer", overview: "The story of J. Robert Oppenheimer and the atomic bomb.", posterPath: "/8Gxv8gSFCU0XGDykEGv7zR1n2ua.jpg", backdropPath: "/neeNHeXjMF5fXoCJRsOmkNGC7q.jpg", releaseDate: "2023-07-19", voteAverage: 8.1, genreIds: [18, 36], adult: false, popularity: 86.0),
            TMDBMovie(id: 155, title: "The Dark Knight", overview: "Batman raises the stakes in his war on crime.", posterPath: "/qJ2tW6WMUDux911r6m7haRef0WH.jpg", backdropPath: "/cfT29Im5VDvjE0RpyKOSdCKZal7.jpg", releaseDate: "2008-07-16", voteAverage: 8.5, genreIds: [18, 28, 80], adult: false, popularity: 92.0)
        ]
        popularMovies = seed
        topRatedMovies = seed
        nowPlayingMovies = seed
        upcomingMovies = seed
    }
}
#endif
