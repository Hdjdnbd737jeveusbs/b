import Foundation
import Observation
import os

enum SeriesCategory: String, CaseIterable, Identifiable {
    case popular = "Popular"
    case topRated = "Top Rated"
    case airingToday = "Airing Today"
    case onTheAir = "On The Air"

    var id: String { rawValue }
}

@Observable
@MainActor
final class SeriesViewModel {

    // MARK: - Published State

    var popularSeries: [TMDBSeries] = []
    var topRatedSeries: [TMDBSeries] = []
    var airingTodaySeries: [TMDBSeries] = []
    var onTheAirSeries: [TMDBSeries] = []
    var addonSeriesCatalogs: [LoadedAddonCatalog] = []
    var selectedCategory: SeriesCategory = .popular
    var isLoading: Bool = false
    var error: String?

    // MARK: - Pagination

    private var popularPage: Int = 1
    private var topRatedPage: Int = 1
    private var airingTodayPage: Int = 1
    private var onTheAirPage: Int = 1

    private var popularTotalPages: Int = 1
    private var topRatedTotalPages: Int = 1
    private var airingTodayTotalPages: Int = 1
    private var onTheAirTotalPages: Int = 1

    private var isLoadingMore: Bool = false

    // MARK: - Dependencies

    private let service = TMDBService.shared
    private let imageCache: AuraImageCache
    private var startedPrefetchRequests: [AuraArtworkRequest] = []
    private var activeLoadTask: Task<Void, Never>?
    private var loadGeneration: UInt64 = 0
    private static let logger = Logger(subsystem: "com.auratv.AuraTV", category: "Series")

    init(imageCache: AuraImageCache? = nil) {
        self.imageCache = imageCache ?? .shared
    }

    private enum InitialSeriesCategoryPart: Sendable {
        case popular(TMDBResponse<TMDBSeries>)
        case topRated(TMDBResponse<TMDBSeries>)
        case airingToday(TMDBResponse<TMDBSeries>)
        case onTheAir(TMDBResponse<TMDBSeries>)
    }

