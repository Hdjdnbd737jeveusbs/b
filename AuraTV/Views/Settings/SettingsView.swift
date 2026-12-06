import SwiftUI
import SwiftData

// MARK: - Settings Categories

enum SettingsCategory: String, CaseIterable, Identifiable {
    case playback = "Playback"
    case subtitles = "Subtitles"
    case skipIntroCredits = "Skip Intro & Credits"
    case appearance = "Appearance"
    case library = "Library"
    case serversAccounts = "Servers & Accounts"
    case artworkMetadata = "Artwork & Metadata"
    case about = "About"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .playback: return "play.rectangle"
        case .subtitles: return "captions.bubble"
        case .skipIntroCredits: return "forward.end"
        case .appearance: return "circle.lefthalf.filled"
        case .library: return "books.vertical"
        case .serversAccounts: return "list.bullet.rectangle"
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
            return "What happens at intros, recaps and end credits."
        case .appearance:
            return "Interface language, Home layout, Movies layout, and spoiler protection."
        case .library:
            return "Preferred quality, JSON addons, backup & restore, and watch history."
        case .serversAccounts:
            return "TMDB, AIOStreams, Stremio, Nuvio addons, MDBList ratings, and subtitle keys."
        case .artworkMetadata:
            return "Transparent title logos, artwork language preferences, and subtitle auto-sync."
        case .about:
            return "AuraTV build details, video engine, and design specifications."
        }
    }
}

