import SwiftUI
import SwiftData
import os

// MARK: - Content View (Native tvOS sidebarAdaptable TabView + Lifecycle State Preservation)

struct ContentView: View {
    private static let logger = Logger(subsystem: "com.auratv.AuraTV", category: "Navigation")

    private enum ScreenshotLaunchMode {
        case standard(AppTab)
        #if DEBUG
        case movieDetail
        case playerHUD
        case subtitlesMenu
        case subtitleSync
        case playbackLoading
        case changeArtwork
        case nativeControlGallery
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
    @SceneStorage("auratv.selectedTabRaw") private var storedTabRaw: String = AppTab.home.rawValue
    @SceneStorage("auratv.searchQuery") private var storedSearchQuery: String = ""
    @SceneStorage("auratv.moviesCategoryRaw") private var storedMoviesCategoryRaw: String = MovieCategory.popular.rawValue
    @SceneStorage("auratv.seriesCategoryRaw") private var storedSeriesCategoryRaw: String = SeriesCategory.popular.rawValue

    @State private var selectedTab: AppTab = ContentView.initialTabFromArguments()
    @State private var lastContentTab: AppTab = {
        let initial = ContentView.initialTabFromArguments()
        return initial == .refresh ? .home : initial
    }()
    @State private var isSidebarRefreshing: Bool = false
    @State private var sidebarRefreshTask: Task<Void, Never>?
    @State private var launchMode: ScreenshotLaunchMode = ContentView.screenshotLaunchModeFromArguments()
    @State private var deepLinkDestination: DeepLinkDestination?
    @State private var didRestoreSceneTab: Bool = false

    // Persist tab ViewModels across tab switches & backgrounding so grids, lists, and selected categories stay instant
    @State private var homeViewModel = HomeViewModel()
    @State private var seriesViewModel = SeriesViewModel()
    @State private var moviesViewModel = MoviesViewModel()
    @State private var searchViewModel = SearchViewModel()
    @State private var navMemory = AuraNavigationMemory.shared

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
        case refresh = "Refresh"

        var iconName: String {
            switch self {
            case .search: return "magnifyingglass"
            case .home: return "house.fill"
            case .series: return "tv"
            case .movies: return "film"
            case .collections: return "square.stack.fill"
            case .settings: return "gearshape.fill"
            case .refresh: return "arrow.clockwise"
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
                #endif
                case .standard:
                    TabView(selection: $selectedTab) {
                        Tab(AppTab.search.rawValue, systemImage: AppTab.search.iconName, value: AppTab.search, role: .search) {
                            NavigationStack {
                                SearchView(viewModel: searchViewModel)
                                    .auraTabRootNavigationDestinations(tabKey: AppTab.search.rawValue, navMemory: navMemory)
                            }
                            .background(Color.black.ignoresSafeArea())
                        }

                        Tab(AppTab.home.rawValue, systemImage: AppTab.home.iconName, value: AppTab.home) {
                            NavigationStack {
                                HomeView(viewModel: homeViewModel)
                                    .auraTabRootNavigationDestinations(tabKey: AppTab.home.rawValue, navMemory: navMemory)
                            }
                            .background(Color.black.ignoresSafeArea())
                        }

                        Tab(AppTab.series.rawValue, systemImage: AppTab.series.iconName, value: AppTab.series) {
                            NavigationStack {
                                SeriesView(viewModel: seriesViewModel)
                                    .auraTabRootNavigationDestinations(tabKey: AppTab.series.rawValue, navMemory: navMemory)
                            }
                            .background(Color.black.ignoresSafeArea())
                        }

                        Tab(AppTab.movies.rawValue, systemImage: AppTab.movies.iconName, value: AppTab.movies) {
                            NavigationStack {
                                MoviesView(viewModel: moviesViewModel)
                                    .auraTabRootNavigationDestinations(tabKey: AppTab.movies.rawValue, navMemory: navMemory)
                            }
                            .background(Color.black.ignoresSafeArea())
                        }

                        Tab(AppTab.collections.rawValue, systemImage: AppTab.collections.iconName, value: AppTab.collections) {
                            NavigationStack {
                                CollectionsView()
                                    .auraTabRootNavigationDestinations(tabKey: AppTab.collections.rawValue, navMemory: navMemory)
                            }
                            .background(Color.black.ignoresSafeArea())
                        }

                        Tab(AppTab.settings.rawValue, systemImage: AppTab.settings.iconName, value: AppTab.settings) {
                            SettingsView()
                                .background(Color.black.ignoresSafeArea())
                        }

                        Tab(AppTab.refresh.rawValue, systemImage: AppTab.refresh.iconName, value: AppTab.refresh) {
                            SidebarRefreshView(
                                returnTabTitle: lastContentTab.rawValue,
                                isRefreshing: isSidebarRefreshing,
                                onReturn: { selectedTab = lastContentTab }
                            )
                        }
                    }
                    .tabViewStyle(.sidebarAdaptable)
                    .background(Color.black.ignoresSafeArea())
                }
            }
        }
        .onAppear {
            launchMode = Self.screenshotLaunchModeFromArguments()
            if case .standard(let requested) = launchMode {
                if !didRestoreSceneTab {
                    if !storedSearchQuery.isEmpty && searchViewModel.query.isEmpty {
                        searchViewModel.query = storedSearchQuery
                    }
                    if let savedMoviesCat = MovieCategory(rawValue: storedMoviesCategoryRaw) {
                        moviesViewModel.selectedCategory = savedMoviesCat
                    }
                    if let savedSeriesCat = SeriesCategory(rawValue: storedSeriesCategoryRaw) {
                        seriesViewModel.selectedCategory = savedSeriesCat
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
            case .playerHUD: activeMode = "PlayerHUD"
            case .subtitlesMenu: activeMode = "SubtitlesMenu"
            case .subtitleSync: activeMode = "SubtitleSync"
            case .playbackLoading: activeMode = "PlaybackLoading"
            case .changeArtwork: activeMode = "ChangeArtwork"
            case .nativeControlGallery: activeMode = "NativeControlGallery"
            #endif
            case .standard(let tab): activeMode = tab.rawValue
            }
            Self.logger.notice("ContentView active tab: \(activeMode, privacy: .public)")
        }
        .onChange(of: selectedTab) { _, newTab in
            if newTab == .refresh {
                AuraNavigationMemory.shared.activeTabKey = AppTab.refresh.rawValue
                AppThemeCoordinator.shared.clearHomePreview()
                triggerSidebarRefresh()
                return
            }
            lastContentTab = newTab
            storedTabRaw = newTab.rawValue
            AuraNavigationMemory.shared.activeTabKey = newTab.rawValue
            if newTab != .home {
                AppThemeCoordinator.shared.clearHomePreview()
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 60_000_000)
                AuraNavigationMemory.shared.requestRestoreFocus(for: newTab.rawValue)
            }
        }
        .onChange(of: searchViewModel.query) { _, newQuery in
            storedSearchQuery = newQuery
        }
        .onChange(of: moviesViewModel.selectedCategory) { _, newCategory in
            storedMoviesCategoryRaw = newCategory.rawValue
        }
        .onChange(of: seriesViewModel.selectedCategory) { _, newCategory in
            storedSeriesCategoryRaw = newCategory.rawValue
        }
        .onChange(of: scenePhase) { _, phase in
            guard launchMode.isStandard else { return }
            switch phase {
            case .active:
                let activeTab = selectedTab == .refresh ? lastContentTab : selectedTab
                AuraNavigationMemory.shared.activeTabKey = activeTab.rawValue
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 80_000_000)
                    AuraNavigationMemory.shared.requestRestoreFocus(for: activeTab.rawValue)
                }
            case .background:
                let persistedTab = selectedTab == .refresh ? lastContentTab : selectedTab
                storedTabRaw = persistedTab.rawValue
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

    private func triggerSidebarRefresh() {
        let returnTab = lastContentTab == .refresh ? .home : lastContentTab
        guard !isSidebarRefreshing else {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 350_000_000)
                if selectedTab == .refresh {
                    selectedTab = returnTab
                }
            }
            return
        }

