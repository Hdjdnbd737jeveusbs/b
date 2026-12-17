import SwiftUI
import SwiftData
import os

// MARK: - Content View (Native tab navigation + Aura sidebar)

struct ContentView: View {
    private static let logger = Logger(subsystem: "com.auratv.AuraTV", category: "Navigation")

    private enum ScreenshotLaunchMode {
        case standard(AppTab)
        #if DEBUG
        case movieDetail
        case seriesDetail
        case addonSeriesDetail
        case addonMovieDetail
        case homeRecovery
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
        case "addonseriesdetail":
            return .addonSeriesDetail
        case "addonmoviedetail":
            return .addonMovieDetail
        case "homerecovery":
            return .homeRecovery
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
    @SceneStorage("auratv.selectedTabRaw") private var storedTabRaw: String = AppTab.home.rawValue
    @SceneStorage("auratv.searchQuery") private var storedSearchQuery: String = ""
    @SceneStorage("auratv.moviesCategoryRaw") private var storedMoviesCategoryRaw: String = MovieCategory.popular.rawValue
    @SceneStorage("auratv.seriesCategoryRaw") private var storedSeriesCategoryRaw: String = SeriesCategory.popular.rawValue

    @State private var selectedTab: AppTab = ContentView.initialTabFromArguments()
    @State private var libraryRefreshTask: Task<Void, Never>?
    @State private var tabFocusRestoreTask: Task<Void, Never>?
    @State private var launchMode: ScreenshotLaunchMode = ContentView.screenshotLaunchModeFromArguments()
    @State private var deepLinkDestination: DeepLinkDestination?
    @State private var searchResultDetailPresented = false
    @State private var didRestoreSceneTab: Bool = false
    @State private var didApplyDebugCatalogSeed: Bool = false

