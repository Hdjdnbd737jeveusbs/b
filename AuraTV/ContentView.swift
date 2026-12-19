import SwiftUI
import SwiftData
import os

// MARK: - Shared Zoom Transition Foundation (Batch 1 -> Batch 2)

private struct AuraZoomNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    var auraZoomNamespace: Namespace.ID? {
        get { self[AuraZoomNamespaceKey.self] }
        set { self[AuraZoomNamespaceKey.self] = newValue }
    }
}

enum AuraZoomTransitionID {
    static func hero(mediaType: String, tmdbId: Int) -> String {
        "zoom_hero_\(mediaType)_\(tmdbId)"
    }

    static func continueWatching(mediaType: String, tmdbId: Int) -> String {
        "zoom_cw_\(mediaType)_\(tmdbId)"
    }

    static func homeShelf(mediaType: String, tmdbId: Int) -> String {
        "zoom_home_\(mediaType)_\(tmdbId)"
    }

    static func addon(tabKey: String, catalogKey: String, itemId: String) -> String {
        "zoom_addon_\(tabKey)_\(catalogKey)_\(itemId)"
    }

    static func catalog(tabKey: String, mediaType: String, tmdbId: Int) -> String {
        "zoom_catalog_\(tabKey)_\(mediaType)_\(tmdbId)"
    }

    static func poster(tmdbId: Int) -> String {
        "zoom_poster_movie_\(tmdbId)"
    }

    static func seriesCard(tmdbId: Int) -> String {
        "zoom_card_series_\(tmdbId)"
    }
}

extension View {
    @ViewBuilder
    func auraMatchedZoomSource<ID: Hashable>(id: ID, in namespace: Namespace.ID?) -> some View {
        if let namespace {
            self.matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }
}

// MARK: - Content View (Native tvOS sidebarAdaptable TabView + Lifecycle State Preservation)

struct ContentView: View {
    private static let logger = Logger(subsystem: "com.auratv.AuraTV", category: "Navigation")

    private enum ScreenshotLaunchMode {
        case standard(AppTab)
        #if DEBUG
        case movieDetail
        case seriesDetail
        case personDetail
        case streamPicker
        case playerHUD
        case subtitlesMenu
        case subtitleSync
        case playbackLoading
        case changeArtwork
        case nativeControlGallery
        case nativeControlLab
        #endif

        var isStandard: Bool {
            if case .standard = self { return true }
            return false
        }
    }

    private static var hasScreenshotLaunchArgument: Bool {
        #if DEBUG
        return AuraTVApp.rawScreenshotTabArgument() != nil
        #else
        return false
        #endif
    }

    /// Reads `-screenshotTab <name>` from launch arguments (or NSArgumentDomain) in DEBUG builds
    /// so CI screenshot automation and PlayerRemoteTests can open onto a preview screen safely.
    private static func screenshotLaunchModeFromArguments() -> ScreenshotLaunchMode {
        #if DEBUG
        guard let value = AuraTVApp.rawScreenshotTabArgument() else {
            return .standard(.home)
        }

        switch value.lowercased() {
        case "moviedetail":
            return .movieDetail
        case "seriesdetail":
            return .seriesDetail
        case "persondetail":
            return .personDetail
        case "streampicker":
            return .streamPicker
        case "playerhud":
            return .playerHUD
        case "subtitlesmenu":
            return .subtitlesMenu
        case "subtitlesync":
            return .subtitleSync
        case "playbackloading":
            return .playbackLoading
        case "changeartwork":
            return .changeArtwork
        case "nativecontrolgallery":
            return .nativeControlGallery
        case "nativecontrollab":
            return .nativeControlLab
        default:
            if let tab = AppTab.allCases.first(where: { $0.rawValue.lowercased() == value.lowercased() }) {
                return .standard(tab)
            }
            return .standard(.home)
        }
        #else
        return .standard(.home)
        #endif
    }

    private static func initialTabFromArguments() -> AppTab {
        if case .standard(let tab) = screenshotLaunchModeFromArguments() {
            return tab
        }
        return .home
    }

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @SceneStorage("auratv.selectedTabRaw") private var storedTabRaw: String = AppTab.home.rawValue
    @SceneStorage("auratv.searchQuery") private var storedSearchQuery: String = ""
    @SceneStorage("auratv.moviesCategoryRaw") private var storedMoviesCategoryRaw: String = MovieCategory.popular.rawValue
    @SceneStorage("auratv.seriesCategoryRaw") private var storedSeriesCategoryRaw: String = SeriesCategory.popular.rawValue

    @State private var selectedTab: AppTab = ContentView.initialTabFromArguments()
    @State private var isSidebarExpanded: Bool = false
    @FocusState private var sidebarFocusedTab: AppTab?
    @State private var sidebarFocusTask: Task<Void, Never>?
    @State private var sidebarEdgeCheckTask: Task<Void, Never>?
    @State private var libraryRefreshTask: Task<Void, Never>?
    @State private var tabFocusRestoreTask: Task<Void, Never>?
    @State private var launchMode: ScreenshotLaunchMode = ContentView.screenshotLaunchModeFromArguments()
    @State private var deepLinkDestination: DeepLinkDestination?
    @State private var didRestoreSceneTab: Bool = false
    @State private var didApplyDebugCatalogSeed: Bool = false

    // Persist tab ViewModels across tab switches & backgrounding so grids, lists, and selected categories stay instant
    @State private var homeViewModel = HomeViewModel()
    @State private var seriesViewModel = SeriesViewModel()
    @State private var moviesViewModel = MoviesViewModel()
    @State private var searchViewModel = SearchViewModel()
    @State private var navMemory = AuraNavigationMemory.shared
    @State private var themeCoordinator = AppThemeCoordinator.shared
    @State private var refreshCoordinator = AuraLibraryRefreshCoordinator.shared
    @State private var catalogPrefs = AuraCatalogPreferences.shared
    @Namespace private var mediaZoomNamespace

    private struct DeepLinkDestination: Identifiable, Hashable {
        let mediaType: String
        let tmdbId: Int
        var id: String { "\(mediaType)-\(tmdbId)" }
    }

