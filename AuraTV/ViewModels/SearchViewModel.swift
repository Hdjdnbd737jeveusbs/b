import Foundation
import Observation

// MARK: - Search Payload & Query Resolver (Movies, Series, Networks, Studios, Franchises)

struct AuraSearchResponsePayload: Sendable {
    let results: [TMDBSearchResult]
    let addonResults: [StremioMetaPreview]
    let contextBanner: String?

    init(
        results: [TMDBSearchResult],
        addonResults: [StremioMetaPreview] = [],
        contextBanner: String? = nil
    ) {
        self.results = results
        self.addonResults = addonResults
        self.contextBanner = contextBanner
    }
}

struct AuraSearchNetworkMatch: Equatable, Sendable {
    let id: Int
    let displayName: String
}

struct AuraSearchFranchiseAlias: Equatable, Sendable {
    let displayName: String
    let collectionQuery: String
    let fallbackSearchQuery: String
}

enum AuraSearchQueryResolver {
    private static let networkMap: [String: AuraSearchNetworkMatch] = [
        "hbo": .init(id: 49, displayName: "HBO"),
        "max": .init(id: 3186, displayName: "Max"),
        "hbo max": .init(id: 3186, displayName: "Max"),
        "cbs": .init(id: 16, displayName: "CBS"),
        "netflix": .init(id: 213, displayName: "Netflix"),
        "apple tv": .init(id: 2552, displayName: "Apple TV+"),
        "apple tv+": .init(id: 2552, displayName: "Apple TV+"),
        "apple": .init(id: 2552, displayName: "Apple TV+"),
        "disney+": .init(id: 2739, displayName: "Disney+"),
        "disney plus": .init(id: 2739, displayName: "Disney+"),
        "amc": .init(id: 174, displayName: "AMC"),
        "fx": .init(id: 88, displayName: "FX"),
        "bbc": .init(id: 4, displayName: "BBC"),
        "bbc one": .init(id: 4, displayName: "BBC One"),
        "nbc": .init(id: 6, displayName: "NBC"),
        "abc": .init(id: 2, displayName: "ABC"),
        "showtime": .init(id: 67, displayName: "Showtime"),
        "hulu": .init(id: 453, displayName: "Hulu"),
        "prime video": .init(id: 1024, displayName: "Prime Video"),
        "amazon": .init(id: 1024, displayName: "Prime Video"),
        "paramount+": .init(id: 4330, displayName: "Paramount+"),
        "paramount plus": .init(id: 4330, displayName: "Paramount+"),
        "peacock": .init(id: 3353, displayName: "Peacock"),
        "starz": .init(id: 318, displayName: "Starz"),
        "fox": .init(id: 19, displayName: "FOX"),
        "cw": .init(id: 71, displayName: "The CW"),
        "the cw": .init(id: 71, displayName: "The CW"),
        "syfy": .init(id: 77, displayName: "Syfy"),
        "tnt": .init(id: 41, displayName: "TNT")
    ]

    private static let franchiseAliases: [String: AuraSearchFranchiseAlias] = [
        "mcu": .init(displayName: "Marvel Cinematic Universe", collectionQuery: "Avengers", fallbackSearchQuery: "Marvel"),
        "lotr": .init(displayName: "The Lord of the Rings", collectionQuery: "The Lord of the Rings", fallbackSearchQuery: "Lord of the Rings"),
        "asoiaf": .init(displayName: "A Song of Ice and Fire", collectionQuery: "Game of Thrones", fallbackSearchQuery: "Game of Thrones"),
        "007": .init(displayName: "James Bond", collectionQuery: "James Bond", fallbackSearchQuery: "James Bond"),
        "james bond": .init(displayName: "James Bond", collectionQuery: "James Bond", fallbackSearchQuery: "James Bond"),
        "dceu": .init(displayName: "DC Universe", collectionQuery: "Justice League", fallbackSearchQuery: "Batman"),
        "dcu": .init(displayName: "DC Universe", collectionQuery: "Justice League", fallbackSearchQuery: "Superman"),
        "wizarding world": .init(displayName: "Harry Potter", collectionQuery: "Harry Potter", fallbackSearchQuery: "Harry Potter"),
        "star wars": .init(displayName: "Star Wars", collectionQuery: "Star Wars", fallbackSearchQuery: "Star Wars"),
        "fast and furious": .init(displayName: "Fast & Furious", collectionQuery: "The Fast and the Furious", fallbackSearchQuery: "Fast & Furious"),
        "jurassic": .init(displayName: "Jurassic Park", collectionQuery: "Jurassic Park", fallbackSearchQuery: "Jurassic"),
        "mission impossible": .init(displayName: "Mission: Impossible", collectionQuery: "Mission: Impossible", fallbackSearchQuery: "Mission: Impossible")
    ]