    // Persist tab ViewModels across tab switches & backgrounding so grids, lists, and selected categories stay instant
    @State private var homeViewModel = HomeViewModel()
    @State private var seriesViewModel = SeriesViewModel()
    @State private var moviesViewModel = MoviesViewModel()
    @State private var searchViewModel = SearchViewModel()
    @State private var navMemory = AuraNavigationMemory.shared
    @State private var refreshCoordinator = AuraLibraryRefreshCoordinator.shared
    @State private var catalogPrefs = AuraCatalogPreferences.shared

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
                case .addonSeriesDetail:
                    AddonSeriesDetailPreviewHostView()
                case .addonMovieDetail:
                    AddonMovieDetailPreviewHostView()
                case .homeRecovery:
                    HomeRecoveryPreviewHostView()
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
                    TabView(selection: $selectedTab) {
                        Tab(AppTab.search.rawValue, systemImage: AppTab.search.iconName, value: AppTab.search, role: .search) {
                            NavigationStack {
                                SearchView(
                                    viewModel: searchViewModel,
                                    onDetailPresentationChange: { searchResultDetailPresented = $0 }
                                )
                                .auraTabRootNavigationDestinations(tabKey: AppTab.search.rawValue, navMemory: navMemory)
                            }
                            // The native search keyboard is managed by the stack,
                            // not a focus descendant of the Search results leaf.
                            .auraSidebarChrome(tab: .search, rootIsVisible: searchChromeAtRoot)
                            .toolbarVisibility(.hidden, for: .tabBar)
                            .background(Color.black.ignoresSafeArea())
                        }

                        Tab(AppTab.home.rawValue, systemImage: AppTab.home.iconName, value: AppTab.home) {
                            NavigationStack {
                                HomeView(viewModel: homeViewModel)
                                    .auraSidebarChrome(tab: .home)
                                    .auraTabRootNavigationDestinations(tabKey: AppTab.home.rawValue, navMemory: navMemory)
                            }
                            .toolbarVisibility(.hidden, for: .tabBar)
                            .background(Color.black.ignoresSafeArea())
                        }

                        Tab(AppTab.series.rawValue, systemImage: AppTab.series.iconName, value: AppTab.series) {
                            NavigationStack {
                                SeriesView(viewModel: seriesViewModel)
                                    .auraSidebarChrome(tab: .series)
                                    .auraTabRootNavigationDestinations(tabKey: AppTab.series.rawValue, navMemory: navMemory)
                            }
                            .toolbarVisibility(.hidden, for: .tabBar)
                            .background(Color.black.ignoresSafeArea())
                        }

                        Tab(AppTab.movies.rawValue, systemImage: AppTab.movies.iconName, value: AppTab.movies) {
                            NavigationStack {
                                MoviesView(viewModel: moviesViewModel)
                                    .auraSidebarChrome(tab: .movies)
                                    .auraTabRootNavigationDestinations(tabKey: AppTab.movies.rawValue, navMemory: navMemory)
                            }
                            .toolbarVisibility(.hidden, for: .tabBar)
                            .background(Color.black.ignoresSafeArea())
                        }

                        Tab(AppTab.collections.rawValue, systemImage: AppTab.collections.iconName, value: AppTab.collections) {
                            NavigationStack {
                                CollectionsView(
                                    referenceMovies: moviesViewModel.popularMovies + homeViewModel.trendingMovies,
                                    referenceSeries: seriesViewModel.popularSeries + homeViewModel.trendingSeries
                                )
                                    .auraSidebarChrome(tab: .collections)
                                    .auraTabRootNavigationDestinations(tabKey: AppTab.collections.rawValue, navMemory: navMemory)
                            }
                            .toolbarVisibility(.hidden, for: .tabBar)
                            .background(Color.black.ignoresSafeArea())
                        }

                        Tab(AppTab.settings.rawValue, systemImage: AppTab.settings.iconName, value: AppTab.settings) {
                            SettingsView()
                                .toolbarVisibility(.hidden, for: .tabBar)
                            .background(Color.black.ignoresSafeArea())
                        }
                    }
                    .tabViewStyle(.tabBarOnly)
                    .environment(\.auraSidebarSelection, $selectedTab)
                    .background(Color.black.ignoresSafeArea())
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
            case .addonSeriesDetail: activeMode = "AddonSeriesDetail"
            case .addonMovieDetail: activeMode = "AddonMovieDetail"
            case .homeRecovery: activeMode = "HomeRecovery"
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

