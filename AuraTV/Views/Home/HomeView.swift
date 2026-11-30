import SwiftUI
import SwiftData

// MARK: - Home View

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var settingsList: [AppSettings]
    @Query private var artworkOverrides: [CustomArtwork]
    let viewModel: HomeViewModel

    init(viewModel: HomeViewModel = HomeViewModel()) {
        self.viewModel = viewModel
    }

    @State private var artworkDate = Date()
    @State private var navMemory = AuraNavigationMemory.shared
    @State private var layoutStore = HomeCatalogLayoutStore.shared

    private var heroStyle: HomeHeroStyle {
        HomeHeroStyle(settingValue: settingsList.first?.homeHeroStyle ?? "Ambient")
    }

    private var shouldRenderHeroCarousel: Bool {
        !viewModel.spotlightItems.isEmpty
            || (autoPlayTrailersOnFocus && HeroTrailerPreviewStore.shared.heroTrailerPreview != nil)
    }

    private var isAmbientHeroAtTop: Bool {
        shouldRenderHeroCarousel && heroStyle == .ambient
    }

    private var backgroundStyle: String {
        settingsList.first?.backgroundStyle ?? "Soft Glow"
    }

    private var autoPlayTrailersOnFocus: Bool {
        settingsList.first?.autoPlayMutedTrailers ?? true
    }

    private var showWatchedIndicators: Bool {
        settingsList.first?.showWatchedIndicators ?? true
    }

    private var includeLogos: Bool {
        settingsList.first?.includeLogosInHome ?? true
    }

    private var customMovieBackdrops: [Int: String] {
        guard !artworkOverrides.isEmpty else { return [:] }
        return Dictionary(
            artworkOverrides.filter { $0.mediaType == "movie" }.compactMap { item in
                item.backdrop(at: artworkDate).map { (item.tmdbId, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private var customSeriesBackdrops: [Int: String] {
        guard !artworkOverrides.isEmpty else { return [:] }
        return Dictionary(
            artworkOverrides.filter { $0.mediaType == "series" }.compactMap { item in
                item.backdrop(at: artworkDate).map { (item.tmdbId, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private var customMovieLogos: [Int: String] {
        guard !artworkOverrides.isEmpty else { return [:] }
        return Dictionary(
            artworkOverrides.filter { $0.mediaType == "movie" }.compactMap { item in
                item.customLogoPath.map { (item.tmdbId, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private var customSeriesLogos: [Int: String] {
        guard !artworkOverrides.isEmpty else { return [:] }
        return Dictionary(
            artworkOverrides.filter { $0.mediaType == "series" }.compactMap { item in
                item.customLogoPath.map { (item.tmdbId, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private var customContinueBackdrops: [String: String] {
        guard !artworkOverrides.isEmpty else { return [:] }
        return Dictionary(
            artworkOverrides.compactMap { item in
                item.backdrop(at: artworkDate).map { (item.key, $0) }
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if viewModel.isLoading && viewModel.trendingMovies.isEmpty {
                ProgressView()
                    .scaleEffect(1.5)
                    .tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .focusable()
                    .auraLeftEdgeSidebarTrigger()
            } else {
                ScrollViewReader { scrollProxy in
                    let resolvedLayoutRows = layoutStore.resolvedRows(loadedCatalogs: viewModel.addonCatalogs)
                    let visibleLayoutRows = resolvedLayoutRows.filter(\.isVisible)
                    let catalogsByConfigID = Dictionary(
                        viewModel.addonCatalogs.map { ($0.homeConfigID, $0) },
                        uniquingKeysWith: { first, _ in first }
                    )

                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if shouldRenderHeroCarousel {
                                // Hero Spotlight / Ambient Banner (zero top spacing offset so Ambient stays full-bleed)
                                SpotlightCarouselView(
                                    items: viewModel.spotlightItems,
                                    style: heroStyle,
                                    logos: viewModel.spotlightLogos.merging(customMovieLogos) { _, custom in custom },
                                    runtimes: viewModel.spotlightRuntimes,
                                    certifications: viewModel.spotlightCertifications,
                                    ratings: viewModel.spotlightRatings,
                                    customBackdrops: customMovieBackdrops,
                                    showLogos: includeLogos,
                                    autoPlayTrailersOnFocus: autoPlayTrailersOnFocus
                                )
                                .id("home_top_anchor")
                                .background(
                                    GeometryReader { geo in
                                        let y = geo.frame(in: .named("homeScroll")).minY
                                        Color.clear
                                            .onChange(of: y) { _, newY in
                                                AuraNavigationMemory.shared.setHomeScrolledPastHero(newY < -140)
                                            }
                                    }
                                )
                                .focusSection()
                            } else {
                                Color.clear
                                    .frame(height: 1)
                                    .id("home_top_anchor")
                            }

                            // Continue Watching Row (16:9 415x233 cards)
                            ContinueWatchingRow(
                                items: viewModel.continueWatching,
                                backdropOverrides: customContinueBackdrops,
                                autoPlayTrailersOnFocus: autoPlayTrailersOnFocus
                            )

                            // Ordered, Renameable, Hideable Built-In & JSON Addon Shelves
                            ForEach(visibleLayoutRows) { row in
                                if row.id == HomeCatalogRowConfig.tvShowsID {
                                    tvShowsShelf(title: row.effectiveTitle)
                                } else if row.id == HomeCatalogRowConfig.moviesID {
                                    moviesShelf(title: row.effectiveTitle)
                                } else if let catalog = catalogsByConfigID[row.id] {
                                    AddonCatalogShelfView(
                                        catalog: catalog,
                                        titleOverride: row.effectiveTitle,
                                        memoryTabKey: "Home"
                                    )
                                }
                            }

                            Spacer().frame(height: 60)
                        }
                        .padding(.top, isAmbientHeroAtTop ? 0 : 114)
                    }
                    .coordinateSpace(name: "homeScroll")
                    .ignoresSafeArea(.container, edges: [.top, .horizontal])
                    .onChange(of: navMemory.homeScrollToTopTick) { _, _ in
                        withAnimation(.easeOut(duration: 0.35)) {
                            scrollProxy.scrollTo("home_top_anchor", anchor: .top)
                        }
                    }
                    .onChange(of: navMemory.restoreTick(for: "Home")) { _, _ in
                        if let scrollTarget = AuraNavigationMemory.shared.lastScrollId(for: "Home") {
                            scrollProxy.scrollTo(scrollTarget, anchor: .center)
                        }
                    }
                }
            }
        }
        .task {
            await viewModel.loadAll(context: modelContext)
            _ = layoutStore.sync(with: viewModel.addonCatalogs)
        }
        .onChange(of: AIOStreamsService.shared.addonsRevision) { _, _ in
            Task {
                await viewModel.refreshAddonCatalogs(force: true)
                _ = layoutStore.sync(with: viewModel.addonCatalogs)
            }
        }
        .onChange(of: viewModel.addonCatalogs) { _, catalogs in
            _ = layoutStore.sync(with: catalogs)
        }
        .task(id: artworkOverrides.contains(where: { $0.multipleArtworkEnabled })) {
            guard artworkOverrides.contains(where: { $0.multipleArtworkEnabled }) else { return }
            while !Task.isCancelled {
                artworkDate = Date()
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            }
        }
        .refreshable {
            await viewModel.refresh(context: modelContext)
        }
        .onDisappear {
            AppThemeCoordinator.shared.clearHomePreview()
            viewModel.stopPrefetchingHomeImages()
        }
    }

    @ViewBuilder
    private func tvShowsShelf(title: String) -> some View {
        let firstSeriesId = viewModel.trendingSeries.first?.id
        let seriesURLs: [URL] = viewModel.trendingSeries.compactMap { series in
            let path = customSeriesBackdrops[series.id] ?? series.backdropPath ?? series.posterPath
            return TMDBService.shared.imageURL(path: path, size: "w780")
        }
        MediaRowView(title: title) {
            ForEach(Array(viewModel.trendingSeries.enumerated()), id: \.element.id) { idx, series in
                HomeLandscapeSeriesCard(
                    series: series,
                    overrideBackdropPath: customSeriesBackdrops[series.id],
                    overrideLogoPath: customSeriesLogos[series.id] ?? viewModel.rowLogos["series_\(series.id)"],
                    isWatched: viewModel.watchedSeriesIds.contains(series.id),
                    showWatchedBadge: showWatchedIndicators,
                    includeLogo: includeLogos,
                    autoPlayTrailersOnFocus: autoPlayTrailersOnFocus,
                    isFirstInRow: series.id == firstSeriesId
                )
                .equatable()
                .id("home_series_\(series.id)")
                .onAppear {
                    AuraImageCache.shared.prefetchWindow(
                        urls: seriesURLs,
                        currentIndex: idx,
                        lookahead: 6,
                        targetSize: CGSize(width: 415, height: 233)
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func moviesShelf(title: String) -> some View {
        let firstMovieId = viewModel.trendingMovies.first?.id
        let movieURLs: [URL] = viewModel.trendingMovies.compactMap { movie in
            let path = customMovieBackdrops[movie.id] ?? movie.backdropPath ?? movie.posterPath
            return TMDBService.shared.imageURL(path: path, size: "w780")
        }
        MediaRowView(title: title) {
            ForEach(Array(viewModel.trendingMovies.enumerated()), id: \.element.id) { idx, movie in
                HomeLandscapeMovieCard(
                    movie: movie,
                    overrideBackdropPath: customMovieBackdrops[movie.id],
                    overrideLogoPath: customMovieLogos[movie.id] ?? viewModel.rowLogos["movie_\(movie.id)"] ?? viewModel.spotlightLogos[movie.id],
                    isWatched: viewModel.watchedMovieIds.contains(movie.id),
                    showWatchedBadge: showWatchedIndicators,
                    includeLogo: includeLogos,
                    autoPlayTrailersOnFocus: autoPlayTrailersOnFocus,
                    isFirstInRow: movie.id == firstMovieId
                )
                .equatable()
                .id("home_movie_\(movie.id)")
                .onAppear {
                    AuraImageCache.shared.prefetchWindow(
                        urls: movieURLs,
                        currentIndex: idx,
                        lookahead: 6,
                        targetSize: CGSize(width: 415, height: 233)
                    )
                }
            }
        }
    }
}

// MARK: - Home 16:9 Landscape Shelf Cards (400x225pt, CornerRadius 14pt)

private struct HomeLandscapeMovieCard: View, Equatable {
    let movie: TMDBMovie
    var overrideBackdropPath: String? = nil
    var overrideLogoPath: String? = nil
    var isWatched: Bool = false
    var showWatchedBadge: Bool = true
    var includeLogo: Bool = true
    var autoPlayTrailersOnFocus: Bool = false
    var isFirstInRow: Bool = false

    @FocusState private var isFocused: Bool
    @State private var navMemory = AuraNavigationMemory.shared

    private var focusId: String { "home_movie_\(movie.id)" }

    static func == (lhs: HomeLandscapeMovieCard, rhs: HomeLandscapeMovieCard) -> Bool {
        lhs.movie.id == rhs.movie.id &&
        lhs.overrideBackdropPath == rhs.overrideBackdropPath &&
        lhs.overrideLogoPath == rhs.overrideLogoPath &&
        lhs.isWatched == rhs.isWatched &&
        lhs.showWatchedBadge == rhs.showWatchedBadge &&
        lhs.includeLogo == rhs.includeLogo &&
        lhs.autoPlayTrailersOnFocus == rhs.autoPlayTrailersOnFocus &&
        lhs.isFirstInRow == rhs.isFirstInRow
    }

    private var subtitleLine: String {
        let year = movie.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
        let vote = movie.voteAverage.flatMap { $0 > 0 ? "★ \(String(format: "%.1f", $0))" : nil }
        let genre = TMDBGenres.movieGenreNames(for: movie.genreIds).first
        let joined = [year, vote, genre].compactMap { $0 }.joined(separator: " · ")
        return joined.isEmpty ? "Movie" : joined
    }

    var body: some View {
        NavigationLink(
            destination: MovieDetailView(
                tmdbId: movie.id,
                initialTitle: movie.title,
                initialOverview: movie.overview,
                initialPosterPath: movie.posterPath,
                initialBackdropPath: overrideBackdropPath ?? movie.backdropPath,
                initialLogoPath: includeLogo ? overrideLogoPath : nil,
                initialYear: movie.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                initialVoteAverage: movie.voteAverage
            )
        ) {
            HomeLandscapeCardContent(
                title: movie.title,
                subtitle: subtitleLine,
                backdropPath: overrideBackdropPath ?? movie.backdropPath ?? movie.posterPath,
                logoPath: includeLogo ? overrideLogoPath : nil,
                isWatched: isWatched && showWatchedBadge,
                isFocused: isFocused,
                placeholderIcon: "film"
            )
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
        .focused($isFocused)
        .auraLeftEdgeSidebarTrigger(isFirstInRow)
        .onChange(of: isFocused) { _, focused in
            if focused {
                AuraNavigationMemory.shared.recordFocus(tab: "Home", itemId: focusId)
                AuraNavigationMemory.shared.setHomeScrolledPastHero(true)
                AppThemeCoordinator.shared.onHomeCardFocused(
                    mediaType: "movie",
                    tmdbId: movie.id,
                    title: movie.title,
                    overview: movie.overview,
                    posterPath: movie.posterPath,
                    backdropPath: overrideBackdropPath ?? movie.backdropPath,
                    releaseYear: movie.releaseDate.map { String($0.prefix(4)) },
                    voteAverage: movie.voteAverage,
                    autoPlayTrailers: autoPlayTrailersOnFocus
                )
            } else if autoPlayTrailersOnFocus {
                AppThemeCoordinator.shared.onHomeCardBlurred(mediaType: "movie", tmdbId: movie.id)
            }
        }
        .onChange(of: navMemory.restoreTick(for: "Home")) { _, _ in
            if AuraNavigationMemory.shared.lastFocusedId(for: "Home") == focusId {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
        .modifier(MediaPosterContextMenuModifier(
            tmdbId: movie.id,
            mediaType: "movie",
            title: movie.title,
            posterPath: movie.posterPath,
            backdropPath: overrideBackdropPath ?? movie.backdropPath,
            initialWatched: isWatched
        ))
    }
}

private struct HomeLandscapeSeriesCard: View, Equatable {
    let series: TMDBSeries
    var overrideBackdropPath: String? = nil
    var overrideLogoPath: String? = nil
    var isWatched: Bool = false
    var showWatchedBadge: Bool = true
    var includeLogo: Bool = true
    var autoPlayTrailersOnFocus: Bool = false
    var isFirstInRow: Bool = false

    @FocusState private var isFocused: Bool
    @State private var navMemory = AuraNavigationMemory.shared

    private var focusId: String { "home_series_\(series.id)" }

    static func == (lhs: HomeLandscapeSeriesCard, rhs: HomeLandscapeSeriesCard) -> Bool {
        lhs.series.id == rhs.series.id &&
        lhs.overrideBackdropPath == rhs.overrideBackdropPath &&
        lhs.overrideLogoPath == rhs.overrideLogoPath &&
        lhs.isWatched == rhs.isWatched &&
        lhs.showWatchedBadge == rhs.showWatchedBadge &&
        lhs.includeLogo == rhs.includeLogo &&
        lhs.autoPlayTrailersOnFocus == rhs.autoPlayTrailersOnFocus &&
        lhs.isFirstInRow == rhs.isFirstInRow
    }

    private var subtitleLine: String {
        let year = series.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
        let vote = series.voteAverage.flatMap { $0 > 0 ? "★ \(String(format: "%.1f", $0))" : nil }
        let genre = TMDBGenres.tvGenreNames(for: series.genreIds).first
        let joined = [year, vote, genre].compactMap { $0 }.joined(separator: " · ")
        return joined.isEmpty ? "TV Series" : joined
    }

    var body: some View {
        NavigationLink(
            destination: SeriesDetailView(
                tmdbId: series.id,
                initialTitle: series.name,
                initialOverview: series.overview,
                initialPosterPath: series.posterPath,
                initialBackdropPath: overrideBackdropPath ?? series.backdropPath,
                initialLogoPath: includeLogo ? overrideLogoPath : nil,
                initialYear: series.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                initialVoteAverage: series.voteAverage
            )
        ) {
            HomeLandscapeCardContent(
                title: series.name,
                subtitle: subtitleLine,
                backdropPath: overrideBackdropPath ?? series.backdropPath ?? series.posterPath,
                logoPath: includeLogo ? overrideLogoPath : nil,
                isWatched: isWatched && showWatchedBadge,
                isFocused: isFocused,
                placeholderIcon: "tv"
            )
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
        .focused($isFocused)
        .auraLeftEdgeSidebarTrigger(isFirstInRow)
        .onChange(of: isFocused) { _, focused in
            if focused {
                AuraNavigationMemory.shared.recordFocus(tab: "Home", itemId: focusId)
                AuraNavigationMemory.shared.setHomeScrolledPastHero(true)
                AppThemeCoordinator.shared.onHomeCardFocused(
                    mediaType: "series",
                    tmdbId: series.id,
                    title: series.name,
                    overview: series.overview,
                    posterPath: series.posterPath,
                    backdropPath: overrideBackdropPath ?? series.backdropPath,
                    releaseYear: series.firstAirDate.map { String($0.prefix(4)) },
                    voteAverage: series.voteAverage,
                    autoPlayTrailers: autoPlayTrailersOnFocus
                )
            } else if autoPlayTrailersOnFocus {
                AppThemeCoordinator.shared.onHomeCardBlurred(mediaType: "series", tmdbId: series.id)
            }
        }
        .onChange(of: navMemory.restoreTick(for: "Home")) { _, _ in
            if AuraNavigationMemory.shared.lastFocusedId(for: "Home") == focusId {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
        .modifier(MediaPosterContextMenuModifier(
            tmdbId: series.id,
            mediaType: "series",
            title: series.name,
            posterPath: series.posterPath,
            backdropPath: overrideBackdropPath ?? series.backdropPath,
            initialWatched: isWatched
        ))
    }
}

private struct HomeLandscapeCardContent: View {
    let title: String
    let subtitle: String
    let backdropPath: String?
    let logoPath: String?
    let isWatched: Bool
    let isFocused: Bool
    let placeholderIcon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                if let backdropPath,
                   let url = TMDBService.shared.imageURL(path: backdropPath, size: "w780") {
                    AuraCachedImage(url: url, targetSize: CGSize(width: 415, height: 233)) { image in
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(width: 415, height: 233)
                    } placeholder: {
                        cardPlaceholder
                    }
                } else {
                    cardPlaceholder
                }

                // Subtle bottom scrim + PNG logo overlay when available
                if let logoPath,
                   let logoURL = TMDBService.shared.imageURL(path: logoPath, size: "w500") {
                    LinearGradient(
                        colors: [Color.black.opacity(0.65), .clear],
                        startPoint: .bottom,
                        endPoint: .center
                    )

                    AuraCachedImage(url: logoURL, targetSize: CGSize(width: 220, height: 58), cropToFill: false) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: 220, maxHeight: 58, alignment: .bottomLeading)
                    } placeholder: {
                        EmptyView()
                    }
                    .padding(16)
                }

                if isWatched {
                    VStack {
                        HStack {
                            Spacer()
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(Color.black.opacity(0.65), in: Circle())
                                .padding(10)
                        }
                        Spacer()
                    }
                }
            }
            .frame(width: 415, height: 233)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(
                        isFocused ? AuraFocusStyle.cardStrokeColor : AuraFocusStyle.unfocusedStrokeColor,
                        lineWidth: isFocused ? AuraFocusStyle.cardFocusedLineWidth : 1
                    )
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .lineLimit(1)
            }
            .frame(width: 415, alignment: .leading)
        }
        .scaleEffect(isFocused ? AuraFocusStyle.cardScale : 1.0)
        .animation(AuraFocusStyle.spring, value: isFocused)
    }

    private var cardPlaceholder: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Color.auraCardSurface)
            .frame(width: 415, height: 233)
            .overlay {
                Image(systemName: placeholderIcon)
                    .font(.system(size: 38))
                    .foregroundStyle(.white.opacity(0.25))
            }
    }
}


// MARK: - Shared Catalog JSON Addon Shelf & Destination Resolver

struct AddonCatalogShelfView: View {
    let catalog: LoadedAddonCatalog
    var titleOverride: String? = nil
    var memoryTabKey: String = "Home"

    var body: some View {
        let firstItemId = catalog.items.first?.id
        let itemURLs: [URL] = catalog.items.compactMap { URL(string: $0.background ?? $0.poster ?? "") }
        MediaRowView(title: titleOverride ?? catalog.catalogName) {
            ForEach(Array(catalog.items.enumerated()), id: \.element.id) { idx, item in
                AddonCatalogMediaCard(
                    item: item,
                    catalogKey: catalog.id,
                    memoryTabKey: memoryTabKey,
                    isFirstInRow: item.id == firstItemId
                )
                .equatable()
                .id("addon_\(catalog.id)_\(item.id)")
                .onAppear {
                    AuraImageCache.shared.prefetchWindow(
                        urls: itemURLs,
                        currentIndex: idx,
                        lookahead: 6,
                        targetSize: CGSize(width: 415, height: 233)
                    )
                }
            }
        }
    }
}

struct AddonCatalogMediaCard: View, Equatable {
    let item: StremioMetaPreview
    let catalogKey: String
    var memoryTabKey: String = "Home"
    var isFirstInRow: Bool = false

    @FocusState private var isFocused: Bool
    @State private var navMemory = AuraNavigationMemory.shared

    private var focusId: String { "addon_\(catalogKey)_\(item.id)" }

    static func == (lhs: AddonCatalogMediaCard, rhs: AddonCatalogMediaCard) -> Bool {
        lhs.item == rhs.item &&
        lhs.catalogKey == rhs.catalogKey &&
        lhs.memoryTabKey == rhs.memoryTabKey &&
        lhs.isFirstInRow == rhs.isFirstInRow
    }

    private var subtitleLine: String {
        let year = item.releaseInfo ?? item.year
        let rating = item.imdbRating.flatMap { !$0.isEmpty ? "★ \($0)" : nil }
        let genre = item.genres?.first
        let typeLabel = item.normalizedMediaType == "series" ? "Series" : "Movie"
        let parts = [year, rating, genre].compactMap { $0?.isEmpty == false ? $0 : nil }
        return parts.isEmpty ? typeLabel : parts.joined(separator: " · ")
    }

    var body: some View {
        NavigationLink(destination: CatalogItemDestinationView(item: item)) {
            VStack(alignment: .leading, spacing: 12) {
                ZStack(alignment: .bottomLeading) {
                    if let imageString = item.background ?? item.poster,
                       let imageURL = URL(string: imageString) {
                        AuraCachedImage(url: imageURL, targetSize: CGSize(width: 415, height: 233)) { image in
                            image
                                .resizable()
                                .scaledToFill()
                                .frame(width: 415, height: 233)
                        } placeholder: {
                            cardPlaceholder
                        }
                    } else {
                        cardPlaceholder
                    }

                    if let logoString = item.logo,
                       let logoURL = URL(string: logoString) {
                        LinearGradient(
                            colors: [Color.black.opacity(0.65), .clear],
                            startPoint: .bottom,
                            endPoint: .center
                        )

                        AuraCachedImage(url: logoURL, targetSize: CGSize(width: 220, height: 58), cropToFill: false) { image in
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: 220, maxHeight: 58, alignment: .bottomLeading)
                        } placeholder: {
                            EmptyView()
                        }
                        .padding(16)
                    }
                }
                .frame(width: 415, height: 233)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(
                            isFocused ? AuraFocusStyle.cardStrokeColor : AuraFocusStyle.unfocusedStrokeColor,
                            lineWidth: isFocused ? AuraFocusStyle.cardFocusedLineWidth : 1
                        )
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.displayName)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(subtitleLine)
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .lineLimit(1)
                }
                .frame(width: 415, alignment: .leading)
            }
            .scaleEffect(isFocused ? AuraFocusStyle.cardScale : 1.0)
            .animation(AuraFocusStyle.spring, value: isFocused)
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
        .focused($isFocused)
        .auraLeftEdgeSidebarTrigger(isFirstInRow)
        .onChange(of: isFocused) { _, focused in
            if focused {
                AuraNavigationMemory.shared.recordFocus(tab: memoryTabKey, itemId: focusId)
                if memoryTabKey == "Home" {
                    AuraNavigationMemory.shared.setHomeScrolledPastHero(true)
                }
            }
        }
        .onChange(of: navMemory.restoreTick(for: memoryTabKey)) { _, _ in
            if AuraNavigationMemory.shared.lastFocusedId(for: memoryTabKey) == focusId {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
    }

    private var cardPlaceholder: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(AppPalette.charcoal)
            .frame(width: 415, height: 233)
            .overlay {
                Image(systemName: item.normalizedMediaType == "series" ? "tv" : "film")
                    .font(.system(size: 38))
                    .foregroundStyle(.white.opacity(0.25))
            }
    }
}

struct CatalogItemDestinationView: View {
    let item: StremioMetaPreview

    @State private var resolvedMovieId: Int?
    @State private var resolvedSeriesId: Int?
    @State private var isResolving: Bool = true

    var body: some View {
        let initPoster = item.poster
        let initBackdrop = item.background ?? item.poster
        let initYear = item.releaseInfo ?? item.year
        let initVote = item.imdbRating.flatMap(Double.init)

        Group {
            if let directId = item.tmdbIdIfAvailable {
                if item.normalizedMediaType == "series" {
                    SeriesDetailView(
                        tmdbId: directId,
                        initialTitle: item.displayName,
                        initialOverview: item.description,
                        initialPosterPath: initPoster,
                        initialBackdropPath: initBackdrop,
                        initialYear: initYear,
                        initialVoteAverage: initVote
                    )
                } else {
                    MovieDetailView(
                        tmdbId: directId,
                        initialTitle: item.displayName,
                        initialOverview: item.description,
                        initialPosterPath: initPoster,
                        initialBackdropPath: initBackdrop,
                        initialYear: initYear,
                        initialVoteAverage: initVote
                    )
                }
            } else if let movieId = resolvedMovieId {
                MovieDetailView(
                    tmdbId: movieId,
                    initialTitle: item.displayName,
                    initialOverview: item.description,
                    initialPosterPath: initPoster,
                    initialBackdropPath: initBackdrop,
                    initialYear: initYear,
                    initialVoteAverage: initVote
                )
            } else if let seriesId = resolvedSeriesId {
                SeriesDetailView(
                    tmdbId: seriesId,
                    initialTitle: item.displayName,
                    initialOverview: item.description,
                    initialPosterPath: initPoster,
                    initialBackdropPath: initBackdrop,
                    initialYear: initYear,
                    initialVoteAverage: initVote
                )
            } else if isResolving {
                ZStack {
                    Color.black.ignoresSafeArea()
                    VStack(spacing: 18) {
                        ProgressView().tint(.white)
                        Text("Loading \(item.displayName)...")
                            .font(.system(size: 24, weight: .medium))
                            .foregroundStyle(AppPalette.textSecondary)
                    }
                }
            } else {
                AddonCustomMetaDetailView(item: item)
            }
        }
        .task(id: item.id) {
            if item.tmdbIdIfAvailable != nil {
                isResolving = false
                return
            }

            if let imdb = item.imdbIdIfAvailable,
               let found = try? await TMDBService.shared.findByIMDbId(imdb) {
                if item.normalizedMediaType == "series" {
                    if let tvId = found.tvResults?.first?.id {
                        resolvedSeriesId = tvId
                        isResolving = false
                        return
                    }
                    if let mvId = found.movieResults?.first?.id {
                        resolvedMovieId = mvId
                        isResolving = false
                        return
                    }
                } else {
                    if let mvId = found.movieResults?.first?.id {
                        resolvedMovieId = mvId
                        isResolving = false
                        return
                    }
                    if let tvId = found.tvResults?.first?.id {
                        resolvedSeriesId = tvId
                        isResolving = false
                        return
                    }
                }
            }

            if let searchResp = try? await TMDBService.shared.searchMulti(query: item.displayName, page: 1) {
                let targetType = item.normalizedMediaType == "series" ? "tv" : "movie"
                if let match = searchResp.results.first(where: { $0.mediaType == targetType })
                    ?? searchResp.results.first(where: { $0.mediaType == "movie" || $0.mediaType == "tv" }) {
                    if match.mediaType == "tv" {
                        resolvedSeriesId = match.id
                    } else {
                        resolvedMovieId = match.id
                    }
                }
            }

            isResolving = false
        }
    }
}

struct AddonCustomMetaDetailView: View {
    let item: StremioMetaPreview

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var settingsList: [AppSettings]

    @State private var meta: StremioMeta?
    @State private var metaSourceName: String?
    @State private var availableStreams: [StremioStream] = []
    @State private var selectedStream: StremioStream?
    @State private var isLoadingStreams = false
    @State private var isLoadingMoreStreams = false
    @State private var showStreamPicker = false
    @State private var showPlayer = false
    @State private var pendingPlayerPresentation = false
    @State private var streamError: String?
    @State private var playerViewModel = PlayerViewModel()
    @FocusState private var playFocused: Bool

    private var displayTitle: String {
        meta?.name ?? item.displayName
    }

    private var effectiveBackdrop: String? {
        meta?.background ?? item.background ?? meta?.poster ?? item.poster
    }

    private var effectiveOverview: String {
        meta?.description ?? item.description ?? ""
    }

    private var metadataLineText: String {
        let yearOrRelease = meta?.releaseInfo ?? item.releaseInfo ?? item.year
        let runtimeText = meta?.runtime
        let genresArray = meta?.genres ?? item.genres
        let genresText = genresArray?.prefix(3).joined(separator: ", ")
        let rawParts: [String?] = [yearOrRelease, runtimeText, genresText, metaSourceName]
        let cleanParts: [String] = rawParts.compactMap { part in
            guard let part, !part.isEmpty else { return nil }
            return part
        }
        return cleanParts.joined(separator: " · ")
    }

    private var isStreamErrorPresented: Binding<Bool> {
        Binding(
            get: { streamError != nil },
            set: { if !$0 { streamError = nil } }
        )
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.black.ignoresSafeArea()
            backdropLayer
            heroContentLayer
        }
        .onExitCommand {
            if !showPlayer && !showStreamPicker {
                dismiss()
            }
        }
        .task {
            playFocused = true
            let type = item.type ?? item.normalizedMediaType
            if let fetched = await AIOStreamsService.shared.fetchMetaFromEnabledAddons(type: type, stremioId: item.id) {
                self.meta = fetched.meta
                self.metaSourceName = fetched.addonName
            }
        }
        .sheet(isPresented: $showStreamPicker, onDismiss: {
            if pendingPlayerPresentation {
                pendingPlayerPresentation = false
                showPlayer = true
            }
        }) {
            streamPickerSheetContent
        }
        .fullScreenCover(isPresented: $showPlayer) {
            PlayerView(viewModel: playerViewModel)
        }
        .alert("Streams", isPresented: isStreamErrorPresented) {
            Button("OK", role: .cancel) { streamError = nil }
        } message: {
            Text(streamError ?? "")
        }
    }

    private var streamPickerSheetContent: some View {
        StreamPickerSheet(
            title: displayTitle,
            streams: availableStreams,
            selectedStream: selectedStream,
            preferredQuality: settingsList.first?.preferredQuality ?? "4K",
            isLoadingMore: isLoadingMoreStreams,
            onSelect: { stream in
                isLoadingMoreStreams = false
                selectedStream = stream
                if let urlString = stream.url, let url = URL(string: urlString) {
                    launchPlayer(url: url, stream: stream)
                }
            },
            onDismiss: {
                isLoadingStreams = false
                isLoadingMoreStreams = false
                pendingPlayerPresentation = false
                showStreamPicker = false
            }
        )
    }

    @ViewBuilder
    private var backdropLayer: some View {
        if let backdropStr = effectiveBackdrop,
           let backdropURL = URL(string: backdropStr) {
            AuraCachedImage(url: backdropURL, targetSize: CGSize(width: 1920, height: 1080)) { image in
                image
                    .resizable()
                    .scaledToFill()
                    .ignoresSafeArea()
            } placeholder: {
                AppPalette.charcoalDeep.ignoresSafeArea()
            }
            .overlay(
                LinearGradient(
                    colors: [Color.black.opacity(0.92), Color.black.opacity(0.55), Color.black.opacity(0.25)],
                    startPoint: .bottomLeading,
                    endPoint: .topTrailing
                )
                .ignoresSafeArea()
            )
        }
    }

    private var heroContentLayer: some View {
        VStack(alignment: .leading, spacing: 22) {
            Spacer()

            Text(displayTitle)
                .font(.system(size: 56, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(2)

            if !metadataLineText.isEmpty {
                Text(metadataLineText)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(AppPalette.textSecondary)
            }

            if !effectiveOverview.isEmpty {
                Text(effectiveOverview)
                    .font(.system(size: 24))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(4)
                    .frame(maxWidth: 860, alignment: .leading)
            }

            actionButtonsRow
        }
        .padding(.horizontal, 80)
        .padding(.bottom, 84)
    }

    private var actionButtonsRow: some View {
        HStack(spacing: 18) {
            Button {
                fetchStreams(forcePicker: false)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "play.fill")
                    Text(isLoadingStreams ? "Loading Streams..." : "Play")
                }
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(playFocused ? AppPalette.focusedInk : .white)
                .padding(.horizontal, 36)
                .frame(height: 70)
                .background(playFocused ? AppPalette.focusedFill : AppPalette.charcoalElevated, in: Capsule())
            }
            .buttonStyle(AuraButtonStyle())
            .focusEffectDisabled()
            .focused($playFocused)

            Button {
                fetchStreams(forcePicker: true)
            } label: {
                Text("Streams")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 30)
                    .frame(height: 70)
                    .background(AppPalette.charcoal, in: Capsule())
            }
            .buttonStyle(AuraButtonStyle())
            .focusEffectDisabled()
        }
    }

    private func fetchStreams(forcePicker: Bool) {
        let stremioType = item.type ?? item.normalizedMediaType
        Task {
            isLoadingStreams = true
            isLoadingMoreStreams = true
            streamError = nil
            do {
                let streams = try await AIOStreamsService.shared.fetchStreamsProgressive(
                    type: stremioType,
                    stremioId: item.id
                ) { partial, stillLoading in
                    availableStreams = partial
                    isLoadingMoreStreams = stillLoading
                }
                isLoadingStreams = false
                isLoadingMoreStreams = false
                availableStreams = streams
                if streams.isEmpty {
                    streamError = "No streams found for \(displayTitle)."
                } else if !forcePicker,
                          streams.count == 1,
                          let chosen = streams.first,
                          let urlString = chosen.url,
                          let url = URL(string: urlString) {
                    selectedStream = chosen
                    launchPlayer(url: url, stream: chosen)
                } else {
                    selectedStream = streams.first
                    showStreamPicker = true
                }
            } catch {
                isLoadingStreams = false
                isLoadingMoreStreams = false
                streamError = error.localizedDescription
            }
        }
    }

    private func launchPlayer(url: URL, stream: StremioStream) {
        let playerVM = PlayerViewModel()
        playerVM.configure(
            url: url,
            title: displayTitle,
            overview: effectiveOverview,
            backdropPath: effectiveBackdrop,
            posterPath: meta?.poster ?? item.poster,
            tmdbId: abs(item.id.hashValue),
            mediaType: item.normalizedMediaType,
            imdbId: item.id,
            availableStreams: availableStreams,
            selectedStream: stream
        )
        playerVM.loadSubtitleSettingsFromPreferences(context: modelContext)
        playerViewModel = playerVM
        if showStreamPicker {
            pendingPlayerPresentation = true
            showStreamPicker = false
        } else {
            showPlayer = true
        }
    }
}
