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
    private var activeLoadTask: Task<Void, Never>?
    private static let logger = Logger(subsystem: "com.auratv.AuraTV", category: "Movies")

    // MARK: - Initial Load

    /// Loads the first page of all categories.
    @MainActor
    func loadMovies(force: Bool = false) async {
        if !force && !popularMovies.isEmpty {
            await refreshAddonCatalogs(force: false)
            return
        }

        if let activeLoadTask {
            await activeLoadTask.value
            return
        }

        isLoading = popularMovies.isEmpty
        error = nil

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.isLoading = false
                self.activeLoadTask = nil
            }

            Self.logger.notice("Fetching TMDB movies categories...")
            let addonCatalogTask = Task { @MainActor [weak self] in
                await self?.refreshAddonCatalogs(force: force)
            }
            defer { addonCatalogTask.cancel() }
            do {
                let svc = self.service
                let (popularRes, topRatedRes, nowPlayingRes, upcomingRes) = try await Task.detached(priority: .userInitiated) {
                    let popularTask = Task { try await svc.fetchPopularMovies(page: 1) }
                    let topRatedTask = Task { try await svc.fetchTopRatedMovies(page: 1) }
                    let nowPlayingTask = Task { try await svc.fetchNowPlayingMovies(page: 1) }
                    let upcomingTask = Task { try await svc.fetchUpcomingMovies(page: 1) }
                    do {
                        let p = try await popularTask.value
                        let t = try await topRatedTask.value
                        let n = try await nowPlayingTask.value
                        let u = try await upcomingTask.value
                        return (p, t, n, u)
                    } catch {
                        popularTask.cancel()
                        topRatedTask.cancel()
                        nowPlayingTask.cancel()
                        upcomingTask.cancel()
                        throw error
                    }
                }.value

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
                print("[MoviesViewModel] Loaded \(popularRes.results.count) popular movies")
            } catch {
                self.error = error.localizedDescription
                Self.logger.error("TMDB movies fetch failed: \(error.localizedDescription, privacy: .public)")
                print("[MoviesViewModel] TMDB fetch failed: \(error)")
            }
            await addonCatalogTask.value
        }

        activeLoadTask = task
        await task.value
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
    func prefetchMovies(_ items: [TMDBMovie]) {
        let posterURLs = items.compactMap { service.imageURL(path: $0.posterPath, size: "w500") }
        AuraImageCache.shared.prefetch(urls: posterURLs, targetSize: CGSize(width: 268, height: 402))
    }

    @MainActor
    func stopPrefetchingCurrent() {
        let posterURLs = movies(for: selectedCategory).prefix(20).compactMap {
            service.imageURL(path: $0.posterPath, size: "w500")
        }
        AuraImageCache.shared.stopPrefetching(urls: posterURLs, targetSize: CGSize(width: 268, height: 402))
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
