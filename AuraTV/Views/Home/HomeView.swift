import SwiftUI
import SwiftData

// MARK: - Home View

private struct HomePlaybackRequest: Sendable {
    let tmdbId: Int
    let mediaType: String // "movie" or "series"
    let title: String
    let overview: String
    let posterPath: String?
    let backdropPath: String?
    let logoPath: String?
    let seasonNumber: Int?
    let episodeNumber: Int?
    let episodeTitle: String?
    let episodeStillPath: String?
    let resumeFrom: Double
}

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.auraZoomNamespace) private var envZoomNamespace
    @Query private var settingsList: [AppSettings]
    @Query private var artworkOverrides: [CustomArtwork]
    let viewModel: HomeViewModel
    private let explicitZoomNamespace: Namespace.ID?

    init(viewModel: HomeViewModel, zoomNamespace: Namespace.ID? = nil) {
        self.viewModel = viewModel
        self.explicitZoomNamespace = zoomNamespace
    }

    @MainActor
    init(zoomNamespace: Namespace.ID? = nil) {
        self.viewModel = HomeViewModel()
        self.explicitZoomNamespace = zoomNamespace
    }

    private var resolvedZoomNamespace: Namespace.ID? {
        explicitZoomNamespace ?? envZoomNamespace
    }

    @State private var artworkDate = Date()
    @State private var navMemory = AuraNavigationMemory.shared
    @State private var layoutStore = HomeCatalogLayoutStore.shared
    @FocusState private var focusedHomeItem: String?
    @Namespace private var homeFocusNamespace
    @State private var didApplyInitialDebugFocus = false
    @State private var heroScrollProgress: CGFloat = 0

    private static var debugHomeFocusArgument: String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-homeFocus"), args.indices.contains(idx + 1) {
            return args[idx + 1].lowercased()
        }
        #endif
        return nil
    }

    private var resolvedDefaultFocusTarget: String {
        if let remembered = AuraNavigationMemory.shared.lastFocusedId(for: "Home") {
            return remembered
        }
        #if DEBUG
        switch Self.debugHomeFocusArgument {
        case "cw":
            return "cw_movie_37724"
        case "landscape":
            return "home_movie_\(viewModel.trendingMovies.first?.id ?? 37724)"
        default:
            break
        }
        #endif
        return "home_hero"
    }

    @State private var homePlayerViewModel: PlayerViewModel?
    @State private var showHomePlayer = false
    @State private var pendingHomePlayerPresentation = false
    @State private var showHomeStreamPicker = false
    @State private var pendingHomePlaybackRequest: HomePlaybackRequest?
    @State private var homeAvailableStreams: [StremioStream] = []
    @State private var homeSelectedStream: StremioStream?
    @State private var homeResolvedImdbId: String = ""
    @State private var isLoadingHomeStreams = false
    @State private var isLoadingMoreHomeStreams = false
    @State private var homeStreamError: String?
    @State private var homeStreamPickerError: String?
    @State private var homeStreamFetchTask: Task<Void, Never>?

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

    private var autoPlayBestStreamEnabled: Bool {
        settingsList.first?.autoPlayBestStream ?? true
    }

    private var preferredQuality: String {
        settingsList.first?.preferredQuality ?? "4K"
    }

    private var homeFallbackBackdropURL: URL? {
        guard let first = viewModel.spotlightItems.first else { return nil }
        let path = customMovieBackdrops[first.id] ?? first.backdropPath ?? first.posterPath
        return AuraArtworkURLBuilder.primaryURL(path: path, role: .catalogBackdrop)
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
            AuraDynamicBackgroundView(
                styleSetting: backgroundStyle,
                fallbackBackdropURL: homeFallbackBackdropURL
            )

            if viewModel.isLoading && !viewModel.hasAnyHomeContent {
                ProgressView()
                    .scaleEffect(1.5)
                    .tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .focusable()
            } else {
                ScrollViewReader { scrollProxy in
                    let resolvedLayoutRows = layoutStore.resolvedRows(loadedCatalogs: viewModel.addonCatalogs)
                    let visibleLayoutRows = resolvedLayoutRows.filter(\.isVisible)
                    let catalogsByConfigID = Dictionary(
                        viewModel.addonCatalogs.map { ($0.homeConfigID, $0) },
                        uniquingKeysWith: { first, _ in first }
                    )

                    let activeZoomNamespace = resolvedZoomNamespace

                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: AuraDesignMetrics.homeSectionSpacing) {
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
                                    autoPlayTrailersOnFocus: autoPlayTrailersOnFocus,
                                    scrollProgress: heroScrollProgress,
                                    zoomNamespace: activeZoomNamespace,
                                    focusedItem: $focusedHomeItem,
                                    onMoveDownFromHero: {
                                        moveFocusDownFromHero(
                                            scrollProxy: scrollProxy,
                                            visibleRows: visibleLayoutRows,
                                            catalogsByConfigID: catalogsByConfigID
                                        )
                                    },
                                    onPlayItem: { movie, forcePicker in
                                        launchPlayback(
                                            HomePlaybackRequest(
                                                tmdbId: movie.id,
                                                mediaType: "movie",
                                                title: movie.title,
                                                overview: movie.overview ?? "",
                                                posterPath: movie.posterPath,
                                                backdropPath: customMovieBackdrops[movie.id] ?? movie.backdropPath,
                                                logoPath: includeLogos ? (customMovieLogos[movie.id] ?? viewModel.spotlightLogos[movie.id]) : nil,
                                                seasonNumber: nil,
                                                episodeNumber: nil,
                                                episodeTitle: nil,
                                                episodeStillPath: nil,
                                                resumeFrom: 0
                                            ),
                                            forcePicker: forcePicker
                                        )
                                    },
                                    onPlayPreview: { preview, forcePicker in
                                        launchPlaybackForPreview(preview, forcePicker: forcePicker)
                                    }
                                )
                                .id("home_top_anchor")
                            } else {
                                Color.clear
                                    .frame(height: 1)
                                    .id("home_top_anchor")
                            }

                            // Continue Watching Row (16:9 336x189 landscape cards with inset progress bar)
                            ContinueWatchingRow(
                                items: viewModel.continueWatching,
                                backdropOverrides: customContinueBackdrops,
                                logoOverrides: viewModel.rowLogos,
                                includeLogos: includeLogos,
                                newEpisodeSeriesIds: viewModel.newEpisodeSeriesIds,
                                autoPlayTrailersOnFocus: autoPlayTrailersOnFocus,
                                zoomNamespace: activeZoomNamespace,
                                focusedItem: $focusedHomeItem,
                                onPlayItem: { historyItem, forcePicker in
                                    let artworkKey = CustomArtwork.makeKey(tmdbId: historyItem.tmdbId, mediaType: historyItem.mediaType)
                                    let logoOverride = historyItem.mediaType == "series"
                                        ? (customSeriesLogos[historyItem.tmdbId] ?? viewModel.rowLogos["series_\(historyItem.tmdbId)"])
                                        : (customMovieLogos[historyItem.tmdbId] ?? viewModel.rowLogos["movie_\(historyItem.tmdbId)"])
                                    launchPlayback(
                                        HomePlaybackRequest(
                                            tmdbId: historyItem.tmdbId,
                                            mediaType: historyItem.mediaType,
                                            title: historyItem.title,
                                            overview: "",
                                            posterPath: historyItem.posterPath,
                                            backdropPath: customContinueBackdrops[artworkKey] ?? historyItem.backdropPath,
                                            logoPath: includeLogos ? logoOverride : nil,
                                            seasonNumber: historyItem.seasonNumber,
                                            episodeNumber: historyItem.episodeNumber,
                                            episodeTitle: historyItem.episodeTitle,
                                            episodeStillPath: historyItem.episodeStillPath,
                                            resumeFrom: forcePicker ? historyItem.currentTime : historyItem.currentTime
                                        ),
                                        forcePicker: forcePicker
                                    )
                                },
                                onRemoveItem: { historyItem in
                                    viewModel.removeFromContinueWatching(historyItem, context: modelContext)
                                },
                                onMarkWatched: { historyItem in
                                    viewModel.markContinueWatchingAsWatched(historyItem, context: modelContext)
                                }
                            )
                            .id("home_row_cw")

                            // Materialize the first non-empty shelf eagerly when Continue Watching is empty
                            // so UIFocusSystem always has a real focusable target below the 1080pt hero.
                            let materializedFirstRowID: String? = viewModel.continueWatching.isEmpty
                                ? firstPopulatedShelfRow(in: visibleLayoutRows, catalogsByConfigID: catalogsByConfigID)?.id
                                : nil
                            if let eagerRowID = materializedFirstRowID,
                               let eagerRow = visibleLayoutRows.first(where: { $0.id == eagerRowID }) {
                                homeShelfView(for: eagerRow, catalogsByConfigID: catalogsByConfigID, zoomNamespace: activeZoomNamespace)
                                    .id("home_row_\(eagerRow.id)")
                                    .onAppear {
                                        if let idx = visibleLayoutRows.firstIndex(where: { $0.id == eagerRow.id }) {
                                            viewModel.prefetchVerticalRowsAhead(
                                                currentRowIndex: idx,
                                                visibleRows: visibleLayoutRows,
                                                catalogsByConfigID: catalogsByConfigID,
                                                customMovieBackdrops: customMovieBackdrops,
                                                customSeriesBackdrops: customSeriesBackdrops
                                            )
                                        }
                                    }
                            }

                            // Ordered, Renameable, Hideable Built-In & JSON Addon Shelves
                            LazyVStack(alignment: .leading, spacing: AuraDesignMetrics.homeSectionSpacing) {
                                ForEach(Array(visibleLayoutRows.enumerated()), id: \.element.id) { rowIndex, row in
                                    if row.id != materializedFirstRowID {
                                        homeShelfView(for: row, catalogsByConfigID: catalogsByConfigID, zoomNamespace: activeZoomNamespace)
                                            .id("home_row_\(row.id)")
                                            .onAppear {
                                                viewModel.prefetchVerticalRowsAhead(
                                                    currentRowIndex: rowIndex,
                                                    visibleRows: visibleLayoutRows,
                                                    catalogsByConfigID: catalogsByConfigID,
                                                    customMovieBackdrops: customMovieBackdrops,
                                                    customSeriesBackdrops: customSeriesBackdrops
                                                )
                                            }
                                    }
                                }
                            }

                            Spacer().frame(height: AuraDesignMetrics.homeBottomMargin)
                        }
                        .padding(.top, isAmbientHeroAtTop ? 0 : AuraDesignMetrics.catalogHeaderTopPadding)
                    }
                    .onScrollGeometryChange(for: CGFloat.self) { geometry in
                        let offset = max(0, geometry.contentOffset.y + geometry.contentInsets.top)
                        let normalized = min(max(offset / 420.0, 0.0), 1.0)
                        return (normalized * 60.0).rounded() / 60.0
                    } action: { _, newProgress in
                        heroScrollProgress = newProgress
                    }
                    .ignoresSafeArea(.container, edges: isAmbientHeroAtTop ? [.top, .bottom, .horizontal] : .horizontal)
                    .focusScope(homeFocusNamespace)
                    .defaultFocus($focusedHomeItem, resolvedDefaultFocusTarget)
                    .task(id: viewModel.continueWatching.first?.tmdbId) {
                        #if DEBUG
                        guard !didApplyInitialDebugFocus,
                              Self.debugHomeFocusArgument == "cw",
                              !viewModel.continueWatching.isEmpty else { return }
                        scrollProxy.scrollTo("home_row_cw", anchor: .bottom)
                        try? await Task.sleep(for: .milliseconds(160))
                        guard !Task.isCancelled else { return }
                        didApplyInitialDebugFocus = true
                        focusedHomeItem = "cw_movie_37724"
                        #endif
                    }
                    .task(id: viewModel.trendingMovies.first?.id) {
                        #if DEBUG
                        guard !didApplyInitialDebugFocus,
                              Self.debugHomeFocusArgument == "landscape",
                              !viewModel.trendingMovies.isEmpty else { return }
                        let target = "home_movie_\(viewModel.trendingMovies.first?.id ?? 37724)"
                        scrollProxy.scrollTo("home_row_\(HomeCatalogRowConfig.moviesID)", anchor: .center)
                        await Task.yield()
                        scrollProxy.scrollTo(target, anchor: .center)
                        try? await Task.sleep(for: .milliseconds(160))
                        guard !Task.isCancelled else { return }
                        didApplyInitialDebugFocus = true
                        focusedHomeItem = target
                        #endif
                    }
                    .onChange(of: navMemory.restoreTick(for: "Home")) { _, _ in
                        if let scrollTarget = AuraNavigationMemory.shared.lastScrollId(for: "Home") {
                            scrollProxy.scrollTo(scrollTarget, anchor: scrollTarget == "home_top_anchor" ? .top : .center)
                        }
                        if let focusTarget = AuraNavigationMemory.shared.lastFocusedId(for: "Home") {
                            focusedHomeItem = focusTarget
                        }
                    }
                    .onChange(of: focusedHomeItem) { oldId, newId in
                        handleHomeFocusChange(from: oldId, to: newId)
                    }
                    .background {
                        TvOSPlayLongPressBridge(isEnabled: true) {
                            handleHomeLongPress()
                        }
                    }
                }
            }
        }
        .onAppear {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-previewCatalogSeed") {
                if !ProcessInfo.processInfo.arguments.contains("-emptyContinueWatching") {
                    ScreenshotPreviewStoreFactory.seedHomeContinueWatchingIfNeeded(context: modelContext)
                }
                viewModel.applyDebugCatalogPreviewIfEmpty(context: modelContext)
            }
            #endif
            if let settings = settingsList.first,
               !settings.showHomeTVShowsRow || !settings.showHomeMoviesRow || !settings.homeRowOrder.isEmpty {
                layoutStore.applyPreferences(
                    showTVShows: settings.showHomeTVShowsRow,
                    showMovies: settings.showHomeMoviesRow,
                    orderedIds: settings.homeRowOrder,
                    loadedCatalogs: viewModel.addonCatalogs
                )
            }
            viewModel.pruneHiddenBuiltInRows(
                showTVShows: layoutStore.showTVShowsRow,
                showMovies: layoutStore.showMoviesRow
            )
        }
        .task {
            await viewModel.loadAll(context: modelContext)
            _ = layoutStore.sync(with: viewModel.addonCatalogs)
        }
        .onChange(of: layoutStore.revision) { _, _ in
            viewModel.pruneHiddenBuiltInRows(
                showTVShows: layoutStore.showTVShowsRow,
                showMovies: layoutStore.showMoviesRow
            )
            if (layoutStore.showTVShowsRow && viewModel.trendingSeries.isEmpty)
                || (layoutStore.showMoviesRow && viewModel.trendingMovies.isEmpty) {
                Task {
                    await viewModel.loadAll(context: modelContext, force: false)
                }
            }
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
        .fullScreenCover(isPresented: $showHomePlayer) {
            if let playerVM = homePlayerViewModel {
                PlayerView(viewModel: playerVM)
            }
        }
        .onChange(of: showHomePlayer) { _, showing in
            if !showing {
                homeStreamFetchTask?.cancel()
                homePlayerViewModel = nil
                viewModel.loadContinueWatching(context: modelContext)
                viewModel.loadWatchedState(context: modelContext)
            }
        }
        .fullScreenCover(isPresented: $showHomeStreamPicker, onDismiss: {
            if !pendingHomePlayerPresentation {
                homeStreamFetchTask?.cancel()
            } else {
                pendingHomePlayerPresentation = false
                DispatchQueue.main.async {
                    showHomePlayer = true
                }
            }
        }) {
            let req = pendingHomePlaybackRequest
            let episodeBadge = (req?.mediaType == "series" && req?.seasonNumber != nil && req?.episodeNumber != nil)
                ? "S\(req!.seasonNumber!) · E\(req!.episodeNumber!)"
                : nil
            let subtitleText: String? = {
                guard let req else { return nil }
                if req.mediaType == "series", let s = req.seasonNumber, let e = req.episodeNumber {
                    return "\(req.title) · S\(s):E\(e)"
                }
                return req.title
            }()
            StreamPickerSheet(
                title: req?.title ?? "Streams",
                streams: StreamAutoSelector.rankedCandidates(from: homeAvailableStreams, includeIncompatibleDVFallback: true),
                selectedStream: homeSelectedStream,
                isLoadingMore: isLoadingMoreHomeStreams || isLoadingHomeStreams,
                subtitle: subtitleText,
                mediaType: req?.mediaType ?? "movie",
                tmdbId: req?.tmdbId,
                backdropPath: req?.backdropPath ?? req?.episodeStillPath,
                posterPath: req?.posterPath,
                logoPath: req?.logoPath,
                contextBadgeText: episodeBadge,
                errorMessage: homeStreamPickerError,
                onRetry: {
                    if let req {
                        launchPlayback(req, forcePicker: true)
                    }
                },
                onSelect: { stream in
                    homeStreamFetchTask?.cancel()
                    homeStreamPickerError = nil
                    homeSelectedStream = stream
                    guard let request = pendingHomePlaybackRequest,
                          let urlString = stream.url,
                          let url = URL(string: urlString) else { return }
                    startHomePlayerWithResolvedStream(request: request, stream: stream, url: url)
                },
                onDismiss: {
                    homeStreamFetchTask?.cancel()
                    homeStreamPickerError = nil
                    pendingHomePlayerPresentation = false
                    showHomeStreamPicker = false
                }
            )
        }
        .alert("Stream Unavailable", isPresented: .init(
            get: { homeStreamError != nil },
            set: { if !$0 { homeStreamError = nil } }
        )) {
            Button("OK", role: .cancel) { homeStreamError = nil }
        } message: {
            Text(homeStreamError ?? "No streams available.")
        }
    }

    @ViewBuilder
    private func homeShelfView(
        for row: HomeCatalogRowConfig,
        catalogsByConfigID: [String: LoadedAddonCatalog],
        zoomNamespace: Namespace.ID?
    ) -> some View {
        if row.id == HomeCatalogRowConfig.tvShowsID {
            if !viewModel.trendingSeries.isEmpty {
                tvShowsShelf(title: row.effectiveTitle)
            }
        } else if row.id == HomeCatalogRowConfig.moviesID {
            if !viewModel.trendingMovies.isEmpty {
                moviesShelf(title: row.effectiveTitle)
            }
        } else if let catalog = catalogsByConfigID[row.id] {
            AddonCatalogShelfView(
                catalog: catalog,
                titleOverride: row.effectiveTitle,
                memoryTabKey: "Home",
                zoomNamespace: zoomNamespace,
                focusedItem: $focusedHomeItem
            )
        }
    }

    private func firstPopulatedShelfRow(
        in visibleRows: [HomeCatalogRowConfig],
        catalogsByConfigID: [String: LoadedAddonCatalog]
    ) -> HomeCatalogRowConfig? {
        for row in visibleRows {
            if row.id == HomeCatalogRowConfig.tvShowsID, !viewModel.trendingSeries.isEmpty {
                return row
            }
            if row.id == HomeCatalogRowConfig.moviesID, !viewModel.trendingMovies.isEmpty {
                return row
            }
            if let catalog = catalogsByConfigID[row.id], !catalog.items.isEmpty {
                return row
            }
        }
        return nil
    }

    private func moveFocusDownFromHero(
        scrollProxy: ScrollViewProxy,
        visibleRows: [HomeCatalogRowConfig],
        catalogsByConfigID: [String: LoadedAddonCatalog]
    ) {
        let target: (scrollId: String, focusId: String)? = {
            if let firstCW = viewModel.continueWatching.first {
                return ("home_row_cw", "cw_\(firstCW.mediaType)_\(firstCW.tmdbId)")
            }
            guard let firstRow = firstPopulatedShelfRow(in: visibleRows, catalogsByConfigID: catalogsByConfigID) else {
                return nil
            }
            if firstRow.id == HomeCatalogRowConfig.tvShowsID, let firstSeries = viewModel.trendingSeries.first {
                return ("home_row_\(firstRow.id)", "home_series_\(firstSeries.id)")
            }
            if firstRow.id == HomeCatalogRowConfig.moviesID, let firstMovie = viewModel.trendingMovies.first {
                return ("home_row_\(firstRow.id)", "home_movie_\(firstMovie.id)")
            }
            if let catalog = catalogsByConfigID[firstRow.id], let firstItem = catalog.items.first {
                return ("home_row_\(firstRow.id)", "addon_\(catalog.id)_\(firstItem.id)")
            }
            return nil
        }()

        guard let target else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) {
            scrollProxy.scrollTo(target.scrollId, anchor: .center)
        }
        focusedHomeItem = target.focusId
        Task { @MainActor in
            await Task.yield()
            if focusedHomeItem == "home_hero" || focusedHomeItem == nil {
                focusedHomeItem = target.focusId
            }
        }
    }

    private func handleHomeFocusChange(from oldId: String?, to newId: String?) {
        if autoPlayTrailersOnFocus, let oldId, oldId != newId {
            if oldId.hasPrefix("cw_movie_"), let tmdbId = Int(oldId.dropFirst("cw_movie_".count)) {
                AppThemeCoordinator.shared.onHomeCardBlurred(mediaType: "movie", tmdbId: tmdbId)
            } else if oldId.hasPrefix("cw_series_"), let tmdbId = Int(oldId.dropFirst("cw_series_".count)) {
                AppThemeCoordinator.shared.onHomeCardBlurred(mediaType: "series", tmdbId: tmdbId)
            } else if oldId.hasPrefix("home_movie_"), let tmdbId = Int(oldId.dropFirst("home_movie_".count)) {
                AppThemeCoordinator.shared.onHomeCardBlurred(mediaType: "movie", tmdbId: tmdbId)
            } else if oldId.hasPrefix("home_series_"), let tmdbId = Int(oldId.dropFirst("home_series_".count)) {
                AppThemeCoordinator.shared.onHomeCardBlurred(mediaType: "series", tmdbId: tmdbId)
            }
        }

        guard let newId else { return }

        if newId == "home_hero",
           AuraNavigationMemory.shared.shouldYieldInitialFocus(tab: "Home", currentItemId: "home_hero"),
           let pendingTarget = AuraNavigationMemory.shared.pendingFocusTarget(for: "Home") {
            focusedHomeItem = pendingTarget
            AuraNavigationMemory.shared.requestRestoreFocus(for: "Home")
            return
        }

        let scrollId = newId == "home_hero" ? "home_top_anchor" : newId
        AuraNavigationMemory.shared.recordFocus(tab: "Home", itemId: newId, scrollId: scrollId)

        if newId == "home_hero" {
            if let currentHero = viewModel.spotlightItems.first {
                AppThemeCoordinator.shared.updateFocusedArtwork(
                    posterPath: currentHero.posterPath,
                    backdropPath: customMovieBackdrops[currentHero.id] ?? currentHero.backdropPath
                )
            }
        } else if newId.hasPrefix("cw_") {
            if let item = viewModel.continueWatching.first(where: { "cw_\($0.mediaType)_\($0.tmdbId)" == newId }) {
                let artworkKey = CustomArtwork.makeKey(tmdbId: item.tmdbId, mediaType: item.mediaType)
                AppThemeCoordinator.shared.onHomeCardFocused(
                    mediaType: item.mediaType,
                    tmdbId: item.tmdbId,
                    title: item.title,
                    overview: nil,
                    posterPath: item.posterPath,
                    backdropPath: customContinueBackdrops[artworkKey] ?? item.backdropPath ?? item.episodeStillPath,
                    releaseYear: nil,
                    voteAverage: nil,
                    autoPlayTrailers: autoPlayTrailersOnFocus
                )
            }
        } else if newId.hasPrefix("home_movie_"),
                  let tmdbId = Int(newId.dropFirst("home_movie_".count)),
                  let movie = viewModel.trendingMovies.first(where: { $0.id == tmdbId }) {
            AppThemeCoordinator.shared.onHomeCardFocused(
                mediaType: "movie",
                tmdbId: movie.id,
                title: movie.title,
                overview: movie.overview,
                posterPath: movie.posterPath,
                backdropPath: customMovieBackdrops[movie.id] ?? movie.backdropPath,
                releaseYear: movie.releaseDate.map { String($0.prefix(4)) },
                voteAverage: movie.voteAverage,
                autoPlayTrailers: autoPlayTrailersOnFocus
            )
        } else if newId.hasPrefix("home_series_"),
                  let tmdbId = Int(newId.dropFirst("home_series_".count)),
                  let series = viewModel.trendingSeries.first(where: { $0.id == tmdbId }) {
            AppThemeCoordinator.shared.onHomeCardFocused(
                mediaType: "series",
                tmdbId: series.id,
                title: series.name,
                overview: series.overview,
                posterPath: series.posterPath,
                backdropPath: customSeriesBackdrops[series.id] ?? series.backdropPath,
                releaseYear: series.firstAirDate.map { String($0.prefix(4)) },
                voteAverage: series.voteAverage,
                autoPlayTrailers: autoPlayTrailersOnFocus
            )
        }
    }

    private func handleHomeLongPress() {
        guard let focusedId = focusedHomeItem else { return }
        if focusedId == "home_hero" {
            if autoPlayTrailersOnFocus, let preview = HeroTrailerPreviewStore.shared.heroTrailerPreview {
                launchPlaybackForPreview(preview, forcePicker: true)
            } else if let movie = viewModel.spotlightItems.first {
                launchPlayback(
                    HomePlaybackRequest(
                        tmdbId: movie.id,
                        mediaType: "movie",
                        title: movie.title,
                        overview: movie.overview ?? "",
                        posterPath: movie.posterPath,
                        backdropPath: customMovieBackdrops[movie.id] ?? movie.backdropPath,
                        logoPath: includeLogos ? (customMovieLogos[movie.id] ?? viewModel.spotlightLogos[movie.id]) : nil,
                        seasonNumber: nil,
                        episodeNumber: nil,
                        episodeTitle: nil,
                        episodeStillPath: nil,
                        resumeFrom: 0
                    ),
                    forcePicker: true
                )
            }
        } else if focusedId.hasPrefix("cw_"),
                  let historyItem = viewModel.continueWatching.first(where: { "cw_\($0.mediaType)_\($0.tmdbId)" == focusedId }) {
            let artworkKey = CustomArtwork.makeKey(tmdbId: historyItem.tmdbId, mediaType: historyItem.mediaType)
            let logoOverride = historyItem.mediaType == "series"
                ? (customSeriesLogos[historyItem.tmdbId] ?? viewModel.rowLogos["series_\(historyItem.tmdbId)"])
                : (customMovieLogos[historyItem.tmdbId] ?? viewModel.rowLogos["movie_\(historyItem.tmdbId)"])
            launchPlayback(
                HomePlaybackRequest(
                    tmdbId: historyItem.tmdbId,
                    mediaType: historyItem.mediaType,
                    title: historyItem.title,
                    overview: "",
                    posterPath: historyItem.posterPath,
                    backdropPath: customContinueBackdrops[artworkKey] ?? historyItem.backdropPath,
                    logoPath: includeLogos ? logoOverride : nil,
                    seasonNumber: historyItem.seasonNumber,
                    episodeNumber: historyItem.episodeNumber,
                    episodeTitle: historyItem.episodeTitle,
                    episodeStillPath: historyItem.episodeStillPath,
                    resumeFrom: historyItem.currentTime
                ),
                forcePicker: true
            )
        } else if focusedId.hasPrefix("home_movie_"),
                  let tmdbId = Int(focusedId.dropFirst("home_movie_".count)),
                  let selectedMovie = viewModel.trendingMovies.first(where: { $0.id == tmdbId }) {
            launchPlayback(
                HomePlaybackRequest(
                    tmdbId: selectedMovie.id,
                    mediaType: "movie",
                    title: selectedMovie.title,
                    overview: selectedMovie.overview ?? "",
                    posterPath: selectedMovie.posterPath,
                    backdropPath: customMovieBackdrops[selectedMovie.id] ?? selectedMovie.backdropPath,
                    logoPath: includeLogos ? (customMovieLogos[selectedMovie.id] ?? viewModel.rowLogos["movie_\(selectedMovie.id)"] ?? viewModel.spotlightLogos[selectedMovie.id]) : nil,
                    seasonNumber: nil,
                    episodeNumber: nil,
                    episodeTitle: nil,
                    episodeStillPath: nil,
                    resumeFrom: 0
                ),
                forcePicker: true
            )
        } else if focusedId.hasPrefix("home_series_"),
                  let tmdbId = Int(focusedId.dropFirst("home_series_".count)),
                  let selectedSeries = viewModel.trendingSeries.first(where: { $0.id == tmdbId }) {
            launchPlayback(
                HomePlaybackRequest(
                    tmdbId: selectedSeries.id,
                    mediaType: "series",
                    title: selectedSeries.name,
                    overview: selectedSeries.overview ?? "",
                    posterPath: selectedSeries.posterPath,
                    backdropPath: customSeriesBackdrops[selectedSeries.id] ?? selectedSeries.backdropPath,
                    logoPath: includeLogos ? (customSeriesLogos[selectedSeries.id] ?? viewModel.rowLogos["series_\(selectedSeries.id)"]) : nil,
                    seasonNumber: nil,
                    episodeNumber: nil,
                    episodeTitle: nil,
                    episodeStillPath: nil,
                    resumeFrom: 0
                ),
                forcePicker: true
            )
        }
    }

    private func launchPlaybackForPreview(_ preview: HomeFocusedTrailerPreview, forcePicker: Bool) {
        let historyMatch = viewModel.continueWatching.first(where: {
            $0.tmdbId == preview.tmdbId && $0.mediaType == preview.mediaType
        })
        let artworkKey = CustomArtwork.makeKey(tmdbId: preview.tmdbId, mediaType: preview.mediaType)
        let logoOverride = preview.mediaType == "series"
            ? (customSeriesLogos[preview.tmdbId] ?? viewModel.rowLogos["series_\(preview.tmdbId)"])
            : (customMovieLogos[preview.tmdbId] ?? viewModel.spotlightLogos[preview.tmdbId] ?? viewModel.rowLogos["movie_\(preview.tmdbId)"])

        launchPlayback(
            HomePlaybackRequest(
                tmdbId: preview.tmdbId,
                mediaType: preview.mediaType,
                title: preview.title,
                overview: preview.overview ?? "",
                posterPath: preview.posterPath,
                backdropPath: customContinueBackdrops[artworkKey] ?? preview.backdropPath,
                logoPath: includeLogos ? logoOverride : nil,
                seasonNumber: historyMatch?.seasonNumber,
                episodeNumber: historyMatch?.episodeNumber,
                episodeTitle: historyMatch?.episodeTitle,
                episodeStillPath: historyMatch?.episodeStillPath,
                resumeFrom: historyMatch?.currentTime ?? 0
            ),
            forcePicker: forcePicker
        )
    }

    private func launchPlayback(_ request: HomePlaybackRequest, forcePicker: Bool) {
        let externalName = settingsList.first?.externalPlayer ?? "Built-in AetherEngine"
        let historyMatch = viewModel.continueWatching.first(where: {
            $0.tmdbId == request.tmdbId && $0.mediaType == request.mediaType
        })
        let resolvedSeason = request.mediaType == "series" ? (request.seasonNumber ?? historyMatch?.seasonNumber ?? 1) : nil
        let resolvedEpisode = request.mediaType == "series" ? (request.episodeNumber ?? historyMatch?.episodeNumber ?? 1) : nil
        let resolvedResume = request.resumeFrom > 0 ? request.resumeFrom : (historyMatch?.currentTime ?? 0)
        let resolvedEpisodeTitle = request.episodeTitle ?? historyMatch?.episodeTitle
        let resolvedStillPath = request.episodeStillPath ?? historyMatch?.episodeStillPath

        let normalizedRequest = HomePlaybackRequest(
            tmdbId: request.tmdbId,
            mediaType: request.mediaType,
            title: request.title,
            overview: request.overview,
            posterPath: request.posterPath,
            backdropPath: request.backdropPath,
            logoPath: request.logoPath,
            seasonNumber: resolvedSeason,
            episodeNumber: resolvedEpisode,
            episodeTitle: resolvedEpisodeTitle,
            episodeStillPath: resolvedStillPath,
            resumeFrom: resolvedResume
        )

        if !forcePicker && autoPlayBestStreamEnabled && externalName == "Built-in AetherEngine" {
            let playerVM = PlayerViewModel()
            playerVM.loadSubtitleSettingsFromPreferences(context: modelContext)
            playerVM.configureForBackgroundResolution(
                title: normalizedRequest.title,
                overview: normalizedRequest.overview,
                backdropPath: normalizedRequest.backdropPath,
                posterPath: normalizedRequest.posterPath,
                logoPath: normalizedRequest.logoPath,
                tmdbId: normalizedRequest.tmdbId,
                mediaType: normalizedRequest.mediaType,
                seasonNumber: normalizedRequest.seasonNumber,
                episodeNumber: normalizedRequest.episodeNumber,
                episodeTitle: normalizedRequest.episodeTitle,
                episodeStillPath: normalizedRequest.episodeStillPath,
                resumeFrom: normalizedRequest.resumeFrom,
                onPlayNextEpisode: normalizedRequest.mediaType == "series" ? { ep in
                    showHomePlayer = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        launchPlayback(
                            HomePlaybackRequest(
                                tmdbId: normalizedRequest.tmdbId,
                                mediaType: "series",
                                title: normalizedRequest.title,
                                overview: normalizedRequest.overview,
                                posterPath: normalizedRequest.posterPath,
                                backdropPath: normalizedRequest.backdropPath,
                                logoPath: normalizedRequest.logoPath,
                                seasonNumber: ep.seasonNumber,
                                episodeNumber: ep.episodeNumber,
                                episodeTitle: ep.name,
                                episodeStillPath: ep.stillPath,
                                resumeFrom: 0
                            ),
                            forcePicker: false
                        )
                    }
                } : nil,
                onSelectRecommendedMovie: { rec in
                    showHomePlayer = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        launchPlayback(
                            HomePlaybackRequest(
                                tmdbId: rec.id,
                                mediaType: "movie",
                                title: rec.title,
                                overview: rec.overview ?? "",
                                posterPath: rec.posterPath,
                                backdropPath: customMovieBackdrops[rec.id] ?? rec.backdropPath,
                                logoPath: includeLogos ? (customMovieLogos[rec.id] ?? viewModel.rowLogos["movie_\(rec.id)"]) : nil,
                                seasonNumber: nil,
                                episodeNumber: nil,
                                episodeTitle: nil,
                                episodeStillPath: nil,
                                resumeFrom: 0
                            ),
                            forcePicker: false
                        )
                    }
                }
            )
            homePlayerViewModel = playerVM
            showHomePlayer = true
            playerVM.beginBackgroundStreamResolution(context: modelContext)

            if normalizedRequest.mediaType == "series", let seasonNum = normalizedRequest.seasonNumber, let epNum = normalizedRequest.episodeNumber {
                Task { @MainActor [weak playerVM] in
                    guard let seasonDetail = try? await TMDBService.shared.fetchSeasonDetails(
                        seriesId: normalizedRequest.tmdbId,
                        seasonNumber: seasonNum
                    ), let episodes = seasonDetail.episodes, let playerVM else { return }
                    playerVM.seasonEpisodes = episodes
                    if let matched = episodes.first(where: { $0.episodeNumber == epNum }) {
                        playerVM.episodeTitle = playerVM.episodeTitle ?? matched.name
                        playerVM.episodeStillPath = playerVM.episodeStillPath ?? matched.stillPath
                    }
                    playerVM.nextEpisode = episodes.first(where: {
                        $0.seasonNumber == seasonNum && $0.episodeNumber == epNum + 1
                    })
                }
            }
            return
        }

        // Manual stream picker path (or non-built-in external player)
        pendingHomePlaybackRequest = normalizedRequest
        homeAvailableStreams = []
        homeSelectedStream = nil
        homeResolvedImdbId = ""
        homeStreamError = nil
        homeStreamPickerError = nil
        isLoadingHomeStreams = true
        isLoadingMoreHomeStreams = true

        if forcePicker || !autoPlayBestStreamEnabled {
            showHomeStreamPicker = true
        }

        homeStreamFetchTask?.cancel()
        homeStreamFetchTask = Task { @MainActor in
            do {
                if normalizedRequest.mediaType == "series" {
                    let ext = try? await TMDBService.shared.fetchSeriesExternalIds(id: normalizedRequest.tmdbId)
                    homeResolvedImdbId = ext?.imdbId ?? ""
                    let s = normalizedRequest.seasonNumber ?? 1
                    let e = normalizedRequest.episodeNumber ?? 1
                    let pref = SeriesPlaybackPreferencesStore.load(seriesId: normalizedRequest.tmdbId)
                    let streams = try await AIOStreamsService.shared.fetchStreamsProgressiveForEpisode(
                        tmdbId: normalizedRequest.tmdbId,
                        season: s,
                        episode: e,
                        preferredQuality: pref?.preferredResolution ?? preferredQuality,
                        preferredProvider: pref?.preferredProvider
                    ) { partial, stillLoading in
                        guard !Task.isCancelled else { return }
                        homeAvailableStreams = partial
                        isLoadingHomeStreams = false
                        isLoadingMoreHomeStreams = stillLoading
                    }
                    guard !Task.isCancelled else { return }
                    homeAvailableStreams = streams
                    isLoadingHomeStreams = false
                    isLoadingMoreHomeStreams = false
                    if externalName != "Built-in AetherEngine" && !forcePicker,
                       let winner = StreamAutoSelector.selectBestStream(from: streams),
                       let urlString = winner.url,
                       let url = URL(string: urlString) {
                        startHomePlayerWithResolvedStream(request: normalizedRequest, stream: winner, url: url)
                    } else if streams.isEmpty {
                        if forcePicker {
                            homeStreamPickerError = nil
                        } else {
                            showHomeStreamPicker = false
                            homeStreamError = "No playable streams found for \(normalizedRequest.title)."
                        }
                    }
                } else {
                    let ext = try? await TMDBService.shared.fetchMovieExternalIds(id: normalizedRequest.tmdbId)
                    homeResolvedImdbId = ext?.imdbId ?? ""
                    let streams = try await AIOStreamsService.shared.fetchStreamsProgressiveForMovie(
                        tmdbId: normalizedRequest.tmdbId,
                        preferredQuality: preferredQuality
                    ) { partial, stillLoading in
                        guard !Task.isCancelled else { return }
                        homeAvailableStreams = partial
                        isLoadingHomeStreams = false
                        isLoadingMoreHomeStreams = stillLoading
                    }
                    guard !Task.isCancelled else { return }
                    homeAvailableStreams = streams
                    isLoadingHomeStreams = false
                    isLoadingMoreHomeStreams = false
                    if externalName != "Built-in AetherEngine" && !forcePicker,
                       let winner = StreamAutoSelector.selectBestStream(from: streams),
                       let urlString = winner.url,
                       let url = URL(string: urlString) {
                        startHomePlayerWithResolvedStream(request: normalizedRequest, stream: winner, url: url)
                    } else if streams.isEmpty {
                        if forcePicker {
                            homeStreamPickerError = nil
                        } else {
                            showHomeStreamPicker = false
                            homeStreamError = "No playable streams found for \(normalizedRequest.title)."
                        }
                    }
                }
            } catch is CancellationError {
                isLoadingHomeStreams = false
                isLoadingMoreHomeStreams = false
            } catch {
                isLoadingHomeStreams = false
                isLoadingMoreHomeStreams = false
                if forcePicker && showHomeStreamPicker {
                    homeStreamPickerError = error.localizedDescription
                } else {
                    homeStreamError = error.localizedDescription
                }
            }
        }
    }

    private func startHomePlayerWithResolvedStream(request: HomePlaybackRequest, stream: StremioStream, url: URL) {
        let externalName = settingsList.first?.externalPlayer ?? "Built-in AetherEngine"
        ExternalPlayerService.openExternalPlayerIfConfigured(
            playerName: externalName,
            streamURL: url,
            title: request.title
        ) { openedExternally in
            if openedExternally {
                showHomeStreamPicker = false
                return
            }

            let playerVM = PlayerViewModel()
            playerVM.configure(
                url: url,
                title: request.title,
                overview: request.overview,
                backdropPath: request.backdropPath,
                posterPath: request.posterPath,
                logoPath: request.logoPath,
                tmdbId: request.tmdbId,
                mediaType: request.mediaType,
                seasonNumber: request.seasonNumber,
                episodeNumber: request.episodeNumber,
                episodeTitle: request.episodeTitle,
                episodeStillPath: request.episodeStillPath,
                resumeFrom: request.resumeFrom,
                imdbId: homeResolvedImdbId,
                availableStreams: homeAvailableStreams,
                selectedStream: stream,
                onPlayNextEpisode: request.mediaType == "series" ? { ep in
                    showHomePlayer = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        launchPlayback(
                            HomePlaybackRequest(
                                tmdbId: request.tmdbId,
                                mediaType: "series",
                                title: request.title,
                                overview: request.overview,
                                posterPath: request.posterPath,
                                backdropPath: request.backdropPath,
                                logoPath: request.logoPath,
                                seasonNumber: ep.seasonNumber,
                                episodeNumber: ep.episodeNumber,
                                episodeTitle: ep.name,
                                episodeStillPath: ep.stillPath,
                                resumeFrom: 0
                            ),
                            forcePicker: false
                        )
                    }
                } : nil,
                onSelectRecommendedMovie: { rec in
                    showHomePlayer = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        launchPlayback(
                            HomePlaybackRequest(
                                tmdbId: rec.id,
                                mediaType: "movie",
                                title: rec.title,
                                overview: rec.overview ?? "",
                                posterPath: rec.posterPath,
                                backdropPath: customMovieBackdrops[rec.id] ?? rec.backdropPath,
                                logoPath: includeLogos ? (customMovieLogos[rec.id] ?? viewModel.rowLogos["movie_\(rec.id)"]) : nil,
                                seasonNumber: nil,
                                episodeNumber: nil,
                                episodeTitle: nil,
                                episodeStillPath: nil,
                                resumeFrom: 0
                            ),
                            forcePicker: false
                        )
                    }
                }
            )
            playerVM.loadSubtitleSettingsFromPreferences(context: modelContext)
            if request.mediaType == "series", let seasonNum = request.seasonNumber, let epNum = request.episodeNumber {
                Task { @MainActor [weak playerVM] in
                    guard let seasonDetail = try? await TMDBService.shared.fetchSeasonDetails(
                        seriesId: request.tmdbId,
                        seasonNumber: seasonNum
                    ), let episodes = seasonDetail.episodes, let playerVM else { return }
                    playerVM.seasonEpisodes = episodes
                    playerVM.nextEpisode = episodes.first(where: {
                        $0.seasonNumber == seasonNum && $0.episodeNumber == epNum + 1
                    })
                }
            }
            homePlayerViewModel = playerVM
            if showHomeStreamPicker {
                pendingHomePlayerPresentation = true
                showHomeStreamPicker = false
            } else {
                showHomePlayer = true
            }
        }
    }

    @ViewBuilder
    private func tvShowsShelf(title: String) -> some View {
        let firstSeriesId = viewModel.trendingSeries.first?.id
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
                    isFirstInRow: series.id == firstSeriesId,
                    zoomNamespace: resolvedZoomNamespace,
                    focusedItem: $focusedHomeItem,
                    onPlayItem: { selectedSeries, forcePicker in
                        launchPlayback(
                            HomePlaybackRequest(
                                tmdbId: selectedSeries.id,
                                mediaType: "series",
                                title: selectedSeries.name,
                                overview: selectedSeries.overview ?? "",
                                posterPath: selectedSeries.posterPath,
                                backdropPath: customSeriesBackdrops[selectedSeries.id] ?? selectedSeries.backdropPath,
                                logoPath: includeLogos ? (customSeriesLogos[selectedSeries.id] ?? viewModel.rowLogos["series_\(selectedSeries.id)"]) : nil,
                                seasonNumber: nil,
                                episodeNumber: nil,
                                episodeTitle: nil,
                                episodeStillPath: nil,
                                resumeFrom: 0
                            ),
                            forcePicker: forcePicker
                        )
                    }
                )
                .equatable()
                .id("home_series_\(series.id)")
                .onAppear {
                    AuraImageCache.shared.prefetchWindow(
                        items: viewModel.trendingSeries,
                        currentIndex: idx,
                        lookahead: 6,
                        role: .shelfCard
                    ) { candidate in
                        let path = customSeriesBackdrops[candidate.id] ?? candidate.backdropPath ?? candidate.posterPath
                        return AuraArtworkURLBuilder.primaryURL(path: path, role: .shelfCard)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func moviesShelf(title: String) -> some View {
        let firstMovieId = viewModel.trendingMovies.first?.id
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
                    isFirstInRow: movie.id == firstMovieId,
                    zoomNamespace: resolvedZoomNamespace,
                    focusedItem: $focusedHomeItem,
                    onPlayItem: { selectedMovie, forcePicker in
                        launchPlayback(
                            HomePlaybackRequest(
                                tmdbId: selectedMovie.id,
                                mediaType: "movie",
                                title: selectedMovie.title,
                                overview: selectedMovie.overview ?? "",
                                posterPath: selectedMovie.posterPath,
                                backdropPath: customMovieBackdrops[selectedMovie.id] ?? selectedMovie.backdropPath,
                                logoPath: includeLogos ? (customMovieLogos[selectedMovie.id] ?? viewModel.rowLogos["movie_\(selectedMovie.id)"] ?? viewModel.spotlightLogos[selectedMovie.id]) : nil,
                                seasonNumber: nil,
                                episodeNumber: nil,
                                episodeTitle: nil,
                                episodeStillPath: nil,
                                resumeFrom: 0
                            ),
                            forcePicker: forcePicker
                        )
                    }
                )
                .equatable()
                .id("home_movie_\(movie.id)")
                .onAppear {
                    AuraImageCache.shared.prefetchWindow(
                        items: viewModel.trendingMovies,
                        currentIndex: idx,
                        lookahead: 6,
                        role: .shelfCard
                    ) { candidate in
                        let path = customMovieBackdrops[candidate.id] ?? candidate.backdropPath ?? candidate.posterPath
                        return AuraArtworkURLBuilder.primaryURL(path: path, role: .shelfCard)
                    }
                }
            }
        }
    }
}

