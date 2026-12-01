import Foundation
import SwiftData
import Observation

@Observable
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
    var crew: [TMDBCrewMember] = []
    var certification: String?
    var mdblistRatings: MDBListRatingsSummary?
    var addonMeta: StremioMeta?
    var addonMetaSourceName: String?
    var resolvedImdbId: String?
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
    private var activeLoadTask: Task<Void, Never>?

    // MARK: - Movie Detail

    @MainActor
    func loadMovieDetail(id: Int, context: ModelContext? = nil) async {
        activeLoadTask?.cancel()

        isLoading = true
        error = nil
        movieDetail = nil
        seriesDetail = nil
        seasonDetail = nil
        collectionName = nil
        collectionParts = []
        similarMovies = []
        similarSeries = []
        logoPath = nil
        cast = []
        crew = []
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
            defer { self.isLoading = false }

            do {
                let svc = self.service
                let hasMetaAddons = !AIOStreamsService.shared.enabledMetaAddons.isEmpty
                let resolved = try await Task.detached(priority: .userInitiated) {
                    let detailTask = Task { try await svc.fetchMovieDetails(id: id) }
                    let logoTask = Task { await svc.fetchBestLogoPath(mediaType: "movie", id: id) }
                    let ratingsTask = Task { await MDBListService.shared.fetchRatings(tmdbId: id, mediaType: "movie") }
                    let extTask = Task { try? await svc.fetchMovieExternalIds(id: id) }
                    let similarTask = Task { (try? await svc.fetchSimilarMovies(id: id)) ?? [] }

                    let detail: TMDBMovieDetail
                    do {
                        detail = try await detailTask.value
                    } catch {
                        logoTask.cancel()
                        ratingsTask.cancel()
                        extTask.cancel()
                        similarTask.cancel()
                        throw error
                    }
                    let resolvedLogo = await logoTask.value
                    let resolvedRatings = await ratingsTask.value
                    let extIds = await extTask.value
                    let resolvedSimilar = await similarTask.value
                    let cert = Self.extractMovieCertification(from: detail)

                    var resolvedCollection: TMDBCollectionDetail? = nil
                    if let collectionId = detail.belongsToCollection?.id {
                        resolvedCollection = try? await svc.fetchCollection(id: collectionId)
                    }

                    var resolvedAddonMeta: (addonName: String, meta: StremioMeta)? = nil
                    if hasMetaAddons {
                        let stremioId = (extIds?.imdbId?.isEmpty == false) ? extIds!.imdbId! : "tmdb:\(id)"
                        resolvedAddonMeta = await AIOStreamsService.shared.fetchMetaFromEnabledAddons(
                            type: "movie",
                            stremioId: stremioId
                        )
                    }
                    return (detail, resolvedLogo, resolvedRatings, cert, extIds?.imdbId, resolvedAddonMeta, resolvedCollection, resolvedSimilar)
                }.value

                self.movieDetail = resolved.0
                self.logoPath = resolved.1
                self.mdblistRatings = resolved.2
                self.cast = resolved.0.credits?.cast ?? []
                self.crew = Self.keyCrewMembers(from: resolved.0.credits?.crew ?? [])
                self.certification = resolved.3
                self.resolvedImdbId = resolved.4
                self.addonMeta = resolved.5?.meta
                self.addonMetaSourceName = resolved.5?.addonName
                self.similarMovies = resolved.7
                if let col = resolved.6 {
                    self.collectionName = col.name
                    self.collectionParts = Self.chronologicalCollectionParts(col.parts ?? [])
                } else if let summary = resolved.0.belongsToCollection {
                    self.collectionName = summary.name
                }
                self.prefetchDetailAssets(
                    backdropPath: resolved.0.backdropPath,
                    posterPath: resolved.0.posterPath,
                    cast: self.cast,
                    collectionParts: self.collectionParts,
                    similarMovieParts: self.similarMovies
                )
            } catch {
                self.error = error.localizedDescription
            }
        }

        activeLoadTask = task
        await task.value
    }

    // MARK: - Series Detail

    @MainActor
    func loadSeriesDetail(id: Int, context: ModelContext? = nil) async {
        activeLoadTask?.cancel()

        isLoading = true
        error = nil
        movieDetail = nil
        seriesDetail = nil
        seasonDetail = nil
        collectionName = nil
        collectionParts = []
        similarMovies = []
        similarSeries = []
        logoPath = nil
        cast = []
        crew = []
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
            defer { self.isLoading = false }

            do {
                let svc = self.service
                let hasMetaAddons = !AIOStreamsService.shared.enabledMetaAddons.isEmpty
                let resolved = try await Task.detached(priority: .userInitiated) {
                    let detailTask = Task { try await svc.fetchSeriesDetails(id: id) }
                    let logoTask = Task { await svc.fetchBestLogoPath(mediaType: "tv", id: id) }
                    let ratingsTask = Task { await MDBListService.shared.fetchRatings(tmdbId: id, mediaType: "series") }
                    let extTask = Task { try? await svc.fetchSeriesExternalIds(id: id) }
                    let similarTask = Task { (try? await svc.fetchSimilarSeries(id: id)) ?? [] }

                    let detail: TMDBSeriesDetail
                    do {
                        detail = try await detailTask.value
                    } catch {
                        logoTask.cancel()
                        ratingsTask.cancel()
                        extTask.cancel()
                        similarTask.cancel()
                        throw error
                    }
                    let resolvedLogo = await logoTask.value
                    let resolvedRatings = await ratingsTask.value
                    let extIds = await extTask.value
                    let resolvedSimilar = await similarTask.value
                    let cert = Self.extractSeriesCertification(from: detail)

                    var resolvedAddonMeta: (addonName: String, meta: StremioMeta)? = nil
                    if hasMetaAddons {
                        let stremioId = (extIds?.imdbId?.isEmpty == false) ? extIds!.imdbId! : "tmdb:\(id)"
                        resolvedAddonMeta = await AIOStreamsService.shared.fetchMetaFromEnabledAddons(
                            type: "series",
                            stremioId: stremioId
                        )
                    }
                    return (detail, resolvedLogo, resolvedRatings, cert, extIds?.imdbId, resolvedAddonMeta, resolvedSimilar)
                }.value

                self.seriesDetail = resolved.0
                self.logoPath = resolved.1
                self.mdblistRatings = resolved.2
                self.cast = resolved.0.credits?.cast ?? []
                self.crew = Self.keyCrewMembers(from: resolved.0.credits?.crew ?? [])
                self.certification = resolved.3
                self.resolvedImdbId = resolved.4
                self.addonMeta = resolved.5?.meta
                self.addonMetaSourceName = resolved.5?.addonName
                self.similarSeries = resolved.6

                if let seasons = resolved.0.seasons, !seasons.isEmpty,
                   let fallbackSeason = seasons.first(where: { $0.seasonNumber > 0 }) ?? seasons.first {
                    let targetSeason = self.watchProgress?.seasonNumber ?? fallbackSeason.seasonNumber
                    self.selectedSeasonNumber = targetSeason
                    await self.loadSeasonDetail(seriesId: id, seasonNumber: targetSeason)
                }
                self.prefetchDetailAssets(
                    backdropPath: resolved.0.backdropPath,
                    posterPath: resolved.0.posterPath,
                    cast: self.cast,
                    episodes: self.seasonDetail?.episodes ?? [],
                    similarSeriesParts: self.similarSeries
                )
            } catch {
                self.error = error.localizedDescription
            }
        }

        activeLoadTask = task
        await task.value
    }

    // MARK: - Season Detail

    @MainActor
    func loadSeasonDetail(seriesId: Int, seasonNumber: Int) async {
        do {
            let detail = try await service.fetchSeasonDetails(seriesId: seriesId, seasonNumber: seasonNumber)
            seasonDetail = detail
            selectedSeasonNumber = seasonNumber
            prefetchDetailAssets(episodes: detail.episodes ?? [])
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor
    private func prefetchDetailAssets(
        backdropPath: String? = nil,
        posterPath: String? = nil,
        cast: [TMDBCastMember] = [],
        episodes: [TMDBEpisode] = [],
        collectionParts: [TMDBMovie] = [],
        similarMovieParts: [TMDBMovie] = [],
        similarSeriesParts: [TMDBSeries] = []
    ) {
        if let backdrop = service.imageURL(path: backdropPath, size: "w1280") {
            AuraImageCache.shared.prefetch(urls: [backdrop], targetSize: CGSize(width: 1920, height: 950))
        }
        let castURLs = cast.prefix(15).compactMap { service.imageURL(path: $0.profilePath, size: "w342") }
        AuraImageCache.shared.prefetch(urls: castURLs, targetSize: CGSize(width: 150, height: 150))

        let epURLs = episodes.prefix(16).compactMap { service.imageURL(path: $0.stillPath, size: "w780") }
        AuraImageCache.shared.prefetch(urls: epURLs, targetSize: CGSize(width: 400, height: 225))

        let collectionURLs = collectionParts.prefix(6).compactMap {
            service.imageURL(path: $0.backdropPath ?? $0.posterPath, size: "w780")
        }
        AuraImageCache.shared.prefetch(urls: collectionURLs, targetSize: CGSize(width: 415, height: 233))

        let similarMovieURLs = similarMovieParts.prefix(6).compactMap {
            service.imageURL(path: $0.backdropPath ?? $0.posterPath, size: "w780")
        }
        AuraImageCache.shared.prefetch(urls: similarMovieURLs, targetSize: CGSize(width: 415, height: 233))

        let similarSeriesURLs = similarSeriesParts.prefix(6).compactMap {
            service.imageURL(path: $0.backdropPath ?? $0.posterPath, size: "w780")
        }
        AuraImageCache.shared.prefetch(urls: similarSeriesURLs, targetSize: CGSize(width: 415, height: 233))
    }

    nonisolated static func keyCrewMembers(from crew: [TMDBCrewMember]) -> [TMDBCrewMember] {
        let priorityJobs: Set<String> = ["Director", "Creator", "Executive Producer", "Writer", "Screenplay"]
        var seenIds = Set<Int>()
        return crew
            .filter { member in
                guard let job = member.job, priorityJobs.contains(job) else { return false }
                return seenIds.insert(member.id).inserted
            }
            .prefix(8)
            .map { $0 }
    }

    @MainActor
    func stopPrefetchingDetailAssets(
        backdropPath: String? = nil,
        cast: [TMDBCastMember] = [],
        episodes: [TMDBEpisode] = [],
        collectionParts: [TMDBMovie] = []
    ) {
        activeLoadTask?.cancel()
        if let backdrop = service.imageURL(path: backdropPath, size: "w1280") {
            AuraImageCache.shared.stopPrefetching(urls: [backdrop], targetSize: CGSize(width: 1920, height: 950))
        }
        let castURLs = cast.prefix(15).compactMap { service.imageURL(path: $0.profilePath, size: "w342") }
        AuraImageCache.shared.stopPrefetching(urls: castURLs, targetSize: CGSize(width: 150, height: 150))

        let epURLs = episodes.prefix(16).compactMap { service.imageURL(path: $0.stillPath, size: "w780") }
        AuraImageCache.shared.stopPrefetching(urls: epURLs, targetSize: CGSize(width: 400, height: 225))

        let collectionURLs = collectionParts.prefix(6).compactMap {
            service.imageURL(path: $0.backdropPath ?? $0.posterPath, size: "w780")
        }
        AuraImageCache.shared.stopPrefetching(urls: collectionURLs, targetSize: CGSize(width: 415, height: 233))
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