    static func normalizedQuery(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .lowercased()
    }

    static func matchNetwork(for rawQuery: String) -> AuraSearchNetworkMatch? {
        networkMap[normalizedQuery(rawQuery)]
    }

    static func matchFranchiseAlias(for rawQuery: String) -> AuraSearchFranchiseAlias? {
        franchiseAliases[normalizedQuery(rawQuery)]
    }

    static func deduplicate(_ items: [TMDBSearchResult]) -> [TMDBSearchResult] {
        var seen = Set<String>()
        var output: [TMDBSearchResult] = []
        output.reserveCapacity(items.count)
        for item in items {
            if seen.insert(item.uniqueKey).inserted {
                output.append(item)
            }
        }
        return output
    }
}

// MARK: - Search ViewModel (Debounced, Generation-Guarded, Duplicate-Safe)

@Observable
@MainActor
final class SearchViewModel {

    typealias SearchExecutor = @Sendable (String) async throws -> AuraSearchResponsePayload

    // MARK: - Published State

    var query: String = "" {
        didSet {
            if query != oldValue {
                handleQueryChange()
            }
        }
    }
    var searchResults: [TMDBSearchResult] = []
    var addonSearchResults: [StremioMetaPreview] = []
    var recentSearches: [String] = RecentSearchStore.load()
    var matchedContextBanner: String?
    var isSearching: Bool = false
    var isDebouncePending: Bool = false
    var hasCompletedSearch: Bool = false
    var error: String?

    // MARK: - Cancellation, Generation & Duplicate Guards

    struct SearchBackend: Sendable {
        var searchMulti: @Sendable (String) async throws -> TMDBSearchResponse
        var discoverNetworkSeries: @Sendable (Int) async throws -> TMDBResponse<TMDBSeries>
        var searchCollections: @Sendable (String) async throws -> TMDBResponse<TMDBCollectionSummary>
        var fetchCollection: @Sendable (Int) async throws -> TMDBCollectionDetail
        var searchCompanies: @Sendable (String) async throws -> TMDBResponse<TMDBCompany>
        var discoverCompanyMovies: @Sendable (Int) async throws -> TMDBResponse<TMDBMovie>
        var discoverCompanySeries: @Sendable (Int) async throws -> TMDBResponse<TMDBSeries>
        var searchAddonCatalogs: @Sendable (String) async -> [StremioMetaPreview]

        static func live(service: TMDBService = .shared) -> SearchBackend {
            SearchBackend(
                searchMulti: { query in try await service.searchMulti(query: query, page: 1) },
                discoverNetworkSeries: { id in try await service.discoverSeries(networkId: id, page: 1) },
                searchCollections: { query in try await service.searchCollections(query: query, page: 1) },
                fetchCollection: { id in try await service.fetchCollection(id: id) },
                searchCompanies: { query in try await service.searchCompanies(query: query, page: 1) },
                discoverCompanyMovies: { id in try await service.discoverMovies(companyId: id, page: 1) },
                discoverCompanySeries: { id in try await service.discoverSeries(companyId: id, page: 1) },
                searchAddonCatalogs: { query in await AIOStreamsService.shared.searchEnabledCatalogs(query: query) }
            )
        }
    }

    private struct CachedSearchEntry {
        let payload: AuraSearchResponsePayload
        let cachedAt: Date
    }

    private static let cacheTTLSeconds: TimeInterval = 60
    private static let maxCachedQueries: Int = 24

    private var searchTask: Task<Void, Never>?
    private var searchGeneration: UInt64 = 0
    private var lastCompletedNormalizedQuery: String?
    private var inFlightNormalizedQuery: String?
    private var queryCache: [String: CachedSearchEntry] = [:]
    private let debounceInterval: Duration
    private let searchExecutor: SearchExecutor

    // MARK: - Dependencies

    private let service = TMDBService.shared

    init(
        debounceInterval: Duration = .milliseconds(300),
        searchExecutor: SearchExecutor? = nil
    ) {
        self.debounceInterval = debounceInterval
        self.searchExecutor = searchExecutor ?? { query in
            try await Self.executeLiveSearch(query: query, backend: .live(service: TMDBService.shared))
        }
    }

