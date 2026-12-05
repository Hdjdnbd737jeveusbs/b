import Foundation
import Observation

@Observable
@MainActor
final class SearchViewModel {

    // MARK: - Published State

    var query: String = "" {
        didSet {
            handleQueryChange()
        }
    }
    var searchResults: [TMDBSearchResult] = []
    var addonSearchResults: [StremioMetaPreview] = []
    var recentSearches: [String] = RecentSearchStore.load()
    var isSearching: Bool = false
    var error: String?

    // MARK: - Debounce

    private var searchTask: Task<Void, Never>?
    private let debounceInterval: Duration = .milliseconds(300)

    // MARK: - Dependencies

    private let service = TMDBService.shared

    // MARK: - Search

    private nonisolated static func performSearch(
        query: String,
        service: TMDBService
    ) async throws -> ([TMDBSearchResult], [StremioMetaPreview]) {
        async let tmdbResults: [TMDBSearchResult] = {
            let response = try await service.searchMulti(query: query, page: 1)
            return response.results.filter { result in
                result.mediaType == "movie" || result.mediaType == "tv"
            }
        }()
        async let addonMatches = AIOStreamsService.shared.searchEnabledCatalogs(query: query)
        return try await (tmdbResults, addonMatches)
    }

    /// Performs a debounced 300ms off-MainActor multi-search against TMDB.
    @MainActor
    func search() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmed.isEmpty else {
            searchResults = []
            addonSearchResults = []
            isSearching = false
            return
        }

        isSearching = true
        error = nil
        defer {
            if query.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed || Task.isCancelled {
                isSearching = false
            }
        }

        do {
            let (filtered, addonMatches) = try await Self.performSearch(query: trimmed, service: service)
            try Task.checkCancellation()
            guard query.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed else { return }
            searchResults = filtered
            addonSearchResults = addonMatches
            prefetchResults(filtered)
            if (!filtered.isEmpty || !addonMatches.isEmpty) && trimmed.count >= 2 {
                recentSearches = RecentSearchStore.add(trimmed)
            }
        } catch {
            guard !DetailViewModel.isCancellationError(error), !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }

    @MainActor
    func selectRecentSearch(_ term: String) {
        searchTask?.cancel()
        query = term
    }

    @MainActor
    func recordSelection(_ term: String) {
        recentSearches = RecentSearchStore.add(term)
    }

    @MainActor
    func clearRecentSearches() {
        RecentSearchStore.clear()
        recentSearches = []
    }

    /// Clears the search state.
    @MainActor
    func clearSearch() {
        searchTask?.cancel()
        query = ""
        searchResults = []
        addonSearchResults = []
        isSearching = false
        error = nil
    }

    @MainActor
    private func prefetchResults(_ results: [TMDBSearchResult]) {
        let urls = results.prefix(16).compactMap {
            service.imageURL(path: $0.backdropPath ?? $0.posterPath, size: "w780")
        }
        AuraImageCache.shared.prefetch(urls: urls, targetSize: CGSize(width: 380, height: 214))
    }

    @MainActor
    func stopPrefetching() {
        searchTask?.cancel()
        let urls = searchResults.prefix(16).compactMap {
            service.imageURL(path: $0.backdropPath ?? $0.posterPath, size: "w780")
        }
        AuraImageCache.shared.stopPrefetching(urls: urls, targetSize: CGSize(width: 380, height: 214))
    }

    // MARK: - Private

    private func handleQueryChange() {
        searchTask?.cancel()

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            searchResults = []
            addonSearchResults = []
            isSearching = false
            error = nil
            return
        }

        let delay = debounceInterval
        searchTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                // Task was cancelled during debounce — do nothing
                return
            }

            // Double-check this is still the current task
            guard let self, !Task.isCancelled else { return }
            await self.search()
        }
    }
}

#if DEBUG
extension SearchViewModel {
    @MainActor
    func applyDebugSearchPreview(query term: String) {
        searchTask?.cancel()
        query = term
        if searchResults.isEmpty {
            searchResults = [
                TMDBSearchResult(id: 37724, mediaType: "movie", title: "Skyfall", name: nil, overview: "James Bond investigates an attack on MI6.", posterPath: "/d0IVecFQvsGdSbnMAHqiYsNYaJT.jpg", backdropPath: "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg", releaseDate: "2012-10-25", firstAirDate: nil, voteAverage: 7.3, genreIds: [28, 12]),
                TMDBSearchResult(id: 1396, mediaType: "tv", title: nil, name: "Breaking Bad", overview: "A chemistry teacher turns to manufacturing.", posterPath: "/ggFHVNu6YYI5L9pCfOacjizRGt.jpg", backdropPath: "/tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg", releaseDate: nil, firstAirDate: "2008-01-20", voteAverage: 8.9, genreIds: [18, 80])
            ]
        }
    }
}
#endif