    enum AppTab: String, Hashable, CaseIterable {
        case search = "Search"
        case home = "Home"
        case series = "Series"
        case movies = "Movies"
        case collections = "Collections"
        case settings = "Settings"

        var iconName: String {
            switch self {
            case .search: return "magnifyingglass"
            case .home: return "house.fill"
            case .series: return "tv"
            case .movies: return "film"
            case .collections: return "square.stack.fill"
            case .settings: return "gearshape.fill"
            }
        }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            Group {
                switch launchMode {
                #if DEBUG
                case .movieDetail:
                    MovieDetailPreviewHostView()
                case .seriesDetail:
                    SeriesDetailPreviewHostView()
                case .personDetail:
                    PersonDetailPreviewHostView()
                case .streamPicker:
                    StreamPickerPreviewHostView()
                case .playerHUD:
                    PlayerPreviewHostView(previewMode: .hud)
                case .subtitlesMenu:
                    PlayerPreviewHostView(previewMode: .subtitlesMenu)
                case .subtitleSync:
                    PlayerPreviewHostView(previewMode: .subtitleSync)
                case .playbackLoading:
                    PlayerPreviewHostView(previewMode: .loading)
                case .changeArtwork:
                    ChangeArtworkPreviewHostView()
                case .nativeControlGallery:
                    NativeControlGalleryView()
                case .nativeControlLab:
                    NativeControlLaboratoryRootView()
                #endif
                case .standard:
                    obsidianSidebarShell
                        .tint(.white)
                        .preferredColorScheme(.dark)
                        .environment(\.auraZoomNamespace, mediaZoomNamespace)
                        .environment(\.auraExpandSidebarAction, { trigger in handleSidebarExpandTrigger(trigger) })
                }
            }
        }
        .onAppear {
            launchMode = Self.screenshotLaunchModeFromArguments()
            if case .standard(let requested) = launchMode {
                if !didRestoreSceneTab {
                    if !Self.hasScreenshotLaunchArgument && !storedSearchQuery.isEmpty && searchViewModel.query.isEmpty {
                        searchViewModel.query = storedSearchQuery
                    }
                    if let savedMoviesCat = MovieCategory(rawValue: storedMoviesCategoryRaw) {
                        moviesViewModel.selectedCategory = savedMoviesCat
                        catalogPrefs.moviesCategory = savedMoviesCat
                    }
                    if let savedSeriesCat = SeriesCategory(rawValue: storedSeriesCategoryRaw) {
                        seriesViewModel.selectedCategory = savedSeriesCat
                        catalogPrefs.seriesCategory = savedSeriesCat
                    }
                }
                if !Self.hasScreenshotLaunchArgument && !didRestoreSceneTab,
                   let persistedTab = AppTab(rawValue: storedTabRaw) {
                    selectedTab = persistedTab
                } else if selectedTab != requested {
                    selectedTab = requested
                }
                AuraNavigationMemory.shared.activeTabKey = selectedTab.rawValue
            }
            didRestoreSceneTab = true
            let activeMode: String
            switch launchMode {
            #if DEBUG
            case .movieDetail: activeMode = "MovieDetail"
            case .seriesDetail: activeMode = "SeriesDetail"
            case .personDetail: activeMode = "PersonDetail"
            case .streamPicker: activeMode = "StreamPicker"
            case .playerHUD: activeMode = "PlayerHUD"
            case .subtitlesMenu: activeMode = "SubtitlesMenu"
            case .subtitleSync: activeMode = "SubtitleSync"
            case .playbackLoading: activeMode = "PlaybackLoading"
            case .changeArtwork: activeMode = "ChangeArtwork"
            case .nativeControlGallery: activeMode = "NativeControlGallery"
            case .nativeControlLab: activeMode = "NativeControlLab"
            #endif
            case .standard(let tab): activeMode = tab.rawValue
            }
            Self.logger.notice("ContentView active tab: \(activeMode, privacy: .public)")
            #if DEBUG
            applyDebugCatalogPreviewIfRequested()
            #endif
        }
        .onChange(of: selectedTab) { _, newTab in
            storedTabRaw = newTab.rawValue
            AuraNavigationMemory.shared.activeTabKey = newTab.rawValue
            if newTab != .home {
                AppThemeCoordinator.shared.clearHomePreview()
            } else {
                AuraNavigationMemory.shared.prepareTabReturnFocusGuard(tab: newTab.rawValue)
            }
            tabFocusRestoreTask?.cancel()
            tabFocusRestoreTask = Task { @MainActor in
                await Task.yield()
                guard !Task.isCancelled else { return }
                AuraNavigationMemory.shared.requestRestoreFocus(for: newTab.rawValue)
            }
        }
        .onChange(of: refreshCoordinator.refreshRequestCount) { _, _ in
            triggerLibraryRefresh()
        }
        .onChange(of: catalogPrefs.moviesCategory) { _, newCategory in
            if moviesViewModel.selectedCategory != newCategory {
                moviesViewModel.selectedCategory = newCategory
            }
        }
        .onChange(of: catalogPrefs.seriesCategory) { _, newCategory in
            if seriesViewModel.selectedCategory != newCategory {
                seriesViewModel.selectedCategory = newCategory
            }
        }
        .onDisappear {
            sidebarFocusTask?.cancel()
            sidebarEdgeCheckTask?.cancel()
            tabFocusRestoreTask?.cancel()
            libraryRefreshTask?.cancel()
        }
        .onChange(of: searchViewModel.query) { _, newQuery in
            storedSearchQuery = newQuery
        }
        .onChange(of: moviesViewModel.selectedCategory) { _, newCategory in
            storedMoviesCategoryRaw = newCategory.rawValue
            if catalogPrefs.moviesCategory != newCategory {
                catalogPrefs.moviesCategory = newCategory
            }
        }
        .onChange(of: seriesViewModel.selectedCategory) { _, newCategory in
            storedSeriesCategoryRaw = newCategory.rawValue
            if catalogPrefs.seriesCategory != newCategory {
                catalogPrefs.seriesCategory = newCategory
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard launchMode.isStandard else { return }
            switch phase {
            case .active:
                AuraNavigationMemory.shared.activeTabKey = selectedTab.rawValue
                tabFocusRestoreTask?.cancel()
                tabFocusRestoreTask = Task { @MainActor in
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    AuraNavigationMemory.shared.requestRestoreFocus(for: selectedTab.rawValue)
                }
            case .background:
                storedTabRaw = selectedTab.rawValue
                storedSearchQuery = searchViewModel.query
                storedMoviesCategoryRaw = moviesViewModel.selectedCategory.rawValue
                storedSeriesCategoryRaw = seriesViewModel.selectedCategory.rawValue
                AppThemeCoordinator.shared.clearHomePreview()
            default:
                break
            }
        }
        .onOpenURL { url in
            guard let destination = Self.parseDeepLink(url) else { return }
            Self.logger.notice("Opening Top Shelf deep link: \(destination.mediaType, privacy: .public) id=\(destination.tmdbId)")
            if case .standard = launchMode {
                selectedTab = .home
            }
            deepLinkDestination = destination
        }
        .sheet(item: $deepLinkDestination) { dest in
            NavigationStack {
                if dest.mediaType == "series" {
                    SeriesDetailView(tmdbId: dest.tmdbId)
                } else {
                    MovieDetailView(tmdbId: dest.tmdbId)
                }
            }
            .presentationBackground(Color.black)
            .preferredColorScheme(.dark)
        }
    }

