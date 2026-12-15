import SwiftUI
import SwiftData

// MARK: - Movies View (Shared Image-Only Hero + 4-Column 16:9 Catalog Layout)

struct MoviesView: View {
    @Query private var historyItems: [WatchHistory]
    @Query private var settingsList: [AppSettings]
    @Query private var artworkOverrides: [CustomArtwork]

    let viewModel: MoviesViewModel
    @State private var catalogPrefs = AuraCatalogPreferences.shared
    @State private var didAttemptCatalogLoad = false

    init(viewModel: MoviesViewModel) {
        self.viewModel = viewModel
    }

    @MainActor
    init() {
        self.viewModel = MoviesViewModel()
    }

    private var watchedMovieIds: Set<Int> {
        Set(historyItems.filter { $0.mediaType == "movie" && $0.isCompleted }.map(\.tmdbId))
    }

    private var showWatchedIndicators: Bool {
        settingsList.first?.showWatchedIndicators ?? true
    }

    private var useListLayout: Bool {
        settingsList.first?.moviesLayoutStyle == "List"
    }

    private var backgroundStyle: String {
        settingsList.first?.backgroundStyle ?? "Soft Glow"
    }

    private var customPosters: [Int: String] {
        Dictionary(
            artworkOverrides.filter { $0.mediaType == "movie" }.compactMap { item in
                item.customPosterPath.map { (item.tmdbId, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private var customBackdrops: [Int: String] {
        Dictionary(
            artworkOverrides.filter { $0.mediaType == "movie" }.compactMap { item in
                item.customBackdropPath.map { (item.tmdbId, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private func cardModels(from movies: [TMDBMovie]) -> [AuraCatalogCardModel] {
        movies.map { movie in
            AuraCatalogCardModel(
                id: "movie_\(movie.id)",
                tmdbId: movie.id,
                mediaType: "movie",
                title: movie.title,
                year: movie.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                rating: movie.voteAverage,
                genre: TMDBGenres.movieGenreNames(for: movie.genreIds).first,
                fallbackSubtitle: "Movie",
                posterPath: customPosters[movie.id] ?? movie.posterPath,
                backdropPath: customBackdrops[movie.id] ?? movie.backdropPath,
                accessibilityId: "card-movie-\(movie.id)",
                isWatched: watchedMovieIds.contains(movie.id) && showWatchedIndicators,
                placeholderIcon: "film"
            )
        }
    }

    var body: some View {
        let currentMovies = viewModel.movies(for: viewModel.selectedCategory)
        let moviesById = Dictionary(currentMovies.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let models = cardModels(from: currentMovies)

        AuraCatalogLayoutView(
            tabKey: "Movies",
            accessibilityId: "movies-catalog-grid",
            items: models,
            backgroundStyle: backgroundStyle,
            useListMode: useListLayout,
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
                let movie = moviesById[model.tmdbId]
                AuraLandscapeMediaCard(
                    model: model,
                    cardSize: cardSize,
                    focusedItem: focusedBinding
                ) {
                    MovieDetailView(
                        tmdbId: model.tmdbId,
                        initialTitle: model.title,
                        initialOverview: movie?.overview,
                        initialPosterPath: model.posterPath,
                        initialBackdropPath: model.backdropPath,
                        initialYear: model.year,
                        initialVoteAverage: model.rating
                    )
                } extraMenuContent: {
                    movieSecondaryMenuContent
                }
                .id(model.id)
            },
            listBuilder: { focusedBinding in
                LazyVStack(spacing: 18) {
                    ForEach(Array(currentMovies.enumerated()), id: \.element.id) { index, movie in
                        MovieListRowView(
                            movie: movie,
                            overridePosterPath: customPosters[movie.id],
                            overrideBackdropPath: customBackdrops[movie.id],
                            isWatched: watchedMovieIds.contains(movie.id),
                            showWatchedBadge: showWatchedIndicators,
                            focusedItem: focusedBinding,
                            extraMenuContent: { movieSecondaryMenuContent }
                        )
                        .id("movie_\(movie.id)")
                        .onAppear {
                            AuraImageCache.shared.prefetchWindow(
                                items: currentMovies,
                                currentIndex: index,
                                lookahead: 6,
                                role: .listRowPoster,
                                logicalSize: CGSize(width: 96, height: 144)
                            ) { item in
                                let path = customPosters[item.id] ?? item.posterPath ?? item.backdropPath
                                return AuraArtworkURLBuilder.primaryURL(path: path, role: .listRowPoster)
                            }
                        }
                    }
                }
            },
            extraSectionsBuilder: {
                if !viewModel.addonMovieCatalogs.isEmpty {
                    VStack(alignment: .leading, spacing: 26) {
                        ForEach(viewModel.addonMovieCatalogs) { catalog in
                            AddonCatalogShelfView(
                                catalog: catalog,
                                memoryTabKey: "Movies"
                            )
                        }
                    }
                    .padding(.bottom, 60)
                }
            },
            emptyStateBuilder: {
                if !viewModel.addonMovieCatalogs.contains(where: { !$0.items.isEmpty }) {
                    if viewModel.isLoading || !didAttemptCatalogLoad {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        AuraCatalogRecoveryView(
                            missingMetadataKey: TMDBService.shared.apiKey.isEmpty,
                            didFail: viewModel.error != nil,
                            onRetry: { Task { await viewModel.loadMovies(force: true) } }
                        )
                    }
                }
            }
        )
        .task {
            await viewModel.loadMovies()
            if !Task.isCancelled { didAttemptCatalogLoad = true }
        }
        .onChange(of: AIOStreamsService.shared.addonsRevision) { _, _ in
            Task {
                await viewModel.refreshAddonCatalogs(force: true)
            }
        }
        .onChange(of: viewModel.selectedCategory) { _, newCategory in
            if catalogPrefs.moviesCategory != newCategory {
                catalogPrefs.moviesCategory = newCategory
            }
            viewModel.prefetchMovies(
                Array(viewModel.movies(for: newCategory).prefix(20)),
                useListMode: useListLayout,
                customPosters: customPosters,
                customBackdrops: customBackdrops
            )
        }
        .onChange(of: useListLayout) { _, isList in
            viewModel.prefetchMovies(
                Array(viewModel.movies(for: viewModel.selectedCategory).prefix(20)),
                useListMode: isList,
                customPosters: customPosters,
                customBackdrops: customBackdrops
            )
        }
        .onChange(of: catalogPrefs.moviesCategory) { _, prefCategory in
            if viewModel.selectedCategory != prefCategory {
                viewModel.selectedCategory = prefCategory
            }
        }
        .onDisappear {
            viewModel.stopPrefetchingCurrent()
        }
    }

    @ViewBuilder
    private var movieSecondaryMenuContent: some View {
        Menu {
            ForEach(MovieCategory.allCases) { category in
                Button {
                    viewModel.selectedCategory = category
                    catalogPrefs.moviesCategory = category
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

private struct MovieListRowView<ExtraMenu: View>: View {
    let movie: TMDBMovie
    var overridePosterPath: String?
    var overrideBackdropPath: String? = nil
    let isWatched: Bool
    let showWatchedBadge: Bool
    var focusedItem: FocusState<String?>.Binding
    @ViewBuilder var extraMenuContent: () -> ExtraMenu

    private var focusId: String { "movie_\(movie.id)" }

    var body: some View {
        NavigationLink(
            destination: MovieDetailView(
                tmdbId: movie.id,
                initialTitle: movie.title,
                initialOverview: movie.overview,
                initialPosterPath: overridePosterPath ?? movie.posterPath,
                initialBackdropPath: overrideBackdropPath ?? movie.backdropPath,
                initialYear: movie.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                initialVoteAverage: movie.voteAverage
            )
        ) {
            HStack(spacing: 24) {
                let listPosterURLs = AuraArtworkURLBuilder.candidateURLs(
                    paths: [overridePosterPath ?? movie.posterPath ?? movie.backdropPath],
                    role: .listRowPoster
                )
                if let url = listPosterURLs.first {
                    AuraCachedImage(
                        url: url,
                        role: .listRowPoster,
                        targetSize: CGSize(width: 96, height: 144),
                        fallbackURLs: Array(listPosterURLs.dropFirst())
                    ) { image in
                        image
                            .resizable()
                            .aspectRatio(2 / 3, contentMode: .fill)
                            .frame(width: 96, height: 144)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    } placeholder: {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.auraSurface)
                            .frame(width: 96, height: 144)
                    }
                } else {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.auraSurface)
                        .frame(width: 96, height: 144)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Text(movie.title)
                            .modifier(AuraTypography.artworkTitle)
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if isWatched && showWatchedBadge {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(.white)
                        }
                    }

                    AuraMediaMetadataLineView(
                        year: movie.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                        rating: movie.voteAverage,
                        genre: TMDBGenres.movieGenreNames(for: movie.genreIds).first,
                        fallbackText: "Movie",
                        placement: .afterYear,
                        foregroundColor: AuraColorSystem.supportingLabel
                    )

                    if let overview = movie.overview, !overview.isEmpty {
                        Text(overview)
                            .modifier(AuraTypography.listSynopsis)
                            .foregroundStyle(AuraColorSystem.supportingLabel)
                            .lineLimit(2)
                    }
                }

                Spacer()

                Image(systemName: "chevron.forward")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(18)
            .background(AuraColorSystem.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.card)
        .buttonBorderShape(.roundedRectangle(radius: 18))
        .focused(focusedItem, equals: focusId)
        .accessibilityIdentifier("card-movie-\(movie.id)")
        .accessibilityLabel(movie.title)
        .accessibilityHint("Opens movie details")
        .modifier(
            MediaPosterContextMenuModifier(
                tmdbId: movie.id,
                mediaType: "movie",
                title: movie.title,
                posterPath: overridePosterPath ?? movie.posterPath,
                backdropPath: overrideBackdropPath ?? movie.backdropPath,
                initialWatched: isWatched,
                extraMenuContent: extraMenuContent
            )
        )
    }
}
