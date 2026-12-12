import SwiftUI
import SwiftData

// MARK: - Collections View (Shared Image-Only Hero + 4-Column 16:9 Catalog Layout)

struct WatchlistCardSnapshot: Equatable, Sendable {
    let tmdbId: Int
    let mediaType: String
    let title: String
    let posterPath: String?
    let backdropPath: String?

    init(
        tmdbId: Int,
        mediaType: String,
        title: String,
        posterPath: String? = nil,
        backdropPath: String? = nil
    ) {
        self.tmdbId = tmdbId
        self.mediaType = mediaType
        self.title = title
        self.posterPath = posterPath
        self.backdropPath = backdropPath
    }

    init(item: WatchlistItem) {
        self.init(
            tmdbId: item.tmdbId,
            mediaType: item.mediaType,
            title: item.title,
            posterPath: item.posterPath,
            backdropPath: item.backdropPath
        )
    }
}

private struct WatchlistDisplayMetadata: Equatable, Sendable {
    let year: String?
    let rating: Double?
    let genre: String?
    let backdropPath: String?
}

struct CollectionsView: View {
    @Query(sort: \WatchlistItem.addedDate, order: .reverse) private var watchlist: [WatchlistItem]
    @Query private var historyItems: [WatchHistory]
    @Query private var settingsList: [AppSettings]
    @Query private var artworkOverrides: [CustomArtwork]

    var referenceMovies: [TMDBMovie] = []
    var referenceSeries: [TMDBSeries] = []

    @State private var catalogPrefs = AuraCatalogPreferences.shared
    @State private var metadataCache: [String: WatchlistDisplayMetadata] = [:]

    private var watchedKeys: Set<String> {
        Set(historyItems.filter(\.isCompleted).map { CustomArtwork.makeKey(tmdbId: $0.tmdbId, mediaType: $0.mediaType) })
    }

    private var showWatchedIndicators: Bool {
        settingsList.first?.showWatchedIndicators ?? true
    }

    private var backgroundStyle: String {
        settingsList.first?.backgroundStyle ?? "Soft Glow"
    }