    // MARK: - Obsidian Glass Floating Sidebar Shell (Reference 02_Sidebar)

    private var activeTabCanvasColor: Color {
        switch selectedTab {
        case .search, .settings:
            return AuraColorSystem.charcoalCanvas
        case .home, .series, .movies, .collections:
            return Color.black
        }
    }

    private var obsidianSidebarShell: some View {
        let harmony = AuraArtworkColorHarmony.resolve(
            from: themeCoordinator.focusedGlowColor == .clear ? nil : themeCoordinator.focusedGlowColor,
            reduceTransparency: reduceTransparency
        )
        let shouldShowCollapsedPill = !isSidebarExpanded && !navMemory.hasActiveDetail && !navMemory.hasActiveNestedSettings

        return ZStack(alignment: .topLeading) {
            activeTabCanvasColor.ignoresSafeArea()

            activeTabDestinationView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .disabled(isSidebarExpanded)
                .allowsHitTesting(!isSidebarExpanded)

            if shouldShowCollapsedPill {
                AuraCollapsedSidebarIndicatorPill(tab: selectedTab, reduceTransparency: reduceTransparency)
                    .padding(.leading, 40)
                    .padding(.top, 38)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }

            if isSidebarExpanded {
                // Subtle darkening veil on left edge so the floating obsidian glass sidebar separates crisply
                LinearGradient(
                    stops: [
                        .init(color: Color.black.opacity(0.56), location: 0.0),
                        .init(color: Color.black.opacity(0.24), location: 0.28),
                        .init(color: .clear, location: 0.54)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .transition(.opacity)

                HStack(alignment: .center, spacing: 0) {
                    VStack {
                        Spacer()
                        AuraObsidianGlassSidebarPanel(
                            selectedTab: selectedTab,
                            focusedTab: $sidebarFocusedTab,
                            harmony: harmony,
                            reduceMotion: reduceMotion,
                            reduceTransparency: reduceTransparency,
                            onActivateTab: { tab in
                                activateSidebarTab(tab)
                            }
                        )
                        Spacer()
                    }

                    // Native UIFocusGuide along the sidebar's trailing edge routes D-Pad Right
                    // deterministically back to the underlying content without brittle fallback hops.
                    AuraFocusGuideBridge(isEnabled: isSidebarExpanded) {
                        collapseSidebar(restoreFocus: true)
                    }
                    .frame(width: 12)
                    .frame(maxHeight: .infinity)
                }
                .padding(.leading, 36)
                .focusSection()
                .onMoveCommand { direction in
                    if direction == .right {
                        collapseSidebar(restoreFocus: true)
                    }
                }
                .onExitCommand {
                    collapseSidebar(restoreFocus: true)
                }
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .move(edge: .leading))
                )
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var activeTabDestinationView: some View {
        switch selectedTab {
        case .search:
            NavigationStack {
                SearchView(viewModel: searchViewModel)
                    .auraTabRootNavigationDestinations(tabKey: AppTab.search.rawValue, navMemory: navMemory)
                    .auraSidebarRootTriggers { handleSidebarExpandTrigger($0) }
            }
            .background(AuraColorSystem.charcoalCanvas.ignoresSafeArea())

        case .home:
            NavigationStack {
                HomeView(viewModel: homeViewModel, zoomNamespace: mediaZoomNamespace)
                    .auraTabRootNavigationDestinations(tabKey: AppTab.home.rawValue, navMemory: navMemory)
                    .auraSidebarRootTriggers { handleSidebarExpandTrigger($0) }
            }
            .background(Color.black.ignoresSafeArea())

        case .series:
            NavigationStack {
                SeriesView(viewModel: seriesViewModel)
                    .auraTabRootNavigationDestinations(tabKey: AppTab.series.rawValue, navMemory: navMemory)
                    .auraSidebarRootTriggers { handleSidebarExpandTrigger($0) }
            }
            .background(Color.black.ignoresSafeArea())

        case .movies:
            NavigationStack {
                MoviesView(viewModel: moviesViewModel)
                    .auraTabRootNavigationDestinations(tabKey: AppTab.movies.rawValue, navMemory: navMemory)
                    .auraSidebarRootTriggers { handleSidebarExpandTrigger($0) }
            }
            .background(Color.black.ignoresSafeArea())

        case .collections:
            NavigationStack {
                CollectionsView(
                    referenceMovies: moviesViewModel.popularMovies + homeViewModel.trendingMovies,
                    referenceSeries: seriesViewModel.popularSeries + homeViewModel.trendingSeries
                )
                .auraTabRootNavigationDestinations(tabKey: AppTab.collections.rawValue, navMemory: navMemory)
                .auraSidebarRootTriggers { handleSidebarExpandTrigger($0) }
            }
            .background(Color.black.ignoresSafeArea())

        case .settings:
            SettingsView()
                .background(AuraColorSystem.charcoalCanvas.ignoresSafeArea())
        }
    }

    private func handleSidebarExpandTrigger(_ trigger: AuraSidebarExpandTrigger) {
        guard !isSidebarExpanded, !navMemory.hasActiveDetail, !navMemory.hasActiveNestedSettings else { return }
        switch trigger {
        case .menu:
            sidebarEdgeCheckTask?.cancel()
            expandSidebarIfEligible()
        case .moveLeft:
            // Only open sidebar when D-Pad Left occurs at the true leading edge (focus did not move left to another item).
            let elapsedSinceFocusMove = CFAbsoluteTimeGetCurrent() - AuraNavigationMemory.shared.lastFocusMoveTime
            guard elapsedSinceFocusMove > 0.14 else { return }
            let genBefore = AuraNavigationMemory.shared.focusMoveGeneration
            sidebarEdgeCheckTask?.cancel()
            sidebarEdgeCheckTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(65))
                guard !Task.isCancelled,
                      !isSidebarExpanded,
                      !navMemory.hasActiveDetail,
                      !navMemory.hasActiveNestedSettings,
                      AuraNavigationMemory.shared.focusMoveGeneration == genBefore else {
                    return
                }
                expandSidebarIfEligible()
            }
        }
    }

    private func expandSidebarIfEligible() {
        guard !isSidebarExpanded, !navMemory.hasActiveDetail, !navMemory.hasActiveNestedSettings else { return }
        sidebarEdgeCheckTask?.cancel()
        withAnimation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0)) {
            isSidebarExpanded = true
        }
        sidebarFocusedTab = selectedTab
        sidebarFocusTask?.cancel()
        sidebarFocusTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled, isSidebarExpanded else { return }
            sidebarFocusedTab = selectedTab
        }
    }

    private func collapseSidebar(restoreFocus: Bool) {
        guard isSidebarExpanded else { return }
        sidebarFocusTask?.cancel()
        sidebarFocusTask = nil
        sidebarFocusedTab = nil
        let tabKey = selectedTab.rawValue
        if restoreFocus {
            AuraNavigationMemory.shared.prepareTabReturnFocusGuard(tab: tabKey)
        }
        withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0)) {
            isSidebarExpanded = false
        }
        if restoreFocus {
            tabFocusRestoreTask?.cancel()
            tabFocusRestoreTask = Task { @MainActor in
                await Task.yield()
                guard !Task.isCancelled, !isSidebarExpanded else { return }
                AuraNavigationMemory.shared.requestRestoreFocus(for: tabKey)
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled, !isSidebarExpanded else { return }
                AuraNavigationMemory.shared.requestRestoreFocus(for: tabKey)
            }
        }
    }

    private func activateSidebarTab(_ tab: AppTab) {
        let didChange = selectedTab != tab
        if didChange {
            selectedTab = tab
        }
        collapseSidebar(restoreFocus: true)
    }

    private func triggerLibraryRefresh() {
        let coordinator = refreshCoordinator
        guard !coordinator.isRefreshing else { return }

        coordinator.isRefreshing = true
        coordinator.statusMessage = nil
        libraryRefreshTask?.cancel()
        let homeVM = homeViewModel
        let seriesVM = seriesViewModel
        let moviesVM = moviesViewModel
        let context = modelContext
        libraryRefreshTask = Task { @MainActor in
            await Self.performSidebarRefresh(
                home: { await homeVM.refresh(context: context) },
                series: { await seriesVM.loadSeries(force: true) },
                movies: { await moviesVM.loadMovies(force: true) }
            )
            coordinator.isRefreshing = false
            guard !Task.isCancelled else { return }
            coordinator.statusMessage = "Library & catalogs updated"
        }
    }

    @MainActor
    static func performSidebarRefresh(
        home: @MainActor () async -> Void,
        series: @escaping @Sendable () async -> Void,
        movies: @escaping @Sendable () async -> Void
    ) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                await series()
            }
            group.addTask {
                await movies()
            }
            await home()
        }
    }

    private static func parseDeepLink(_ url: URL) -> DeepLinkDestination? {
        guard url.scheme?.lowercased() == "auratv" else { return nil }
        let host = url.host?.lowercased() ?? ""

        if host == "detail",
           let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let queryItems = components.queryItems {
            let typeVal = queryItems.first(where: { $0.name == "type" })?.value?.lowercased() ?? "movie"
            if let rawId = queryItems.first(where: { $0.name == "id" })?.value,
               let tmdbId = Int(rawId), tmdbId > 0 {
                let normalizedType = (typeVal == "series" || typeVal == "tv") ? "series" : "movie"
                return DeepLinkDestination(mediaType: normalizedType, tmdbId: tmdbId)
            }
        }

        if (host == "movie" || host == "series" || host == "tv"),
           let idSegment = url.pathComponents.first(where: { Int($0) != nil }),
           let tmdbId = Int(idSegment), tmdbId > 0 {
            let normalizedType = (host == "series" || host == "tv") ? "series" : "movie"
            return DeepLinkDestination(mediaType: normalizedType, tmdbId: tmdbId)
        }

        return nil
    }

    #if DEBUG
    @MainActor
    private func applyDebugCatalogPreviewIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        let wantsCatalogSeed = args.contains("-previewCatalogSeed")
        let wantsSearchQuery = args.firstIndex(of: "-searchQuery")
        let wantsSearchEmpty = args.contains("-searchEmpty")
        let wantsSearchFailure = args.contains("-searchFailure")
        let wantsSearchClearRecent = args.contains("-searchClearRecent")
        guard !didApplyDebugCatalogSeed,
              (wantsCatalogSeed || wantsSearchQuery != nil || wantsSearchEmpty || wantsSearchFailure || wantsSearchClearRecent) else {
            return
        }
        didApplyDebugCatalogSeed = true

        if wantsSearchClearRecent {
            searchViewModel.clearRecentSearches()
            searchViewModel.clearSearch()
        }

        if wantsCatalogSeed {
            ScreenshotPreviewStoreFactory.seedStandardPreviewCatalogIfNeeded(
                context: modelContext,
                homeViewModel: homeViewModel,
                moviesViewModel: moviesViewModel,
                seriesViewModel: seriesViewModel,
                searchViewModel: searchViewModel
            )
        }

        if wantsSearchEmpty {
            let query = (wantsSearchQuery.flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }) ?? "zxqjv-no-match"
            searchViewModel.applyDebugSearchEmpty(query: query)
        } else if wantsSearchFailure {
            let query = (wantsSearchQuery.flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }) ?? "Skyfall"
            searchViewModel.applyDebugSearchFailure(query: query)
        } else if !wantsCatalogSeed, let idx = wantsSearchQuery, args.indices.contains(idx + 1) {
            searchViewModel.applyDebugSearchPreview(query: args[idx + 1])
        }

        if let homeFocusIdx = args.firstIndex(of: "-homeFocus"), args.indices.contains(homeFocusIdx + 1) {
            switch args[homeFocusIdx + 1].lowercased() {
            case "cw":
                navMemory.requestProgrammaticFocus(tab: AppTab.home.rawValue, itemId: "cw_movie_37724", scrollId: "cw_movie_37724")
            case "landscape":
                let movieId = homeViewModel.trendingMovies.first?.id ?? 37724
                navMemory.requestProgrammaticFocus(tab: AppTab.home.rawValue, itemId: "home_movie_\(movieId)", scrollId: "home_movie_\(movieId)")
            default:
                break
            }
        } else if wantsSearchQuery != nil,
                  !args.contains("-searchKeepKeyboardFocus"),
                  !wantsSearchEmpty,
                  !wantsSearchFailure,
                  case .standard(let activeTab) = launchMode,
                  activeTab == .search {
            navMemory.requestProgrammaticFocus(tab: AppTab.search.rawValue, itemId: "search_movie_37724")
        }
    }
    #endif
}