    private var searchChromeAtRoot: Bool {
        let tab = AppTab.search.rawValue
        let contextBelongsToSearch = (navMemory.pendingContextTabKey ?? navMemory.activeTabKey) == tab
        let addonBelongsToSearch = (navMemory.pendingAddonTabKey ?? navMemory.activeTabKey) == tab
        return !searchResultDetailPresented
            && (!contextBelongsToSearch || navMemory.pendingContextNavigation == nil)
            && (!addonBelongsToSearch || navMemory.pendingAddonNavigation == nil)
            && deepLinkDestination == nil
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

// MARK: - Aura Sidebar (native tvOS controls, app-owned geometry)

private struct AuraSidebarSelectionKey: EnvironmentKey {
    static var defaultValue: Binding<ContentView.AppTab>? { nil }
}

private struct AuraSidebarOwnsFocusKey: EnvironmentKey {
    static var defaultValue: Bool { false }
}

extension EnvironmentValues {
    var auraSidebarOwnsFocus: Bool {
        get { self[AuraSidebarOwnsFocusKey.self] }
        set { self[AuraSidebarOwnsFocusKey.self] = newValue }
    }

    fileprivate var auraSidebarSelection: Binding<ContentView.AppTab>? {
        get { self[AuraSidebarSelectionKey.self] }
        set { self[AuraSidebarSelectionKey.self] = newValue }
    }
}

extension View {
    func auraSidebarChrome(tab: ContentView.AppTab, rootIsVisible: Bool = true) -> some View {
        modifier(AuraSidebarChrome(tab: tab, rootIsVisible: rootIsVisible))
    }
}

private struct AuraSidebarChrome: ViewModifier {
    typealias Tab = ContentView.AppTab

    private enum SidebarFocus: Hashable {
        case opener
        case row(Tab)
    }

    let tab: Tab
    let rootIsVisible: Bool
    @Environment(\.auraSidebarSelection) private var selection
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var sidebarFocus: SidebarFocus?
    @State private var expanded = false
    @State private var ignoreOpenerFocus = false
    @State private var focusTask: Task<Void, Never>?
    @State private var returnAnchor: RootFocusAnchor?

    private struct RootFocusAnchor {
        let itemID: String
        let scrollID: String?
    }

    private var isCurrentRoot: Bool { rootIsVisible && selection?.wrappedValue == tab }
    // Native plain focus adds an outer focus/hit region. The slimmer label
    // leaves room for it without lowering the 60-point row height.
    private static let panelWidth: CGFloat = 280
    private static let rowHeight: CGFloat = 60

    func body(content: Content) -> some View {
        content
            .environment(\.auraSidebarOwnsFocus, isCurrentRoot && (expanded || sidebarFocus != nil))
            .overlay(alignment: .topLeading) {
                if isCurrentRoot {
                    Group {
                        if expanded {
                            expandedRows
                        } else {
                            collapsedEntry
                        }
                    }
                    .padding(.leading, 32)
                    .padding(.top, 34)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .ignoresSafeArea(.container)
                }
            }
            // Most tabs attach this inside the root navigation destination.
            // Search attaches to its stack so the native keyboard has this
            // responder as an ancestor, but disables it for pushed details.
            // Native child commands retain their normal precedence.
            .onExitCommand(perform: isCurrentRoot ? handleRootBack : nil)
            .onChange(of: sidebarFocus) { old, new in
                guard isCurrentRoot else { return }
                if new == .opener && !expanded && !ignoreOpenerFocus {
                    open()
                } else if case .row = old, new == nil, expanded {
                    // Geometric focus can also move out without a directional command.
                    focusTask?.cancel()
                    focusTask = Task { @MainActor in
                        await Task.yield()
                        guard !Task.isCancelled, sidebarFocus == nil, expanded else { return }
                        close(restoreFocus: true)
                    }
                }
            }
            .onChange(of: rootIsVisible) { _, visible in
                if !visible { resetChrome() }
            }
            .onDisappear(perform: resetChrome)
    }

    private func resetChrome() {
        focusTask?.cancel()
        expanded = false
        sidebarFocus = nil
        ignoreOpenerFocus = false
        returnAnchor = nil
    }

    private var collapsedEntry: some View {
        // A narrow leading focus section lets Left from the first card reach
        // its real top button without consuming Left inside a row of cards.
        VStack(alignment: .leading, spacing: 0) {
            Button(action: open) {
                HStack(spacing: 9) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .semibold))
                    Label(tab.rawValue, systemImage: tab.iconName)
                        .font(.system(size: 21, weight: .semibold))
                        .labelStyle(.titleAndIcon)
                }
                .padding(.horizontal, 13)
                .frame(minHeight: 46)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .fixedSize(horizontal: true, vertical: false)
            .focused($sidebarFocus, equals: .opener)
            .accessibilityLabel("Open sidebar")
            .accessibilityValue(tab.rawValue)
            .accessibilityIdentifier("aura-sidebar-open")
            .onMoveCommand { direction in
                switch direction {
                case .left, .up:
                    open()
                case .right, .down:
                    close(restoreFocus: true)
                @unknown default:
                    break
                }
            }

            Spacer(minLength: 0)
        }
        .frame(width: 42, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .focusSection()
    }

    private var expandedRows: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Tab.allCases, id: \.self) { destination in
                Button {
                    activate(destination)
                } label: {
                    HStack(spacing: 16) {
                        Image(systemName: destination.iconName)
                            .font(.system(size: 24, weight: .medium))
                            .frame(width: 32)
                            .accessibilityHidden(true)
                        Text(destination.rawValue)
                            .font(.system(size: 27, weight: .medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 15)
                    .frame(maxWidth: .infinity, minHeight: Self.rowHeight, alignment: .leading)
                    .contentShape(RoundedRectangle(cornerRadius: 14))
                    .background {
                        if destination == tab && sidebarFocus != .row(destination) {
                            RoundedRectangle(cornerRadius: 14)
                                .fill(.white.opacity(0.10))
                        }
                    }
                }
                .buttonStyle(.plain)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .focused($sidebarFocus, equals: .row(destination))
                .accessibilityLabel(destination.rawValue)
                .accessibilityAddTraits(destination == tab ? .isSelected : [])
                .accessibilityIdentifier("aura-sidebar-row-\(destination.rawValue.lowercased())")
            }
        }
        .padding(12)
        .frame(width: Self.panelWidth)
        .background {
            let silhouette = RoundedRectangle(cornerRadius: 22)
            if reduceTransparency {
                silhouette.fill(.black)
            } else {
                silhouette.fill(.regularMaterial)
                    .overlay { silhouette.fill(.black.opacity(0.36)) }
            }
        }
        .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.12), lineWidth: 1) }
        .focusSection()
        .defaultFocus($sidebarFocus, .row(tab), priority: .userInitiated)
        .onMoveCommand { direction in
            // Up and Down are owned by the tvOS focus engine. A second
            // programmatic move here makes a single press skip a row.
            if direction == .right {
                close(restoreFocus: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("aura-sidebar-panel")
    }

    private func handleRootBack() {
        expanded ? close(restoreFocus: true) : open()
    }

    private func open() {
        guard isCurrentRoot, !expanded else { return }
        focusTask?.cancel()
        let memory = AuraNavigationMemory.shared
        returnAnchor = memory.lastFocusedId(for: tab.rawValue).map {
            RootFocusAnchor(itemID: $0, scrollID: memory.lastScrollId(for: tab.rawValue))
        }
        ignoreOpenerFocus = false
        expanded = true
        sidebarFocus = .row(tab)
    }

    private func activate(_ destination: Tab) {
        guard let selection else { return }
        if destination == tab {
            close(restoreFocus: true)
        } else {
            // Let TabView retain its own stack and the shared tab-restore pipeline
            // handle the new selection. Focus movement alone doesn't change tabs.
            if let returnAnchor {
                AuraNavigationMemory.shared.recordFocus(
                    tab: tab.rawValue, itemId: returnAnchor.itemID,
                    scrollId: returnAnchor.scrollID, force: true
                )
            }
            selection.wrappedValue = destination
            close(restoreFocus: false)
        }
    }

    private func close(restoreFocus: Bool) {
        let savedAnchor = returnAnchor
        returnAnchor = nil
        ignoreOpenerFocus = true
        expanded = false
        sidebarFocus = nil
        focusTask?.cancel()
        guard restoreFocus else { return }
        focusTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled, isCurrentRoot, !expanded else { return }
            let memory = AuraNavigationMemory.shared
            if let savedAnchor {
                // A native move can momentarily land on the full-bleed hero.
                // Restore the original card, not that transient focus update.
                memory.requestProgrammaticFocus(
                    tab: tab.rawValue, itemId: savedAnchor.itemID, scrollId: savedAnchor.scrollID
                )
            } else {
                memory.requestRestoreFocus(for: tab.rawValue)
            }
            await Task.yield()
            guard !Task.isCancelled, !expanded else { return }
            if sidebarFocus != .opener { ignoreOpenerFocus = false }
        }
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

private struct HomeRecoveryPreviewHostView: View {
    @State private var previewContainer: ModelContainer = ScreenshotPreviewStoreFactory.makeSeriesDetailPreviewContainer()
    @State private var homeViewModel = HomeViewModel(hydrateFromDiskSnapshot: false)

    var body: some View {
        HomeView(viewModel: homeViewModel, loadOverride: { force in
            if force {
                homeViewModel.applyDebugCatalogPreviewIfEmpty(context: previewContainer.mainContext)
            } else {
                homeViewModel.error = "Fixture catalog load failed"
            }
        })
        .modelContainer(previewContainer)
        .preferredColorScheme(.dark)
    }
}

private struct AddonMovieDetailPreviewHostView: View {
    @State private var previewContainer = ScreenshotPreviewStoreFactory.makeSeriesDetailPreviewContainer()

    var body: some View {
        CatalogItemDestinationView(
            item: StremioMetaPreview(
                id: "custom:movie-cast", type: "movie", name: "Add-on Movie Fixture", title: nil,
                poster: nil, posterShape: nil, background: nil, logo: nil,
                description: "This movie is identified by the catalog add-on.",
                releaseInfo: "2026", imdbRating: "7.8", genres: ["Drama"], year: nil
            ),
            addonMetadataLoader: { type, id in
                guard type == "movie", id == "custom:movie-cast",
                      !ProcessInfo.processInfo.arguments.contains("-previewAddonEmpty") else { return nil }
                // Ensure production updates an already visible detail with delayed provider data.
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return nil }
                let fixture = """
                {"id":"custom:movie-cast","type":"movie","name":"Add-on Movie Fixture","cast":[" Sample Performer ","Sample Performer","Second Performer"]}
                """
                guard let meta = try? JSONDecoder().decode(StremioMeta.self, from: Data(fixture.utf8)) else { return nil }
                return ("Test Add-on", meta)
            }
        )
        .modelContainer(previewContainer)
        .preferredColorScheme(.dark)
    }
}

private struct AddonSeriesDetailPreviewHostView: View {
    @State private var previewContainer: ModelContainer = {
        let container = ScreenshotPreviewStoreFactory.makeSeriesDetailPreviewContainer()
        if ProcessInfo.processInfo.arguments.contains("-previewAddonResume") {
            container.mainContext.insert(WatchHistory(
                tmdbId: AuraAddonSeriesIdentity.localID(for: "tt99999999"), mediaType: "series",
                title: "Addon Series Fixture", currentTime: 720, totalDuration: 3000,
                seasonNumber: 2, episodeNumber: 3
            ))
            try? container.mainContext.save()
        }
        return container
    }()

    var body: some View {
        CatalogItemDestinationView(
            item: StremioMetaPreview(
                id: "tt99999999", type: "series", name: "Addon Series Fixture", title: nil,
                poster: nil, posterShape: nil,
                background: "https://image.tmdb.org/t/p/w1280/tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg",
                logo: nil, description: "A series opened from an installed add-on.",
                releaseInfo: "2025", imdbRating: nil, genres: nil, year: nil
            ),
            addonMetadataLoader: { _, _ in
                if ProcessInfo.processInfo.arguments.contains("-previewAddonEmpty") { return nil }
                let fixture = """
                {"id":"tt99999999","type":"series","name":"Addon Series Fixture","genres":["Drama","Mystery"],"imdbRating":"8.1","videos":[
                  {"id":"tt99999999:1:1","season":1,"episode":1,"title":"First Episode","thumbnail":"https://image.tmdb.org/t/p/w780/tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg"},
                  {"id":"tt99999999:2:3","season":2,"episode":3,"title":"Third Episode"},
                  {"id":"custom-episode-four","season":2,"episode":4,"title":"Fourth Episode"}
                ]}
                """
                guard let meta = try? JSONDecoder().decode(StremioMeta.self, from: Data(fixture.utf8)) else { return nil }
                return ("Cinemeta", meta)
            },
            addonStreamLoader: { type, id in
                throw NSError(
                    domain: "AddonSeriesPreview", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Requested \(type)/\(id)"]
                )
            }
        )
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