    private var customBackdrops: [String: String] {
        Dictionary(
            artworkOverrides.compactMap { item in
                item.customBackdropPath.map { (item.key, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private var customPosters: [String: String] {
        Dictionary(
            artworkOverrides.compactMap { item in
                item.customPosterPath.map { (item.key, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private var inMemoryMetadataByKey: [String: WatchlistDisplayMetadata] {
        var map: [String: WatchlistDisplayMetadata] = [:]
        for movie in referenceMovies {
            let key = CustomArtwork.makeKey(tmdbId: movie.id, mediaType: "movie")
            map[key] = WatchlistDisplayMetadata(
                year: movie.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                rating: movie.voteAverage,
                genre: TMDBGenres.movieGenreNames(for: movie.genreIds).first,
                backdropPath: movie.backdropPath
            )
        }
        for series in referenceSeries {
            let key = CustomArtwork.makeKey(tmdbId: series.id, mediaType: "series")
            map[key] = WatchlistDisplayMetadata(
                year: series.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                rating: series.voteAverage,
                genre: TMDBGenres.tvGenreNames(for: series.genreIds).first,
                backdropPath: series.backdropPath
            )
        }
        return map
    }

    private func metadata(for key: String) -> WatchlistDisplayMetadata? {
        metadataCache[key] ?? inMemoryMetadataByKey[key]
    }

    private var sortedWatchlist: [WatchlistItem] {
        let items = watchlist
        switch catalogPrefs.collectionsSortOrder {
        case .recentlyAdded:
            return items
        case .titleAZ:
            return items.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .highestRated:
            let snapshotMeta = inMemoryMetadataByKey.merging(metadataCache) { _, cached in cached }
            return items.sorted { lhs, rhs in
                let lhsKey = CustomArtwork.makeKey(tmdbId: lhs.tmdbId, mediaType: lhs.mediaType)
                let rhsKey = CustomArtwork.makeKey(tmdbId: rhs.tmdbId, mediaType: rhs.mediaType)
                let lhsScore = snapshotMeta[lhsKey]?.rating ?? -1
                let rhsScore = snapshotMeta[rhsKey]?.rating ?? -1
                if lhsScore != rhsScore {
                    return lhsScore > rhsScore
                }
                return lhs.addedDate > rhs.addedDate
            }
        }
    }

    private func cardModels(from items: [WatchlistItem]) -> [AuraCatalogCardModel] {
        items.map { item in
            let key = CustomArtwork.makeKey(tmdbId: item.tmdbId, mediaType: item.mediaType)
            let meta = metadata(for: key)
            let isSeries = item.mediaType == "series"
            return AuraCatalogCardModel(
                id: "collection_\(key)",
                tmdbId: item.tmdbId,
                mediaType: item.mediaType,
                title: item.title,
                year: meta?.year,
                rating: meta?.rating,
                genre: meta?.genre,
                fallbackSubtitle: isSeries ? "TV Series" : "Movie",
                posterPath: customPosters[key] ?? item.posterPath,
                backdropPath: customBackdrops[key] ?? item.backdropPath ?? meta?.backdropPath,
                accessibilityId: "card-watchlist-\(item.mediaType)-\(item.tmdbId)",
                isWatched: watchedKeys.contains(key) && showWatchedIndicators,
                placeholderIcon: isSeries ? "tv" : "film"
            )
        }
    }

    var body: some View {
        let orderedItems = sortedWatchlist
        let models = cardModels(from: orderedItems)

        AuraCatalogLayoutView(
            tabKey: "Collections",
            accessibilityId: "collections-catalog-grid",
            items: models,
            backgroundStyle: backgroundStyle,
            onAppearPrefetch: { allModels, index, _ in
                let urls: [URL] = allModels.compactMap {
                    AuraArtworkURLBuilder.primaryURL(path: $0.heroImagePath, role: .catalogCard)
                }
                AuraImageCache.shared.prefetchWindow(
                    urls: urls,
                    currentIndex: index,
                    lookahead: 6,
                    role: .catalogCard
                )
            },
            cardBuilder: { model, _, cardSize, focusedBinding in
                AuraLandscapeMediaCard(
                    model: model,
                    cardSize: cardSize,
                    focusedItem: focusedBinding
                ) {
                    if model.mediaType == "series" {
                        SeriesDetailView(
                            tmdbId: model.tmdbId,
                            initialTitle: model.title,
                            initialPosterPath: model.posterPath,
                            initialBackdropPath: model.backdropPath,
                            initialYear: model.year,
                            initialVoteAverage: model.rating
                        )
                    } else {
                        MovieDetailView(
                            tmdbId: model.tmdbId,
                            initialTitle: model.title,
                            initialPosterPath: model.posterPath,
                            initialBackdropPath: model.backdropPath,
                            initialYear: model.year,
                            initialVoteAverage: model.rating
                        )
                    }
                } extraMenuContent: {
                    collectionsSecondaryMenuContent
                }
                .id(model.id)
            },
            listBuilder: { _ in EmptyView() },
            extraSectionsBuilder: { EmptyView() },
            emptyStateBuilder: {
                emptyWatchlistView
            }
        )
        .onChange(of: watchlist.map { "collection_\(CustomArtwork.makeKey(tmdbId: $0.tmdbId, mediaType: $0.mediaType))" }) { _, validIds in
            if AuraNavigationMemory.shared.reconcileFocusedItem(tab: "Collections", prefix: "collection_", validIds: validIds) {
                AuraNavigationMemory.shared.requestRestoreFocus(for: "Collections")
            }
        }
        .task(id: watchlist.map { "\($0.mediaType)_\($0.tmdbId)" }.joined(separator: ",")) {
            await hydrateMissingMetadata()
        }
    }

    @ViewBuilder
    private var collectionsSecondaryMenuContent: some View {
        Menu {
            ForEach(CollectionsSortOrder.allCases) { sort in
                Button {
                    catalogPrefs.collectionsSortOrder = sort
                } label: {
                    if catalogPrefs.collectionsSortOrder == sort {
                        Label(sort.rawValue, systemImage: "checkmark")
                    } else {
                        Text(sort.rawValue)
                    }
                }
            }
        } label: {
            Label("Sort: \(catalogPrefs.collectionsSortOrder.rawValue)", systemImage: "arrow.up.arrow.down")
        }

        Button {
            AuraLibraryRefreshCoordinator.shared.requestRefresh()
        } label: {
            Label("Refresh Library", systemImage: "arrow.clockwise")
        }
    }

    private var emptyWatchlistView: some View {
        VStack(spacing: 16) {
            Image(systemName: "square.stack.3d.up.slash")
                .font(.system(size: 64))
                .foregroundStyle(AuraColorSystem.metadataGray.opacity(0.6))

            Text("Your Watchlist is Empty")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)

            Text("Browse movies and series, then add items to save them here.")
                .font(.system(size: 17))
                .foregroundStyle(AuraColorSystem.metadataGray)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .focusable()
    }

    @MainActor
    private func hydrateMissingMetadata() async {
        let localMap = inMemoryMetadataByKey
        let snapshots: [(key: String, tmdbId: Int, mediaType: String)] = watchlist.compactMap { item in
            let key = CustomArtwork.makeKey(tmdbId: item.tmdbId, mediaType: item.mediaType)
            guard metadataCache[key] == nil, localMap[key] == nil else { return nil }
            return (key: key, tmdbId: item.tmdbId, mediaType: item.mediaType)
        }
        guard !snapshots.isEmpty else { return }

        for entry in snapshots.prefix(24) {
            if Task.isCancelled { return }
            if entry.mediaType == "series" {
                if let detail = try? await TMDBService.shared.fetchSeriesDetails(id: entry.tmdbId) {
                    metadataCache[entry.key] = WatchlistDisplayMetadata(
                        year: detail.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                        rating: detail.voteAverage,
                        genre: detail.genres?.first?.name,
                        backdropPath: detail.backdropPath
                    )
                }
            } else {
                if let detail = try? await TMDBService.shared.fetchMovieDetails(id: entry.tmdbId) {
                    metadataCache[entry.key] = WatchlistDisplayMetadata(
                        year: detail.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                        rating: detail.voteAverage,
                        genre: detail.genres?.first?.name,
                        backdropPath: detail.backdropPath
                    )
                }
            }
        }
    }
}