// MARK: - Root Context Navigation Destinations (Scoped per Tab NavigationStack)

private extension View {
    func auraTabRootNavigationDestinations(
        tabKey: String,
        navMemory: AuraNavigationMemory
    ) -> some View {
        self
            .navigationDestination(item: Binding(
                get: {
                    let owner = navMemory.pendingContextTabKey ?? navMemory.activeTabKey
                    return owner == tabKey ? navMemory.pendingContextNavigation : nil
                },
                set: { newValue in
                    navMemory.pendingContextNavigation = newValue
                    if newValue == nil {
                        navMemory.pendingContextTabKey = nil
                    }
                }
            )) { target in
                if target.mediaType == "series" {
                    SeriesDetailView(
                        tmdbId: target.tmdbId,
                        autoPlayOnAppear: target.autoPlay && !target.forcePicker,
                        forceStreamPickerOnAppear: target.forcePicker,
                        initialTitle: target.title,
                        initialPosterPath: target.posterPath,
                        initialBackdropPath: target.backdropPath
                    )
                } else {
                    MovieDetailView(
                        tmdbId: target.tmdbId,
                        autoPlayOnAppear: target.autoPlay && !target.forcePicker,
                        forceStreamPickerOnAppear: target.forcePicker,
                        initialTitle: target.title,
                        initialPosterPath: target.posterPath,
                        initialBackdropPath: target.backdropPath
                    )
                }
            }
            .navigationDestination(item: Binding(
                get: {
                    let owner = navMemory.pendingAddonTabKey ?? navMemory.activeTabKey
                    return owner == tabKey ? navMemory.pendingAddonNavigation : nil
                },
                set: { newValue in
                    navMemory.pendingAddonNavigation = newValue
                    if newValue == nil {
                        navMemory.pendingAddonTabKey = nil
                    }
                }
            )) { addonItem in
                CatalogItemDestinationView(item: addonItem)
            }
    }
}

