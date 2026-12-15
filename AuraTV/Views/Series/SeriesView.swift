import SwiftUI
import SwiftData

// MARK: - Series View (Shared Image-Only Hero + 4-Column 16:9 Catalog Layout)

struct SeriesView: View {
    @Query private var historyItems: [WatchHistory]
    @Query private var settingsList: [AppSettings]
    @Query private var artworkOverrides: [CustomArtwork]

    let viewModel: SeriesViewModel
    @State private var catalogPrefs = AuraCatalogPreferences.shared
    @State private var didAttemptCatalogLoad = false

    init(viewModel: SeriesViewModel) {
        self.viewModel = viewModel
    }

    @MainActor
    init() {
        self.viewModel = SeriesViewModel()
    }

    private var watchedSeriesIds: Set<Int> {
        Set(historyItems.filter { $0.mediaType == "series" && $0.isCompleted }.map(\.tmdbId))
    }

    private var showWatchedIndicators: Bool {
        settingsList.first?.showWatchedIndicators ?? true
    }

    private var backgroundStyle: String {
        settingsList.first?.backgroundStyle ?? "Soft Glow"
    }

    private var customBackdrops: [Int: String] {
        Dictionary(
            artworkOverrides.filter { $0.mediaType == "series" }.compactMap { item in
                item.customBackdropPath.map { (item.tmdbId, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private func cardModels(from items: [TMDBSeries]) -> [AuraCatalogCardModel] {
        items.map { series in
            AuraCatalogCardModel(
                id: "series_\(series.id)",
                tmdbId: series.id,
                mediaType: "series",
                title: series.name,
                year: series.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                rating: series.voteAverage,
                genre: TMDBGenres.tvGenreNames(for: series.genreIds).first,
                fallbackSubtitle: "TV Series",
                posterPath: series.posterPath,
                backdropPath: customBackdrops[series.id] ?? series.backdropPath,
                accessibilityId: "card-series-\(series.id)",
                isWatched: watchedSeriesIds.contains(series.id) && showWatchedIndicators,
                placeholderIcon: "tv"
            )
        }
    }

    var body: some View {
        let currentSeries = viewModel.series(for: viewModel.selectedCategory)
        let seriesById = Dictionary(currentSeries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let models = cardModels(from: currentSeries)

        AuraCatalogLayoutView(
            tabKey: "Series",
            accessibilityId: "series-catalog-grid",
            items: models,
            backgroundStyle: backgroundStyle,
            onAppearPrefetch: { allModels, index, _ in
                AuraImageCache.shared.prefetchWindow(
                    items: allModels,
                    currentIndex: index,
                    lookahead: 8,
                    role: .catalogCard
                ) { model in
                    AuraArtworkURLBuilder.primaryURL(path: model.heroImagePath, role: .catalogCard)
                }
                if index >= max(0, allModels.count - 4),
                   viewModel.hasMorePages(for: viewModel.selectedCategory) {
                    Task {
                        await viewModel.loadCategory(category: viewModel.selectedCategory)
                    }
                }
            },
            cardBuilder: { model, _, cardSize, focusedBinding in
                let series = seriesById[model.tmdbId]
                AuraLandscapeMediaCard(
                    model: model,
                    cardSize: cardSize,
                    focusedItem: focusedBinding
                ) {
                    SeriesDetailView(
                        tmdbId: model.tmdbId,
                        initialTitle: model.title,
                        initialOverview: series?.overview,
                        initialPosterPath: model.posterPath,
                        initialBackdropPath: model.backdropPath,
                        initialYear: model.year,
                        initialVoteAverage: model.rating
                    )
                } extraMenuContent: {
                    seriesSecondaryMenuContent
                }
                .id(model.id)
            },
            listBuilder: { _ in EmptyView() },
            extraSectionsBuilder: {
                if !viewModel.addonSeriesCatalogs.isEmpty {
                    VStack(alignment: .leading, spacing: 26) {
                        ForEach(viewModel.addonSeriesCatalogs) { catalog in
                            AddonCatalogShelfView(
                                catalog: catalog,
                                memoryTabKey: "Series"
                            )
                        }
                    }
                    .padding(.bottom, 60)
                }
            },
            emptyStateBuilder: {
                if !viewModel.addonSeriesCatalogs.contains(where: { !$0.items.isEmpty }) {
                    if viewModel.isLoading || !didAttemptCatalogLoad {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        AuraCatalogRecoveryView(
                            missingMetadataKey: TMDBService.shared.apiKey.isEmpty,
                            didFail: viewModel.error != nil,
                            onRetry: { Task { await viewModel.loadSeries(force: true) } }
                        )
                    }
                }
            }
        )
        .task {
            await viewModel.loadSeries()
            if !Task.isCancelled { didAttemptCatalogLoad = true }
        }
        .onChange(of: AIOStreamsService.shared.addonsRevision) { _, _ in
            Task {
                await viewModel.refreshAddonCatalogs(force: true)
            }
        }
        .onChange(of: viewModel.selectedCategory) { _, newCategory in
            if catalogPrefs.seriesCategory != newCategory {
                catalogPrefs.seriesCategory = newCategory
            }
            viewModel.prefetchSeries(
                Array(viewModel.series(for: newCategory).prefix(20)),
                customBackdrops: customBackdrops
            )
        }
        .onChange(of: catalogPrefs.seriesCategory) { _, prefCategory in
            if viewModel.selectedCategory != prefCategory {
                viewModel.selectedCategory = prefCategory
            }
        }
        .onDisappear {
            viewModel.stopPrefetchingCurrent()
        }
    }

    @ViewBuilder
    private var seriesSecondaryMenuContent: some View {
        Menu {
            ForEach(SeriesCategory.allCases) { category in
                Button {
                    viewModel.selectedCategory = category
                    catalogPrefs.seriesCategory = category
                } label: {
                    if viewModel.selectedCategory == category {
                        Label(category.rawValue, systemImage: "checkmark")
                    } else {
                        Text(category.rawValue)
                    }
                }
            }
        } label: {
            Label("Category: \(viewModel.selectedCategory.rawValue)", systemImage: "line.3.horizontal.decrease.circle")
        }

        Button {
            AuraLibraryRefreshCoordinator.shared.requestRefresh()
        } label: {
            Label("Refresh Library", systemImage: "arrow.clockwise")
        }
    }
}