// MARK: - Home 16:9 Landscape Shelf Cards (336x189pt exact 16:9, CornerRadius 14pt)

private struct HomeLandscapeMovieCard: View, Equatable {
    let movie: TMDBMovie
    var overrideBackdropPath: String? = nil
    var overrideLogoPath: String? = nil
    var isWatched: Bool = false
    var showWatchedBadge: Bool = true
    var includeLogo: Bool = true
    var autoPlayTrailersOnFocus: Bool = false
    var isFirstInRow: Bool = false
    var zoomNamespace: Namespace.ID? = nil
    var focusedItem: FocusState<String?>.Binding
    var onPlayItem: ((TMDBMovie, Bool) -> Void)? = nil

    @FocusState private var isLocalCardFocused: Bool

    private var focusId: String { "home_movie_\(movie.id)" }

    static func == (lhs: HomeLandscapeMovieCard, rhs: HomeLandscapeMovieCard) -> Bool {
        lhs.movie == rhs.movie &&
        lhs.overrideBackdropPath == rhs.overrideBackdropPath &&
        lhs.overrideLogoPath == rhs.overrideLogoPath &&
        lhs.isWatched == rhs.isWatched &&
        lhs.showWatchedBadge == rhs.showWatchedBadge &&
        lhs.includeLogo == rhs.includeLogo &&
        lhs.autoPlayTrailersOnFocus == rhs.autoPlayTrailersOnFocus &&
        lhs.isFirstInRow == rhs.isFirstInRow &&
        lhs.zoomNamespace == rhs.zoomNamespace
    }