#if DEBUG
enum ScreenshotPreviewStoreFactory {
    /// Sample stream options shared between StreamPickerSheet previews and deterministic DEBUG UI tests.
    static let samplePreviewStreams: [StremioStream] = [
        StremioStream(
            name: "[RD+] Torrentio\n4K DV",
            title: "Skyfall.2012.2160p.UHD.BluRay.DoVi.TrueHD.7.1.HEVC\n💾 42.8 GB · ⚡ Cached",
            url: "https://cdn.example/preview-4k.mkv"
        ),
        StremioStream(
            name: "[PM+] MediaFusion\n4K HDR10",
            title: "Skyfall.2012.2160p.WEB-DL.HDR10.DDP5.1.Atmos.HEVC-FLUX\n💾 24.6 GB · ⚡ Cached",
            url: "https://cdn.example/preview-4k-hdr.mkv"
        ),
        StremioStream(
            name: "Comet\n1080p BluRay",
            title: "Skyfall.2012.1080p.BluRay.Atmos.x264-ETHEL\n💾 14.2 GB",
            url: "https://cdn.example/preview-1080p.mkv"
        ),
        StremioStream(
            name: "Peerflix\n1080p WEB-DL",
            title: "Skyfall.2012.1080p.WEB-DL.AAC.5.1.H264-playWEB\n💾 6.8 GB",
            url: "https://cdn.example/preview-webdl.mkv"
        )
    ]

