import Foundation
import SwiftData
import Observation

@Observable
@MainActor
final class DetailViewModel {

    // MARK: - Published State

    var movieDetail: TMDBMovieDetail?
    var seriesDetail: TMDBSeriesDetail?
    var seasonDetail: TMDBSeasonDetail?
    var collectionName: String?
    var collectionParts: [TMDBMovie] = []
    var similarMovies: [TMDBMovie] = []
    var similarSeries: [TMDBSeries] = []
    var selectedSeasonNumber: Int = 1
    var logoPath: String?
    var cast: [TMDBCastMember] = []
    var certification: String?
    var mdblistRatings: MDBListRatingsSummary?
    var addonMeta: StremioMeta?
    var addonMetaSourceName: String?
    var resolvedImdbId: String?
    var episodeImdbRatings: [Int: Double] = [:]
    var episodeWatchedVersion: Int = 0
    var revealedEpisodeTokens: Set<String> = []
    var showAllSpoilers: Bool = false
    var isLoading: Bool = false
    var isInWatchlist: Bool = false
    var isWatched: Bool = false
    var watchProgress: WatchHistory?
    var error: String?

    var watchProgressFraction: Double {
        watchProgress?.progress ?? 0
    }

    var remainingTimeFormatted: String {
        watchProgress?.remainingTimeFormatted ?? ""
    }

    // MARK: - Dependencies

    private let service = TMDBService.shared
    private let imageCache: AuraImageCache
    private var startedPrefetchRequests: [AuraArtworkRequest] = []
    private var activeLoadTask: Task<Void, Never>?
    private var seasonLoadTask: Task<Void, Never>?
    private var episodeRatingsTask: Task<Void, Never>?
    private var loadGeneration: UInt64 = 0
    private var seasonLoadGeneration: UInt64 = 0
    private var seasonCache: [Int: [Int: TMDBSeasonDetail]] = [:]
    private var episodeImdbRatingsBySeason: [String: [Int: Double]] = [:]

    init(imageCache: AuraImageCache? = nil) {
        self.imageCache = imageCache ?? .shared
    }