    private var cardYear: String? {
        movie.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
    }

    private var cardGenre: String? {
        TMDBGenres.movieGenreNames(for: movie.genreIds).first
    }

    private var subtitleLine: String {
        AuraMediaMetadataLineView.accessibleText(
            year: cardYear,
            rating: movie.voteAverage,
            genre: cardGenre,
            fallbackText: "Movie",
            placement: .afterYear
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(
                destination: MovieDetailView(
                    tmdbId: movie.id,
                    initialTitle: movie.title,
                    initialOverview: movie.overview,
                    initialPosterPath: movie.posterPath,
                    initialBackdropPath: overrideBackdropPath ?? movie.backdropPath,
                    initialLogoPath: includeLogo ? overrideLogoPath : nil,
                    initialYear: cardYear,
                    initialVoteAverage: movie.voteAverage
                )
            ) {
                HomeLandscapeCardArtwork(
                    backdropPath: overrideBackdropPath ?? movie.backdropPath ?? movie.posterPath,
                    fallbackPath: movie.posterPath,
                    isWatched: isWatched && showWatchedBadge,
                    placeholderIcon: "film"
                )
            }
            .auraNativeParallaxCardStyle(cornerRadius: AuraDesignMetrics.cardCornerRadius)
            .focused(focusedItem, equals: focusId)
            .focused($isLocalCardFocused)
            .auraMatchedZoomSource(
                id: AuraZoomTransitionID.homeShelf(mediaType: "movie", tmdbId: movie.id),
                in: zoomNamespace
            )
            .accessibilityIdentifier("card-home-movie-\(movie.id)")
            .accessibilityLabel("\(movie.title), \(subtitleLine)")
            .accessibilityHint("Opens movie details")
            .onPlayPauseCommand {
                onPlayItem?(movie, false)
            }
            .modifier(MediaPosterContextMenuModifier(
                tmdbId: movie.id,
                mediaType: "movie",
                title: movie.title,
                posterPath: movie.posterPath,
                backdropPath: overrideBackdropPath ?? movie.backdropPath,
                initialWatched: isWatched
            ) {
                Button {
                    AuraLibraryRefreshCoordinator.shared.requestRefresh()
                } label: {
                    Label("Refresh Library", systemImage: "arrow.clockwise")
                }
            })

            HomeLandscapeCardCaption(
                title: movie.title,
                year: cardYear,
                rating: movie.voteAverage,
                genre: cardGenre,
                fallbackSubtitle: "Movie",
                isFocused: isLocalCardFocused
            )
        }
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
    var zoomNamespace: Namespace.ID? = nil
    var focusedItem: FocusState<String?>.Binding
    var onPlayItem: ((TMDBSeries, Bool) -> Void)? = nil

    @FocusState private var isLocalCardFocused: Bool

    private var focusId: String { "home_series_\(series.id)" }

    static func == (lhs: HomeLandscapeSeriesCard, rhs: HomeLandscapeSeriesCard) -> Bool {
        lhs.series == rhs.series &&
        lhs.overrideBackdropPath == rhs.overrideBackdropPath &&
        lhs.overrideLogoPath == rhs.overrideLogoPath &&
        lhs.isWatched == rhs.isWatched &&
        lhs.showWatchedBadge == rhs.showWatchedBadge &&
        lhs.includeLogo == rhs.includeLogo &&
        lhs.autoPlayTrailersOnFocus == rhs.autoPlayTrailersOnFocus &&
        lhs.isFirstInRow == rhs.isFirstInRow &&
        lhs.zoomNamespace == rhs.zoomNamespace
    }

    private var cardYear: String? {
        series.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
    }

    private var cardGenre: String? {
        TMDBGenres.tvGenreNames(for: series.genreIds).first
    }

    private var subtitleLine: String {
        AuraMediaMetadataLineView.accessibleText(
            year: cardYear,
            rating: series.voteAverage,
            genre: cardGenre,
            fallbackText: "TV Series",
            placement: .afterYear
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(
                destination: SeriesDetailView(
                    tmdbId: series.id,
                    initialTitle: series.name,
                    initialOverview: series.overview,
                    initialPosterPath: series.posterPath,
                    initialBackdropPath: overrideBackdropPath ?? series.backdropPath,
                    initialLogoPath: includeLogo ? overrideLogoPath : nil,
                    initialYear: cardYear,
                    initialVoteAverage: series.voteAverage
                )
            ) {
                HomeLandscapeCardArtwork(
                    backdropPath: overrideBackdropPath ?? series.backdropPath ?? series.posterPath,
                    fallbackPath: series.posterPath,
                    isWatched: isWatched && showWatchedBadge,
                    placeholderIcon: "tv"
                )
            }
            .auraNativeParallaxCardStyle(cornerRadius: AuraDesignMetrics.cardCornerRadius)
            .focused(focusedItem, equals: focusId)
            .focused($isLocalCardFocused)
            .auraMatchedZoomSource(
                id: AuraZoomTransitionID.homeShelf(mediaType: "series", tmdbId: series.id),
                in: zoomNamespace
            )
            .accessibilityIdentifier("card-home-series-\(series.id)")
            .accessibilityLabel("\(series.name), \(subtitleLine)")
            .accessibilityHint("Opens series details")
            .onPlayPauseCommand {
                onPlayItem?(series, false)
            }
            .modifier(MediaPosterContextMenuModifier(
                tmdbId: series.id,
                mediaType: "series",
                title: series.name,
                posterPath: series.posterPath,
                backdropPath: overrideBackdropPath ?? series.backdropPath,
                initialWatched: isWatched
            ) {
                Button {
                    AuraLibraryRefreshCoordinator.shared.requestRefresh()
                } label: {
                    Label("Refresh Library", systemImage: "arrow.clockwise")
                }
            })

            HomeLandscapeCardCaption(
                title: series.name,
                year: cardYear,
                rating: series.voteAverage,
                genre: cardGenre,
                fallbackSubtitle: "TV Series",
                isFocused: isLocalCardFocused
            )
        }
    }
}

private struct HomeLandscapeCardArtwork: View {
    let backdropPath: String?
    var fallbackPath: String? = nil
    let isWatched: Bool
    let placeholderIcon: String