    /// Builds an isolated in-memory SwiftData container for DEBUG screenshot & UI test fixtures
    /// so preview launches never insert or mutate real persistent user watch history.
    @MainActor
    static func seedHomeContinueWatchingIfNeeded(context: ModelContext) {
        let historyDescriptor = FetchDescriptor<WatchHistory>()
        if (try? context.fetch(historyDescriptor).isEmpty) ?? true {
            context.insert(
                WatchHistory(
                    tmdbId: 37724,
                    mediaType: "movie",
                    title: "Skyfall",
                    posterPath: "/d0IVecFQvsGdSbnMAHqiYsNYaJT.jpg",
                    backdropPath: "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg",
                    currentTime: 2400,
                    totalDuration: 8580,
                    lastWatched: Date(),
                    isCompleted: false
                )
            )
            context.insert(
                WatchHistory(
                    tmdbId: 1396,
                    mediaType: "series",
                    title: "Breaking Bad",
                    posterPath: "/anFx9aTOOYqgS3v7x3R84Kz67ly.jpg",
                    backdropPath: "/tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg",
                    currentTime: 900,
                    totalDuration: 2820,
                    seasonNumber: 1,
                    episodeNumber: 1,
                    episodeTitle: "Pilot",
                    lastWatched: Date().addingTimeInterval(-3600),
                    isCompleted: false
                )
            )
            context.insert(
                WatchHistory(
                    tmdbId: 335984,
                    mediaType: "movie",
                    title: "Blade Runner 2049",
                    posterPath: "/gajva2L0rPYkEWjzgFlBXCAVBE5.jpg",
                    backdropPath: "/gNdLJU9TxrpGx4dkZidjys3fyy0.jpg",
                    currentTime: 3600,
                    totalDuration: 9780,
                    lastWatched: Date().addingTimeInterval(-7200),
                    isCompleted: false
                )
            )
            context.insert(
                WatchHistory(
                    tmdbId: 95396,
                    mediaType: "series",
                    title: "Severance",
                    posterPath: "/pPHpeI2X1qEd1CS1SeyrdhZ4qnT.jpg",
                    backdropPath: "/ixgFmf1X59PUZam2qbAfskx2gQr.jpg",
                    currentTime: 1440,
                    totalDuration: 3000,
                    seasonNumber: 2,
                    episodeNumber: 4,
                    episodeTitle: "Woe's Hollow",
                    lastWatched: Date().addingTimeInterval(-10800),
                    isCompleted: false
                )
            )
            context.insert(
                WatchHistory(
                    tmdbId: 157336,
                    mediaType: "movie",
                    title: "Interstellar",
                    posterPath: "/yQvGrMoipbRoddT0ZR8tPoR7NfX.jpg",
                    backdropPath: "/8sNiAPPYU14PUepFNeSNGUTiHW.jpg",
                    currentTime: 4800,
                    totalDuration: 10140,
                    lastWatched: Date().addingTimeInterval(-14400),
                    isCompleted: false
                )
            )
        }
        try? context.save()
    }

    @MainActor
    static func seedStandardPreviewCatalogIfNeeded(
        context: ModelContext,
        homeViewModel: HomeViewModel,
        moviesViewModel: MoviesViewModel,
        seriesViewModel: SeriesViewModel,
        searchViewModel: SearchViewModel
    ) {
        seedHomeContinueWatchingIfNeeded(context: context)

        let watchlistDescriptor = FetchDescriptor<WatchlistItem>()
        if (try? context.fetch(watchlistDescriptor).isEmpty) ?? true {
            let now = Date()
            context.insert(WatchlistItem(tmdbId: 37724, mediaType: "movie", title: "Skyfall", posterPath: "/d0IVecFQvsGdSbnMAHqiYsNYaJT.jpg", backdropPath: "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg", addedDate: now))
            context.insert(WatchlistItem(tmdbId: 1396, mediaType: "series", title: "Breaking Bad", posterPath: "/anFx9aTOOYqgS3v7x3R84Kz67ly.jpg", backdropPath: "/tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg", addedDate: now.addingTimeInterval(-60)))
            context.insert(WatchlistItem(tmdbId: 335984, mediaType: "movie", title: "Blade Runner 2049", posterPath: "/gajva2L0rPYkEWjzgFlBXCAVBE5.jpg", backdropPath: "/gNdLJU9TxrpGx4dkZidjys3fyy0.jpg", addedDate: now.addingTimeInterval(-120)))
            context.insert(WatchlistItem(tmdbId: 100088, mediaType: "series", title: "The Last of Us", posterPath: "/dmo6TYuuJgaYinXBPjrgG9mB5od.jpg", backdropPath: "/lY2DhbA7Hy44fAKddr06UrXWWaQ.jpg", addedDate: now.addingTimeInterval(-180)))
            context.insert(WatchlistItem(tmdbId: 157336, mediaType: "movie", title: "Interstellar", posterPath: "/yQvGrMoipbRoddT0ZR8tPoR7NfX.jpg", backdropPath: "/8sNiAPPYU14PUepFNeSNGUTiHW.jpg", addedDate: now.addingTimeInterval(-240)))
            context.insert(WatchlistItem(tmdbId: 95396, mediaType: "series", title: "Severance", posterPath: "/pPHpeI2X1qEd1CS1SeyrdhZ4qnT.jpg", backdropPath: "/ixgFmf1X59PUZam2qbAfskx2gQr.jpg", addedDate: now.addingTimeInterval(-300)))
            context.insert(WatchlistItem(tmdbId: 438631, mediaType: "movie", title: "Dune", posterPath: "/v1tRXZ4JtD2Iv6fjkPvT4GiwslV.jpg", backdropPath: "/xS0g3s4blsiPmtpjjb7chFjI1ip.jpg", addedDate: now.addingTimeInterval(-360)))
            context.insert(WatchlistItem(tmdbId: 60059, mediaType: "series", title: "Better Call Saul", posterPath: "/fC2HDm5t0kHl7mTm7jxMR31b7by.jpg", backdropPath: "/rfxryDIv8huejujg4JueDJx8zCz.jpg", addedDate: now.addingTimeInterval(-420)))
        }
        try? context.save()

        homeViewModel.applyDebugCatalogPreviewIfEmpty(context: context)
        moviesViewModel.applyDebugCatalogPreviewIfEmpty()
        seriesViewModel.applyDebugCatalogPreviewIfEmpty()

        let args = ProcessInfo.processInfo.arguments
        if let qIdx = args.firstIndex(of: "-searchQuery"), args.indices.contains(qIdx + 1) {
            searchViewModel.applyDebugSearchPreview(query: args[qIdx + 1])
        }
    }