    private nonisolated static func fetchInitialCategories(
        service: TMDBService
    ) async throws -> (TMDBResponse<TMDBSeries>, TMDBResponse<TMDBSeries>, TMDBResponse<TMDBSeries>, TMDBResponse<TMDBSeries>) {
        try await withThrowingTaskGroup(of: InitialSeriesCategoryPart.self) { group in
            defer { group.cancelAll() }
            group.addTask { .popular(try await service.fetchPopularSeries(page: 1)) }
            group.addTask { .topRated(try await service.fetchTopRatedSeries(page: 1)) }
            group.addTask { .airingToday(try await service.fetchAiringTodaySeries(page: 1)) }
            group.addTask { .onTheAir(try await service.fetchOnTheAirSeries(page: 1)) }

            var popular: TMDBResponse<TMDBSeries>?
            var topRated: TMDBResponse<TMDBSeries>?
            var airingToday: TMDBResponse<TMDBSeries>?
            var onTheAir: TMDBResponse<TMDBSeries>?
            for try await part in group {
                switch part {
                case .popular(let res): popular = res
                case .topRated(let res): topRated = res
                case .airingToday(let res): airingToday = res
                case .onTheAir(let res): onTheAir = res
                }
            }
            guard let popular, let topRated, let airingToday, let onTheAir else {
                throw CancellationError()
            }
            return (popular, topRated, airingToday, onTheAir)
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
    func loadSeries(force: Bool = false) async {
        if !force && !popularSeries.isEmpty {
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
        isLoading = popularSeries.isEmpty
        error = nil

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.loadGeneration == gen {
                    self.isLoading = false
                    self.activeLoadTask = nil
                }
            }

            Self.logger.notice("Fetching TMDB series categories...")
            let addonCatalogTask = Task { @MainActor [weak self] in
                await self?.refreshAddonCatalogs(force: force)
            }
            defer { addonCatalogTask.cancel() }
            do {
                let (popularRes, topRatedRes, airingTodayRes, onTheAirRes) = try await Self.fetchInitialCategories(service: self.service)
                try Task.checkCancellation()
                guard self.loadGeneration == gen else {
                    addonCatalogTask.cancel()
                    return
                }

                self.popularSeries = popularRes.results
                self.popularPage = popularRes.page
                self.popularTotalPages = popularRes.totalPages

                self.topRatedSeries = topRatedRes.results
                self.topRatedPage = topRatedRes.page
                self.topRatedTotalPages = topRatedRes.totalPages

                self.airingTodaySeries = airingTodayRes.results
                self.airingTodayPage = airingTodayRes.page
                self.airingTodayTotalPages = airingTodayRes.totalPages

                self.onTheAirSeries = onTheAirRes.results
                self.onTheAirPage = onTheAirRes.page
                self.onTheAirTotalPages = onTheAirRes.totalPages

                self.prefetchSeries(Array(self.series(for: self.selectedCategory).prefix(20)))

                Self.logger.notice("Loaded \(popularRes.results.count) popular, \(topRatedRes.results.count) topRated, \(airingTodayRes.results.count) airingToday, \(onTheAirRes.results.count) onTheAir series")
            } catch {
                if !DetailViewModel.isCancellationError(error), !Task.isCancelled, self.loadGeneration == gen {
                    self.error = error.localizedDescription
                    Self.logger.error("TMDB series fetch failed: \(error.localizedDescription, privacy: .public)")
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
    func loadCategory(category: SeriesCategory) async {
        guard !isLoadingMore else { return }

        switch category {
        case .popular:
            guard popularPage < popularTotalPages else { return }
            isLoadingMore = true
            do {
                let response = try await service.fetchPopularSeries(page: popularPage + 1)
                popularSeries.append(contentsOf: response.results)
                popularPage = response.page
                popularTotalPages = response.totalPages
            } catch {
                self.error = error.localizedDescription
            }

        case .topRated:
            guard topRatedPage < topRatedTotalPages else { return }
            isLoadingMore = true
            do {
                let response = try await service.fetchTopRatedSeries(page: topRatedPage + 1)
                topRatedSeries.append(contentsOf: response.results)
                topRatedPage = response.page
                topRatedTotalPages = response.totalPages
            } catch {
                self.error = error.localizedDescription
            }

        case .airingToday:
            guard airingTodayPage < airingTodayTotalPages else { return }
            isLoadingMore = true
            do {
                let response = try await service.fetchAiringTodaySeries(page: airingTodayPage + 1)
                airingTodaySeries.append(contentsOf: response.results)
                airingTodayPage = response.page
                airingTodayTotalPages = response.totalPages
            } catch {
                self.error = error.localizedDescription
            }

        case .onTheAir:
            guard onTheAirPage < onTheAirTotalPages else { return }
            isLoadingMore = true
            do {
                let response = try await service.fetchOnTheAirSeries(page: onTheAirPage + 1)
                onTheAirSeries.append(contentsOf: response.results)
                onTheAirPage = response.page
                onTheAirTotalPages = response.totalPages
            } catch {
                self.error = error.localizedDescription
            }
        }

        isLoadingMore = false
    }

    @MainActor
    func refreshAddonCatalogs(force: Bool = false) async {
        let all = await AIOStreamsService.shared.fetchAllEnabledCatalogs(forceRefresh: force)
        self.addonSeriesCatalogs = all.filter {
            let t = $0.mediaType.lowercased()
            return t == "series" || t == "tv" || t == "anime"
        }
    }

    @MainActor
    func prefetchSeries(
        _ items: [TMDBSeries],
        customBackdrops: [Int: String] = [:]
    ) {
        stopPrefetchingCurrent()
        let backdropURLs = items.prefix(12).compactMap { show in
            let path = customBackdrops[show.id] ?? show.backdropPath ?? show.posterPath
            return AuraArtworkURLBuilder.primaryURL(path: path, role: .catalogCard)
        }
        startedPrefetchRequests = imageCache.prefetch(
            urls: backdropURLs,
            role: .catalogCard,
            limit: 8
        )
    }

    @MainActor
    func stopPrefetchingCurrent() {
        guard !startedPrefetchRequests.isEmpty else { return }
        imageCache.stopPrefetchRequests(startedPrefetchRequests)
        startedPrefetchRequests.removeAll()
    }

    // MARK: - Helpers

    /// Returns the series array for a given category.
    func series(for category: SeriesCategory) -> [TMDBSeries] {
        switch category {
        case .popular: return popularSeries
        case .topRated: return topRatedSeries
        case .airingToday: return airingTodaySeries
        case .onTheAir: return onTheAirSeries
        }
    }

    /// Whether more pages are available for the given category.
    func hasMorePages(for category: SeriesCategory) -> Bool {
        switch category {
        case .popular: return popularPage < popularTotalPages
        case .topRated: return topRatedPage < topRatedTotalPages
        case .airingToday: return airingTodayPage < airingTodayTotalPages
        case .onTheAir: return onTheAirPage < onTheAirTotalPages
        }
    }
}

#if DEBUG
extension SeriesViewModel {
    @MainActor
    func applyDebugCatalogPreviewIfEmpty() {
        guard popularSeries.isEmpty else { return }
        let simulateBrokenPrimaryBackdrop = ProcessInfo.processInfo.arguments.contains("-catalogFallback")
        let ringsBackdropPath = simulateBrokenPrimaryBackdrop
            ? "/nonexistent_broken_backdrop_phase072.jpg"
            : "/uVOcz7JBOuZxsx9IYpx6Ah174LX.jpg"
        let seed = [
            TMDBSeries(id: 1396, name: "Breaking Bad", overview: "A chemistry teacher turns to manufacturing.", posterPath: "/anFx9aTOOYqgS3v7x3R84Kz67ly.jpg", backdropPath: "/tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg", firstAirDate: "2008-01-20", voteAverage: 9.0, genreIds: [18, 80], popularity: 95.0, originCountry: ["US"]),
            TMDBSeries(id: 84773, name: "The Lord of the Rings: The Rings of Power", overview: "Epic drama set thousands of years before The Hobbit.", posterPath: "/bMXWXKM9ydUmMTNvDnYo9QtCBRt.jpg", backdropPath: ringsBackdropPath, firstAirDate: "2022-09-01", voteAverage: 7.2, genreIds: [10759, 10765], popularity: 89.0, originCountry: ["US"]),
            TMDBSeries(id: 95396, name: "Severance", overview: "Employees undergo surgical separation of memories.", posterPath: "/pPHpeI2X1qEd1CS1SeyrdhZ4qnT.jpg", backdropPath: "/ixgFmf1X59PUZam2qbAfskx2gQr.jpg", firstAirDate: "2022-02-18", voteAverage: 8.7, genreIds: [18, 9648], popularity: 86.0, originCountry: ["US"]),
            TMDBSeries(id: 100088, name: "The Last of Us", overview: "Twenty years after modern civilization was destroyed.", posterPath: "/dmo6TYuuJgaYinXBPjrgG9mB5od.jpg", backdropPath: "/lY2DhbA7Hy44fAKddr06UrXWWaQ.jpg", firstAirDate: "2023-01-15", voteAverage: 8.8, genreIds: [10765, 18], popularity: 88.0, originCountry: ["US"]),
            TMDBSeries(id: 60059, name: "Better Call Saul", overview: "The trials and tribulations of criminal lawyer Jimmy McGill.", posterPath: "/fC2HDm5t0kHl7mTm7jxMR31b7by.jpg", backdropPath: "/rfxryDIv8huejujg4JueDJx8zCz.jpg", firstAirDate: "2015-02-08", voteAverage: 8.7, genreIds: [80, 18], popularity: 82.0, originCountry: ["US"]),
            TMDBSeries(id: 94997, name: "House of the Dragon", overview: "The Targaryen dynasty is at the absolute apex of its power.", posterPath: "/7V0Ebks0GgpKvQ7QbLAIdX5dos4.jpg", backdropPath: "/577eXC8wFQT0eUrJcgznSiFPRmk.jpg", firstAirDate: "2022-08-21", voteAverage: 8.4, genreIds: [10765, 18], popularity: 91.0, originCountry: ["US"]),
            TMDBSeries(id: 83867, name: "Andor", overview: "Cassian Andor discovers the difference he can make against the Empire.", posterPath: "/khZqmwHQicTYoS7Flreb9EddFZC.jpg", backdropPath: "/ajztm40qDPqMONaSJhQ2PaNe2Xd.jpg", firstAirDate: "2022-09-21", voteAverage: 8.3, genreIds: [10765, 10759], popularity: 80.0, originCountry: ["US"]),
            TMDBSeries(id: 1399, name: "Game of Thrones", overview: "Seven noble families fight for control of Westeros.", posterPath: "/1XS1oqL89opfnbLl8WnZY1O1uJx.jpg", backdropPath: "/zZqpAXxVSBtxV9qPBcscfXBcL2w.jpg", firstAirDate: "2011-04-17", voteAverage: 8.4, genreIds: [10765, 18], popularity: 96.0, originCountry: ["US"])
        ]
        popularSeries = seed
        topRatedSeries = seed
        airingTodaySeries = seed
        onTheAirSeries = seed
    }
}
#endif