    private let cardSize = AuraDesignMetrics.homeShelfCardSize

    var body: some View {
        ZStack(alignment: .topTrailing) {
            let candidateURLs = AuraArtworkURLBuilder.candidateURLs(
                paths: [backdropPath, fallbackPath],
                role: .shelfCard
            )
            if let url = candidateURLs.first {
                AuraCachedImage(
                    url: url,
                    role: .shelfCard,
                    targetSize: cardSize,
                    fallbackURLs: Array(candidateURLs.dropFirst())
                ) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: cardSize.width, height: cardSize.height)
                        .clipped()
                } placeholder: {
                    cardPlaceholder
                }
            } else {
                cardPlaceholder
            }

            if isWatched {
                Image(systemName: AuraSymbols.checkmark)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Color.black.opacity(0.65), in: Circle())
                    .padding(10)
            }
        }
        .frame(width: cardSize.width, height: cardSize.height)
        .auraNativeArtworkFocusShape(cornerRadius: AuraDesignMetrics.cardCornerRadius)
    }

    private var cardPlaceholder: some View {
        AuraShimmerPlaceholderView(cornerRadius: AuraDesignMetrics.cardCornerRadius, iconName: placeholderIcon)
            .frame(width: cardSize.width, height: cardSize.height)
    }
}