    @MainActor
    static func makeMovieDetailPreviewContainer() -> ModelContainer {
        let container = AuraTVApp.makeResilientModelContainer(inMemory: true)
        let context = container.mainContext
        let descriptor = FetchDescriptor<WatchHistory>(
            predicate: #Predicate<WatchHistory> { item in
                item.tmdbId == 37724 && item.mediaType == "movie"
            }
        )
        if !ProcessInfo.processInfo.arguments.contains("-noResumeProgress"),
           (try? context.fetch(descriptor).first) == nil {
            let demoProgress = WatchHistory(
                tmdbId: 37724,
                mediaType: "movie",
                title: "Skyfall",
                backdropPath: "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg",
                currentTime: 2400,
                totalDuration: 8580,
                lastWatched: Date(),
                isCompleted: false
            )
            context.insert(demoProgress)
            try? context.save()
        }
        return container
    }

    @MainActor
    static func makeSeriesDetailPreviewContainer() -> ModelContainer {
        let container = AuraTVApp.makeResilientModelContainer(inMemory: true)
        let context = container.mainContext
        let descriptor = FetchDescriptor<WatchHistory>(
            predicate: #Predicate<WatchHistory> { item in
                item.tmdbId == 1396 && item.mediaType == "series"
            }
        )
        if !ProcessInfo.processInfo.arguments.contains("-noResumeProgress"),
           (try? context.fetch(descriptor).first) == nil {
            let demoProgress = WatchHistory(
                tmdbId: 1396,
                mediaType: "series",
                title: "Breaking Bad",
                currentTime: 900,
                totalDuration: 2820,
                seasonNumber: 1,
                episodeNumber: 1,
                episodeTitle: "Pilot",
                lastWatched: Date(),
                isCompleted: false
            )
            context.insert(demoProgress)
            try? context.save()
        }
        return container
    }
}

private struct PersonDetailPreviewHostView: View {
    @State private var previewContainer: ModelContainer = AuraTVApp.makeResilientModelContainer(inMemory: true)

    var body: some View {
        NavigationStack {
            PersonDetailView(
                personId: 8784,
                initialName: "Daniel Craig",
                initialProfilePath: "/iFerDZUmC5Fu26i4qI8xnUVEHc7.jpg",
                initialKnownFor: "Acting"
            )
        }
        .modelContainer(previewContainer)
        .preferredColorScheme(.dark)
    }
}

private struct MovieDetailPreviewHostView: View {
    @State private var previewContainer: ModelContainer = ScreenshotPreviewStoreFactory.makeMovieDetailPreviewContainer()

    var body: some View {
        NavigationStack {
            MovieDetailView(tmdbId: 37724, initialTitle: "Skyfall")
        }
        .modelContainer(previewContainer)
        .preferredColorScheme(.dark)
    }
}

private struct SeriesDetailPreviewHostView: View {
    @State private var previewContainer: ModelContainer = ScreenshotPreviewStoreFactory.makeSeriesDetailPreviewContainer()

    var body: some View {
        NavigationStack {
            SeriesDetailView(tmdbId: 1396, initialTitle: "Breaking Bad")
        }
        .modelContainer(previewContainer)
        .preferredColorScheme(.dark)
    }
}

private struct StreamPickerPreviewHostView: View {
    @State private var selectedStreamId: String?
    @State private var progressiveStreams: [StremioStream]
    @State private var progressiveLoadingMore: Bool

    init() {
        let isProgressive = ProcessInfo.processInfo.arguments.contains("-previewProgressiveStreams")
        let all = ScreenshotPreviewStoreFactory.samplePreviewStreams
        if isProgressive, all.count >= 4 {
            _selectedStreamId = State(initialValue: nil)
            _progressiveStreams = State(initialValue: [all[1], all[2]])
            _progressiveLoadingMore = State(initialValue: true)
        } else {
            _selectedStreamId = State(initialValue: "https://cdn.example/preview-4k.mkv")
            _progressiveStreams = State(initialValue: [])
            _progressiveLoadingMore = State(initialValue: false)
        }
    }

    private var isLoadingPreview: Bool {
        ProcessInfo.processInfo.arguments.contains("-previewStreamLoading")
    }

    private var isEmptyPreview: Bool {
        ProcessInfo.processInfo.arguments.contains("-previewStreamEmpty")
    }

    private var isProgressivePreview: Bool {
        ProcessInfo.processInfo.arguments.contains("-previewProgressiveStreams")
    }

    private var previewErrorMessage: String? {
        ProcessInfo.processInfo.arguments.contains("-previewStreamError")
            ? "Unable to reach configured stream providers."
            : nil
    }

    private var previewStreams: [StremioStream] {
        if isLoadingPreview || isEmptyPreview || previewErrorMessage != nil {
            return []
        }
        if isProgressivePreview {
            return progressiveStreams
        }
        return ScreenshotPreviewStoreFactory.samplePreviewStreams
    }

    var body: some View {
        StreamPickerSheet(
            title: "Skyfall",
            streams: previewStreams,
            selectedStream: previewStreams.first(where: { $0.id == selectedStreamId }),
            isLoadingMore: isLoadingPreview || (isProgressivePreview && progressiveLoadingMore),
            subtitle: "Skyfall",
            mediaType: "movie",
            tmdbId: 37724,
            backdropPath: "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg",
            posterPath: "/d0IVecFQvsGdSbnMAHqiYsNYaJT.jpg",
            logoPath: "/3FJMB018u5gvnDl7dv0IMVSWym9.png",
            metadataText: "2012 · PG-13 · 2h 23m · Action, Adventure",
            errorMessage: previewErrorMessage,
            onRetry: {},
            onSelect: { stream in
                selectedStreamId = stream.id
            },
            onDismiss: {}
        )
        .preferredColorScheme(.dark)
        .task {
            guard isProgressivePreview else { return }
            let all = ScreenshotPreviewStoreFactory.samplePreviewStreams
            guard all.count >= 4 else { return }
            try? await Task.sleep(for: .milliseconds(5000))
            guard !Task.isCancelled else { return }
            // Progressively prepend Torrentio ahead of the focused MediaFusion card and append Peerflix
            progressiveStreams = all
            progressiveLoadingMore = false
        }
    }
}