    // MARK: - Live Multi-Category Search (Bounded Parallel TaskGroup, Zero async let)

    private enum Stage1SearchPart: Sendable {
        case multi(Result<TMDBSearchResponse, Error>)
        case network(TMDBResponse<TMDBSeries>?)
        case collections(TMDBResponse<TMDBCollectionSummary>?)
        case companies(TMDBResponse<TMDBCompany>?)
        case addons([StremioMetaPreview])
    }

    private enum StudioDiscoverPart: Sendable {
        case movies([TMDBMovie])
        case series([TMDBSeries])
    }

    nonisolated static func executeLiveSearch(
        query: String,
        backend: SearchBackend = .live()
    ) async throws -> AuraSearchResponsePayload {
        try Task.checkCancellation()

        let matchedNetwork = AuraSearchQueryResolver.matchNetwork(for: query)
        let franchiseAlias = matchedNetwork == nil ? AuraSearchQueryResolver.matchFranchiseAlias(for: query) : nil
        let shouldQueryCollections = matchedNetwork == nil
        let collectionTerm = franchiseAlias?.collectionQuery ?? query
        let shouldQueryCompanies = matchedNetwork == nil && franchiseAlias == nil && query.count >= 2

        // Stage 1: Run independent category lookups concurrently in a single bounded task group.
        var multiResult: Result<TMDBSearchResponse, Error>?
        var networkResponse: TMDBResponse<TMDBSeries>?
        var collectionsResponse: TMDBResponse<TMDBCollectionSummary>?
        var companiesResponse: TMDBResponse<TMDBCompany>?
        var addonMatches: [StremioMetaPreview] = []

        await withTaskGroup(of: Stage1SearchPart.self) { group in
            group.addTask {
                do {
                    return .multi(.success(try await backend.searchMulti(query)))
                } catch {
                    return .multi(.failure(error))
                }
            }
            if let matchedNetwork {
                let networkId = matchedNetwork.id
                group.addTask {
                    .network(try? await backend.discoverNetworkSeries(networkId))
                }
            }
            if shouldQueryCollections {
                group.addTask {
                    .collections(try? await backend.searchCollections(collectionTerm))
                }
            }
            if shouldQueryCompanies {
                group.addTask {
                    .companies(try? await backend.searchCompanies(query))
                }
            }
            group.addTask {
                .addons(await backend.searchAddonCatalogs(query))
            }

            for await part in group {
                switch part {
                case .multi(let res): multiResult = res
                case .network(let res): networkResponse = res
                case .collections(let res): collectionsResponse = res
                case .companies(let res): companiesResponse = res
                case .addons(let res): addonMatches = res
                }
            }
        }

        try Task.checkCancellation()

        var mergedResults: [TMDBSearchResult] = []
        var contextBanner: String?
        var primaryError: Error?

        // 1. Primary Movies & TV Series search
        switch multiResult {
        case .success(let multi):
            mergedResults.append(contentsOf: multi.results.filter {
                $0.mediaType == "movie" || $0.mediaType == "tv"
            })
        case .failure(let error):
            if DetailViewModel.isCancellationError(error) || Task.isCancelled {
                throw CancellationError()
            }
            primaryError = error
        case .none:
            break
        }

        // 2. Network search (e.g., HBO, CBS, Apple TV+, Netflix)
        if let network = matchedNetwork,
           let discovered = networkResponse,
           !discovered.results.isEmpty {
            let networkResults = discovered.results.prefix(20).map { TMDBSearchResult(series: $0) }
            mergedResults = networkResults + mergedResults
            contextBanner = "\(network.displayName) · Network"
        }

        try Task.checkCancellation()

        // 3. Franchise / Collection follow-up (only when Stage 1 found a matching collection or alias fallback)
        if contextBanner == nil {
            if let topCollection = collectionsResponse?.results.first,
               let detail = try? await backend.fetchCollection(topCollection.id),
               let parts = detail.parts, !parts.isEmpty {
                let sortedParts = parts.sorted { ($0.releaseDate ?? "9999") < ($1.releaseDate ?? "9999") }
                let franchiseResults = sortedParts.map { TMDBSearchResult(movie: $0) }
                mergedResults = franchiseResults + mergedResults
                contextBanner = "\(franchiseAlias?.displayName ?? detail.name) · Franchise"
            } else if let franchiseAlias {
                if let expanded = try? await backend.searchMulti(franchiseAlias.fallbackSearchQuery) {
                    let expandedTitles = expanded.results.filter { $0.mediaType == "movie" || $0.mediaType == "tv" }
                    if !expandedTitles.isEmpty {
                        mergedResults = expandedTitles + mergedResults
                        contextBanner = "\(franchiseAlias.displayName) · Franchise"
                    }
                }
            }
        }

        try Task.checkCancellation()

        // 4. Studio / Production Company follow-up (parallel movies + series discovery)
        if contextBanner == nil,
           let companies = companiesResponse,
           let matchedCompany = companies.results.first(where: { company in
               let normalizedName = AuraSearchQueryResolver.normalizedQuery(company.name)
               let normalizedInput = AuraSearchQueryResolver.normalizedQuery(query)
               return normalizedName == normalizedInput || normalizedName.contains(normalizedInput)
           }) {
            var discoveredMovies: [TMDBMovie] = []
            var discoveredSeries: [TMDBSeries] = []
            let companyId = matchedCompany.id
            await withTaskGroup(of: StudioDiscoverPart.self) { group in
                group.addTask {
                    .movies((try? await backend.discoverCompanyMovies(companyId).results) ?? [])
                }
                group.addTask {
                    .series((try? await backend.discoverCompanySeries(companyId).results) ?? [])
                }
                for await part in group {
                    switch part {
                    case .movies(let m): discoveredMovies = m
                    case .series(let s): discoveredSeries = s
                    }
                }
            }
            try Task.checkCancellation()

            var studioItems: [TMDBSearchResult] = []
            studioItems.append(contentsOf: discoveredMovies.prefix(12).map { TMDBSearchResult(movie: $0) })
            studioItems.append(contentsOf: discoveredSeries.prefix(8).map { TMDBSearchResult(series: $0) })
            if !studioItems.isEmpty {
                let shouldPromote = mergedResults.count < 4
                    || AuraSearchQueryResolver.normalizedQuery(matchedCompany.name) == AuraSearchQueryResolver.normalizedQuery(query)
                mergedResults = shouldPromote ? (studioItems + mergedResults) : (mergedResults + studioItems)
                contextBanner = "\(matchedCompany.name) · Studio"
            }
        }

        try Task.checkCancellation()

        let deduplicated = AuraSearchQueryResolver.deduplicate(mergedResults)
        if deduplicated.isEmpty && addonMatches.isEmpty, let primaryError {
            throw primaryError
        }

        return AuraSearchResponsePayload(
            results: deduplicated,
            addonResults: addonMatches,
            contextBanner: contextBanner
        )
    }