private struct HomeLandscapeCardCaption: View {
    let title: String
    let year: String?
    let rating: Double?
    let genre: String?
    let fallbackSubtitle: String
    let isFocused: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .callout) private var titleFontSize: CGFloat = 19
    @ScaledMetric(relativeTo: .caption) private var subtitleFontSize: CGFloat = 15

    private let cardWidth = AuraDesignMetrics.homeShelfCardSize.width

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: titleFontSize, weight: .semibold))
                .foregroundStyle(isFocused ? Color.white : Color.white.opacity(0.92))
                .lineLimit(1)

            AuraMediaMetadataLineView(
                year: year,
                rating: rating,
                genre: genre,
                fallbackText: fallbackSubtitle,
                placement: .afterYear,
                fontSize: subtitleFontSize,
                foregroundColor: AuraColorSystem.metadataGray,
                starColor: AuraColorSystem.metadataGray
            )
        }
        .frame(width: cardWidth, alignment: .leading)
        .offset(y: isFocused ? 10 : 0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isFocused)
        .allowsHitTesting(false)
    }
}


// MARK: - Shared Catalog JSON Addon Shelf & Destination Resolver

struct AddonCatalogShelfView: View {
    let catalog: LoadedAddonCatalog
    var titleOverride: String? = nil
    var memoryTabKey: String = "Home"
    var zoomNamespace: Namespace.ID? = nil
    var focusedItem: FocusState<String?>.Binding? = nil
    @Environment(\.auraZoomNamespace) private var envZoomNamespace