// MARK: - Native tvOS Settings View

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
    @Query private var artworkOverrides: [CustomArtwork]
    @State private var viewModel = SettingsViewModel()

    @SceneStorage("auratv.settingsCategoryRaw") private var storedCategoryRaw: String = SettingsCategory.playback.rawValue
    @State private var navMemory = AuraNavigationMemory.shared
    @State private var showSavedAlert: Bool = false
    @State private var showPhoneQRSetup: Bool = false
    @State private var layoutStore = HomeCatalogLayoutStore.shared
    @State private var cacheService = CacheMaintenanceService.shared
    @State private var refreshCoordinator = AuraLibraryRefreshCoordinator.shared
    @State private var catalogPrefs = AuraCatalogPreferences.shared

    // Native Confirmation Dialogs
    @State private var showClearCacheConfirmation: Bool = false
    @State private var showClearHistoryConfirmation: Bool = false
    @State private var showClearWatchlistConfirmation: Bool = false
    @State private var showRestoreArtworkConfirmation: Bool = false
    @State private var pendingAddonRemoval: InstalledJSONAddon? = nil

    @FocusState private var focusedCategory: SettingsCategory?
    @FocusState private var focusedRowID: String?
    @State private var focusRestoreTask: Task<Void, Never>?

    private var visibleCategories: [SettingsCategory] {
        SettingsCategory.allCases
    }

    private var rememberedCategory: SettingsCategory {
        if let saved = SettingsCategory(rawValue: storedCategoryRaw) {
            return saved
        }
        return .playback
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(visibleCategories) { category in
                        NavigationLink(value: category) {
                            HStack(spacing: 18) {
                                Image(systemName: category.iconName)
                                    .font(.title3.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.88))
                                    .frame(width: 34)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(category.rawValue)
                                        .font(.headline)
                                        .foregroundStyle(.white)
                                        .lineLimit(1)

                                    Text(category.summarySubtitle)
                                        .font(.subheadline)
                                        .foregroundStyle(Color.auraSecondaryText)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.vertical, 6)
                        }
                        .focused($focusedCategory, equals: category)
                    }
                }
            }
            .listStyle(.grouped)
            .auraSettingsScrollMargins()
            .auraSettingsNavigationHeader("Settings")
            .background { settingsBackground }
            .defaultFocus($focusedCategory, rememberedCategory)
            .navigationDestination(for: SettingsCategory.self) { category in
                Form {
                    categorySections(for: category)
                }
                .formStyle(.grouped)
                .auraSettingsScrollMargins()
                .auraSettingsNavigationHeader(category.rawValue)
                .background { settingsBackground }
                .onAppear {
                    storedCategoryRaw = category.rawValue
                    if category == .library {
                        cacheService.clearStatusMessage()
                        Task {
                            await cacheService.refreshCacheSize()
                        }
                    }
                }
            }
        }
        .onAppear {
            if focusedCategory == nil && focusedRowID == nil {
                focusRestoreTask?.cancel()
                focusRestoreTask = Task { @MainActor in
                    await Task.yield()
                    guard !Task.isCancelled, focusedCategory == nil, focusedRowID == nil else { return }
                    restoreRememberedSettingsFocus()
                }
            }
        }
        .onDisappear {
            focusRestoreTask?.cancel()
        }
        .task {
            viewModel.loadSettings(context: modelContext)
            await cacheService.refreshCacheSize()
        }
        .onChange(of: focusedCategory) { _, newCat in
            if let newCat {
                AuraNavigationMemory.shared.recordFocus(
                    tab: Self.focusMemoryTabKey,
                    itemId: Self.categoryFocusID(for: newCat)
                )
            }
        }
        .onChange(of: focusedRowID) { _, newRowID in
            if let newRowID {
                AuraNavigationMemory.shared.recordFocus(
                    tab: Self.focusMemoryTabKey,
                    itemId: newRowID
                )
            }
        }
        .onChange(of: navMemory.restoreTick(for: Self.focusMemoryTabKey)) { _, _ in
            restoreRememberedSettingsFocus()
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
            .presentationBackground(Color.black)
            .preferredColorScheme(.dark)
        }
        .onDisappear {
            viewModel.saveSettings(context: modelContext)
        }
    }

    private func restoreRememberedSettingsFocus() {
        let targetID = AuraNavigationMemory.shared.lastFocusedId(for: Self.focusMemoryTabKey)
        if let targetID, targetID.hasPrefix("settings_row_") {
            DispatchQueue.main.async {
                focusedRowID = targetID
            }
        } else if let category = Self.category(forFocusID: targetID) {
            DispatchQueue.main.async {
                focusedCategory = category
            }
        } else {
            DispatchQueue.main.async {
                focusedCategory = rememberedCategory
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
        Color.black
            .ignoresSafeArea()
    }

    // MARK: - Native Grouped Category Sections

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
                NavigationLink {
                    SettingsSubtitleStylePreviewView(viewModel: viewModel)
                        .onDisappear {
                            AuraNavigationMemory.shared.requestRestoreFocus(for: Self.focusMemoryTabKey)
                        }
                } label: {
                    LabeledContent("Style & Preview") {
                        Text("\(viewModel.subtitleTextColor) · \(Int((viewModel.subtitleTextOpacity * 100).rounded()))%")
                    }
                }
                .focused($focusedRowID, equals: "settings_row_style_preview")

                NavigationLink {
                    SettingsSubtitleSizePositionView(viewModel: viewModel)
                        .onDisappear {
                            AuraNavigationMemory.shared.requestRestoreFocus(for: Self.focusMemoryTabKey)
                        }
                } label: {
                    LabeledContent("Size & Position") {
                        Text("\(Int(viewModel.subtitleFontSize)) pt · \(viewModel.subtitleFontWeight)")
                    }
                }
                .focused($focusedRowID, equals: "settings_row_size_position")

                NavigationLink {
                    SettingsCustomFontsView(viewModel: viewModel, showPhoneQRSetup: $showPhoneQRSetup)
                        .onDisappear {
                            AuraNavigationMemory.shared.requestRestoreFocus(for: Self.focusMemoryTabKey)
                        }
                } label: {
                    LabeledContent("Custom Fonts", value: viewModel.subtitleFontName)
                }
                .focused($focusedRowID, equals: "settings_row_custom_fonts")

                NavigationLink {
                    SettingsLanguagePickerView(
                        title: "First Language",
                        selection: persistedBinding(\.subtitleLanguage),
                        viewModel: viewModel
                    )
                    .onDisappear {
                        AuraNavigationMemory.shared.requestRestoreFocus(for: Self.focusMemoryTabKey)
                    }
                } label: {
                    LabeledContent("First Language", value: viewModel.displayLanguageName(for: viewModel.subtitleLanguage))
                }
                .focused($focusedRowID, equals: "settings_row_first_language")

                NavigationLink {
                    SettingsLanguagePickerView(
                        title: "Second Language",
                        selection: persistedBinding(\.secondarySubtitleLanguage),
                        viewModel: viewModel
                    )
                    .onDisappear {
                        AuraNavigationMemory.shared.requestRestoreFocus(for: Self.focusMemoryTabKey)
                    }
                } label: {
                    LabeledContent("Second Language", value: viewModel.displayLanguageName(for: viewModel.secondarySubtitleLanguage))
                }
                .focused($focusedRowID, equals: "settings_row_second_language")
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
            } header: {
                Text("Intro, Recap & End Credits")
            } footer: {
                Text("Configures skip prompts and chapter detection behavior during playback.")
            }

        case .appearance:
            Section {
                NavigationLink {
                    SettingsHomeLayoutView(layoutStore: layoutStore, viewModel: viewModel)
                        .onDisappear {
                            AuraNavigationMemory.shared.requestRestoreFocus(for: Self.focusMemoryTabKey)
                        }
                } label: {
                    LabeledContent("Home Layout & Row Order") {
                        Text("\(layoutStore.rows.filter(\.isVisible).count) of \(layoutStore.rows.count) rows")
                    }
                }
                .focused($focusedRowID, equals: "settings_row_home_layout")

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
                .accessibilityIdentifier("settings-refresh-library")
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
                NavigationLink {
                    SettingsBackupRestoreView(viewModel: viewModel, showPhoneQRSetup: $showPhoneQRSetup)
                        .onDisappear {
                            AuraNavigationMemory.shared.requestRestoreFocus(for: Self.focusMemoryTabKey)
                        }
                } label: {
                    LabeledContent("Backup & Restore", value: "QR Server / JSON URL")
                }
                .focused($focusedRowID, equals: "settings_row_backup_restore")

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
            Color.black.ignoresSafeArea()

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
            Color.black.ignoresSafeArea()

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
            Color.black.ignoresSafeArea()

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
                            if fontName == "The Year of The Camel" {
                                viewModel.subtitleFontWeight = "Medium"
                                viewModel.subtitleFontSize = 58
                            }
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
            Color.black.ignoresSafeArea()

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
            Color.black.ignoresSafeArea()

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
            Color.black.ignoresSafeArea()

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