    @MainActor
    func clearQueryCache() {
        queryCache.removeAll()
    }

    // MARK: - Search Execution

    @MainActor
    func search(force: Bool = false) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = AuraSearchQueryResolver.normalizedQuery(trimmed)

        guard !trimmed.isEmpty else {
            resetResultsState()
            return
        }

        // Prevent duplicate requests for identical query already loaded, in flight, or freshly cached
        if !force {
            if inFlightNormalizedQuery == normalized {
                return
            }
            if lastCompletedNormalizedQuery == normalized && hasCompletedSearch && error == nil {
                isDebouncePending = false
                isSearching = false
                return
            }
            if let cached = queryCache[normalized],
               Date().timeIntervalSince(cached.cachedAt) <= Self.cacheTTLSeconds {
                searchResults = cached.payload.results
                addonSearchResults = cached.payload.addonResults
                matchedContextBanner = cached.payload.contextBanner
                hasCompletedSearch = true
                lastCompletedNormalizedQuery = normalized
                isDebouncePending = false
                isSearching = false
                error = nil
                return
            }
        } else {
            queryCache.removeValue(forKey: normalized)
        }

        searchGeneration &+= 1
        let activeGeneration = searchGeneration
        inFlightNormalizedQuery = normalized
        isDebouncePending = false
        isSearching = true
        error = nil

        defer {
            if searchGeneration == activeGeneration {
                isSearching = false
                inFlightNormalizedQuery = nil
                searchTask = nil
            }
        }