    private var resolvedZoomNamespace: Namespace.ID? {
        zoomNamespace ?? envZoomNamespace
    }

    private var shelfCardSize: CGSize {
        memoryTabKey == "Home" ? AuraDesignMetrics.homeShelfCardSize : AuraDesignMetrics.landscapeCardSize
    }

    var body: some View {
        let firstItemId = catalog.items.first?.id
        let targetCardSize = shelfCardSize
        let activeZoomNamespace = resolvedZoomNamespace
        MediaRowView(title: titleOverride ?? catalog.catalogName) {
            ForEach(Array(catalog.items.enumerated()), id: \.element.id) { idx, item in
                AddonCatalogMediaCard(
                    item: item,
                    catalogKey: catalog.id,
                    memoryTabKey: memoryTabKey,
                    isFirstInRow: item.id == firstItemId,
                    cardSize: targetCardSize,
                    zoomNamespace: activeZoomNamespace,
                    focusedItem: focusedItem
                )
                .equatable()
                .id("addon_\(catalog.id)_\(item.id)")
                .onAppear {
                    AuraImageCache.shared.prefetchWindow(
                        items: catalog.items,
                        currentIndex: idx,
                        lookahead: 6,
                        role: .shelfCard,
                        logicalSize: targetCardSize
                    ) { candidate in
                        AuraArtworkURLBuilder.primaryURL(path: candidate.background ?? candidate.poster, role: .shelfCard)
                    }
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
    var cardSize: CGSize = AuraDesignMetrics.homeShelfCardSize
    var zoomNamespace: Namespace.ID? = nil
    var focusedItem: FocusState<String?>.Binding? = nil
    @Environment(\.auraZoomNamespace) private var envZoomNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isLocalAddonFocused: Bool
    @ScaledMetric(relativeTo: .callout) private var titleFontSize: CGFloat = 19
    @ScaledMetric(relativeTo: .caption) private var subtitleFontSize: CGFloat = 15

    private var focusId: String { "addon_\(catalogKey)_\(item.id)" }

    static func == (lhs: AddonCatalogMediaCard, rhs: AddonCatalogMediaCard) -> Bool {
        lhs.item == rhs.item &&
        lhs.catalogKey == rhs.catalogKey &&
        lhs.memoryTabKey == rhs.memoryTabKey &&
        lhs.isFirstInRow == rhs.isFirstInRow &&
        lhs.cardSize == rhs.cardSize &&
        lhs.zoomNamespace == rhs.zoomNamespace
    }

    private var cardYear: String? {
        item.releaseInfo ?? item.year
    }

    private var cardRating: Double? {
        item.imdbRating.flatMap(Double.init)
    }

    private var cardGenre: String? {
        item.genres?.first
    }

    private var typeLabel: String {
        item.normalizedMediaType == "series" ? "Series" : "Movie"
    }

    private var subtitleLine: String {
        AuraMediaMetadataLineView.accessibleText(
            year: cardYear,
            rating: cardRating,
            genre: cardGenre,
            fallbackText: typeLabel,
            placement: .afterYear
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(destination: CatalogItemDestinationView(item: item)) {
                ZStack {
                    let addonURLs = AuraArtworkURLBuilder.candidateURLs(
                        paths: [item.background, item.poster],
                        role: .shelfCard
                    )
                    if let imageURL = addonURLs.first {
                        AuraCachedImage(
                            url: imageURL,
                            role: .shelfCard,
                            targetSize: cardSize,
                            fallbackURLs: Array(addonURLs.dropFirst())
                        ) { image in
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: cardSize.width, height: cardSize.height)
                                .clipped()
                        } placeholder: {
                            cardPlaceholder
                        }
                    } else {
                        cardPlaceholder
                    }
                }
                .frame(width: cardSize.width, height: cardSize.height)
                .auraNativeArtworkFocusShape(cornerRadius: AuraDesignMetrics.cardCornerRadius)
            }
            .auraNativeParallaxCardStyle(cornerRadius: AuraDesignMetrics.cardCornerRadius)
            .modifier(
                OptionalAddonFocusModifier(
                    focusedItem: focusedItem,
                    focusId: focusId,
                    memoryTabKey: memoryTabKey
                )
            )
            .focused($isLocalAddonFocused)
            .auraMatchedZoomSource(
                id: AuraZoomTransitionID.addon(tabKey: memoryTabKey, catalogKey: catalogKey, itemId: item.id),
                in: zoomNamespace ?? envZoomNamespace
            )
            .accessibilityLabel("\(item.displayName), \(subtitleLine)")
            .accessibilityHint("Opens details")
            .modifier(AddonCatalogContextMenuModifier(item: item))

            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayName)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(isLocalAddonFocused ? Color.white : Color.white.opacity(0.92))
                    .lineLimit(1)

                AuraMediaMetadataLineView(
                    year: cardYear,
                    rating: cardRating,
                    genre: cardGenre,
                    fallbackText: typeLabel,
                    placement: .afterYear,
                    fontSize: subtitleFontSize,
                    foregroundColor: AuraColorSystem.metadataGray,
                    starColor: AuraColorSystem.metadataGray
                )
            }
            .frame(width: cardSize.width, alignment: .leading)
            .offset(y: isLocalAddonFocused ? 10 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isLocalAddonFocused)
            .allowsHitTesting(false)
        }
    }

    private var cardPlaceholder: some View {
        AuraShimmerPlaceholderView(cornerRadius: AuraDesignMetrics.cardCornerRadius, iconName: item.normalizedMediaType == "series" ? "tv" : "film")
            .frame(width: cardSize.width, height: cardSize.height)
    }
}

private struct OptionalAddonFocusModifier: ViewModifier {
    let focusedItem: FocusState<String?>.Binding?
    let focusId: String
    let memoryTabKey: String
    @FocusState private var localFocused: Bool
    @State private var navMemory = AuraNavigationMemory.shared