        isSidebarRefreshing = true
        sidebarRefreshTask?.cancel()
        let homeVM = homeViewModel
        let seriesVM = seriesViewModel
        let moviesVM = moviesViewModel
        let context = modelContext
        sidebarRefreshTask = Task { @MainActor in
            await Self.performSidebarRefresh(
                home: { await homeVM.refresh(context: context) },
                series: { await seriesVM.loadSeries(force: true) },
                movies: { await moviesVM.loadMovies(force: true) }
            )
            guard !Task.isCancelled else {
                isSidebarRefreshing = false
                return
            }
            try? await Task.sleep(nanoseconds: 450_000_000)
            isSidebarRefreshing = false
            if selectedTab == .refresh {
                selectedTab = returnTab
            }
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

private struct SidebarRefreshView: View {
    let returnTabTitle: String
    let isRefreshing: Bool
    let onReturn: () -> Void

    @FocusState private var isButtonFocused: Bool
    @ScaledMetric(relativeTo: .title3) private var statusFontSize: CGFloat = 24
    @ScaledMetric(relativeTo: .headline) private var buttonFontSize: CGFloat = 20

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 22) {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
                Text(isRefreshing ? "Refreshing Library…" : "Library Updated")
                    .font(.system(size: statusFontSize, weight: .semibold))
                    .foregroundStyle(.white)
                Button(action: onReturn) {
                    Text("Back to \(returnTabTitle)")
                        .font(.system(size: buttonFontSize, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 28)
                        .frame(height: 56)
                        .auraDeepGlossyBlackGlass(in: Capsule(), isFocused: isButtonFocused)
                        .scaleEffect(isButtonFocused ? 1.05 : 1.0)
                        .animation(AuraMotion.quickSpring, value: isButtonFocused)
                }
                .buttonStyle(AuraButtonStyle())
                .focusEffectDisabled()
                .focused($isButtonFocused)
                .accessibilityLabel("Back to \(returnTabTitle)")
                .accessibilityHint("Returns to the \(returnTabTitle) tab")
            }
        }
        .preferredColorScheme(.dark)
    }
}

#if DEBUG
enum ScreenshotPreviewStoreFactory {
    /// Builds an isolated in-memory SwiftData container for DEBUG screenshot & UI test fixtures
    /// so preview launches never insert or mutate real persistent user watch history.
    @MainActor
    static func makeMovieDetailPreviewContainer() -> ModelContainer {
        let container = AuraTVApp.makeResilientModelContainer(inMemory: true)
        let context = container.mainContext
        let descriptor = FetchDescriptor<WatchHistory>(
            predicate: #Predicate<WatchHistory> { item in
                item.tmdbId == 37724 && item.mediaType == "movie"
            }
        )
        if (try? context.fetch(descriptor).first) == nil {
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
}

private struct MovieDetailPreviewHostView: View {
    @State private var previewContainer: ModelContainer = ScreenshotPreviewStoreFactory.makeMovieDetailPreviewContainer()

    var body: some View {
        NavigationStack {
            MovieDetailView(tmdbId: 37724)
        }
        .modelContainer(previewContainer)
        .preferredColorScheme(.dark)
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