        do {
            let payload = try await searchExecutor(trimmed)
            try Task.checkCancellation()
            guard searchGeneration == activeGeneration,
                  AuraSearchQueryResolver.normalizedQuery(query) == normalized else {
                return
            }

            searchResults = payload.results
            addonSearchResults = payload.addonResults
            matchedContextBanner = payload.contextBanner
            hasCompletedSearch = true
            lastCompletedNormalizedQuery = normalized
            error = nil

            if queryCache.count >= Self.maxCachedQueries,
               let oldestKey = queryCache.min(by: { $0.value.cachedAt < $1.value.cachedAt })?.key {
                queryCache.removeValue(forKey: oldestKey)
            }
            queryCache[normalized] = CachedSearchEntry(payload: payload, cachedAt: Date())

            prefetchResults(payload.results)
            if (!payload.results.isEmpty || !payload.addonResults.isEmpty) && trimmed.count >= 2 {
                recentSearches = RecentSearchStore.add(trimmed)
            }
        } catch {
            guard !DetailViewModel.isCancellationError(error),
                  !Task.isCancelled,
                  searchGeneration == activeGeneration,
                  AuraSearchQueryResolver.normalizedQuery(query) == normalized else {
                return
            }
            searchResults = []
            addonSearchResults = []
            matchedContextBanner = nil
            hasCompletedSearch = true
            lastCompletedNormalizedQuery = nil
            self.error = error.localizedDescription
        }
    }

    @MainActor
    func cancelActiveSearch() {
        searchTask?.cancel()
        searchTask = nil
        searchGeneration &+= 1
        inFlightNormalizedQuery = nil
        isSearching = false
        isDebouncePending = false
    }

    @MainActor
    func retrySearch() {
        cancelActiveSearch()
        searchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.search(force: true)
        }
    }

    @MainActor
    func submitCurrentQueryImmediately() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalized = AuraSearchQueryResolver.normalizedQuery(trimmed)
        recordSelection(trimmed)

        // If an uncancelled request for this exact query is already executing, let it finish without duplicate fetch.
        if inFlightNormalizedQuery == normalized,
           let activeTask = searchTask,
           !activeTask.isCancelled {
            return
        }

        // If this exact query already succeeded without error, avoid a redundant fetch.
        if lastCompletedNormalizedQuery == normalized && hasCompletedSearch && error == nil {
            isDebouncePending = false
            isSearching = false
            return
        }

        cancelActiveSearch()
        searchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.search(force: false)
        }
    }

    @MainActor
    func resumePendingSearchIfNeeded() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalized = AuraSearchQueryResolver.normalizedQuery(trimmed)
        if lastCompletedNormalizedQuery == normalized && hasCompletedSearch && error == nil {
            return
        }
        if inFlightNormalizedQuery == normalized, let activeTask = searchTask, !activeTask.isCancelled {
            return
        }
        guard error == nil else { return }
        cancelActiveSearch()
        searchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.search(force: false)
        }
    }

    @MainActor
    func selectRecentSearch(_ term: String) {
        cancelActiveSearch()
        query = term
    }

    @MainActor
    func recordSelection(_ term: String) {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentSearches = RecentSearchStore.add(trimmed)
    }

    @MainActor
    func clearRecentSearches() {
        RecentSearchStore.clear()
        recentSearches = []
    }

    @MainActor
    func clearSearch() {
        cancelActiveSearch()
        query = ""
        resetResultsState()
    }

    @MainActor
    private func resetResultsState() {
        searchResults = []
        addonSearchResults = []
        matchedContextBanner = nil
        isSearching = false
        isDebouncePending = false
        hasCompletedSearch = false
        lastCompletedNormalizedQuery = nil
        inFlightNormalizedQuery = nil
        error = nil
    }

    @MainActor
    private func prefetchResults(_ results: [TMDBSearchResult]) {
        let urls = results.prefix(8).compactMap {
            AuraArtworkURLBuilder.primaryURL(path: $0.backdropPath ?? $0.posterPath, role: .catalogCard)
        }
        AuraImageCache.shared.prefetchBatch(key: "search_results", urls: urls, role: .catalogCard)
    }

    @MainActor
    func stopPrefetching() {
        cancelActiveSearch()
        AuraImageCache.shared.cancelPrefetchBatch(key: "search_results")
        let urls = searchResults.prefix(8).compactMap {
            AuraArtworkURLBuilder.primaryURL(path: $0.backdropPath ?? $0.posterPath, role: .catalogCard)
        }
        AuraImageCache.shared.stopPrefetching(urls: urls, role: .catalogCard)
    }

    // MARK: - Private Debounce

    private func handleQueryChange() {
        cancelActiveSearch()
        AuraImageCache.shared.cancelPrefetchBatch(key: "search_results")

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            resetResultsState()
            return
        }

        let normalized = AuraSearchQueryResolver.normalizedQuery(trimmed)
        if lastCompletedNormalizedQuery == normalized && hasCompletedSearch && error == nil {
            isDebouncePending = false
            isSearching = false
            return
        }

        isDebouncePending = true
        hasCompletedSearch = false
        error = nil

        let delay = debounceInterval
        let expectedGeneration = searchGeneration
        searchTask = Task { @MainActor [weak self] in
            if delay > .zero {
                do {
                    try await Task.sleep(for: delay)
                } catch {
                    return
                }
            }
            guard let self,
                  !Task.isCancelled,
                  self.searchGeneration == expectedGeneration else {
                return
            }
            await self.search(force: false)
        }
    }
}