    func body(content: Content) -> some View {
        if let focusedItem {
            content.focused(focusedItem, equals: focusId)
        } else {
            content
                .focused($localFocused)
                .onChange(of: localFocused) { _, focused in
                    if focused {
                        AuraNavigationMemory.shared.recordFocus(tab: memoryTabKey, itemId: focusId)
                    }
                }
                .onChange(of: navMemory.restoreTick(for: memoryTabKey)) { _, _ in
                    if AuraNavigationMemory.shared.lastFocusedId(for: memoryTabKey) == focusId {
                        Task { @MainActor in
                            await Task.yield()
                            localFocused = true
                        }
                    }
                }
        }
    }
}

private struct AddonCatalogContextMenuModifier: ViewModifier {
    let item: StremioMetaPreview

    @ViewBuilder
    func body(content: Content) -> some View {
        if let tmdbId = item.tmdbIdIfAvailable {
            content.modifier(
                MediaPosterContextMenuModifier(
                    tmdbId: tmdbId,
                    mediaType: item.normalizedMediaType,
                    title: item.displayName,
                    posterPath: nil,
                    backdropPath: nil
                )
            )
        } else {
            content
                .contextMenu {
                    Button {
                        Task { await resolveAndNavigate(autoPlay: true, forcePicker: false) }
                    } label: {
                        Label("Play Best Stream", systemImage: "play.fill")
                    }

                    Button {
                        Task { await resolveAndNavigate(autoPlay: true, forcePicker: true) }
                    } label: {
                        Label("Choose Stream Source...", systemImage: "list.bullet.rectangle")
                    }

                    Button {
                        Task { await resolveAndNavigate(autoPlay: false, forcePicker: false) }
                    } label: {
                        Label("Details", systemImage: "info.circle")
                    }
                }
        }
    }

