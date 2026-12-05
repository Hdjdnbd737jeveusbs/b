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
    case trakt = "Trakt"
    case artworkMetadata = "Artwork & Metadata"
    case quickSetup = "Quick Setup"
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
        case .trakt: return "checkmark.circle"
        case .artworkMetadata: return "photo.on.rectangle"
        case .quickSetup: return "qrcode"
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
        case .trakt:
            return "Scrobbling and watched history sync settings."
        case .artworkMetadata:
            return "Transparent title logos, artwork language preferences, and subtitle auto-sync."
        case .quickSetup:
            return "Paste any Stremio, AIOStreams, or Nuvio manifest URL directly or scan QR from phone."
        case .about:
            return "AuraTV build details, video engine, and design specifications."
        }
    }
}

// MARK: - Native tvOS Settings View

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var artworkOverrides: [CustomArtwork]
    @State private var viewModel = SettingsViewModel()

    @State private var selectedCategory: SettingsCategory = .playback
    @State private var showSavedAlert: Bool = false
    @State private var showPhoneQRSetup: Bool = false
    @State private var layoutStore = HomeCatalogLayoutStore.shared
    @State private var cacheService = CacheMaintenanceService.shared

    // Native Confirmation Dialogs
    @State private var showClearCacheConfirmation: Bool = false
    @State private var showClearHistoryConfirmation: Bool = false
    @State private var showClearWatchlistConfirmation: Bool = false
    @State private var showRestoreArtworkConfirmation: Bool = false
    @State private var pendingAddonRemoval: InstalledJSONAddon? = nil

    @FocusState private var focusedCategory: SettingsCategory?

    private var visibleCategories: [SettingsCategory] {
        SettingsCategory.allCases.filter { $0 != .quickSetup }
    }

    var body: some View {
        ZStack {
            AuraDynamicBackgroundView(
                styleSetting: viewModel.backgroundStyle,
                fallbackBackdropURL: viewModel.ambientBannerBackdropPath.flatMap {
                    TMDBService.shared.imageURL(path: $0, size: "w780")
                }
            )

            HStack(alignment: .top, spacing: 52) {
                leftSidebarColumn
                    .frame(width: 440, alignment: .leading)
                    .focusSection()

                rightFormPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .focusSection()
            }
            .padding(.horizontal, 84)
            .padding(.top, 92)
            .padding(.bottom, 56)
        }
        .ignoresSafeArea()
        .defaultFocus($focusedCategory, .playback)
        .onAppear {
            if focusedCategory == nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    if focusedCategory == nil {
                        focusedCategory = selectedCategory
                    }
                }
            }
        }
        .task {
            viewModel.loadSettings(context: modelContext)
            await viewModel.loadAmbientBannerIfNeeded()
            await cacheService.refreshCacheSize()
        }
        .onChange(of: selectedCategory) { _, newCat in
            if newCat == .library {
                cacheService.clearStatusMessage()
                Task {
                    await cacheService.refreshCacheSize()
                }
            }
        }
        .onChange(of: focusedCategory) { _, newCat in
            if let newCat {
                withAnimation(AuraMotion.quickSpring) {
                    selectedCategory = newCat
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
        }
        .onDisappear {
            viewModel.saveSettings(context: modelContext)
        }
    }

    // MARK: - Left Category Navigation Rail

    private var leftSidebarColumn: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Settings")
                .font(.system(size: 50, weight: .bold))
                .foregroundStyle(.white)
                .padding(.leading, 14)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 6) {
                    ForEach(visibleCategories) { category in
                        let isFocused = focusedCategory == category
                        let isSelected = selectedCategory == category

                        Button {
                            selectedCategory = category
                        } label: {
                            HStack(spacing: 18) {
                                Image(systemName: category.iconName)
                                    .font(.system(size: 24, weight: .medium))
                                    .frame(width: 32)

                                Text(category.rawValue)
                                    .font(.system(size: 26, weight: (isFocused || isSelected) ? .semibold : .medium))
                                    .lineLimit(1)

                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(isFocused ? Color.black : Color.white.opacity(isSelected ? 0.96 : 0.72))
                            .padding(.horizontal, 22)
                            .padding(.vertical, 17)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background {
                                if isFocused {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(Color.white)
                                } else if isSelected {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(.ultraThinMaterial)
                                        .environment(\.colorScheme, .dark)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                .fill(Color.auraDarkGlassTint)
                                        )
                                }
                            }
                            .overlay {
                                if isSelected && !isFocused {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(Color.auraGlassBorder, lineWidth: 1)
                                }
                            }
                            .scaleEffect(isFocused ? 1.03 : 1.0)
                            .animation(AuraMotion.quickSpring, value: isFocused)
                        }
                        .buttonStyle(AuraButtonStyle())
                        .focusEffectDisabled()
                        .focused($focusedCategory, equals: category)
                        .auraLeftEdgeSidebarTrigger()
                    }
                }
                .padding(.vertical, 6)
            }
        }
    }

    // MARK: - Right Column (Native Grouped tvOS Form)

    private var rightFormPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 14) {
                    Image(systemName: selectedCategory.iconName)
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                    Text(selectedCategory.rawValue)
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(.white)
                }

                Text(selectedCategory.summarySubtitle)
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(Color.auraSecondaryText)
                    .lineLimit(2)
            }
            .padding(.horizontal, 16)

            Form {
                categorySections(for: selectedCategory)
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

    @ViewBuilder
    private func nativeToggle(_ title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Native Grouped Category Sections

    @ViewBuilder
    private func categorySections(for category: SettingsCategory) -> some View {
        switch category {
        case .playback:
            Section("Playback & Resume") {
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

                nativeToggle(
                    "Smart Auto-Play Best Stream",
                    subtitle: "Short-press Play picks the best HDR10+ / Remux stream automatically. Long-press Play opens manual picker.",
                    isOn: persistedBinding(\.autoPlayBestStream)
                )

                nativeToggle(
                    "Play at Once (Auto-Play First Stream)",
                    subtitle: "Preserves exact AIOStreams order and starts playing the first returned stream automatically.",
                    isOn: persistedBinding(\.playAtOnce)
                )
            }

            Section("Player & Audio") {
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

                nativeToggle(
                    "Dialogue Boost",
                    subtitle: "Boosts speech clarity (1–4 kHz), softens heavy bass (< 150 Hz), and applies gentle dynamics compression.",
                    isOn: persistedBinding(\.dialogueBoostEnabled)
                )

                nativeToggle(
                    "Lossless Multichannel Audio",
                    subtitle: "Bridge TrueHD and DTS tracks up to 7.1 lossless LPCM/FLAC.",
                    isOn: persistedBinding(\.losslessMultichannelAudio)
                )

                nativeToggle(
                    "TrueHD Atmos & DTS:X",
                    subtitle: "Enable spatial height and object audio rendering when supported.",
                    isOn: persistedBinding(\.objectAudioEnabled)
                )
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

            Section("Dynamic Range & Caching") {
                nativeToggle(
                    "Dolby Vision Enabled",
                    subtitle: "Present Dolby Vision on compatible displays.",
                    isOn: persistedBinding(\.dolbyVisionEnabled)
                )

                nativeToggle(
                    "Dolby Vision Profile 7 to HDR10 Fallback",
                    subtitle: "Convert Profile 7 enhancement streams to HDR10 for incompatible displays.",
                    isOn: persistedBinding(\.dolbyVisionP7ToHDR10Fallback)
                )

                nativeToggle(
                    "HDR Enabled",
                    subtitle: "Allow HDR10 and HLG dynamic range output; turn off to force SDR tone-mapping.",
                    isOn: persistedBinding(\.hdrEnabled)
                )

                nativeToggle(
                    "Match Content Frame Rate",
                    subtitle: "Automatically switch display refresh rate and dynamic range criteria.",
                    isOn: persistedBinding(\.matchContentFrameRate)
                )

                nativeToggle(
                    "Seek Cache",
                    subtitle: "Spools read-ahead cache (2–4 GB) to temporary disk while keeping RAM within safe tvOS limits.",
                    isOn: persistedBinding(\.seekCacheEnabled)
                )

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
            }

        case .subtitles:
            Section("Style, Fonts & Languages") {
                NavigationLink {
                    SettingsSubtitleStylePreviewView(viewModel: viewModel)
                } label: {
                    LabeledContent("Style & Preview") {
                        Text("\(viewModel.subtitleTextColor) · \(Int((viewModel.subtitleTextOpacity * 100).rounded()))%")
                    }
                }

                NavigationLink {
                    SettingsSubtitleSizePositionView(viewModel: viewModel)
                } label: {
                    LabeledContent("Size & Position") {
                        Text("\(Int(viewModel.subtitleFontSize)) pt · \(viewModel.subtitleFontWeight)")
                    }
                }

                NavigationLink {
                    SettingsCustomFontsView(viewModel: viewModel, showPhoneQRSetup: $showPhoneQRSetup)
                } label: {
                    LabeledContent("Custom Fonts", value: viewModel.subtitleFontName)
                }

                NavigationLink {
                    SettingsLanguagePickerView(
                        title: "First Language",
                        selection: persistedBinding(\.subtitleLanguage),
                        viewModel: viewModel
                    )
                } label: {
                    LabeledContent("First Language", value: viewModel.displayLanguageName(for: viewModel.subtitleLanguage))
                }

                NavigationLink {
                    SettingsLanguagePickerView(
                        title: "Second Language",
                        selection: persistedBinding(\.secondarySubtitleLanguage),
                        viewModel: viewModel
                    )
                } label: {
                    LabeledContent("Second Language", value: viewModel.displayLanguageName(for: viewModel.secondarySubtitleLanguage))
                }
            }

            Section("Behavior & Arabic Engine") {
                Picker("Turn On Subtitles", selection: persistedBinding(\.subtitleAutoMode)) {
                    ForEach(SettingsViewModel.subtitleAutoOptions, id: \.self) { mode in
                        Text(mode).tag(mode)
                    }
                }

                nativeToggle(
                    "Fix Arabic RTL Alignment",
                    subtitle: "Applies proper right-to-left directional embedding to Arabic subtitle lines.",
                    isOn: persistedBinding(\.fixArabicRTL)
                )

                nativeToggle(
                    "Fix Reversed Punctuation",
                    subtitle: "Anchors commas, periods, dashes, and question marks on Arabic lines.",
                    isOn: persistedBinding(\.fixReversedPunctuation)
                )
            }

            Section("AI Live Subtitle Translation") {
                nativeToggle(
                    "AI Live Subtitle Translation",
                    subtitle: "Translates upcoming SRT/VTT lines in batches ahead of playback (leaves ASS & PGS untouched).",
                    isOn: persistedBinding(\.aiTranslationEnabled)
                )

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
            }

        case .skipIntroCredits:
            Section("Intro, Recap & End Credits") {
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

                nativeToggle(
                    "Use IntroDB",
                    subtitle: "Ask online database for community intro, recap, and credits markers.",
                    isOn: persistedBinding(\.useIntroDB)
                )
            }

        case .appearance:
            Section("Home Screen") {
                NavigationLink {
                    SettingsHomeLayoutView(layoutStore: layoutStore, viewModel: viewModel)
                } label: {
                    LabeledContent("Home Layout & Row Order") {
                        Text("\(layoutStore.rows.filter(\.isVisible).count) of \(layoutStore.rows.count) rows")
                    }
                }

                nativeToggle(
                    "Show TV Shows Row",
                    subtitle: "Displays the built-in TV Shows shelf on Home. Reorder rows in Home Layout & Row Order.",
                    isOn: persistedBinding(\.showHomeTVShowsRow)
                )

                nativeToggle(
                    "Show Movies Row",
                    subtitle: "Displays the built-in Movies shelf on Home. Reorder rows in Home Layout & Row Order.",
                    isOn: persistedBinding(\.showHomeMoviesRow)
                )

                Picker("Home Hero Layout", selection: persistedBinding(\.homeHeroStyle)) {
                    ForEach(SettingsViewModel.homeLayoutOptions, id: \.self) { style in
                        Text(style).tag(style)
                    }
                }

                nativeToggle(
                    "Auto-Play Muted Trailers on Focus",
                    subtitle: "Expands focused Home cards and plays muted TMDB trailer previews after 2 seconds.",
                    isOn: persistedBinding(\.autoPlayMutedTrailers)
                )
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

                Picker("Interface Language", selection: persistedBinding(\.preferredLanguage)) {
                    ForEach(SettingsViewModel.languageOptions, id: \.code) { lang in
                        Text(lang.name).tag(lang.code)
                    }
                }
            }

            Section("Spoilers & Watched Status") {
                nativeToggle(
                    "Show Watched Indicator",
                    subtitle: "Displays a small checkmark badge on watched movie and series posters.",
                    isOn: persistedBinding(\.showWatchedIndicators)
                )

                nativeToggle(
                    "Blur Unwatched Episode Thumbnails",
                    subtitle: "Blurs Series episode thumbnails for unwatched episodes until watched or revealed.",
                    isOn: persistedBinding(\.blurUnwatchedEpisodeThumbnails)
                )

                nativeToggle(
                    "Hide Unwatched Episode Descriptions",
                    subtitle: "Hides Series episode synopses on unwatched episodes until watched, focused, or revealed.",
                    isOn: persistedBinding(\.hideUnwatchedEpisodeDescriptions)
                )
            }

        case .library:
            jsonAddonFormSections

            Section("Backup & Data") {
                NavigationLink {
                    SettingsBackupRestoreView(viewModel: viewModel, showPhoneQRSetup: $showPhoneQRSetup)
                } label: {
                    LabeledContent("Backup & Restore", value: "QR Server / JSON URL")
                }

                Button("Export Watch History (JSON)") {
                    _ = viewModel.exportWatchHistory(context: modelContext)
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
            Section("Trakt Sync") {
                TextField("Trakt Username", text: $viewModel.traktUsername)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                nativeToggle(
                    "Scrobble to Trakt",
                    subtitle: "Automatically updates Trakt progress and watched status at 80%.",
                    isOn: persistedBinding(\.traktScrobbleEnabled)
                )

                LabeledContent("Auto-Sync Threshold", value: "80%")

                Button("Save Trakt Settings") {
                    viewModel.saveSettings(context: modelContext)
                    showSavedAlert = true
                }
            }

        case .artworkMetadata:
            Section("Artwork & Subtitles") {
                nativeToggle(
                    "Official TMDB Logos on Home",
                    subtitle: "Uses transparent studio title artwork in the Home hero banner.",
                    isOn: persistedBinding(\.includeLogosInHome)
                )

                Picker("Preferred Logo Language", selection: persistedBinding(\.preferredArtworkLanguage)) {
                    ForEach(SettingsViewModel.artworkLanguageOptions, id: \.self) { lang in
                        Text(lang).tag(lang)
                    }
                }

                nativeToggle(
                    "Auto-Sync External Subtitles",
                    subtitle: "Aligns downloaded SRT/VTT timing automatically when opening playback.",
                    isOn: persistedBinding(\.autoSyncSubtitles)
                )

                Button("Restore All Default Artwork (\(artworkOverrides.count))", role: .destructive) {
                    showRestoreArtworkConfirmation = true
                }
            }

        case .quickSetup:
            Section("Quick Setup") {
                Button {
                    showPhoneQRSetup = true
                } label: {
                    Label("Setup via Phone (QR Code)", systemImage: "qrcode.viewfinder")
                }
            }

        case .about:
            Section("Application") {
                LabeledContent("Application", value: "AuraTV 1.0.0")
                LabeledContent("Target Platform", value: "Apple TV 4K (tvOS 18+)")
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

            Form {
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

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(preset.name)
                                    Text(preset.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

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
        }
        .navigationTitle("Style & Preview")
    }
}

private struct SettingsSubtitleSizePositionView: View {
    @Environment(\.modelContext) private var modelContext
    let viewModel: SettingsViewModel

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            Form {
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
        }
        .navigationTitle("Size & Position")
    }
}

private struct SettingsCustomFontsView: View {
    @Environment(\.modelContext) private var modelContext
    let viewModel: SettingsViewModel
    @Binding var showPhoneQRSetup: Bool

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            Form {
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
                            fontSize: 24,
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
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(fontName)
                                        .font(.headline)
                                    Text("Sample subtitle text · خط الترجمة")
                                        .font(sampleStyle.font)
                                        .foregroundStyle(sampleStyle.colorValue)
                                }

                                Spacer()

                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .fontWeight(.bold)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Custom Fonts")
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

            Form {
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
        }
        .navigationTitle(title)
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

            Form {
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
        }
        .navigationTitle("Home Layout")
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

            Form {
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
        }
        .navigationTitle("Backup & Restore")
    }
}