private struct ChangeArtworkPreviewHostView: View {
    @State private var previewContainer: ModelContainer = AuraTVApp.makeResilientModelContainer(inMemory: true)

    var body: some View {
        NavigationStack {
            ChangeArtworkView(
                tmdbId: 37724,
                mediaType: "movie",
                title: "Skyfall",
                defaultPosterPath: "/d0IVecFQvsGdSbnMAHqiYsNYaJT.jpg",
                defaultBackdropPath: "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg",
                defaultLogoPath: "/3FJMB018u5gvnDl7dv0IMVSWym9.png"
            )
        }
        .modelContainer(previewContainer)
        .preferredColorScheme(.dark)
    }
}

private struct PlayerPreviewHostView: View {
    let previewMode: PlayerViewModel.PreviewScreenMode
    @State private var previewContainer: ModelContainer = AuraTVApp.makeResilientModelContainer(inMemory: true)
    @State private var playerViewModel = PlayerViewModel()
    @State private var isReady = false

    var body: some View {
        ZStack {
            Color.auraBackground.ignoresSafeArea()
            if isReady {
                PlayerView(viewModel: playerViewModel)
            }
        }
        .modelContainer(previewContainer)
        .preferredColorScheme(.dark)
        .onAppear {
            if !isReady {
                playerViewModel.configurePreviewHUD(mode: previewMode)
                isReady = true
            }
        }
    }
}
#endif

// MARK: - Obsidian Glass Floating Sidebar Components (Reference 02_Sidebar)

private struct AuraCollapsedSidebarIndicatorPill: View {
    let tab: ContentView.AppTab
    let reduceTransparency: Bool

    var body: some View {
        let shape = Capsule(style: .continuous)
        HStack(spacing: 8) {
            Image(systemName: "chevron.left")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.62))

            Image(systemName: tab.iconName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)

            Text(tab.rawValue)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background {
            if reduceTransparency {
                shape.fill(AuraColorSystem.reducedTransparencySurface)
            } else {
                ZStack {
                    AuraNativeBlurView(style: .dark)
                    Color(red: 12.0 / 255.0, green: 14.0 / 255.0, blue: 19.0 / 255.0).opacity(0.76)
                }
                .clipShape(shape)
            }
        }
        .overlay(
            shape.strokeBorder(Color.white.opacity(0.11), lineWidth: 1)
        )
        .clipShape(shape)
    }
}

private struct AuraObsidianSidebarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

private struct AuraObsidianGlassSidebarPanel: View {
    let selectedTab: ContentView.AppTab
    var focusedTab: FocusState<ContentView.AppTab?>.Binding
    let harmony: AuraArtworkColorHarmony
    let reduceMotion: Bool
    let reduceTransparency: Bool
    let onActivateTab: (ContentView.AppTab) -> Void

    var body: some View {
        let panelShape = RoundedRectangle(cornerRadius: 28, style: .continuous)

        VStack(alignment: .leading, spacing: 8) {
            ForEach(ContentView.AppTab.allCases, id: \.self) { tab in
                sidebarRow(for: tab)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 18)
        .frame(width: 306)
        .background {
            if reduceTransparency {
                panelShape
                    .fill(AuraColorSystem.reducedTransparencySurface)
                    .overlay(
                        panelShape.strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                    )
            } else {
                ZStack {
                    AuraNativeBlurView(style: .dark)
                        .clipShape(panelShape)

                    panelShape
                        .fill(Color(red: 7.0 / 255.0, green: 8.0 / 255.0, blue: 12.0 / 255.0).opacity(0.84))

                    // Subtle artwork-harmonized ambient glow bleeding through the lower-right obsidian glass
                    RadialGradient(
                        stops: [
                            .init(color: harmony.sidebarBleed.opacity(0.36), location: 0.0),
                            .init(color: harmony.sidebarBleed.opacity(0.14), location: 0.45),
                            .init(color: .clear, location: 0.85)
                        ],
                        center: UnitPoint(x: 0.86, y: 0.72),
                        startRadius: 12,
                        endRadius: 250
                    )
                    .clipShape(panelShape)
                }
                .overlay(
                    panelShape.strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.56), radius: 28, x: 0, y: 12)
            }
        }
        .clipShape(panelShape)
    }

    private func sidebarRow(for tab: ContentView.AppTab) -> some View {
        let isFocused = focusedTab.wrappedValue == tab
        let isSelected = selectedTab == tab
        let rowShape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        return Button {
            onActivateTab(tab)
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(
                            isFocused
                                ? Color.black.opacity(0.08)
                                : Color.white.opacity(isSelected ? 0.14 : 0.10)
                        )
                        .frame(width: 36, height: 36)

                    Image(systemName: tab.iconName)
                        .font(.system(size: 18, weight: isFocused ? .semibold : .medium))
                        .foregroundStyle(isFocused ? .black : (isSelected ? .white : Color.white.opacity(0.86)))
                }

                Text(tab.rawValue)
                    .font(.system(size: 22, weight: (isFocused || isSelected) ? .semibold : .medium))
                    .foregroundStyle(isFocused ? .black : (isSelected ? .white : Color.white.opacity(0.82)))
                    .lineLimit(1)

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 14)
            .frame(width: 282, height: 58, alignment: .leading)
            .background {
                if isFocused {
                    rowShape.fill(Color(white: 0.94))
                } else if isSelected {
                    rowShape.fill(Color.white.opacity(0.07))
                } else {
                    rowShape.fill(Color.clear)
                }
            }
            .clipShape(rowShape)
            .contentShape(rowShape)
            .scaleEffect(isFocused && !reduceMotion ? 1.015 : 1.0)
            .shadow(color: isFocused ? Color.black.opacity(0.28) : .clear, radius: 10, y: 4)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isFocused)
        }
        .buttonStyle(AuraObsidianSidebarButtonStyle())
        .focusEffectDisabled()
        .focused(focusedTab, equals: tab)
        .accessibilityIdentifier(tab.rawValue)
        .accessibilityLabel(tab.rawValue)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
