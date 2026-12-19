import SwiftUI
import SwiftData

// MARK: - Settings Categories (Approved 9-Category Hierarchy)

enum SettingsCategory: String, CaseIterable, Identifiable, Hashable, Sendable {
    case playback = "Playback"
    case subtitles = "Subtitles"
    case skipIntroCredits = "Skip Intro & Credits"
    case appearance = "Appearance"
    case library = "Library"
    case serversAccounts = "Servers & Accounts"
    case trakt = "Trakt"
    case artworkMetadata = "Artwork & Metadata"
    case about = "About"

    var id: String { rawValue }

    var accessibilitySlug: String {
        switch self {
        case .playback: return "playback"
        case .subtitles: return "subtitles"
        case .skipIntroCredits: return "skip-intro-credits"
        case .appearance: return "appearance"
        case .library: return "library"
        case .serversAccounts: return "servers-accounts"
        case .trakt: return "trakt"
        case .artworkMetadata: return "artwork-metadata"
        case .about: return "about"
        }
    }

    var iconName: String {
        switch self {
        case .playback: return "play.rectangle"
        case .subtitles: return "captions.bubble"
        case .skipIntroCredits: return "forward.end"
        case .appearance: return "circle.lefthalf.filled"
        case .library: return "books.vertical"
        case .serversAccounts: return "list.bullet.rectangle"
        case .trakt: return "checkmark.circle"
        case .artworkMetadata: return "photo.on.rectangle"
        case .about: return "info.circle"
        }
    }

    var summarySubtitle: String {
        switch self {
        case .playback:
            return "How titles start, what plays next, and which player and audio Aura uses."
        case .subtitles:
            return "Languages, Mini LED-safe look of the text, custom fonts, and online subtitles."
        case .skipIntroCredits:
            return "What happens at intros, recaps, and end credits during playback."
        case .appearance:
            return "Interface language, Home layout, catalog views, and spoiler protection."
        case .library:
            return "Library refresh, JSON addons, backup & restore, cache, and watch history."
        case .serversAccounts:
            return "Phone QR onboarding, addon validation, TMDB, MDBList, and subtitle keys."
        case .trakt:
            return "Trakt profile preferences, scrobbling setting, and backup compatibility."
        case .artworkMetadata:
            return "Transparent title logos, artwork language preferences, and subtitle auto-sync."
        case .about:
            return "AuraTV build details, video engine, and platform specifications."
        }
    }
}

// MARK: - Testable Single-Focus-Highlight Policy (Eliminates Dual White Highlight Defect)

enum AuraSettingsRowVisualState: Equatable, Sendable {
    case focused          // Prominent white capsule highlight — at most ONE control on screen
    case selectedInactive // Subtle neutral dark tint + indicator without competing white fill
    case idle             // Clean transparent row with muted label
}

enum AuraSettingsHighlightPolicy {
    static func visualState(
        for category: SettingsCategory,
        selectedCategory: SettingsCategory,
        focusedCategory: SettingsCategory?
    ) -> AuraSettingsRowVisualState {
        if focusedCategory == category {
            return .focused
        }
        if selectedCategory == category {
            return .selectedInactive
        }
        return .idle
    }

    static func prominentWhiteCount(
        selectedCategory: SettingsCategory,
        focusedCategory: SettingsCategory?
    ) -> Int {
        SettingsCategory.allCases.filter {
            visualState(for: $0, selectedCategory: selectedCategory, focusedCategory: focusedCategory) == .focused
        }.count
    }
}

// MARK: - Settings Navigation Routes & Unified Focus Target

private enum SettingsRoute: Hashable {
    case fullCategory(SettingsCategory)
    case subtitleStyle
    case subtitleSize
    case customFonts
    case firstLanguage
    case secondLanguage
    case homeLayout
    case backupRestore
}

private enum SettingsFocusTarget: Hashable {
    case category(SettingsCategory)
    case tile(String)
    case openAll(SettingsCategory)
}

private struct SettingsSummaryTileItem: Identifiable {
    let id: String
    let accessibilityId: String
    let label: String
    let value: String
    let isInteractive: Bool
    let action: () -> Void
}

// MARK: - Native Two-Column tvOS Settings View

struct SettingsView: View {
    static let focusMemoryTabKey: String = "Settings"

    static func categoryFocusID(for category: SettingsCategory) -> String {
        "settings_cat_\(category.rawValue)"
    }

    static func category(forFocusID focusID: String?) -> SettingsCategory? {
        guard let focusID else { return nil }
        return SettingsCategory.allCases.first { categoryFocusID(for: $0) == focusID }
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.auraExpandSidebarAction) private var expandSidebarAction
    @Query private var artworkOverrides: [CustomArtwork]
    @Query(sort: \WatchHistory.lastWatched, order: .reverse) private var recentHistory: [WatchHistory]

    @State private var viewModel = SettingsViewModel()
    @SceneStorage("auratv.settingsCategoryRaw") private var storedCategoryRaw: String = SettingsCategory.playback.rawValue
    @State private var selectedCategory: SettingsCategory = .playback
    @State private var navigationPath: [SettingsRoute] = []
    @State private var lastFocusedRootTarget: SettingsFocusTarget?
    @State private var didInitializeState: Bool = false

    @State private var navMemory = AuraNavigationMemory.shared
    @State private var showSavedAlert: Bool = false
    @State private var showPhoneQRSetup: Bool = false
    @State private var layoutStore = HomeCatalogLayoutStore.shared
    @State private var cacheService = CacheMaintenanceService.shared
    @State private var refreshCoordinator = AuraLibraryRefreshCoordinator.shared
    @State private var catalogPrefs = AuraCatalogPreferences.shared
    @State private var themeCoordinator = AppThemeCoordinator.shared

    // Native Confirmation Dialogs
    @State private var showClearCacheConfirmation: Bool = false
    @State private var showClearHistoryConfirmation: Bool = false
    @State private var showClearWatchlistConfirmation: Bool = false
    @State private var showRestoreArtworkConfirmation: Bool = false
    @State private var pendingAddonRemoval: InstalledJSONAddon? = nil

    @FocusState private var focusTarget: SettingsFocusTarget?

    private var focusedCategoryInSidebar: SettingsCategory? {
        if case .category(let cat) = focusTarget {
            return cat
        }
        return nil
    }

    private var contextualBackdropURL: URL? {
        if let active = themeCoordinator.focusedBackdropURL {
            return active
        }
        if let historyPath = recentHistory.first(where: { !($0.backdropPath?.isEmpty ?? true) })?.backdropPath {
            return AuraArtworkURLBuilder.primaryURL(path: historyPath, role: .settingsBackdrop)
        }
        return nil
    }

