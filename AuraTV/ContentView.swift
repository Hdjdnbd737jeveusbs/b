import SwiftUI
import SwiftData
import os

// MARK: - Content View (Apple TV+ Centered Floating Glass Top Navigation)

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
    @State private var isTopNavFocused: Bool = false
    @State private var focusTopNavNonce: UInt = 0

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
                ZStack(alignment: .top) {
                    // Main Tab Content Zone (Prefers Initial Focus; preserves scroll & ViewModels across tab switches)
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
                    }
                    .id(selectedTab)
                    .environment(\.auraOpenSidebar, openTopNavBar)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .focusSection()
                    .prefersDefaultFocus(true, in: rootFocusScope)

                    // Centered Floating Translucent Glass Capsule Top Navigation (hidden inside Detail screens)
                    if navMemory.detailStackDepth == 0 {
                        FloatingTopNavOverlay(
                            selectedTab: $selectedTab,
                            isNavBarFocused: $isTopNavFocused,
                            focusRequestNonce: focusTopNavNonce,
                            onReturnFocusToContent: closeTopNavReturningFocus
                        )
                        .frame(maxWidth: .infinity, alignment: .top)
                        .focusSection()
                    }
                }
                .focusScope(rootFocusScope)
                .ignoresSafeArea()
            }
        }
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
            if isTopNavFocused {
                closeTopNavReturningFocus()
            } else if AuraNavigationMemory.shared.hasActiveDetail {
                _ = AuraNavigationMemory.shared.dismissTopDetail()
            } else if selectedTab == .home && AuraNavigationMemory.shared.homeScrolledPastHero() {
                AuraNavigationMemory.shared.setTopNavHidden(false)
                AuraNavigationMemory.shared.requestHomeScrollToTop()
            } else if navMemory.isTopNavHidden {
                AuraNavigationMemory.shared.setTopNavHidden(false)
                focusTopNavNonce &+= 1
            } else {
                openTopNavBar()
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

    // MARK: - Top Navigation Bar Focus Transitions

    private func openTopNavBar() {
        AuraNavigationMemory.shared.setTopNavHidden(false)
        focusTopNavNonce &+= 1
    }

    private func closeTopNavReturningFocus() {
        isTopNavFocused = false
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

// MARK: - Centered Apple TV+ Floating Glass Top Navigation Capsule

private struct FloatingTopNavOverlay: View {
    @Binding var selectedTab: ContentView.AppTab
    @Binding var isNavBarFocused: Bool
    let focusRequestNonce: UInt
    let onReturnFocusToContent: () -> Void

    @FocusState private var focusedTab: ContentView.AppTab?
    @State private var navMemory = AuraNavigationMemory.shared

    private static let focusedPillFill = Color(red: 236 / 255, green: 236 / 255, blue: 238 / 255) // #ECECEE
    private static let focusedPillInk = Color(red: 17 / 255, green: 17 / 255, blue: 17 / 255)     // #111111

    var body: some View {
        let isHiddenByScroll = navMemory.isTopNavHidden && focusedTab == nil

        HStack(spacing: 6) {
            ForEach(ContentView.AppTab.allCases, id: \.self) { tab in
                let isFocused = focusedTab == tab
                let isSelected = selectedTab == tab

                Button {
                    selectedTab = tab
                    AuraNavigationMemory.shared.setTopNavHidden(false)
                } label: {
                    HStack(spacing: 8) {
                        if tab == .search {
                            Image(systemName: tab.iconName)
                                .font(.system(size: 17, weight: .semibold))
                        }

                        Text(tab.rawValue)
                            .font(.system(size: 21, weight: isSelected || isFocused ? .semibold : .medium))
                    }
                    .foregroundStyle(
                        isFocused
                            ? Self.focusedPillInk
                            : (isSelected ? Color.white : Color.white.opacity(0.76))
                    )
                    .padding(.horizontal, 22)
                    .padding(.vertical, 10)
                    .background {
                        if isFocused {
                            Capsule().fill(Self.focusedPillFill)
                        } else if isSelected {
                            Capsule().fill(Color.white.opacity(0.18))
                        } else {
                            Capsule().fill(Color.clear)
                        }
                    }
                    .scaleEffect(isFocused ? 1.04 : 1.0)
                    .animation(AuraFocusStyle.spring, value: isFocused)
                }
                .buttonStyle(AuraButtonStyle())
                .focusEffectDisabled()
                .focused($focusedTab, equals: tab)
            }
        }
        .padding(6)
        .background {
            Capsule()
                .fill(Color.black.opacity(0.32))
                .background(.ultraThinMaterial, in: Capsule())
        }
        .overlay(
            Capsule()
                .stroke(Color.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.42), radius: 24, y: 12)
        .padding(.top, 36)
        .opacity(isHiddenByScroll ? 0.0 : 1.0)
        .offset(y: isHiddenByScroll ? -88 : 0)
        .allowsHitTesting(!isHiddenByScroll)
        .animation(.easeInOut(duration: 0.24), value: isHiddenByScroll)
        .onMoveCommand { direction in
            if direction == .down {
                focusedTab = nil
                onReturnFocusToContent()
            }
        }
        .onChange(of: focusedTab) { _, newTab in
            isNavBarFocused = (newTab != nil)
            if newTab != nil {
                AuraNavigationMemory.shared.setTopNavHidden(false)
            }
        }
        .onChange(of: focusRequestNonce) { _, _ in
            AuraNavigationMemory.shared.setTopNavHidden(false)
            DispatchQueue.main.async {
                focusedTab = selectedTab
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
        .onAppear {
            if !isReady {
                playerViewModel.configurePreviewHUD(mode: previewMode)
                isReady = true
            }
        }
    }
}