#if DEBUG
extension SearchViewModel {
    @MainActor
    func applyDebugSearchPreview(query term: String) {
        searchTask?.cancel()
        searchGeneration &+= 1
        query = term
        searchTask?.cancel()
        let normalized = AuraSearchQueryResolver.normalizedQuery(term)
        searchResults = [
            TMDBSearchResult(id: 37724, mediaType: "movie", title: "Skyfall", name: nil, overview: "James Bond investigates an attack on MI6.", posterPath: "/d0IVecFQvsGdSbnMAHqiYsNYaJT.jpg", backdropPath: "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg", releaseDate: "2012-10-25", firstAirDate: nil, voteAverage: 7.3, genreIds: [28, 12]),
            TMDBSearchResult(id: 335984, mediaType: "movie", title: "Blade Runner 2049", name: nil, overview: "A young blade runner discovers a long-buried secret.", posterPath: "/gajva2L0rPYkEWjzgFlBXCAVBE5.jpg", backdropPath: "/gNdLJU9TxrpGx4dkZidjys3fyy0.jpg", releaseDate: "2017-10-04", firstAirDate: nil, voteAverage: 7.6, genreIds: [878, 18]),
            TMDBSearchResult(id: 157336, mediaType: "movie", title: "Interstellar", name: nil, overview: "Explorers travel through a wormhole in space.", posterPath: "/yQvGrMoipbRoddT0ZR8tPoR7NfX.jpg", backdropPath: "/8sNiAPPYU14PUepFNeSNGUTiHW.jpg", releaseDate: "2014-11-05", firstAirDate: nil, voteAverage: 8.4, genreIds: [12, 18, 878]),
            TMDBSearchResult(id: 361743, mediaType: "movie", title: "Top Gun: Maverick", name: nil, overview: "Maverick confronts ghosts of his past while training graduates.", posterPath: "/n0YuM4f5lvGAP6MAW2kBIzugXnc.jpg", backdropPath: "/AaV1YIdWKnjAIAOe8UUKBFm327v.jpg", releaseDate: "2022-05-24", firstAirDate: nil, voteAverage: 8.2, genreIds: [28, 18]),
            TMDBSearchResult(id: 1396, mediaType: "tv", title: nil, name: "Breaking Bad", overview: "A chemistry teacher turns to manufacturing.", posterPath: "/ggFHVNu6YYI5L9pCfOacjizRGt.jpg", backdropPath: "/tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg", releaseDate: nil, firstAirDate: "2008-01-20", voteAverage: 8.9, genreIds: [18, 80])
        ]
        addonSearchResults = []
        matchedContextBanner = AuraSearchQueryResolver.matchFranchiseAlias(for: term).map { "\($0.displayName) · Franchise" }
            ?? AuraSearchQueryResolver.matchNetwork(for: term).map { "\($0.displayName) · Network" }
        isSearching = false
        isDebouncePending = false
        hasCompletedSearch = true
        lastCompletedNormalizedQuery = normalized
        error = nil
    }

    @MainActor
    func applyDebugSearchEmpty(query term: String) {
        searchTask?.cancel()
        searchGeneration &+= 1
        query = term
        searchTask?.cancel()
        searchResults = []
        addonSearchResults = []
        matchedContextBanner = nil
        isSearching = false
        isDebouncePending = false
        hasCompletedSearch = true
        lastCompletedNormalizedQuery = AuraSearchQueryResolver.normalizedQuery(term)
        error = nil
    }

    @MainActor
    func applyDebugSearchFailure(query term: String, message: String = "Unable to reach TMDB search service. Check your connection and try again.") {
        searchTask?.cancel()
        searchGeneration &+= 1
        query = term
        searchTask?.cancel()
        searchResults = []
        addonSearchResults = []
        matchedContextBanner = nil
        isSearching = false
        isDebouncePending = false
        hasCompletedSearch = true
        lastCompletedNormalizedQuery = nil
        error = message
    }
}
#endif