    @MainActor
    private func resolveAndNavigate(autoPlay: Bool, forcePicker: Bool) async {
        let normalizedType = item.normalizedMediaType
        var resolvedId: Int? = item.tmdbIdIfAvailable

        if resolvedId == nil,
           let imdb = item.imdbIdIfAvailable,
           let found = try? await TMDBService.shared.findByIMDbId(imdb) {
            if normalizedType == "series" {
                resolvedId = found.tvResults?.first?.id ?? found.movieResults?.first?.id
            } else {
                resolvedId = found.movieResults?.first?.id ?? found.tvResults?.first?.id
            }
        }

        if resolvedId == nil,
           let searchResp = try? await TMDBService.shared.searchMulti(query: item.displayName, page: 1) {
            let targetMedia = normalizedType == "series" ? "tv" : "movie"
            let match = searchResp.results.first(where: { $0.mediaType == targetMedia })
                ?? searchResp.results.first(where: { $0.mediaType == "movie" || $0.mediaType == "tv" })
            resolvedId = match?.id
        }

        if let resolvedId {
            AuraNavigationMemory.shared.pendingContextNavigation = AuraContextNavigationTarget(
                tmdbId: resolvedId,
                mediaType: normalizedType,
                autoPlay: autoPlay,
                forcePicker: forcePicker,
                title: item.displayName
            )
        } else {
            AuraNavigationMemory.shared.pendingAddonNavigation = item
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
    @FocusState private var streamsFocused: Bool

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
        .fullScreenCover(isPresented: $showStreamPicker, onDismiss: {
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
            isLoadingMore: isLoadingMoreStreams,
            mediaType: item.normalizedMediaType,
            backdropPath: effectiveBackdrop,
            posterPath: meta?.poster ?? item.poster,
            logoPath: meta?.logo,
            metadataText: metadataLineText.isEmpty ? nil : metadataLineText,
            onRetry: {
                fetchStreams(forcePicker: true)
            },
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
           let backdropURL = AuraArtworkURLBuilder.primaryURL(path: backdropStr, role: .detailBackdrop) {
            AuraCachedImage(url: backdropURL, role: .detailBackdrop, targetSize: CGSize(width: 1920, height: 1080)) { image in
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
        AuraNativeGlassActionGroup(spacing: 18) {
            AuraNativeCapsuleButton(
                title: isLoadingStreams ? "Loading Streams..." : "Play",
                systemImage: AuraSymbols.play
            ) {
                fetchStreams(forcePicker: false)
            }
            .focused($playFocused)
            .accessibilityLabel(isLoadingStreams ? "Loading Streams" : "Play \(displayTitle)")
            .accessibilityHint("Starts playback")

            AuraNativeCapsuleButton(title: "Streams") {
                fetchStreams(forcePicker: true)
            }
            .focused($streamsFocused)
            .accessibilityLabel("Choose Streams")
            .accessibilityHint("Opens available streams for \(displayTitle)")
        }
    }

    private func fetchStreams(forcePicker: Bool) {
        let stremioType = item.type ?? item.normalizedMediaType
        Task {
            isLoadingStreams = !forcePicker
            isLoadingMoreStreams = true
            streamError = nil
            availableStreams = []
            if forcePicker {
                showStreamPicker = true
            }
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
