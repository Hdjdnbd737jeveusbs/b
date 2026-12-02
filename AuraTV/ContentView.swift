import SwiftUI
import SwiftData
import os

// MARK: - Content View (Native Glass Sidebar Navigation)

struct ContentView: View {
    private static let logger = Logger(subsystem: "com.auratv.AuraTV", category: "Navigation")

    private enum ScreenshotLaunchMode {
        case standard(AppTab)
        case movieDetail
        case playerHUD
        case subtitlesMenu
        case subtitleSync
        case playbackLoading
        case changeArtwork
    }

    /// Reads `-screenshotTab <name>` from launch arguments (or NSArgumentDomain)
    /// so CI screenshot automation can open directly onto any tab or preview screen.
    private static func screenshotLaunchModeFromArguments() -> ScreenshotLaunchMode {
        let args = ProcessInfo.processInfo.arguments
        let rawArg: String?
        if let idx = args.firstIndex(of: "-screenshotTab"), args.indices.contains(idx + 1) {
            rawArg = args[idx + 1]
        } else {
            rawArg = UserDefaults.standard.string(forKey: "screenshotTab")
        }

        guard let value = rawArg?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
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
        default:
            if let tab = AppTab.allCases.first(where: { $0.rawValue.lowercased() == value.lowercased() }) {
                return .standard(tab)
            }
            return .standard(.home)
        }
    }

    private static func initialTabFromArguments() -> AppTab {
        if case .standard(let tab) = screenshotLaunchModeFromArguments() {
            return tab
        }
        return .home
    }

    @State private var selectedTab: AppTab = ContentView.initialTabFromArguments()
    @State private var launchMode: ScreenshotLaunchMode = ContentView.screenshotLaunchModeFromArguments()
    @State private var deepLinkDestination: DeepLinkDestination?
    @State private var isSidebarExpanded: Bool = false

    // Persist tab ViewModels across tab switches so grids, lists, and selected categories stay instant
    @State private var homeViewModel = HomeViewModel()
    @State private var seriesViewModel = SeriesViewModel()
    @State private var moviesViewModel = MoviesViewModel()
    @State private var searchViewModel = SearchViewModel()
    @State private var navMemory = AuraNavigationMemory.shared

    @Namespace private var rootFocusScope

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
        Group {
            switch launchMode {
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
            case .standard:
                ZStack(alignment: .topLeading) {
                    // Main Tab Content Zone (Prefers Initial Focus; preserves scroll & ViewModels across sidebar opens)
                    NavigationStack {
                        activeTabRootView
                            .navigationDestination(item: Binding(
                                get: { navMemory.pendingContextNavigation },
                                set: { navMemory.pendingContextNavigation = $0 }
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
                                get: { navMemory.pendingAddonNavigation },
                                set: { navMemory.pendingAddonNavigation = $0 }
                            )) { addonItem in
                                CatalogItemDestinationView(item: addonItem)
                            }
                    }
                    .id(selectedTab)
                    .environment(\.auraOpenSidebar, openSidebar)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .focusSection()
                    .prefersDefaultFocus(true, in: rootFocusScope)

                    // Isolated Floating Rounded Left Sidebar (hidden inside pushed Detail screens so Up/Left never traps Detail focus)
                    if navMemory.detailStackDepth == 0 {
                        FloatingSidebarOverlay(
                            selectedTab: $selectedTab,
                            isSidebarExpanded: $isSidebarExpanded,
                            onOpenSidebar: openSidebar,
                            onCloseReturningFocus: closeSidebarReturningFocus
                        )
                        .frame(maxHeight: .infinity, alignment: .topLeading)
                        .focusSection()
                    }
                }
                .focusScope(rootFocusScope)
                .ignoresSafeArea()
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            launchMode = Self.screenshotLaunchModeFromArguments()
            if case .standard(let requested) = launchMode, selectedTab != requested {
                selectedTab = requested
            }
            AuraNavigationMemory.shared.activeTabKey = selectedTab.rawValue
            let activeMode: String
            switch launchMode {
            case .movieDetail: activeMode = "MovieDetail"
            case .playerHUD: activeMode = "PlayerHUD"
            case .subtitlesMenu: activeMode = "SubtitlesMenu"
            case .subtitleSync: activeMode = "SubtitleSync"
            case .playbackLoading: activeMode = "PlaybackLoading"
            case .changeArtwork: activeMode = "ChangeArtwork"
            case .standard(let tab): activeMode = tab.rawValue
            }
            Self.logger.notice("ContentView active tab: \(activeMode, privacy: .public)")
            print("[AuraTV] ContentView active tab: \(activeMode)")
        }
        .onChange(of: selectedTab) { _, newTab in
            AuraNavigationMemory.shared.activeTabKey = newTab.rawValue
            AuraNavigationMemory.shared.setTopNavHidden(false)
            if newTab != .home {
                AppThemeCoordinator.shared.clearHomePreview()
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 60_000_000)
                AuraNavigationMemory.shared.requestRestoreFocus(for: newTab.rawValue)
            }
        }
        .onExitCommand {
            if isSidebarExpanded {
                closeSidebarReturningFocus()
            } else if AuraNavigationMemory.shared.hasActiveDetail {
                _ = AuraNavigationMemory.shared.dismissTopDetail()
            } else if selectedTab == .home && AuraNavigationMemory.shared.homeScrolledPastHero() {
                AuraNavigationMemory.shared.requestHomeScrollToTop()
            } else {
                openSidebar()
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
        }
    }

    // MARK: - Sidebar Focus Transitions

    private func openSidebar() {
        guard !isSidebarExpanded else { return }
        withAnimation(AuraFocusStyle.overlaySpring) {
            isSidebarExpanded = true
        }
    }

    private func closeSidebarReturningFocus() {
        withAnimation(AuraFocusStyle.overlaySpring) {
            isSidebarExpanded = false
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 40_000_000)
            AuraNavigationMemory.shared.requestRestoreFocus(for: selectedTab.rawValue)
        }
    }

    // MARK: - Active Tab View

    @ViewBuilder
    private var activeTabRootView: some View {
        switch selectedTab {
        case .search: SearchView(viewModel: searchViewModel)
        case .home: HomeView(viewModel: homeViewModel)
        case .series: SeriesView(viewModel: seriesViewModel)
        case .movies: MoviesView(viewModel: moviesViewModel)
        case .collections: CollectionsView()
        case .settings: SettingsView()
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

// MARK: - Isolated Floating Sidebar Overlay (350pt Expanded Card / Top-Left Collapsed Trigger)

private struct FloatingSidebarOverlay: View {
    @Binding var selectedTab: ContentView.AppTab
    @Binding var isSidebarExpanded: Bool
    let onOpenSidebar: () -> Void
    let onCloseReturningFocus: () -> Void

    @FocusState private var isCollapsedPillFocused: Bool
    @FocusState private var focusedSidebarTab: ContentView.AppTab?
    @State private var navMemory = AuraNavigationMemory.shared

    private static let sidebarFill = Color(red: 0.04, green: 0.04, blue: 0.043).opacity(0.90)
    private static let focusedRowFill = Color(red: 236 / 255, green: 236 / 255, blue: 238 / 255) // #ECECEE
    private static let focusedRowInk = Color(red: 17 / 255, green: 17 / 255, blue: 17 / 255)  // #111111

    var body: some View {
        Group {
            if isSidebarExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(ContentView.AppTab.allCases, id: \.self) { tab in
                        let isFocused = focusedSidebarTab == tab

                        Button {
                            selectedTab = tab
                            isCollapsedPillFocused = false
                            focusedSidebarTab = nil
                            withAnimation(AuraFocusStyle.overlaySpring) {
                                isSidebarExpanded = false
                            }
                        } label: {
                            HStack(spacing: 18) {
                                Image(systemName: tab.iconName)
                                    .font(.system(size: 26, weight: isFocused ? .semibold : .medium))
                                    .frame(width: 32)

                                Text(tab.rawValue)
                                    .font(.system(size: 26, weight: isFocused ? .semibold : .medium))

                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(isFocused ? Self.focusedRowInk : Color.white.opacity(0.75))
                            .padding(.horizontal, 18)
                            .frame(maxWidth: .infinity, minHeight: 68, maxHeight: 68, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(isFocused ? Self.focusedRowFill : Color.clear)
                            )
                        }
                        .buttonStyle(AuraButtonStyle())
                        .focusEffectDisabled()
                        .focused($focusedSidebarTab, equals: tab)
                    }
                }
                .padding(16)
                .frame(width: 350)
                .background {
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .fill(.regularMaterial)
                        .environment(\.colorScheme, .dark)
                        .overlay(
                            RoundedRectangle(cornerRadius: 30, style: .continuous)
                                .fill(Self.sidebarFill)
                        )
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .stroke(Color.white.opacity(0.14), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.55), radius: 24, y: 12)
                .padding(.top, 40)
                .padding(.leading, 44)
                .focusSection()
                .onMoveCommand { direction in
                    if direction == .right {
                        focusedSidebarTab = nil
                        isCollapsedPillFocused = false
                        onCloseReturningFocus()
                    }
                }
                .onExitCommand {
                    focusedSidebarTab = nil
                    isCollapsedPillFocused = false
                    onCloseReturningFocus()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topLeading)))
                .onAppear {
                    DispatchQueue.main.async {
                        focusedSidebarTab = selectedTab
                    }
                }
                .onChange(of: focusedSidebarTab) { oldTab, newTab in
                    if oldTab != nil && newTab == nil && isSidebarExpanded {
                        onCloseReturningFocus()
                    }
                }
            } else if selectedTab != .settings {
                let isHiddenByScroll = navMemory.isTopNavHidden && !isCollapsedPillFocused

                Button {
                    if !AuraNavigationMemory.shared.dismissTopDetail() {
                        onOpenSidebar()
                    }
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(isCollapsedPillFocused ? Color.black.opacity(0.16) : Color(white: 0.28))
                                .frame(width: 34, height: 34)

                            Image(systemName: selectedTab.iconName)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(isCollapsedPillFocused ? Color.black : Color.white)
                        }

                        Text(selectedTab.rawValue)
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(isCollapsedPillFocused ? Color.black : Color.white)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background {
                        Capsule()
                            .fill(isCollapsedPillFocused ? AnyShapeStyle(Color.white) : AnyShapeStyle(.ultraThinMaterial))
                            .environment(\.colorScheme, .dark)
                            .overlay {
                                if !isCollapsedPillFocused {
                                    Capsule().fill(Color.black.opacity(0.50))
                                }
                            }
                            .navigationDestination(item: Binding(
                                get: { navMemory.pendingAddonNavigation },
                                set: { navMemory.pendingAddonNavigation = $0 }
                            )) { addonItem in
                                CatalogItemDestinationView(item: addonItem)
                            }
                    }
                    .overlay(
                        Capsule()
                            .stroke(Color.white.opacity(isCollapsedPillFocused ? 1.0 : 0.14), lineWidth: isCollapsedPillFocused ? 1.8 : 1)
                    )
                    .scaleEffect(isCollapsedPillFocused ? 1.04 : 1.0)
                    .animation(AuraMotion.quickSpring, value: isCollapsedPillFocused)
                }
                .buttonStyle(AuraButtonStyle())
                .focusEffectDisabled()
                .focused($isCollapsedPillFocused)
                .auraLeftEdgeSidebarTrigger()
                .padding(.top, 40)
                .padding(.leading, 48)
                .opacity(isHiddenByScroll ? 0.0 : 1.0)
                .offset(y: isHiddenByScroll ? -28 : 0)
                .allowsHitTesting(!isHiddenByScroll)
                .animation(.easeInOut(duration: 0.24), value: isHiddenByScroll)
            }
        }
    }
}

private struct MovieDetailPreviewHostView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var seeded = false

    var body: some View {
        NavigationStack {
            if seeded {
                MovieDetailView(tmdbId: 37724)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            if !seeded {
                let descriptor = FetchDescriptor<WatchHistory>(
                    predicate: #Predicate<WatchHistory> { item in
                        item.tmdbId == 37724 && item.mediaType == "movie"
                    }
                )
                if (try? modelContext.fetch(descriptor).first) == nil {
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
                    modelContext.insert(demoProgress)
                    try? modelContext.save()
                }
                seeded = true
            }
        }
    }
}

private struct PlayerPreviewHostView: View {
    let previewMode: PlayerViewModel.PreviewScreenMode
    @State private var playerViewModel = PlayerViewModel()
    @State private var isReady = false

    var body: some View {
        ZStack {
            Color.auraBackground.ignoresSafeArea()
            if isReady {
                PlayerView(viewModel: playerViewModel)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            if !isReady {
                playerViewModel.configurePreviewHUD(mode: previewMode)
                isReady = true
            }
        }
    }
}