    nonisolated static func isCancellationError(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return true }
        if case let TMDBError.networkError(underlying) = error {
            return isCancellationError(underlying)
        }
        if case let AIOStreamsError.networkError(underlying) = error {
            return isCancellationError(underlying)
        }
        return false
    }

    func cancelPendingLoads() {
        loadGeneration &+= 1
        seasonLoadGeneration &+= 1
        activeLoadTask?.cancel()
        activeLoadTask = nil
        seasonLoadTask?.cancel()
        seasonLoadTask = nil
        episodeRatingsTask?.cancel()
        episodeRatingsTask = nil
        isLoading = false
    }

    private struct ResolvedMoviePayload: Sendable {
        let detail: TMDBMovieDetail
        let logoPath: String?
        let ratings: MDBListRatingsSummary?
        let certification: String?
        let imdbId: String?
        let addonMeta: (addonName: String, meta: StremioMeta)?
        let collection: TMDBCollectionDetail?
        let similarMovies: [TMDBMovie]
    }

    private struct ResolvedSeriesPayload: Sendable {
        let detail: TMDBSeriesDetail
        let logoPath: String?
        let ratings: MDBListRatingsSummary?
        let certification: String?
        let imdbId: String?
        let addonMeta: (addonName: String, meta: StremioMeta)?
        let similarSeries: [TMDBSeries]
    }

    private enum MoviePayloadPart: Sendable {
        case detail(TMDBMovieDetail)
        case logo(String?)
        case ratings(MDBListRatingsSummary?)
        case externalIds(TMDBExternalIds?)
        case similar([TMDBMovie])
    }

    private enum SeriesPayloadPart: Sendable {
        case detail(TMDBSeriesDetail)
        case logo(String?)
        case ratings(MDBListRatingsSummary?)
        case externalIds(TMDBExternalIds?)
        case similar([TMDBSeries])
    }

    private nonisolated static func fetchMoviePayload(
        id: Int,
        service: TMDBService,
        hasMetaAddons: Bool
    ) async throws -> ResolvedMoviePayload {
        var resolvedDetail: TMDBMovieDetail?
        var resolvedLogo: String?
        var resolvedRatings: MDBListRatingsSummary?
        var extIds: TMDBExternalIds?
        var resolvedSimilar: [TMDBMovie] = []

        try await withThrowingTaskGroup(of: MoviePayloadPart.self) { group in
            defer { group.cancelAll() }
            group.addTask { .detail(try await service.fetchMovieDetails(id: id)) }
            group.addTask { .logo(await service.fetchBestLogoPath(mediaType: "movie", id: id)) }
            group.addTask { .ratings(await MDBListService.shared.fetchRatings(tmdbId: id, mediaType: "movie")) }
            group.addTask { .externalIds(try? await service.fetchMovieExternalIds(id: id)) }
            group.addTask { .similar((try? await service.fetchSimilarMovies(id: id)) ?? []) }

            for try await part in group {
                switch part {
                case .detail(let val): resolvedDetail = val
                case .logo(let val): resolvedLogo = val
                case .ratings(let val): resolvedRatings = val
                case .externalIds(let val): extIds = val
                case .similar(let val): resolvedSimilar = val
                }
            }
        }

        try Task.checkCancellation()
        guard let detail = resolvedDetail else {
            throw CancellationError()
        }
        let cert = Self.extractMovieCertification(from: detail)

        var resolvedCollection: TMDBCollectionDetail? = nil
        if let collectionId = detail.belongsToCollection?.id {
            try Task.checkCancellation()
            resolvedCollection = try? await service.fetchCollection(id: collectionId)
        }

        var resolvedAddonMeta: (addonName: String, meta: StremioMeta)? = nil
        if hasMetaAddons {
            try Task.checkCancellation()
            let stremioId = (extIds?.imdbId?.isEmpty == false) ? extIds!.imdbId! : "tmdb:\(id)"
            resolvedAddonMeta = await AIOStreamsService.shared.fetchMetaFromEnabledAddons(
                type: "movie",
                stremioId: stremioId
            )
        }

        return ResolvedMoviePayload(
            detail: detail,
            logoPath: resolvedLogo,
            ratings: resolvedRatings,
            certification: cert,
            imdbId: extIds?.imdbId,
            addonMeta: resolvedAddonMeta,
            collection: resolvedCollection,
            similarMovies: resolvedSimilar
        )
    }

    private nonisolated static func fetchSeriesPayload(
        id: Int,
        service: TMDBService,
        hasMetaAddons: Bool
    ) async throws -> ResolvedSeriesPayload {
        var resolvedDetail: TMDBSeriesDetail?
        var resolvedLogo: String?
        var resolvedRatings: MDBListRatingsSummary?
        var extIds: TMDBExternalIds?
        var resolvedSimilar: [TMDBSeries] = []

        try await withThrowingTaskGroup(of: SeriesPayloadPart.self) { group in
            defer { group.cancelAll() }
            group.addTask { .detail(try await service.fetchSeriesDetails(id: id)) }
            group.addTask { .logo(await service.fetchBestLogoPath(mediaType: "tv", id: id)) }
            group.addTask { .ratings(await MDBListService.shared.fetchRatings(tmdbId: id, mediaType: "series")) }
            group.addTask { .externalIds(try? await service.fetchSeriesExternalIds(id: id)) }
            group.addTask { .similar((try? await service.fetchSimilarSeries(id: id)) ?? []) }

            for try await part in group {
                switch part {
                case .detail(let val): resolvedDetail = val
                case .logo(let val): resolvedLogo = val
                case .ratings(let val): resolvedRatings = val
                case .externalIds(let val): extIds = val
                case .similar(let val): resolvedSimilar = val
                }
            }
        }

        try Task.checkCancellation()
        guard let detail = resolvedDetail else {
            throw CancellationError()
        }
        let cert = Self.extractSeriesCertification(from: detail)

        var resolvedAddonMeta: (addonName: String, meta: StremioMeta)? = nil
        if hasMetaAddons {
            try Task.checkCancellation()
            let stremioId = (extIds?.imdbId?.isEmpty == false) ? extIds!.imdbId! : "tmdb:\(id)"
            resolvedAddonMeta = await AIOStreamsService.shared.fetchMetaFromEnabledAddons(
                type: "series",
                stremioId: stremioId
            )
        }

        return ResolvedSeriesPayload(
            detail: detail,
            logoPath: resolvedLogo,
            ratings: resolvedRatings,
            certification: cert,
            imdbId: extIds?.imdbId,
            addonMeta: resolvedAddonMeta,
            similarSeries: resolvedSimilar
        )
    }

    // MARK: - Movie Detail

    @MainActor
    func loadMovieDetail(id: Int, context: ModelContext? = nil) async {
        loadGeneration &+= 1
        let gen = loadGeneration
        seasonLoadGeneration &+= 1
        seasonLoadTask?.cancel()
        seasonLoadTask = nil
        episodeRatingsTask?.cancel()
        episodeRatingsTask = nil
        activeLoadTask?.cancel()

        isLoading = true
        error = nil
        movieDetail = nil
        seriesDetail = nil
        seasonDetail = nil
        episodeImdbRatings = [:]
        collectionName = nil
        collectionParts = []
        similarMovies = []
        similarSeries = []
        logoPath = nil
        cast = []
        certification = nil
        mdblistRatings = nil
        addonMeta = nil
        addonMetaSourceName = nil
        resolvedImdbId = nil

        if let context {
            checkWatchlistStatus(tmdbId: id, mediaType: "movie", context: context)
            loadWatchProgress(tmdbId: id, mediaType: "movie", context: context)
        }

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.loadGeneration == gen {
                    self.isLoading = false
                    self.activeLoadTask = nil
                }
            }

            do {
                let svc = self.service
                let hasMetaAddons = !AIOStreamsService.shared.enabledMetaAddons.isEmpty
                let resolved = try await Self.fetchMoviePayload(
                    id: id,
                    service: svc,
                    hasMetaAddons: hasMetaAddons
                )
                try Task.checkCancellation()
                guard self.loadGeneration == gen else { return }

                self.movieDetail = resolved.detail
                self.logoPath = resolved.logoPath
                self.mdblistRatings = resolved.ratings
                self.cast = resolved.detail.credits?.cast ?? []
                self.certification = resolved.certification
                self.resolvedImdbId = resolved.imdbId
                self.addonMeta = resolved.addonMeta?.meta
                self.addonMetaSourceName = resolved.addonMeta?.addonName
                self.similarMovies = resolved.similarMovies
                if let col = resolved.collection {
                    self.collectionName = col.name
                    self.collectionParts = Self.chronologicalCollectionParts(col.parts ?? [])
                } else if let summary = resolved.detail.belongsToCollection {
                    self.collectionName = summary.name
                }
                #if DEBUG
                if let arg = AuraTVApp.rawScreenshotTabArgument()?.lowercased(),
                   arg == "moviedetail",
                   id == 37724 {
                    let collectionIds = Set(self.collectionParts.map(\.id))
                    let visibleSimilar = self.similarMovies.filter { $0.id != id && !collectionIds.contains($0.id) }
                    if visibleSimilar.isEmpty {
                        self.similarMovies = [
                            TMDBMovie(id: 335984, title: "Blade Runner 2049", overview: "A young blade runner discovers a long-buried secret.", posterPath: "/gajva2L0rPYkEWjzgFlBXCAVBE5.jpg", backdropPath: "/gNdLJU9TxrpGx4dkZidjys3fyy0.jpg", releaseDate: "2017-10-04", voteAverage: 7.6, genreIds: [878, 18], adult: false, popularity: 75.0),
                            TMDBMovie(id: 157336, title: "Interstellar", overview: "Explorers travel through a wormhole in space.", posterPath: "/yQvGrMoipbRoddT0ZR8tPoR7NfX.jpg", backdropPath: "/8sNiAPPYU14PUepFNeSNGUTiHW.jpg", releaseDate: "2014-11-05", voteAverage: 8.4, genreIds: [12, 18, 878], adult: false, popularity: 90.0),
                            TMDBMovie(id: 361743, title: "Top Gun: Maverick", overview: "Maverick confronts ghosts of his past while training graduates.", posterPath: "/n0YuM4f5lvGAP6MAW2kBIzugXnc.jpg", backdropPath: "/AaV1YIdWKnjAIAOe8UUKBFm327v.jpg", releaseDate: "2022-05-24", voteAverage: 8.2, genreIds: [28, 18], adult: false, popularity: 88.0),
                            TMDBMovie(id: 155, title: "The Dark Knight", overview: "Batman raises the stakes in his war on crime.", posterPath: "/qJ2tW6WMUDux911r6m7haRef0WH.jpg", backdropPath: "/cfT29Im5VDvjE0RpyKOSdCKZal7.jpg", releaseDate: "2008-07-16", voteAverage: 8.5, genreIds: [18, 28, 80], adult: false, popularity: 92.0)
                        ]
                    }
                }
                #endif
                self.prefetchDetailAssets(
                    backdropPath: resolved.detail.backdropPath,
                    posterPath: resolved.detail.posterPath,
                    cast: self.cast,
                    collectionParts: self.collectionParts,
                    similarMovieParts: self.similarMovies
                )
            } catch {
                #if DEBUG
                if let arg = AuraTVApp.rawScreenshotTabArgument()?.lowercased(),
                   arg == "moviedetail",
                   id == 37724 {
                    applyOfflineMoviePreviewFixture()
                    return
                }
                #endif
                guard !Self.isCancellationError(error), !Task.isCancelled, self.loadGeneration == gen else { return }
                self.error = error.localizedDescription
            }
        }

        activeLoadTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    // MARK: - Series Detail

    @MainActor
    func loadSeriesDetail(id: Int, context: ModelContext? = nil) async {
        loadGeneration &+= 1
        let gen = loadGeneration
        seasonLoadGeneration &+= 1
        seasonLoadTask?.cancel()
        seasonLoadTask = nil
        episodeRatingsTask?.cancel()
        episodeRatingsTask = nil
        activeLoadTask?.cancel()

        isLoading = true
        error = nil
        movieDetail = nil
        seriesDetail = nil
        seasonDetail = nil
        episodeImdbRatings = [:]
        collectionName = nil
        collectionParts = []
        similarMovies = []
        similarSeries = []
        logoPath = nil
        cast = []
        certification = nil
        mdblistRatings = nil
        addonMeta = nil
        addonMetaSourceName = nil
        resolvedImdbId = nil

        if let context {
            checkWatchlistStatus(tmdbId: id, mediaType: "series", context: context)
            loadWatchProgress(tmdbId: id, mediaType: "series", context: context)
        }

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.loadGeneration == gen {
                    self.isLoading = false
                    self.activeLoadTask = nil
                }
            }

            do {
                let svc = self.service
                let hasMetaAddons = !AIOStreamsService.shared.enabledMetaAddons.isEmpty
                let resolved = try await Self.fetchSeriesPayload(
                    id: id,
                    service: svc,
                    hasMetaAddons: hasMetaAddons
                )
                try Task.checkCancellation()
                guard self.loadGeneration == gen else { return }

                self.seriesDetail = resolved.detail
                self.logoPath = resolved.logoPath
                self.mdblistRatings = resolved.ratings
                self.cast = resolved.detail.credits?.cast ?? []
                self.certification = resolved.certification
                self.resolvedImdbId = resolved.imdbId
                self.addonMeta = resolved.addonMeta?.meta
                self.addonMetaSourceName = resolved.addonMeta?.addonName
                self.similarSeries = resolved.similarSeries

                if let seasons = resolved.detail.seasons, !seasons.isEmpty,
                   let fallbackSeason = seasons.first(where: { $0.seasonNumber > 0 }) ?? seasons.first {
                    let targetSeason = self.watchProgress?.seasonNumber ?? fallbackSeason.seasonNumber
                    self.selectedSeasonNumber = targetSeason
                    await self.loadSeasonDetail(seriesId: id, seasonNumber: targetSeason)
                }
                guard !Task.isCancelled, self.loadGeneration == gen else { return }
                self.prefetchDetailAssets(
                    backdropPath: resolved.detail.backdropPath,
                    posterPath: resolved.detail.posterPath,
                    cast: self.cast,
                    episodes: self.seasonDetail?.episodes ?? [],
                    similarSeriesParts: self.similarSeries
                )
            } catch {
                #if DEBUG
                if let arg = AuraTVApp.rawScreenshotTabArgument()?.lowercased(),
                   arg == "seriesdetail",
                   id == 1396 {
                    applyOfflineSeriesPreviewFixture()
                    return
                }
                #endif
                guard !Self.isCancellationError(error), !Task.isCancelled, self.loadGeneration == gen else { return }
                self.error = error.localizedDescription
            }
        }

        activeLoadTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    // MARK: - Season Detail

    func isSeasonCached(seriesId: Int, seasonNumber: Int) -> Bool {
        seasonCache[seriesId]?[seasonNumber] != nil
    }

    #if DEBUG
    func seedCachedSeasonForTesting(seriesId: Int, seasonNumber: Int, detail: TMDBSeasonDetail) {
        seasonCache[seriesId, default: [:]][seasonNumber] = detail
    }
    #endif

    @MainActor
    func loadSeasonDetail(seriesId: Int, seasonNumber: Int) async {
        #if DEBUG
        if let arg = AuraTVApp.rawScreenshotTabArgument()?.lowercased(),
           arg == "seriesdetail",
           seriesId == 1396 {
            let detail = seasonCache[seriesId]?[seasonNumber] ?? Self.offlinePreviewSeasonDetail(seasonNumber: seasonNumber)
            seasonCache[seriesId, default: [:]][seasonNumber] = detail
            self.seasonDetail = detail
            self.selectedSeasonNumber = seasonNumber
            return
        }
        #endif
        if let cached = seasonCache[seriesId]?[seasonNumber] {
            self.seasonDetail = cached
            self.selectedSeasonNumber = seasonNumber
            self.prefetchDetailAssets(episodes: cached.episodes ?? [])
            self.loadEpisodeImdbRatingsIfNeeded(seriesId: seriesId, seasonNumber: seasonNumber)
            return
        }
        seasonLoadGeneration &+= 1
        let seasonGen = seasonLoadGeneration
        seasonLoadTask?.cancel()
        self.loadEpisodeImdbRatingsIfNeeded(seriesId: seriesId, seasonNumber: seasonNumber)

        let svc = service
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.seasonLoadGeneration == seasonGen {
                    self.seasonLoadTask = nil
                }
            }
            do {
                let detail = try await svc.fetchSeasonDetails(seriesId: seriesId, seasonNumber: seasonNumber)
                try Task.checkCancellation()
                guard self.seasonLoadGeneration == seasonGen else { return }
                self.seasonCache[seriesId, default: [:]][seasonNumber] = detail
                self.seasonDetail = detail
                self.selectedSeasonNumber = seasonNumber
                self.prefetchDetailAssets(episodes: detail.episodes ?? [])
                if let imdbId = self.resolvedImdbId?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !imdbId.isEmpty,
                   let cachedRatings = self.episodeImdbRatingsBySeason["\(imdbId)_S\(seasonNumber)"] {
                    self.episodeImdbRatings = cachedRatings
                }
            } catch {
                guard !Self.isCancellationError(error), !Task.isCancelled, self.seasonLoadGeneration == seasonGen else { return }
                self.error = error.localizedDescription
            }
        }
        seasonLoadTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    @MainActor
    private func loadEpisodeImdbRatingsIfNeeded(seriesId: Int, seasonNumber: Int) {
        episodeRatingsTask?.cancel()
        episodeRatingsTask = nil

        guard seasonNumber > 0,
              let imdbId = resolvedImdbId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !imdbId.isEmpty else {
            episodeImdbRatings = [:]
            return
        }

        let cacheKey = "\(imdbId)_S\(seasonNumber)"
        if let cached = episodeImdbRatingsBySeason[cacheKey] {
            episodeImdbRatings = cached
            return
        }

        // Clear stale ratings from the previously viewed season while fetching
        episodeImdbRatings = [:]

        guard !OMDbSeasonRatingsService.shared.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        let expectedSeriesId = seriesId
        let expectedSeason = seasonNumber
        episodeRatingsTask = Task { @MainActor [weak self] in
            let ratings = await OMDbSeasonRatingsService.shared.fetchSeasonRatings(
                imdbId: imdbId,
                seasonNumber: seasonNumber
            )
            guard !Task.isCancelled, let self else { return }
            self.episodeImdbRatingsBySeason[cacheKey] = ratings
            if self.seriesDetail?.id == expectedSeriesId && self.selectedSeasonNumber == expectedSeason {
                self.episodeImdbRatings = ratings
            }
        }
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
    func prefetchDetailAssets(
        backdropPath: String? = nil,
        posterPath: String? = nil,
        cast: [TMDBCastMember] = [],
        episodes: [TMDBEpisode] = [],
        collectionParts: [TMDBMovie] = [],
        similarMovieParts: [TMDBMovie] = [],
        similarSeriesParts: [TMDBSeries] = []
    ) {
        if let backdrop = AuraArtworkURLBuilder.primaryURL(path: backdropPath ?? posterPath, role: .detailBackdrop) {
            recordStartedPrefetchRequests(
                imageCache.prefetch(urls: [backdrop], role: .detailBackdrop, limit: 1)
            )
        }
        let castURLs = cast.prefix(8).compactMap {
            AuraArtworkURLBuilder.primaryURL(path: $0.profilePath, role: .castAvatar)
        }
        recordStartedPrefetchRequests(
            imageCache.prefetch(urls: castURLs, role: .castAvatar, limit: 8)
        )

        let epURLs = episodes.prefix(8).compactMap {
            AuraArtworkURLBuilder.primaryURL(path: $0.stillPath, role: .episodeStill)
        }
        recordStartedPrefetchRequests(
            imageCache.prefetch(urls: epURLs, role: .episodeStill, limit: 8)
        )

        let collectionURLs = collectionParts.prefix(6).compactMap {
            AuraArtworkURLBuilder.primaryURL(path: $0.backdropPath ?? $0.posterPath, role: .shelfCard)
        }
        recordStartedPrefetchRequests(
            imageCache.prefetch(urls: collectionURLs, role: .shelfCard, limit: 6)
        )

        let similarMovieURLs = similarMovieParts.prefix(6).compactMap {
            AuraArtworkURLBuilder.primaryURL(path: $0.backdropPath ?? $0.posterPath, role: .shelfCard)
        }
        recordStartedPrefetchRequests(
            imageCache.prefetch(urls: similarMovieURLs, role: .shelfCard, limit: 6)
        )

        let similarSeriesURLs = similarSeriesParts.prefix(6).compactMap {
            AuraArtworkURLBuilder.primaryURL(path: $0.backdropPath ?? $0.posterPath, role: .shelfCard)
        }
        recordStartedPrefetchRequests(
            imageCache.prefetch(urls: similarSeriesURLs, role: .shelfCard, limit: 6)
        )
    }

    @MainActor
    func stopPrefetchingDetailAssets(
        backdropPath: String? = nil,
        cast: [TMDBCastMember] = [],
        episodes: [TMDBEpisode] = [],
        collectionParts: [TMDBMovie] = []
    ) {
        activeLoadTask?.cancel()
        if !startedPrefetchRequests.isEmpty {
            imageCache.stopPrefetchRequests(startedPrefetchRequests)
            startedPrefetchRequests.removeAll()
        }
        if let backdrop = AuraArtworkURLBuilder.primaryURL(path: backdropPath, role: .detailBackdrop) {
            imageCache.stopPrefetching(urls: [backdrop], role: .detailBackdrop)
        }
    }

    nonisolated static func chronologicalCollectionParts(_ parts: [TMDBMovie]) -> [TMDBMovie] {
        parts.sorted { lhs, rhs in
            let dL = lhs.releaseDate?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let dR = rhs.releaseDate?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if dL.isEmpty && dR.isEmpty {
                return lhs.id < rhs.id
            }
            if dL.isEmpty { return false }
            if dR.isEmpty { return true }
            if dL != dR {
                return dL < dR
            }
            return lhs.id < rhs.id
        }
    }

    /// Resolves the smart primary episode for Play button (advances to next unwatched if current reached 90%+).
    @MainActor
    func resolveActiveEpisode(tmdbId: Int) -> TMDBEpisode? {
        let episodes = seasonDetail?.episodes ?? []
        if let progress = watchProgress,
           let ps = progress.seasonNumber,
           let pe = progress.episodeNumber {
            let currentDone = progress.isCompleted
                || progress.progress >= 0.90
                || EpisodeWatchedStore.isWatched(tmdbId: tmdbId, season: ps, episode: pe)

            if !currentDone,
               let exact = episodes.first(where: { $0.seasonNumber == ps && $0.episodeNumber == pe }) {
                return exact
            }

            if let nextInSeason = episodes.first(where: {
                $0.seasonNumber == ps && $0.episodeNumber > pe && !isEpisodeWatched(tmdbId: tmdbId, season: $0.seasonNumber, episode: $0.episodeNumber)
            }) {
                return nextInSeason
            }
        }
        return episodes.first(where: { !isEpisodeWatched(tmdbId: tmdbId, season: $0.seasonNumber, episode: $0.episodeNumber) })
            ?? episodes.first
    }

    @MainActor
    func resolveNextEpisode(afterSeason season: Int, episode: Int) -> TMDBEpisode? {
        seasonDetail?.episodes?.first(where: {
            $0.seasonNumber == season && $0.episodeNumber == episode + 1
        })
    }

    // MARK: - Watchlist Management

    @MainActor
    func checkWatchlistStatus(tmdbId: Int, mediaType: String, context: ModelContext) {
        let descriptor = FetchDescriptor<WatchlistItem>(
            predicate: #Predicate<WatchlistItem> { item in
                item.tmdbId == tmdbId && item.mediaType == mediaType
            }
        )
        do {
            let items = try context.fetch(descriptor)
            isInWatchlist = !items.isEmpty
        } catch {
            isInWatchlist = false
        }
    }

    @MainActor
    func toggleWatchlist(
        tmdbId: Int,
        mediaType: String,
        title: String,
        posterPath: String?,
        backdropPath: String?,
        context: ModelContext
    ) {
        let descriptor = FetchDescriptor<WatchlistItem>(
            predicate: #Predicate<WatchlistItem> { item in
                item.tmdbId == tmdbId && item.mediaType == mediaType
            }
        )

        do {
            let items = try context.fetch(descriptor)
            if let existing = items.first {
                context.delete(existing)
                isInWatchlist = false
            } else {
                let item = WatchlistItem(
                    tmdbId: tmdbId,
                    mediaType: mediaType,
                    title: title,
                    posterPath: posterPath,
                    backdropPath: backdropPath,
                    addedDate: Date()
                )
                context.insert(item)
                isInWatchlist = true
            }
            try context.save()
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - Watch Progress Management

    @MainActor
    func loadWatchProgress(tmdbId: Int, mediaType: String, context: ModelContext) {
        let descriptor = FetchDescriptor<WatchHistory>(
            predicate: #Predicate<WatchHistory> { item in
                item.tmdbId == tmdbId && item.mediaType == mediaType
            }
        )
        do {
            let items = try context.fetch(descriptor)
            watchProgress = items.first
            isWatched = items.first?.isCompleted ?? false
        } catch {
            watchProgress = nil
            isWatched = false
        }
    }

    @MainActor
    func toggleWatched(
        tmdbId: Int,
        mediaType: String,
        title: String,
        posterPath: String?,
        backdropPath: String?,
        context: ModelContext
    ) {
        let descriptor = FetchDescriptor<WatchHistory>(
            predicate: #Predicate<WatchHistory> { item in
                item.tmdbId == tmdbId && item.mediaType == mediaType
            }
        )

        do {
            let existing = try context.fetch(descriptor)
            if let history = existing.first {
                history.isCompleted.toggle()
                history.lastWatched = Date()
                isWatched = history.isCompleted
                watchProgress = history
            } else {
                let history = WatchHistory(
                    tmdbId: tmdbId,
                    mediaType: mediaType,
                    title: title,
                    posterPath: posterPath,
                    backdropPath: backdropPath,
                    isCompleted: true
                )
                context.insert(history)
                isWatched = true
                watchProgress = history
            }
            try context.save()
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - Episode Spoiler & Watched Helpers

    @MainActor
    func isEpisodeWatched(tmdbId: Int, season: Int, episode: Int) -> Bool {
        _ = episodeWatchedVersion
        if isWatched { return true }
        if EpisodeWatchedStore.isWatched(tmdbId: tmdbId, season: season, episode: episode) {
            return true
        }
        if let progress = watchProgress,
           let ps = progress.seasonNumber,
           let pe = progress.episodeNumber {
            if ps > season { return true }
            if ps == season && (pe > episode || (pe == episode && progress.isCompleted)) {
                return true
            }
        }
        return false
    }

    @MainActor
    func toggleEpisodeWatched(tmdbId: Int, season: Int, episode: Int) {
        EpisodeWatchedStore.toggleWatched(tmdbId: tmdbId, season: season, episode: episode)
        episodeWatchedVersion += 1
    }

    @MainActor
    func isEpisodeSpoilerRevealed(season: Int, episode: Int) -> Bool {
        showAllSpoilers || revealedEpisodeTokens.contains("S\(season)E\(episode)")
    }

    @MainActor
    func toggleEpisodeSpoilerReveal(season: Int, episode: Int) {
        let key = "S\(season)E\(episode)"
        if revealedEpisodeTokens.contains(key) {
            revealedEpisodeTokens.remove(key)
        } else {
            revealedEpisodeTokens.insert(key)
        }
    }

    @MainActor
    func markAsWatched(
        tmdbId: Int,
        mediaType: String,
        title: String,
        context: ModelContext
    ) {
        let descriptor = FetchDescriptor<WatchHistory>(
            predicate: #Predicate<WatchHistory> { item in
                item.tmdbId == tmdbId && item.mediaType == mediaType
            }
        )

        do {
            let existing = try context.fetch(descriptor)
            if let history = existing.first {
                history.isCompleted = true
                history.lastWatched = Date()
            } else {
                let history = WatchHistory(
                    tmdbId: tmdbId,
                    mediaType: mediaType,
                    title: title,
                    isCompleted: true
                )
                context.insert(history)
            }
            try context.save()
            isWatched = true
            watchProgress?.isCompleted = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor
    func updateWatchProgress(
        tmdbId: Int,
        mediaType: String,
        title: String,
        posterPath: String?,
        backdropPath: String?,
        currentTime: Double,
        totalDuration: Double,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        episodeTitle: String? = nil,
        episodeStillPath: String? = nil,
        context: ModelContext
    ) {
        let descriptor = FetchDescriptor<WatchHistory>(
            predicate: #Predicate<WatchHistory> { item in
                item.tmdbId == tmdbId && item.mediaType == mediaType
            }
        )

        do {
            let existing = try context.fetch(descriptor)
            let history: WatchHistory

            if let found = existing.first {
                history = found
            } else {
                history = WatchHistory(
                    tmdbId: tmdbId,
                    mediaType: mediaType,
                    title: title,
                    posterPath: posterPath,
                    backdropPath: backdropPath
                )
                context.insert(history)
            }

            history.currentTime = currentTime
            history.totalDuration = totalDuration
            history.lastWatched = Date()
            history.seasonNumber = seasonNumber
            history.episodeNumber = episodeNumber
            history.episodeTitle = episodeTitle
            history.episodeStillPath = episodeStillPath

            if totalDuration > 0 {
                let ratio = currentTime / totalDuration
                history.isCompleted = ratio >= 0.90
                if mediaType == "series",
                   ratio >= 0.90,
                   let seasonNumber,
                   let episodeNumber {
                    EpisodeWatchedStore.markWatched(
                        tmdbId: tmdbId,
                        season: seasonNumber,
                        episode: episodeNumber,
                        watched: true
                    )
                }
            }

            try context.save()
            watchProgress = history
            isWatched = history.isCompleted
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - Certification Extraction

    private nonisolated static func extractMovieCertification(from detail: TMDBMovieDetail) -> String? {
        guard let results = detail.releaseDates?.results else { return nil }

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

    private nonisolated static func extractSeriesCertification(from detail: TMDBSeriesDetail) -> String? {
        guard let results = detail.contentRatings?.results else { return nil }

        if let usRating = results.first(where: { $0.iso31661 == "US" }) {
            return usRating.rating
        }

        return nil
    }
}

#if DEBUG
extension DetailViewModel {
    @MainActor
    func applyOfflineMoviePreviewFixture() {
        self.error = nil
        self.movieDetail = TMDBMovieDetail(
            id: 37724,
            title: "Skyfall",
            overview: "When Bond's latest assignment goes gravely wrong, agents around the world are exposed and MI6 headquarters is attacked. It is up to Bond to locate the mastermind behind the attack.",
            posterPath: "/d0IVecFQvsGdSbnMAHqiYsNYaJT.jpg",
            backdropPath: "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg",
            releaseDate: "2012-10-25",
            voteAverage: 7.3,
            runtime: 143,
            genres: [TMDBGenre(id: 28, name: "Action"), TMDBGenre(id: 12, name: "Adventure")],
            productionCountries: nil,
            spokenLanguages: nil,
            status: "Released",
            tagline: nil,
            budget: nil,
            revenue: nil,
            credits: nil,
            releaseDates: nil,
            belongsToCollection: nil
        )
        self.certification = "PG-13"
        if self.cast.isEmpty {
            self.cast = [
                TMDBCastMember(id: 8784, name: "Daniel Craig", character: "James Bond", profilePath: "/iFerDZUmC5Fu26i4qI8xnUVEHc7.jpg", order: 0),
                TMDBCastMember(id: 5309, name: "Judi Dench", character: "M", profilePath: "/cpna5VGvAxuKuC31xJPBHgGUeWr.jpg", order: 1),
                TMDBCastMember(id: 3810, name: "Javier Bardem", character: "Raoul Silva", profilePath: "/e05iq2ZVFX97FYm8aT3iN4tQ5vM.jpg", order: 2)
            ]
        }
        if self.similarMovies.isEmpty {
            self.similarMovies = [
                TMDBMovie(id: 335984, title: "Blade Runner 2049", overview: "A young blade runner discovers a long-buried secret.", posterPath: "/gajva2L0rPYkEWjzgFlBXCAVBE5.jpg", backdropPath: "/gNdLJU9TxrpGx4dkZidjys3fyy0.jpg", releaseDate: "2017-10-04", voteAverage: 7.6, genreIds: [878, 18], adult: false, popularity: 75.0),
                TMDBMovie(id: 157336, title: "Interstellar", overview: "Explorers travel through a wormhole in space.", posterPath: "/yQvGrMoipbRoddT0ZR8tPoR7NfX.jpg", backdropPath: "/8sNiAPPYU14PUepFNeSNGUTiHW.jpg", releaseDate: "2014-11-05", voteAverage: 8.4, genreIds: [12, 18, 878], adult: false, popularity: 90.0),
                TMDBMovie(id: 361743, title: "Top Gun: Maverick", overview: "Maverick confronts ghosts of his past while training graduates.", posterPath: "/n0YuM4f5lvGAP6MAW2kBIzugXnc.jpg", backdropPath: "/AaV1YIdWKnjAIAOe8UUKBFm327v.jpg", releaseDate: "2022-05-24", voteAverage: 8.2, genreIds: [28, 18], adult: false, popularity: 88.0),
                TMDBMovie(id: 155, title: "The Dark Knight", overview: "Batman raises the stakes in his war on crime.", posterPath: "/qJ2tW6WMUDux911r6m7haRef0WH.jpg", backdropPath: "/cfT29Im5VDvjE0RpyKOSdCKZal7.jpg", releaseDate: "2008-07-16", voteAverage: 8.5, genreIds: [18, 28, 80], adult: false, popularity: 92.0)
            ]
        }
    }

    @MainActor
    func applyOfflineSeriesPreviewFixture() {
        self.error = nil
        let seasons = [
            TMDBSeason(id: 3572, name: "Season 1", seasonNumber: 1, episodeCount: 7, posterPath: nil, overview: nil, airDate: "2008-01-20"),
            TMDBSeason(id: 3573, name: "Season 2", seasonNumber: 2, episodeCount: 13, posterPath: nil, overview: nil, airDate: "2009-03-08"),
            TMDBSeason(id: 3575, name: "Season 3", seasonNumber: 3, episodeCount: 13, posterPath: nil, overview: nil, airDate: "2010-03-21")
        ]
        self.seriesDetail = TMDBSeriesDetail(
            id: 1396,
            name: "Breaking Bad",
            overview: "A chemistry teacher diagnosed with inoperable lung cancer turns to manufacturing and selling methamphetamine to secure his family's future.",
            posterPath: "/anFx9aTOOYqgS3v7x3R84Kz67ly.jpg",
            backdropPath: "/tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg",
            firstAirDate: "2008-01-20",
            voteAverage: 8.9,
            genres: [TMDBGenre(id: 18, name: "Drama"), TMDBGenre(id: 80, name: "Crime")],
            numberOfSeasons: seasons.count,
            numberOfEpisodes: 62,
            seasons: seasons,
            lastEpisodeToAir: nil,
            nextEpisodeToAir: nil,
            status: "Ended",
            tagline: nil,
            episodeRunTime: [47],
            credits: nil,
            contentRatings: nil
        )
        self.certification = "TV-MA"
        let targetSeason = self.watchProgress?.seasonNumber ?? 1
        self.selectedSeasonNumber = targetSeason
        let previewSeason = Self.offlinePreviewSeasonDetail(seasonNumber: targetSeason)
        self.seasonCache[1396, default: [:]][targetSeason] = previewSeason
        self.seasonDetail = previewSeason
    }

    @MainActor
    func applyOfflineSeriesManySeasonsIfRequested() {
        guard ProcessInfo.processInfo.arguments.contains("-manySeasons") else { return }
        if seriesDetail == nil {
            applyOfflineSeriesPreviewFixture()
        }
        guard let current = seriesDetail else { return }
        let expandedSeasons: [TMDBSeason] = (1...10).map { num in
            TMDBSeason(id: 3570 + num, name: "Season \(num)", seasonNumber: num, episodeCount: 10, posterPath: nil, overview: nil, airDate: nil)
        } + [
            TMDBSeason(id: 3570, name: "Specials", seasonNumber: 0, episodeCount: 4, posterPath: nil, overview: nil, airDate: nil)
        ]
        self.seriesDetail = TMDBSeriesDetail(
            id: current.id,
            name: current.name,
            overview: current.overview,
            posterPath: current.posterPath,
            backdropPath: current.backdropPath,
            firstAirDate: current.firstAirDate,
            voteAverage: current.voteAverage,
            genres: current.genres,
            numberOfSeasons: 10,
            numberOfEpisodes: current.numberOfEpisodes,
            seasons: expandedSeasons,
            lastEpisodeToAir: current.lastEpisodeToAir,
            nextEpisodeToAir: current.nextEpisodeToAir,
            status: current.status,
            tagline: current.tagline,
            episodeRunTime: current.episodeRunTime,
            credits: current.credits,
            contentRatings: current.contentRatings
        )
    }

    nonisolated static func offlinePreviewSeasonDetail(seasonNumber: Int) -> TMDBSeasonDetail {
        if seasonNumber == 1 {
            return TMDBSeasonDetail(episodes: [
                TMDBEpisode(id: 101, name: "Pilot", overview: "Walter White is diagnosed with cancer and begins cooking meth.", episodeNumber: 1, seasonNumber: 1, stillPath: "/ydlY3iPfeOAvu8gVqrxPoMvzNCn.jpg", airDate: "2008-01-20", voteAverage: 8.3, runtime: 59),
                TMDBEpisode(id: 102, name: "Cat's in the Bag...", overview: "Walt and Jesse attempt to dispose of two bodies.", episodeNumber: 2, seasonNumber: 1, stillPath: "/AbMoecO0ZZio0LcgeLxlzdyGs6X.jpg", airDate: "2008-01-27", voteAverage: 8.1, runtime: 49),
                TMDBEpisode(id: 103, name: "...And the Bag's in the River", overview: "Walt confronts a captive Krazy-8.", episodeNumber: 3, seasonNumber: 1, stillPath: "/n8Dah3Tc1vlc4i7bQ9zYPWaFO0e.jpg", airDate: "2008-02-10", voteAverage: 8.4, runtime: 49),
                TMDBEpisode(id: 104, name: "Cancer Man", overview: "Walt reveals his illness at a family barbecue.", episodeNumber: 4, seasonNumber: 1, stillPath: "/ibisMf9E9XyOhxnowzeqit8VUB4.jpg", airDate: "2008-02-17", voteAverage: 7.9, runtime: 49),
                TMDBEpisode(id: 105, name: "Gray Matter", overview: "Walt refuses an offer of financial help.", episodeNumber: 5, seasonNumber: 1, stillPath: "/suivM07HVMrmWi5WEvd8fmQfQGt.jpg", airDate: "2008-02-24", voteAverage: 8.1, runtime: 49)
            ])
        } else if seasonNumber == 2 {
            return TMDBSeasonDetail(episodes: [
                TMDBEpisode(id: 201, name: "Seven Thirty-Seven", overview: "Walt and Jesse worry about Tuco's volatility.", episodeNumber: 1, seasonNumber: 2, stillPath: "/6Uo1z56uKnX60JXvYYFWACHR31u.jpg", airDate: "2009-03-08", voteAverage: 8.4, runtime: 48),
                TMDBEpisode(id: 202, name: "Grilled", overview: "Tuco takes Walt and Jesse hostage in the desert.", episodeNumber: 2, seasonNumber: 2, stillPath: "/th3SNe0gNgRguv8VveLd4f2JcaH.jpg", airDate: "2009-03-15", voteAverage: 8.9, runtime: 48),
                TMDBEpisode(id: 203, name: "Bit by a Dead Bee", overview: "Walt stages a fugue state to cover his disappearance.", episodeNumber: 3, seasonNumber: 2, stillPath: "/abgJTOWYPdZGxAWhsg6lmtM8qcU.jpg", airDate: "2009-03-22", voteAverage: 8.0, runtime: 47)
            ])
        }
        return TMDBSeasonDetail(episodes: [
            TMDBEpisode(
                id: seasonNumber * 100 + 1,
                name: "S\(seasonNumber) Episode 1",
                overview: "Episode 1 of season \(seasonNumber).",
                episodeNumber: 1,
                seasonNumber: seasonNumber,
                stillPath: "/6Uo1z56uKnX60JXvYYFWACHR31u.jpg",
                airDate: "2009-03-08",
                voteAverage: 8.5,
                runtime: 47
            ),
            TMDBEpisode(
                id: seasonNumber * 100 + 2,
                name: "S\(seasonNumber) Episode 2",
                overview: "Episode 2 of season \(seasonNumber).",
                episodeNumber: 2,
                seasonNumber: seasonNumber,
                stillPath: "/th3SNe0gNgRguv8VveLd4f2JcaH.jpg",
                airDate: "2009-03-15",
                voteAverage: 8.6,
                runtime: 47
            )
        ])
    }
}
#endif