    private var artworkHarmony: AuraArtworkColorHarmony {
        AuraArtworkColorHarmony.resolve(
            from: themeCoordinator.focusedGlowColor == .clear ? nil : themeCoordinator.focusedGlowColor,
            reduceTransparency: reduceTransparency
        )
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ZStack {
                AuraColorSystem.charcoalCanvas.ignoresSafeArea()

                twoColumnRootLayout
                    .auraSidebarRootTriggers { trigger in
                        expandSidebarAction?(trigger)
                    }
            }
            .navigationDestination(for: SettingsRoute.self) { route in
                destinationView(for: route)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            initializeCategoryAndFocusIfNeeded()
        }
        .task {
            viewModel.loadSettings(context: modelContext)
            await cacheService.refreshCacheSize()
        }
        .onChange(of: selectedCategory) { _, newCat in
            storedCategoryRaw = newCat.rawValue
            if newCat == .library {
                cacheService.clearStatusMessage()
                Task {
                    await cacheService.refreshCacheSize()
                }
            }
        }
        .onChange(of: focusTarget) { _, newTarget in
            if let newTarget, navigationPath.isEmpty {
                lastFocusedRootTarget = newTarget
                if case .category(let cat) = newTarget {
                    AuraNavigationMemory.shared.recordFocus(
                        tab: Self.focusMemoryTabKey,
                        itemId: Self.categoryFocusID(for: cat)
                    )
                }
            }
        }
        .onChange(of: navigationPath.count) { oldCount, newCount in
            AuraNavigationMemory.shared.hasActiveNestedSettings = newCount > 0
            if oldCount > 0 && newCount == 0 {
                let targetToRestore = lastFocusedRootTarget ?? .category(selectedCategory)
                Task { @MainActor in
                    await Task.yield()
                    focusTarget = targetToRestore
                }
            }
        }
        .onChange(of: navMemory.restoreTick(for: Self.focusMemoryTabKey)) { _, _ in
            if navigationPath.isEmpty {
                let target = lastFocusedRootTarget ?? .category(selectedCategory)
                Task { @MainActor in
                    await Task.yield()
                    focusTarget = target
                }
            }
        }
        .alert("Settings Saved", isPresented: $showSavedAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("All preferences and manifest settings have been saved.")
        }
        .confirmationDialog("Clear Cache?", isPresented: $showClearCacheConfirmation, titleVisibility: .visible) {
            Button("Clear Cache (\(cacheService.formattedSize))", role: .destructive) {
                Task {
                    await cacheService.clearAllCaches()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Clears cached artwork, HTTP responses, subtitles, MDBList cache, and temporary player segments. Watch history, addons, and custom fonts are kept.")
        }
        .confirmationDialog("Clear Watch History?", isPresented: $showClearHistoryConfirmation, titleVisibility: .visible) {
            Button("Clear Watch History", role: .destructive) {
                viewModel.clearWatchHistory(context: modelContext)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes all Continue Watching items and playback progress from this Apple TV.")
        }
        .confirmationDialog("Clear Watchlist?", isPresented: $showClearWatchlistConfirmation, titleVisibility: .visible) {
            Button("Clear Watchlist", role: .destructive) {
                viewModel.clearWatchlist(context: modelContext)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes all saved movies and series from Collections.")
        }
        .confirmationDialog("Restore Default Artwork?", isPresented: $showRestoreArtworkConfirmation, titleVisibility: .visible) {
            Button("Restore All Default Artwork", role: .destructive) {
                viewModel.clearCustomArtwork(context: modelContext)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes custom posters, backdrops, and clear logos for \(artworkOverrides.count) titles.")
        }
        .confirmationDialog(
            "Remove Addon?",
            isPresented: Binding(
                get: { pendingAddonRemoval != nil },
                set: { if !$0 { pendingAddonRemoval = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingAddonRemoval
        ) { addon in
            Button("Remove \(addon.name)", role: .destructive) {
                viewModel.removeJSONAddon(addon, context: modelContext)
                pendingAddonRemoval = nil
            }
            Button("Cancel", role: .cancel) {
                pendingAddonRemoval = nil
            }
        } message: { addon in
            Text("Removes \(addon.name) from installed catalogs and stream providers.")
        }
        .sheet(isPresented: $showPhoneQRSetup) {
            PhoneQRSetupView(settingsViewModel: viewModel) {
                viewModel.loadSettings(context: modelContext)
            }
            .presentationBackground(AuraColorSystem.charcoalCanvas)
            .preferredColorScheme(.dark)
        }
        .onDisappear {
            AuraNavigationMemory.shared.hasActiveNestedSettings = false
            viewModel.saveSettings(context: modelContext)
        }
    }

    // MARK: - Two-Column Approved Reference Layout

    private var twoColumnRootLayout: some View {
        HStack(alignment: .top, spacing: 52) {
            leftCategoryColumn
                .frame(width: 520, alignment: .topLeading)
                .focusSection()

            rightContextPanel
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .focusSection()
        }
        .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
        .padding(.top, 104)
        .padding(.bottom, 50)
        .defaultFocus($focusTarget, .category(selectedCategory))
    }

    private var leftCategoryColumn: some View {
        VStack(alignment: .leading, spacing: 26) {
            Text("Settings")
                .font(.system(size: 52, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.leading, 20)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(SettingsCategory.allCases) { category in
                        let rowState = AuraSettingsHighlightPolicy.visualState(
                            for: category,
                            selectedCategory: selectedCategory,
                            focusedCategory: focusedCategoryInSidebar
                        )

                        SettingsCategoryRowButton(
                            category: category,
                            visualState: rowState,
                            isSelected: selectedCategory == category,
                            reduceTransparency: reduceTransparency
                        ) {
                            // Explicit activation switches category cleanly (focus movement alone never switches it)
                            if selectedCategory != category {
                                selectedCategory = category
                            }
                        }
                        .equatable()
                        .focused($focusTarget, equals: .category(category))
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 10)
            }
            .scrollClipDisabled()
        }
    }

    private var rightContextPanel: some View {
        let tiles = summaryTiles(for: selectedCategory)
        let harmony = artworkHarmony
        let panelShape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        let cardSurface = reduceTransparency
            ? AuraColorSystem.reducedTransparencySurface
            : AuraColorSystem.elevatedSurface
        let gridColumns = [
            GridItem(.flexible(), spacing: 20),
            GridItem(.flexible(), spacing: 20)
        ]

        return ZStack(alignment: .top) {
            Group {
                if reduceTransparency {
                    panelShape
                        .fill(cardSurface)
                        .overlay(
                            panelShape.strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                        )
                } else {
                    ZStack {
                        panelShape
                            .fill(cardSurface.opacity(0.92))
                            .glassEffect(.regular, in: panelShape)

                        panelShape
                            .fill(harmony.deepCanvas.opacity(0.45))
                    }
                    .overlay(
                        panelShape.strokeBorder(harmony.borderTint.opacity(0.18), lineWidth: 1)
                    )
                }
            }
            .allowsHitTesting(false)

            // Upper cinematic artwork band fading cleanly into the harmonized dark panel surface
            rightPanelHeaderArtwork(cardSurface: cardSurface, harmony: harmony)
                .frame(height: 336)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 30,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 30,
                        style: .continuous
                    )
                )
                .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 24) {
                Spacer(minLength: 132)

                // Category icon badge + title + description (keyed per category to prevent text ghosting/overlap)
                VStack(alignment: .leading, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(reduceTransparency ? Color(white: 0.20) : harmony.cardTint.opacity(0.55))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(harmony.borderTint.opacity(0.28), lineWidth: 1)
                            )
                        Image(systemName: selectedCategory.iconName)
                            .font(.system(size: 26, weight: .medium))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 64, height: 64)

                    Text(selectedCategory.rawValue)
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .accessibilityIdentifier("settings-detail-title")

                    Text(selectedCategory.summarySubtitle)
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(AuraColorSystem.metadataGray)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("settings-detail-subtitle")
                }
                .id(selectedCategory)

                // Compact 2-column summary & quick-control cards (zero text overlap or clipping)
                LazyVGrid(columns: gridColumns, spacing: 20) {
                    ForEach(tiles) { tile in
                        SettingsSummaryTileButton(
                            tile: tile,
                            isFocused: focusTarget == .tile(tile.id),
                            harmony: harmony,
                            reduceTransparency: reduceTransparency
                        )
                        .focused($focusTarget, equals: .tile(tile.id))
                    }
                }
                .id("grid-\(selectedCategory.rawValue)")
                .scrollClipDisabled()

                HStack {
                    GlassEffectContainer(spacing: 12) {
                        AuraNativeCapsuleButton(
                            title: "All \(selectedCategory.rawValue) Settings",
                            systemImage: "slider.horizontal.3"
                        ) {
                            pushRoute(.fullCategory(selectedCategory))
                        }
                        .controlSize(.small)
                        .focused($focusTarget, equals: .openAll(selectedCategory))
                        .accessibilityIdentifier("settings-open-all-\(selectedCategory.accessibilitySlug)")
                    }

                    Spacer()
                }
                .padding(.top, 4)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 44)
            .padding(.bottom, 36)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings-detail-panel")
    }

    @ViewBuilder
    private func rightPanelHeaderArtwork(cardSurface: Color, harmony: AuraArtworkColorHarmony) -> some View {
        GeometryReader { geo in
            ZStack {
                if let url = contextualBackdropURL, !reduceTransparency {
                    AuraCachedImage(
                        url: url,
                        role: .settingsBackdrop,
                        targetSize: CGSize(width: 1120, height: 380),
                        keepPreviousWhileLoading: true,
                        crossfadeDuration: reduceMotion ? 0.0 : 0.25
                    ) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                            .clipped()
                            .opacity(0.42)
                    } placeholder: {
                        atmosphericFallbackBackdrop
                    }
                } else {
                    atmosphericFallbackBackdrop
                }

                // Moody artwork-harmonized vignette + smooth transition into dark panel surface
                RadialGradient(
                    colors: [
                        (reduceTransparency ? Color.white.opacity(0.03) : harmony.ambientWash.opacity(0.28)),
                        Color.clear
                    ],
                    center: .top,
                    startRadius: 20,
                    endRadius: 380
                )

                LinearGradient(
                    stops: [
                        .init(color: Color.black.opacity(0.20), location: 0.0),
                        .init(color: cardSurface.opacity(0.68), location: 0.56),
                        .init(color: cardSurface, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }

    private var atmosphericFallbackBackdrop: some View {
        LinearGradient(
            colors: [
                Color(white: 0.16),
                Color(white: 0.08),
                AuraColorSystem.elevatedSurface
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // MARK: - Category Summary Tiles (Compact Interactive Controls + Sub-Navigation)

    private func summaryTiles(for category: SettingsCategory) -> [SettingsSummaryTileItem] {
        switch category {
        case .playback:
            return [
                SettingsSummaryTileItem(
                    id: "playback-resume",
                    accessibilityId: "settings-tile-playback-resume",
                    label: "Resume",
                    value: viewModel.resumePlaybackBehavior,
                    isInteractive: true
                ) {
                    viewModel.resumePlaybackBehavior = viewModel.nextValue(
                        after: viewModel.resumePlaybackBehavior,
                        in: SettingsViewModel.resumeOptions
                    )
                    viewModel.saveSettings(context: modelContext)
                },
                SettingsSummaryTileItem(
                    id: "playback-next",
                    accessibilityId: "settings-tile-playback-next",
                    label: "Next episode",
                    value: viewModel.nextEpisodeBehavior,
                    isInteractive: true
                ) {
                    viewModel.nextEpisodeBehavior = viewModel.nextValue(
                        after: viewModel.nextEpisodeBehavior,
                        in: SettingsViewModel.nextEpisodeOptions
                    )
                    viewModel.saveSettings(context: modelContext)
                },
                SettingsSummaryTileItem(
                    id: "playback-engine",
                    accessibilityId: "settings-tile-playback-engine",
                    label: "Player engine",
                    value: viewModel.playerEngineName,
                    isInteractive: true
                ) {
                    viewModel.playerEngineName = viewModel.nextValue(
                        after: viewModel.playerEngineName,
                        in: SettingsViewModel.playerEngineOptions
                    )
                    viewModel.saveSettings(context: modelContext)
                },
                SettingsSummaryTileItem(
                    id: "playback-audio",
                    accessibilityId: "settings-tile-playback-audio",
                    label: "TrueHD and DTS-HD",
                    value: viewModel.audioOutputMode,
                    isInteractive: true
                ) {
                    viewModel.audioOutputMode = viewModel.nextValue(
                        after: viewModel.audioOutputMode,
                        in: SettingsViewModel.audioModeOptions
                    )
                    viewModel.saveSettings(context: modelContext)
                }
            ]

        case .subtitles:
            return [
                SettingsSummaryTileItem(
                    id: "subtitles-mode",
                    accessibilityId: "settings-tile-subtitles-mode",
                    label: "Turn on subtitles",
                    value: viewModel.subtitleAutoMode,
                    isInteractive: true
                ) {
                    viewModel.subtitleAutoMode = viewModel.nextValue(
                        after: viewModel.subtitleAutoMode,
                        in: SettingsViewModel.subtitleAutoOptions
                    )
                    viewModel.saveSettings(context: modelContext)
                },
                SettingsSummaryTileItem(
                    id: "subtitles-lang",
                    accessibilityId: "settings-tile-subtitles-lang",
                    label: "First language",
                    value: viewModel.displayLanguageName(for: viewModel.subtitleLanguage),
                    isInteractive: true
                ) {
                    pushRoute(.firstLanguage)
                },
                SettingsSummaryTileItem(
                    id: "subtitles-font",
                    accessibilityId: "settings-tile-subtitles-font",
                    label: "Font & size",
                    value: "\(viewModel.subtitleFontName) · \(Int(viewModel.subtitleFontSize)) pt",
                    isInteractive: true
                ) {
                    pushRoute(.customFonts)
                },
                SettingsSummaryTileItem(
                    id: "subtitles-style",
                    accessibilityId: "settings-tile-subtitles-style",
                    label: "Style & preview",
                    value: "\(viewModel.subtitleTextColor) · \(Int((viewModel.subtitleTextOpacity * 100).rounded()))%",
                    isInteractive: true
                ) {
                    pushRoute(.subtitleStyle)
                }
            ]

        case .skipIntroCredits:
            return [
                SettingsSummaryTileItem(
                    id: "skip-intro",
                    accessibilityId: "settings-tile-skip-intro",
                    label: "Skip intro",
                    value: viewModel.skipIntroMode,
                    isInteractive: true
                ) {
                    viewModel.skipIntroMode = viewModel.nextValue(
                        after: viewModel.skipIntroMode,
                        in: SettingsViewModel.skipModeOptions
                    )
                    viewModel.saveSettings(context: modelContext)
                },
                SettingsSummaryTileItem(
                    id: "skip-recap",
                    accessibilityId: "settings-tile-skip-recap",
                    label: "Skip recap",
                    value: viewModel.skipRecapMode,
                    isInteractive: true
                ) {
                    viewModel.skipRecapMode = viewModel.nextValue(
                        after: viewModel.skipRecapMode,
                        in: SettingsViewModel.skipModeOptions
                    )
                    viewModel.saveSettings(context: modelContext)
                },
                SettingsSummaryTileItem(
                    id: "skip-credits",
                    accessibilityId: "settings-tile-skip-credits",
                    label: "End credits",
                    value: viewModel.skipCreditsMode,
                    isInteractive: true
                ) {
                    viewModel.skipCreditsMode = viewModel.nextValue(
                        after: viewModel.skipCreditsMode,
                        in: SettingsViewModel.skipModeOptions
                    )
                    viewModel.saveSettings(context: modelContext)
                },
                SettingsSummaryTileItem(
                    id: "skip-delay",
                    accessibilityId: "settings-tile-skip-delay",
                    label: "Automatic skip delay",
                    value: "\(viewModel.skipDelaySeconds) s",
                    isInteractive: true
                ) {
                    viewModel.skipDelaySeconds = viewModel.nextValue(
                        after: viewModel.skipDelaySeconds,
                        in: SettingsViewModel.skipDelayOptions
                    )
                    viewModel.saveSettings(context: modelContext)
                }
            ]

        case .appearance:
            return [
                SettingsSummaryTileItem(
                    id: "appearance-hero",
                    accessibilityId: "settings-tile-appearance-hero",
                    label: "Home hero",
                    value: viewModel.homeHeroStyle,
                    isInteractive: true
                ) {
                    viewModel.homeHeroStyle = viewModel.nextValue(
                        after: viewModel.homeHeroStyle,
                        in: SettingsViewModel.homeLayoutOptions
                    )
                    viewModel.saveSettings(context: modelContext)
                },
                SettingsSummaryTileItem(
                    id: "appearance-bg",
                    accessibilityId: "settings-tile-appearance-bg",
                    label: "Background style",
                    value: viewModel.backgroundStyle,
                    isInteractive: true
                ) {
                    viewModel.backgroundStyle = viewModel.nextValue(
                        after: viewModel.backgroundStyle,
                        in: SettingsViewModel.backgroundStyleOptions
                    )
                    viewModel.saveSettings(context: modelContext)
                },
                SettingsSummaryTileItem(
                    id: "appearance-layout",
                    accessibilityId: "settings-tile-appearance-layout",
                    label: "Home layout",
                    value: "\(layoutStore.rows.filter(\.isVisible).count) of \(layoutStore.rows.count) rows",
                    isInteractive: true
                ) {
                    pushRoute(.homeLayout)
                },
                SettingsSummaryTileItem(
                    id: "appearance-spoilers",
                    accessibilityId: "settings-tile-appearance-spoilers",
                    label: "Blur unwatched episodes",
                    value: viewModel.blurUnwatchedEpisodeThumbnails ? "On" : "Off",
                    isInteractive: true
                ) {
                    viewModel.blurUnwatchedEpisodeThumbnails.toggle()
                    viewModel.saveSettings(context: modelContext)
                }
            ]

        case .library:
            return [
                SettingsSummaryTileItem(
                    id: "library-refresh",
                    accessibilityId: "settings-refresh-library",
                    label: "Catalogs & Home",
                    value: refreshCoordinator.isRefreshing ? "Refreshing…" : "Refresh Library",
                    isInteractive: true
                ) {
                    refreshCoordinator.requestRefresh()
                },
                SettingsSummaryTileItem(
                    id: "library-addons",
                    accessibilityId: "settings-tile-library-addons",
                    label: "JSON addons",
                    value: "\(viewModel.installedAddons.filter(\.isEnabled).count) enabled",
                    isInteractive: true
                ) {
                    pushRoute(.fullCategory(.library))
                },
                SettingsSummaryTileItem(
                    id: "library-backup",
                    accessibilityId: "settings-tile-library-backup",
                    label: "Backup & restore",
                    value: "QR Server / JSON URL",
                    isInteractive: true
                ) {
                    pushRoute(.backupRestore)
                },
                SettingsSummaryTileItem(
                    id: "library-cache",
                    accessibilityId: "settings-tile-library-cache",
                    label: "Cache storage",
                    value: cacheService.isClearing ? "Clearing…" : cacheService.formattedSize,
                    isInteractive: true
                ) {
                    cacheService.clearStatusMessage()
                    showClearCacheConfirmation = true
                }
            ]

        case .serversAccounts:
            return [
                SettingsSummaryTileItem(
                    id: "servers-qr",
                    accessibilityId: "settings-tile-servers-qr",
                    label: "Phone onboarding",
                    value: "Setup via QR Code",
                    isInteractive: true
                ) {
                    showPhoneQRSetup = true
                },
                SettingsSummaryTileItem(
                    id: "servers-addons",
                    accessibilityId: "settings-tile-servers-addons",
                    label: "Installed manifests",
                    value: "\(viewModel.installedAddons.count) configured",
                    isInteractive: true
                ) {
                    pushRoute(.fullCategory(.serversAccounts))
                },
                SettingsSummaryTileItem(
                    id: "servers-validate",
                    accessibilityId: "settings-tile-servers-validate",
                    label: "Addon connection",
                    value: viewModel.isTestingConnection ? "Validating…" : "Validate Addons",
                    isInteractive: true
                ) {
                    viewModel.saveSettings(context: modelContext)
                    Task {
                        await viewModel.testAIOStreamsConnection()
                    }
                },
                SettingsSummaryTileItem(
                    id: "servers-keys",
                    accessibilityId: "settings-tile-servers-keys",
                    label: "Metadata API keys",
                    value: viewModel.tmdbApiKey.isEmpty ? "Not Configured" : "TMDB Active",
                    isInteractive: true
                ) {
                    pushRoute(.fullCategory(.serversAccounts))
                }
            ]

        case .trakt:
            return [
                SettingsSummaryTileItem(
                    id: "trakt-username",
                    accessibilityId: "settings-tile-trakt-account",
                    label: "Trakt profile",
                    value: viewModel.traktUsername.isEmpty ? "Not Set" : "@\(viewModel.traktUsername)",
                    isInteractive: true
                ) {
                    pushRoute(.fullCategory(.trakt))
                },
                SettingsSummaryTileItem(
                    id: "trakt-scrobble",
                    accessibilityId: "settings-tile-trakt-scrobble",
                    label: "Scrobble preference",
                    value: viewModel.traktScrobbleEnabled ? "Enabled" : "Disabled",
                    isInteractive: true
                ) {
                    viewModel.traktScrobbleEnabled.toggle()
                    viewModel.saveSettings(context: modelContext)
                },
                SettingsSummaryTileItem(
                    id: "trakt-backup",
                    accessibilityId: "settings-tile-trakt-backup",
                    label: "Backup compatibility",
                    value: "Included in JSON Backup",
                    isInteractive: true
                ) {
                    pushRoute(.backupRestore)
                },
                SettingsSummaryTileItem(
                    id: "trakt-history",
                    accessibilityId: "settings-tile-trakt-history",
                    label: "Watch progress",
                    value: "On-Device SwiftData",
                    isInteractive: true
                ) {
                    pushRoute(.fullCategory(.trakt))
                }
            ]

        case .artworkMetadata:
            return [
                SettingsSummaryTileItem(
                    id: "artwork-logos",
                    accessibilityId: "settings-tile-artwork-logos",
                    label: "Home ClearLogos",
                    value: viewModel.includeLogosInHome ? "Enabled" : "Off",
                    isInteractive: true
                ) {
                    viewModel.includeLogosInHome.toggle()
                    viewModel.saveSettings(context: modelContext)
                },
                SettingsSummaryTileItem(
                    id: "artwork-lang",
                    accessibilityId: "settings-tile-artwork-lang",
                    label: "Preferred logo language",
                    value: viewModel.preferredArtworkLanguage,
                    isInteractive: true
                ) {
                    viewModel.preferredArtworkLanguage = viewModel.nextValue(
                        after: viewModel.preferredArtworkLanguage,
                        in: SettingsViewModel.artworkLanguageOptions
                    )
                    viewModel.saveSettings(context: modelContext)
                },
                SettingsSummaryTileItem(
                    id: "artwork-autosync",
                    accessibilityId: "settings-tile-artwork-autosync",
                    label: "Subtitle auto-sync",
                    value: viewModel.autoSyncSubtitles ? "On" : "Off",
                    isInteractive: true
                ) {
                    viewModel.autoSyncSubtitles.toggle()
                    viewModel.saveSettings(context: modelContext)
                },
                SettingsSummaryTileItem(
                    id: "artwork-restore",
                    accessibilityId: "settings-tile-artwork-restore",
                    label: "Custom artwork",
                    value: "\(artworkOverrides.count) title\(artworkOverrides.count == 1 ? "" : "s")",
                    isInteractive: true
                ) {
                    showRestoreArtworkConfirmation = true
                }
            ]

        case .about:
            return [
                SettingsSummaryTileItem(
                    id: "about-app",
                    accessibilityId: "settings-tile-about-app",
                    label: "Application",
                    value: "AuraTV 1.0.0",
                    isInteractive: true
                ) {
                    pushRoute(.fullCategory(.about))
                },
                SettingsSummaryTileItem(
                    id: "about-platform",
                    accessibilityId: "settings-tile-about-platform",
                    label: "Target platform",
                    value: "Apple TV 4K · tvOS 27.2",
                    isInteractive: true
                ) {
                    pushRoute(.fullCategory(.about))
                },
                SettingsSummaryTileItem(
                    id: "about-engine",
                    accessibilityId: "settings-tile-about-engine",
                    label: "Video engine",
                    value: "AetherEngine",
                    isInteractive: true
                ) {
                    pushRoute(.fullCategory(.about))
                },
                SettingsSummaryTileItem(
                    id: "about-providers",
                    accessibilityId: "settings-tile-about-providers",
                    label: "Metadata & streams",
                    value: "TMDB · AIOStreams",
                    isInteractive: true
                ) {
                    pushRoute(.fullCategory(.about))
                }
            ]
        }
    }

    // MARK: - Nested Native Destinations

    @ViewBuilder
    private func destinationView(for route: SettingsRoute) -> some View {
        switch route {
        case .fullCategory(let category):
            Form {
                categorySections(for: category)
            }
            .formStyle(.grouped)
            .auraSettingsScrollMargins()
            .auraSettingsNavigationHeader(category.rawValue)
            .background { settingsBackground }
            .onAppear {
                if category == .library {
                    cacheService.clearStatusMessage()
                    Task {
                        await cacheService.refreshCacheSize()
                    }
                }
            }

        case .subtitleStyle:
            SettingsSubtitleStylePreviewView(viewModel: viewModel)

        case .subtitleSize:
            SettingsSubtitleSizePositionView(viewModel: viewModel)

        case .customFonts:
            SettingsCustomFontsView(viewModel: viewModel, showPhoneQRSetup: $showPhoneQRSetup)

        case .firstLanguage:
            SettingsLanguagePickerView(
                title: "First Language",
                selection: persistedBinding(\.subtitleLanguage),
                viewModel: viewModel
            )

        case .secondLanguage:
            SettingsLanguagePickerView(
                title: "Second Language",
                selection: persistedBinding(\.secondarySubtitleLanguage),
                viewModel: viewModel
            )

        case .homeLayout:
            SettingsHomeLayoutView(layoutStore: layoutStore, viewModel: viewModel)

        case .backupRestore:
            SettingsBackupRestoreView(viewModel: viewModel, showPhoneQRSetup: $showPhoneQRSetup)
        }
    }

    private func pushRoute(_ route: SettingsRoute) {
        if let current = focusTarget {
            lastFocusedRootTarget = current
        }
        navigationPath.append(route)
    }

    private func initializeCategoryAndFocusIfNeeded() {
        guard !didInitializeState else { return }
        didInitializeState = true

        var initialCategory = SettingsCategory(rawValue: storedCategoryRaw) ?? .playback
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-settingsCategory"), args.indices.contains(idx + 1) {
            let requested = args[idx + 1].lowercased()
            if let matched = SettingsCategory.allCases.first(where: {
                $0.rawValue.lowercased() == requested || $0.accessibilitySlug == requested
            }) {
                initialCategory = matched
            }
        }
        #endif
        selectedCategory = initialCategory
        lastFocusedRootTarget = .category(initialCategory)

        if focusTarget == nil {
            Task { @MainActor in
                await Task.yield()
                if focusTarget == nil && navigationPath.isEmpty {
                    focusTarget = .category(initialCategory)
                }
            }
        }
    }

    // MARK: - Persisted Auto-Saving Binding Helper

    private func persistedBinding<T>(_ keyPath: ReferenceWritableKeyPath<SettingsViewModel, T>) -> Binding<T> {
        Binding(
            get: { viewModel[keyPath: keyPath] },
            set: { newValue in
                viewModel[keyPath: keyPath] = newValue
                viewModel.saveSettings(context: modelContext)
            }
        )
    }

    private var settingsBackground: some View {
        AuraColorSystem.charcoalCanvas
            .ignoresSafeArea()
    }

    // MARK: - Complete Native Grouped Category Forms (All Existing Settings Preserved)

    @ViewBuilder
    private func categorySections(for category: SettingsCategory) -> some View {
        switch category {
        case .playback:
            Section {
                Picker("Resume Playback", selection: persistedBinding(\.resumePlaybackBehavior)) {
                    ForEach(SettingsViewModel.resumeOptions, id: \.self) { option in
                        Text(option).tag(option)
                    }
                }

                Picker("Rewind on Resume", selection: persistedBinding(\.rewindOnResumeSeconds)) {
                    ForEach(SettingsViewModel.rewindOnResumeOptions, id: \.self) { seconds in
                        Text(viewModel.displayRewindOnResume(seconds)).tag(seconds)
                    }
                }

                Picker("Next Episode", selection: persistedBinding(\.nextEpisodeBehavior)) {
                    ForEach(SettingsViewModel.nextEpisodeOptions, id: \.self) { option in
                        Text(option).tag(option)
                    }
                }

                Toggle("Smart Auto-Play Best Stream", isOn: persistedBinding(\.autoPlayBestStream))

                Toggle("Play at Once", isOn: persistedBinding(\.playAtOnce))
            } header: {
                Text("Playback & Resume")
            } footer: {
                Text("Smart Auto-Play picks the best HDR10+ / Remux stream on Play tap (long-press Play opens manual streams). Play at Once starts the first AIOStreams result immediately.")
            }

            Section {
                Picker("Player Engine", selection: persistedBinding(\.playerEngineName)) {
                    ForEach(SettingsViewModel.playerEngineOptions, id: \.self) { engine in
                        Text(engine).tag(engine)
                    }
                }

                Picker("External Player", selection: persistedBinding(\.externalPlayer)) {
                    ForEach(SettingsViewModel.externalPlayerOptions, id: \.self) { player in
                        Text(player).tag(player)
                    }
                }

                Picker("Audio Output", selection: persistedBinding(\.audioOutputMode)) {
                    ForEach(SettingsViewModel.audioModeOptions, id: \.self) { mode in
                        Text(mode).tag(mode)
                    }
                }

                Picker("Preferred Stream Quality", selection: persistedBinding(\.preferredQuality)) {
                    ForEach(SettingsViewModel.qualityOptions, id: \.self) { quality in
                        Text(quality).tag(quality)
                    }
                }

                Toggle("Dialogue Boost", isOn: persistedBinding(\.dialogueBoostEnabled))

                Toggle("Lossless Multichannel Audio", isOn: persistedBinding(\.losslessMultichannelAudio))

                Toggle("TrueHD Atmos & DTS:X", isOn: persistedBinding(\.objectAudioEnabled))
            } header: {
                Text("Player & Audio")
            } footer: {
                Text("Dialogue Boost clarifies speech (1–4 kHz) and tames loud bass. Lossless Multichannel and Spatial Audio pass through 7.1 LPCM and object tracks when supported.")
            }

            Section("Audio Sync Offset") {
                LabeledContent("Current Audio Delay") {
                    Text(viewModel.formatAudioSyncOffset(viewModel.audioSyncOffsetMs))
                        .monospacedDigit()
                }

                Button("Shift Earlier (-25 ms)") {
                    viewModel.adjustAudioSyncOffset(by: -25)
                    viewModel.saveSettings(context: modelContext)
                }

                Button("Reset Delay to 0 ms") {
                    viewModel.audioSyncOffsetMs = 0
                    viewModel.saveSettings(context: modelContext)
                }

                Button("Shift Later (+25 ms)") {
                    viewModel.adjustAudioSyncOffset(by: 25)
                    viewModel.saveSettings(context: modelContext)
                }
            }

            Section {
                Toggle("Dolby Vision Enabled", isOn: persistedBinding(\.dolbyVisionEnabled))

                Toggle("DV Profile 7 to HDR10 Fallback", isOn: persistedBinding(\.dolbyVisionP7ToHDR10Fallback))

                Toggle("HDR Enabled", isOn: persistedBinding(\.hdrEnabled))

                Toggle("Match Content Frame Rate", isOn: persistedBinding(\.matchContentFrameRate))

                Toggle("Seek Cache", isOn: persistedBinding(\.seekCacheEnabled))

                Picker("Buffer Ahead", selection: persistedBinding(\.bufferAheadMode)) {
                    ForEach(SettingsViewModel.bufferAheadOptions, id: \.self) { option in
                        Text(option).tag(option)
                    }
                }

                Picker("Session Cache Limit", selection: persistedBinding(\.sessionCacheLimitGB)) {
                    ForEach(SettingsViewModel.sessionCacheLimitOptions, id: \.self) { gb in
                        Text(viewModel.displaySessionCacheLimit(gb)).tag(gb)
                    }
                }
            } header: {
                Text("Dynamic Range & Caching")
            } footer: {
                Text("Match Content Frame Rate aligns TV refresh rate and dynamic range. Seek Cache spools 2–4 GB to disk to protect Apple TV memory.")
            }

        case .subtitles:
            Section("Style, Fonts & Languages") {
                NavigationLink(value: SettingsRoute.subtitleStyle) {
                    LabeledContent("Style & Preview") {
                        Text("\(viewModel.subtitleTextColor) · \(Int((viewModel.subtitleTextOpacity * 100).rounded()))%")
                    }
                }

                NavigationLink(value: SettingsRoute.subtitleSize) {
                    LabeledContent("Size & Position") {
                        Text("\(Int(viewModel.subtitleFontSize)) pt · \(viewModel.subtitleFontWeight)")
                    }
                }

                NavigationLink(value: SettingsRoute.customFonts) {
                    LabeledContent("Custom Fonts", value: viewModel.subtitleFontName)
                }

                NavigationLink(value: SettingsRoute.firstLanguage) {
                    LabeledContent("First Language", value: viewModel.displayLanguageName(for: viewModel.subtitleLanguage))
                }

                NavigationLink(value: SettingsRoute.secondLanguage) {
                    LabeledContent("Second Language", value: viewModel.displayLanguageName(for: viewModel.secondarySubtitleLanguage))
                }
            }

            Section {
                Picker("Turn On Subtitles", selection: persistedBinding(\.subtitleAutoMode)) {
                    ForEach(SettingsViewModel.subtitleAutoOptions, id: \.self) { mode in
                        Text(mode).tag(mode)
                    }
                }

                Toggle("Fix Arabic RTL Alignment", isOn: persistedBinding(\.fixArabicRTL))

                Toggle("Fix Reversed Punctuation", isOn: persistedBinding(\.fixReversedPunctuation))
            } header: {
                Text("Behavior & Arabic Engine")
            } footer: {
                Text("Applies right-to-left directional embedding and anchors punctuation on Arabic subtitle lines.")
            }

            Section {
                Toggle("AI Live Subtitle Translation", isOn: persistedBinding(\.aiTranslationEnabled))

                Picker("Translation Provider", selection: persistedBinding(\.aiTranslationProvider)) {
                    ForEach(SettingsViewModel.aiTranslationProviderOptions, id: \.self) { provider in
                        Text(provider).tag(provider)
                    }
                }

                Picker("Target Language", selection: persistedBinding(\.aiTranslationTargetLanguage)) {
                    ForEach(SettingsViewModel.languageOptions, id: \.code) { lang in
                        Text(lang.name).tag(lang.code)
                    }
                }

                SecureField("Translation API Key", text: $viewModel.aiTranslationApiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit {
                        viewModel.saveSettings(context: modelContext)
                    }

                if viewModel.aiTranslationProvider == "Custom (Ollama / OpenAI)" {
                    TextField("Custom Endpoint URL (http://localhost:11434/v1/chat/completions)", text: $viewModel.aiTranslationCustomEndpoint)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit {
                            viewModel.saveSettings(context: modelContext)
                        }
                }

                TextField("Translation Model (\(viewModel.defaultAIModelPlaceholder(for: viewModel.aiTranslationProvider)))", text: $viewModel.aiTranslationModel)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit {
                        viewModel.saveSettings(context: modelContext)
                    }

                Button("Save Subtitle Keys") {
                    viewModel.saveSettings(context: modelContext)
                    showSavedAlert = true
                }
            } header: {
                Text("AI Live Subtitle Translation")
            } footer: {
                Text("Translates upcoming SRT/VTT lines in batches ahead of playback while leaving ASS and PGS graphics untouched.")
            }

        case .skipIntroCredits:
            Section {
                Picker("Skip Intro", selection: persistedBinding(\.skipIntroMode)) {
                    ForEach(SettingsViewModel.skipModeOptions, id: \.self) { mode in
                        Text(mode).tag(mode)
                    }
                }

                Picker("Skip Recap", selection: persistedBinding(\.skipRecapMode)) {
                    ForEach(SettingsViewModel.skipModeOptions, id: \.self) { mode in
                        Text(mode).tag(mode)
                    }
                }

                Picker("End Credits Overlay", selection: persistedBinding(\.skipCreditsMode)) {
                    ForEach(SettingsViewModel.skipModeOptions, id: \.self) { mode in
                        Text(mode).tag(mode)
                    }
                }

                Picker("Delay Before Automatic Skip", selection: persistedBinding(\.skipDelaySeconds)) {
                    ForEach(SettingsViewModel.skipDelayOptions, id: \.self) { seconds in
                        Text("\(seconds) s").tag(seconds)
                    }
                }

                Toggle("Use IntroDB Timestamps", isOn: persistedBinding(\.useIntroDB))
            } header: {
                Text("Intro, Recap & End Credits")
            } footer: {
                Text("Configures skip prompts, automatic delay timing, and chapter/IntroDB detection during playback.")
            }

        case .appearance:
            Section {
                NavigationLink(value: SettingsRoute.homeLayout) {
                    LabeledContent("Home Layout & Row Order") {
                        Text("\(layoutStore.rows.filter(\.isVisible).count) of \(layoutStore.rows.count) rows")
                    }
                }

                Toggle("Show TV Shows Row", isOn: persistedBinding(\.showHomeTVShowsRow))

                Toggle("Show Movies Row", isOn: persistedBinding(\.showHomeMoviesRow))

                Picker("Home Hero Layout", selection: persistedBinding(\.homeHeroStyle)) {
                    ForEach(SettingsViewModel.homeLayoutOptions, id: \.self) { style in
                        Text(style).tag(style)
                    }
                }

                Toggle("Auto-Play Muted Trailers on Focus", isOn: persistedBinding(\.autoPlayMutedTrailers))
            } header: {
                Text("Home Screen")
            } footer: {
                Text("Manage row visibility, order, and titles in Home Layout & Row Order. Muted trailers play on focused Home cards after 2 seconds.")
            }

            Section("Theme & Browsing") {
                Picker("Background Style", selection: persistedBinding(\.backgroundStyle)) {
                    ForEach(SettingsViewModel.backgroundStyleOptions, id: \.self) { style in
                        Text(style).tag(style)
                    }
                }

                Picker("Movies Grid Layout", selection: persistedBinding(\.moviesLayoutStyle)) {
                    ForEach(SettingsViewModel.moviesLayoutOptions, id: \.self) { style in
                        Text(style).tag(style)
                    }
                }

                Picker("Movies Category", selection: $catalogPrefs.moviesCategory) {
                    ForEach(MovieCategory.allCases) { category in
                        Text(category.rawValue).tag(category)
                    }
                }

                Picker("Series Category", selection: $catalogPrefs.seriesCategory) {
                    ForEach(SeriesCategory.allCases) { category in
                        Text(category.rawValue).tag(category)
                    }
                }

                Picker("Collections Sort Order", selection: $catalogPrefs.collectionsSortOrder) {
                    ForEach(CollectionsSortOrder.allCases) { sort in
                        Text(sort.rawValue).tag(sort)
                    }
                }

                Picker("Interface Language", selection: persistedBinding(\.preferredLanguage)) {
                    ForEach(SettingsViewModel.languageOptions, id: \.code) { lang in
                        Text(lang.name).tag(lang.code)
                    }
                }
            }

            Section {
                Toggle("Show Watched Indicator", isOn: persistedBinding(\.showWatchedIndicators))

                Toggle("Blur Unwatched Episode Thumbnails", isOn: persistedBinding(\.blurUnwatchedEpisodeThumbnails))

                Toggle("Hide Unwatched Episode Descriptions", isOn: persistedBinding(\.hideUnwatchedEpisodeDescriptions))
            } header: {
                Text("Spoilers & Watched Status")
            } footer: {
                Text("Protects unwatched Series episode thumbnails and synopses until watched, focused, or revealed.")
            }

        case .library:
            Section {
                Button {
                    refreshCoordinator.requestRefresh()
                } label: {
                    HStack {
                        Label(
                            refreshCoordinator.isRefreshing ? "Refreshing Library…" : "Refresh Library & Catalogs",
                            systemImage: "arrow.clockwise"
                        )
                        Spacer()
                        if refreshCoordinator.isRefreshing {
                            ProgressView()
                                .tint(.white)
                        }
                    }
                }
                .accessibilityIdentifier("settings-form-refresh-library")
                .disabled(refreshCoordinator.isRefreshing)

                if let refreshStatus = refreshCoordinator.statusMessage, !refreshStatus.isEmpty {
                    Text(refreshStatus)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Catalogs & Home")
            } footer: {
                Text("Reloads Home shelves, Continue Watching, Movies, and Series catalogs.")
            }

            jsonAddonFormSections

            Section("Backup & Data") {
                NavigationLink(value: SettingsRoute.backupRestore) {
                    LabeledContent("Backup & Restore", value: "QR Server / JSON URL")
                }

                if let status = viewModel.statusMessage, !status.isEmpty {
                    Text(status)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Storage & Maintenance") {
                Button(role: .destructive) {
                    cacheService.clearStatusMessage()
                    showClearCacheConfirmation = true
                } label: {
                    LabeledContent("Clear Cache") {
                        Text(cacheService.isClearing ? "Clearing..." : (cacheService.isCalculating ? "Calculating..." : cacheService.formattedSize))
                    }
                }

                if let cacheStatus = cacheService.statusMessage {
                    Text(cacheStatus)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Button("Clear Watch History", role: .destructive) {
                    showClearHistoryConfirmation = true
                }

                Button("Clear Watchlist", role: .destructive) {
                    showClearWatchlistConfirmation = true
                }
            }

        case .serversAccounts:
            Section("Quick Onboarding") {
                Button {
                    showPhoneQRSetup = true
                } label: {
                    Label("Setup via Phone (QR Code)", systemImage: "qrcode")
                }
            }

            jsonAddonFormSections

            Section("Validation") {
                Button(viewModel.isTestingConnection ? "Validating Addons..." : "Validate Enabled JSON Addons") {
                    viewModel.saveSettings(context: modelContext)
                    Task {
                        await viewModel.testAIOStreamsConnection()
                    }
                }

                if let connectionStatus = viewModel.connectionTestStatus {
                    Text(connectionStatus)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section("API Keys & Metadata") {
                SecureField("TMDB API Key (v3)", text: $viewModel.tmdbApiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                SecureField("MDBList API Key (Optional)", text: $viewModel.mdblistApiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                SecureField("OMDb API Key (Optional — Episode IMDb)", text: $viewModel.omdbApiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                SecureField("SubDL API Key (Optional)", text: $viewModel.subdlApiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                SecureField("OpenSubtitles API Key (Optional)", text: $viewModel.openSubtitlesApiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Button("Save API Keys") {
                    viewModel.saveSettings(context: modelContext)
                    showSavedAlert = true
                }
            }

        case .trakt:
            Section {
                TextField("Trakt Username (Optional)", text: $viewModel.traktUsername)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit {
                        viewModel.saveSettings(context: modelContext)
                    }

                Toggle("Enable Trakt Scrobbling Preference", isOn: persistedBinding(\.traktScrobbleEnabled))

                Button("Save Trakt Preferences") {
                    viewModel.saveSettings(context: modelContext)
                    showSavedAlert = true
                }
            } header: {
                Text("Trakt Profile & Scrobbling")
            } footer: {
                Text("Stores your Trakt username and scrobble preference locally in SwiftData and includes them in AuraTV JSON backups. Local watch history remains stored on this Apple TV.")
            }

        case .artworkMetadata:
            Section {
                Toggle("Official TMDB Logos on Home", isOn: persistedBinding(\.includeLogosInHome))

                Picker("Preferred Logo Language", selection: persistedBinding(\.preferredArtworkLanguage)) {
                    ForEach(SettingsViewModel.artworkLanguageOptions, id: \.self) { lang in
                        Text(lang).tag(lang)
                    }
                }

                Toggle("Auto-Sync External Subtitles", isOn: persistedBinding(\.autoSyncSubtitles))

                Button("Restore All Default Artwork (\(artworkOverrides.count))", role: .destructive) {
                    showRestoreArtworkConfirmation = true
                }
            } header: {
                Text("Artwork & Subtitles")
            } footer: {
                Text("Loads transparent TMDB ClearLogos on Home and auto-aligns external SRT/VTT subtitles on playback start.")
            }

        case .about:
            Section("Application") {
                LabeledContent("Application", value: "AuraTV 1.0.0")
                LabeledContent("Target Platform", value: "Apple TV 4K (tvOS 27.2)")
                LabeledContent("Media Playback", value: "AetherEngine (4K HDR10+ / Dolby Vision / TrueHD)")
                LabeledContent("Metadata & Streams", value: "TMDB v3 · AIOStreams · Wyzie / SubDL")
            }
        }
    }

    // MARK: - Shared JSON Addon Sections

    @ViewBuilder
    private var jsonAddonFormSections: some View {
        Section {
            TextField("https://.../manifest.json", text: $viewModel.libraryAddonURLInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit {
                    Task {
                        await viewModel.addStrictJSONAddon(viewModel.libraryAddonURLInput, context: modelContext)
                    }
                }

            Button(viewModel.isAddingJSONAddon ? "Installing Addon..." : "Install Addon from URL") {
                Task {
                    await viewModel.addStrictJSONAddon(viewModel.libraryAddonURLInput, context: modelContext)
                }
            }
            .disabled(viewModel.isAddingJSONAddon)

            if viewModel.isAddingJSONAddon {
                HStack(spacing: 12) {
                    ProgressView().tint(.white)
                    Text("Validating and fetching JSON...")
                        .foregroundStyle(.secondary)
                }
            } else if let errorMsg = viewModel.jsonAddonErrorMessage, !errorMsg.isEmpty {
                Label(errorMsg, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(AppPalette.errorInk)
            } else if let okMsg = viewModel.jsonAddonStatusMessage, !okMsg.isEmpty {
                Label(okMsg, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.white)
            }
        } header: {
            Text("Install JSON Addon")
        } footer: {
            Text("Enter any valid http:// or https:// .json addon URL (Catalog, Subtitles, Stream, or Meta).")
        }

        if viewModel.installedAddons.isEmpty {
            Section("Installed JSON Addons") {
                Text("No JSON addons installed yet.")
                    .foregroundStyle(.secondary)
            }
        } else {
            ForEach(viewModel.installedAddons) { addon in
                let capsText = addon.capabilities.isEmpty ? "JSON" : addon.capabilities.map(\.rawValue).joined(separator: " · ")
                Section {
                    LabeledContent("Capabilities", value: capsText)

                    Toggle(
                        "Enabled",
                        isOn: Binding(
                            get: { addon.isEnabled },
                            set: { _ in
                                viewModel.toggleJSONAddon(addon, context: modelContext)
                            }
                        )
                    )

                    Button("Remove Addon", role: .destructive) {
                        pendingAddonRemoval = addon
                    }
                } header: {
                    Text(addon.name)
                } footer: {
                    Text(addon.url)
                }
            }
        }
    }
}

// MARK: - Left-Column Category Row (Strictly Single White Focus Highlight)

private struct SettingsCategoryCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

private struct SettingsCategoryRowButton: View, Equatable {
    let category: SettingsCategory
    let visualState: AuraSettingsRowVisualState
    let isSelected: Bool
    let reduceTransparency: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func == (lhs: SettingsCategoryRowButton, rhs: SettingsCategoryRowButton) -> Bool {
        lhs.category == rhs.category &&
        lhs.visualState == rhs.visualState &&
        lhs.isSelected == rhs.isSelected &&
        lhs.reduceTransparency == rhs.reduceTransparency
    }

    private var foregroundColor: Color {
        switch visualState {
        case .focused:
            return .black
        case .selectedInactive:
            return .white
        case .idle:
            return Color.white.opacity(0.78)
        }
    }

    private var surfaceFill: Color {
        switch visualState {
        case .focused:
            return Color(white: 0.94)
        case .selectedInactive:
            return reduceTransparency ? AuraColorSystem.reducedTransparencySurface : Color.white.opacity(0.08)
        case .idle:
            return .clear
        }
    }

    private var strokeColor: Color {
        switch visualState {
        case .selectedInactive:
            return Color.white.opacity(0.16)
        case .focused, .idle:
            return .clear
        }
    }

    private var accessibilityStateValue: String {
        switch visualState {
        case .focused:
            return isSelected ? "Focused, Selected" : "Focused"
        case .selectedInactive:
            return "Selected"
        case .idle:
            return ""
        }
    }

    var body: some View {
        let shape = Capsule(style: .continuous)
        let isFocused = visualState == .focused

        Button(action: action) {
            HStack(spacing: 18) {
                Image(systemName: category.iconName)
                    .font(.system(size: 25, weight: isFocused ? .semibold : .medium))
                    .foregroundStyle(foregroundColor)
                    .frame(width: 34)

                Text(category.rawValue)
                    .font(.system(size: 25, weight: visualState == .idle ? .medium : .semibold))
                    .foregroundStyle(foregroundColor)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 8)

                if visualState == .selectedInactive {
                    Circle()
                        .fill(Color.white.opacity(0.76))
                        .frame(width: 8, height: 8)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .background {
                if visualState == .selectedInactive && !reduceTransparency {
                    shape
                        .fill(surfaceFill)
                        .glassEffect(.regular, in: shape)
                } else {
                    shape.fill(surfaceFill)
                }
            }
            .overlay(shape.strokeBorder(strokeColor, lineWidth: 1))
            .clipShape(shape)
            .contentShape(shape)
            .scaleEffect(isFocused && !reduceMotion ? 1.015 : 1.0)
            .shadow(color: isFocused ? Color.black.opacity(0.32) : .clear, radius: 10, y: 4)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isFocused)
        }
        .buttonStyle(SettingsCategoryCapsuleButtonStyle())
        .focusEffectDisabled()
        .accessibilityIdentifier("settings-cat-\(category.accessibilitySlug)")
        .accessibilityLabel(category.rawValue)
        .accessibilityValue(accessibilityStateValue)
        .accessibilityHint("Selects \(category.rawValue) settings")
    }
}

// MARK: - Right-Column Interactive Summary Tile (Native tvOS Card + Liquid Glass)

private struct SettingsSummaryTileButton: View {
    let tile: SettingsSummaryTileItem
    let isFocused: Bool
    let harmony: AuraArtworkColorHarmony
    let reduceTransparency: Bool

    private var unfocusedFill: Color {
        reduceTransparency ? AuraColorSystem.reducedTransparencySurface : harmony.cardTint.opacity(0.56)
    }

    var body: some View {
        let tileShape = RoundedRectangle(cornerRadius: 18, style: .continuous)

        Button(action: tile.action) {
            VStack(alignment: .leading, spacing: 8) {
                Text(tile.label)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(isFocused ? Color.black.opacity(0.64) : AuraColorSystem.metadataGray)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(tile.value)
                    .font(.system(size: 23, weight: .semibold))
                    .foregroundStyle(isFocused ? .black : .white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(0.86)
            }
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            .background {
                if isFocused {
                    tileShape.fill(Color.white)
                } else if reduceTransparency {
                    tileShape
                        .fill(unfocusedFill)
                        .overlay(tileShape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                } else {
                    tileShape
                        .fill(unfocusedFill)
                        .glassEffect(.regular, in: tileShape)
                        .overlay(tileShape.strokeBorder(harmony.borderTint.opacity(0.22), lineWidth: 1))
                }
            }
            .clipShape(tileShape)
        }
        .buttonStyle(.card)
        .accessibilityIdentifier(tile.accessibilityId)
        .accessibilityLabel("\(tile.label), \(tile.value)")
    }
}

// MARK: - Native Pushed Settings Sub-Views

private struct SettingsSubtitleStylePreviewView: View {
    @Environment(\.modelContext) private var modelContext
    let viewModel: SettingsViewModel

    var body: some View {
        let previewStyle = SubtitleStyle(
            fontSize: viewModel.subtitleFontSize,
            fontWeight: viewModel.subtitleFontWeight,
            fontName: viewModel.subtitleFontName,
            textColor: viewModel.subtitleTextColor,
            textOpacity: viewModel.subtitleTextOpacity,
            backgroundOpacity: viewModel.subtitleBackgroundOpacity,
            bottomOffset: viewModel.subtitleBottomOffset
        )

        ZStack {
            AuraColorSystem.charcoalCanvas.ignoresSafeArea()

            List {
                Section("Mini LED Live Preview") {
                    VStack(spacing: 10) {
                        Text(SubtitleProcessor.process(
                            text: "هذه ترجمة عربية مصممة لشاشات Mini LED بدون توهج.",
                            isArabic: true,
                            fixRTL: viewModel.fixArabicRTL,
                            fixReversedPunctuation: viewModel.fixReversedPunctuation
                        ))
                        .font(previewStyle.font)
                        .foregroundStyle(previewStyle.colorValue)

                        Text("Sharp cinema subtitles with zero Mini LED blooming.")
                            .font(previewStyle.font)
                            .foregroundStyle(previewStyle.colorValue)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .padding(.horizontal, 24)
                    .background(
                        Color.black.opacity(max(viewModel.subtitleBackgroundOpacity, 0.0)),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                }

                Section("Preset Color") {
                    ForEach(SubtitleStyle.miniLEDPresets) { preset in
                        let isSelected = viewModel.subtitleTextColor.lowercased() == preset.name.lowercased()
                        Button {
                            viewModel.subtitleTextColor = preset.name
                            viewModel.saveSettings(context: modelContext)
                        } label: {
                            HStack(spacing: 16) {
                                Circle()
                                    .fill(preset.color)
                                    .frame(width: 22, height: 22)
                                    .overlay(Circle().stroke(Color.white.opacity(0.24), lineWidth: 1))

                                Text(preset.name)

                                Spacer()

                                Text(preset.subtitle)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)

                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .fontWeight(.bold)
                                }
                            }
                        }
                    }
                }

                Section("Opacity & Background Box") {
                    LabeledContent("Subtitle Opacity") {
                        Text("\(Int((viewModel.subtitleTextOpacity * 100).rounded()))%")
                            .monospacedDigit()
                    }

                    Button("Decrease Opacity (-5%)") {
                        viewModel.subtitleTextOpacity = max(0.40, viewModel.subtitleTextOpacity - 0.05)
                        viewModel.saveSettings(context: modelContext)
                    }

                    Button("Increase Opacity (+5%)") {
                        viewModel.subtitleTextOpacity = min(1.00, viewModel.subtitleTextOpacity + 0.05)
                        viewModel.saveSettings(context: modelContext)
                    }

                    Picker(
                        "Background Box Opacity",
                        selection: Binding(
                            get: { viewModel.subtitleBackgroundOpacity },
                            set: { newValue in
                                viewModel.subtitleBackgroundOpacity = newValue
                                viewModel.saveSettings(context: modelContext)
                            }
                        )
                    ) {
                        ForEach(SettingsViewModel.subtitleBackgroundOpacityOptions, id: \.self) { value in
                            Text("\(Int(value * 100))%").tag(value)
                        }
                    }
                }
            }
            .listStyle(.grouped)
            .auraSettingsScrollMargins()
        }
        .auraSettingsNavigationHeader("Style & Preview")
    }
}

private struct SettingsSubtitleSizePositionView: View {
    @Environment(\.modelContext) private var modelContext
    let viewModel: SettingsViewModel

    var body: some View {
        ZStack {
            AuraColorSystem.charcoalCanvas.ignoresSafeArea()

            List {
                Section("Typography & Placement") {
                    Picker(
                        "Font Size",
                        selection: Binding(
                            get: { viewModel.subtitleFontSize },
                            set: { newValue in
                                viewModel.subtitleFontSize = newValue
                                viewModel.saveSettings(context: modelContext)
                            }
                        )
                    ) {
                        ForEach(SettingsViewModel.subtitleSizeOptions, id: \.self) { size in
                            Text("\(Int(size)) pt").tag(size)
                        }
                    }

                    Picker(
                        "Font Weight",
                        selection: Binding(
                            get: { viewModel.subtitleFontWeight },
                            set: { newValue in
                                viewModel.subtitleFontWeight = newValue
                                viewModel.saveSettings(context: modelContext)
                            }
                        )
                    ) {
                        ForEach(SettingsViewModel.fontWeightOptions, id: \.self) { weight in
                            Text(weight).tag(weight)
                        }
                    }

                    Picker(
                        "Bottom Offset",
                        selection: Binding(
                            get: { viewModel.subtitleBottomOffset },
                            set: { newValue in
                                viewModel.subtitleBottomOffset = newValue
                                viewModel.saveSettings(context: modelContext)
                            }
                        )
                    ) {
                        ForEach(SettingsViewModel.subtitleBottomOffsetOptions, id: \.self) { offset in
                            Text("\(Int(offset)) pt").tag(offset)
                        }
                    }
                }
            }
            .listStyle(.grouped)
            .auraSettingsScrollMargins()
        }
        .auraSettingsNavigationHeader("Size & Position")
    }
}

private struct SettingsCustomFontsView: View {
    @Environment(\.modelContext) private var modelContext
    let viewModel: SettingsViewModel
    @Binding var showPhoneQRSetup: Bool

    var body: some View {
        ZStack {
            AuraColorSystem.charcoalCanvas.ignoresSafeArea()

            List {
                Section {
                    Button {
                        showPhoneQRSetup = true
                    } label: {
                        Label("Import Font from Phone (QR)", systemImage: "qrcode")
                    }
                }

                Section("Available Fonts") {
                    ForEach(SettingsViewModel.fontNameOptions, id: \.self) { fontName in
                        let isSelected = viewModel.subtitleFontName == fontName
                        let sampleStyle = SubtitleStyle(
                            fontSize: 22,
                            fontWeight: viewModel.subtitleFontWeight,
                            fontName: fontName,
                            textColor: viewModel.subtitleTextColor,
                            textOpacity: viewModel.subtitleTextOpacity
                        )

                        Button {
                            viewModel.subtitleFontName = fontName
                            viewModel.saveSettings(context: modelContext)
                        } label: {
                            HStack {
                                Text(fontName)
                                    .lineLimit(1)

                                Spacer()

                                Text("Aa · خط الترجمة")
                                    .font(sampleStyle.font)
                                    .foregroundStyle(sampleStyle.colorValue)
                                    .lineLimit(1)

                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .fontWeight(.bold)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.grouped)
            .auraSettingsScrollMargins()
        }
        .auraSettingsNavigationHeader("Custom Fonts")
    }
}

private struct SettingsLanguagePickerView: View {
    @Environment(\.modelContext) private var modelContext
    let title: String
    @Binding var selection: String
    let viewModel: SettingsViewModel

    var body: some View {
        ZStack {
            AuraColorSystem.charcoalCanvas.ignoresSafeArea()

            List {
                Section(title) {
                    ForEach(SettingsViewModel.languageOptions, id: \.code) { lang in
                        let isSelected = selection == lang.code
                        Button {
                            selection = lang.code
                            viewModel.saveSettings(context: modelContext)
                        } label: {
                            HStack {
                                Text(lang.name)
                                Spacer()
                                Text(lang.code.uppercased())
                                    .foregroundStyle(.secondary)
                                    .padding(.trailing, 8)
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .fontWeight(.bold)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.grouped)
            .auraSettingsScrollMargins()
        }
        .auraSettingsNavigationHeader(title)
    }
}

private struct SettingsHomeLayoutView: View {
    @Environment(\.modelContext) private var modelContext
    let layoutStore: HomeCatalogLayoutStore
    let viewModel: SettingsViewModel
    @State private var editingLayoutRow: HomeCatalogRowConfig? = nil
    @State private var editingLayoutRowDraft: String = ""

    var body: some View {
        let rows = layoutStore.rows

        ZStack {
            AuraColorSystem.charcoalCanvas.ignoresSafeArea()

            List {
                Section {
                    Button {
                        layoutStore.resetToDefault()
                        viewModel.syncHomeLayoutFromStore(layoutStore, context: modelContext)
                    } label: {
                        Label("Reset Home Layout to Default Order", systemImage: "arrow.counterclockwise")
                    }
                } footer: {
                    Text("Reorder, rename (Arabic or English), or hide built-in and JSON addon shelves on Home.")
                }

                if rows.isEmpty {
                    Section("Home Shelves") {
                        Text("No catalog shelves registered yet. Visit Home to populate built-in and JSON addon rows.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        Section {
                            Toggle(
                                "Show on Home",
                                isOn: Binding(
                                    get: { row.isVisible },
                                    set: { _ in
                                        layoutStore.toggleVisibility(id: row.id)
                                        viewModel.syncHomeLayoutFromStore(layoutStore, context: modelContext)
                                    }
                                )
                            )

                            Button {
                                layoutStore.moveUp(id: row.id)
                                viewModel.syncHomeLayoutFromStore(layoutStore, context: modelContext)
                            } label: {
                                Label("Move Up", systemImage: "arrow.up")
                            }
                            .disabled(index == 0)

                            Button {
                                layoutStore.moveDown(id: row.id)
                                viewModel.syncHomeLayoutFromStore(layoutStore, context: modelContext)
                            } label: {
                                Label("Move Down", systemImage: "arrow.down")
                            }
                            .disabled(index + 1 >= rows.count)

                            Button {
                                editingLayoutRowDraft = row.customTitle ?? row.defaultTitle
                                editingLayoutRow = row
                            } label: {
                                LabeledContent("Rename Shelf", value: row.effectiveTitle)
                            }

                            if row.hasCustomTitle {
                                Button("Reset to \"\(row.defaultTitle)\"") {
                                    layoutStore.resetName(id: row.id)
                                    viewModel.syncHomeLayoutFromStore(layoutStore, context: modelContext)
                                }
                            }
                        } header: {
                            Text("\(index + 1). \(row.effectiveTitle)")
                        } footer: {
                            Text(row.hasCustomTitle ? "Renamed · Default: \(row.defaultTitle)" : row.sourceSubtitle)
                        }
                    }
                }
            }
            .listStyle(.grouped)
            .auraSettingsScrollMargins()
        }
        .auraSettingsNavigationHeader("Home Layout")
        .alert(
            "Rename Shelf",
            isPresented: Binding(
                get: { editingLayoutRow != nil },
                set: { if !$0 { editingLayoutRow = nil } }
            ),
            presenting: editingLayoutRow
        ) { row in
            TextField("Row Title (Arabic or English)", text: $editingLayoutRowDraft)
            Button("Save") {
                layoutStore.rename(id: row.id, to: editingLayoutRowDraft)
                viewModel.syncHomeLayoutFromStore(layoutStore, context: modelContext)
                editingLayoutRow = nil
            }
            if row.hasCustomTitle {
                Button("Reset Name") {
                    layoutStore.resetName(id: row.id)
                    viewModel.syncHomeLayoutFromStore(layoutStore, context: modelContext)
                    editingLayoutRow = nil
                }
            }
            Button("Cancel", role: .cancel) {
                editingLayoutRow = nil
            }
        } message: { row in
            Text("Enter a custom Arabic or English title for \(row.defaultTitle).")
        }
        .onAppear {
            _ = layoutStore.sync()
        }
    }
}

private struct SettingsBackupRestoreView: View {
    @Environment(\.modelContext) private var modelContext
    let viewModel: SettingsViewModel
    @Binding var showPhoneQRSetup: Bool

    var body: some View {
        ZStack {
            AuraColorSystem.charcoalCanvas.ignoresSafeArea()

            List {
                Section("Phone / Web Browser") {
                    Button {
                        showPhoneQRSetup = true
                    } label: {
                        Label("Open QR Backup & Restore Server", systemImage: "qrcode.viewfinder")
                    }
                }

                Section {
                    TextField(
                        "https://.../auratv-backup.json",
                        text: Binding(
                            get: { viewModel.backupRestoreURLInput },
                            set: { viewModel.backupRestoreURLInput = $0 }
                        )
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit {
                        Task {
                            await viewModel.restoreBackupFromURL(viewModel.backupRestoreURLInput, context: modelContext)
                        }
                    }

                    Button(viewModel.isRestoringBackup ? "Restoring..." : "Restore from Backup URL") {
                        Task {
                            await viewModel.restoreBackupFromURL(viewModel.backupRestoreURLInput, context: modelContext)
                        }
                    }
                    .disabled(viewModel.isRestoringBackup)

                    if viewModel.isRestoringBackup {
                        HStack(spacing: 12) {
                            ProgressView().tint(.white)
                            Text("Downloading and validating backup...")
                                .foregroundStyle(.secondary)
                        }
                    } else if let err = viewModel.backupRestoreErrorMessage, !err.isEmpty {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(AppPalette.errorInk)
                    } else if let ok = viewModel.backupRestoreStatusMessage, !ok.isEmpty {
                        Label(ok, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.white)
                    }
                } header: {
                    Text("Restore from Backup URL (.json)")
                } footer: {
                    Text("Export or restore settings, addons, Home layout, watch history, and artwork without iCloud.")
                }
            }
            .listStyle(.grouped)
            .auraSettingsScrollMargins()
        }
        .auraSettingsNavigationHeader("Backup & Restore")
    }
}

private extension View {
    func auraSettingsScrollMargins() -> some View {
        self
            .contentMargins(.horizontal, 240, for: .scrollContent)
            .contentMargins(.top, 32, for: .scrollContent)
    }

    func auraSettingsNavigationHeader(_ title: String) -> some View {
        self
            .navigationTitle(title)
            .toolbarTitleDisplayMode(.inline)
    }
}
