import SwiftUI
import AVKit
import UIKit

// MARK: - Player HUD View (Zero-Blast-Radius 10-Foot tvOS HUD + Isolated Timeline & Menus)

struct PlayerHUDView: View {
    @Bindable var viewModel: PlayerViewModel
    @FocusState private var focusedControl: HUDFocusTarget?

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        ZStack {
            // Static top scrim + title logo (plain value props -> never re-evaluates on focus or time ticks)
            VStack {
                PlayerHUDTopBar(
                    title: viewModel.title,
                    mediaType: viewModel.mediaType,
                    tmdbId: viewModel.tmdbId,
                    logoPath: viewModel.logoPath,
                    seasonNumber: viewModel.seasonNumber,
                    episodeNumber: viewModel.episodeNumber,
                    episodeTitle: viewModel.episodeTitle
                )
                Spacer()
            }
            .allowsHitTesting(false)

            // Bottom Control Bar + Isolated Timeline Scrubber
            VStack {
                Spacer()
                PlayerHUDBottomBar(
                    viewModel: viewModel,
                    isDisabled: viewModel.hasActiveModalOverlay,
                    focusedControl: $focusedControl
                )
            }
        }
        .ignoresSafeArea()
        .defaultFocus($focusedControl, Optional(viewModel.requestedHUDFocusControl ?? .subtitles))
        .onAppear {
            applyRequestedHUDFocus(fallback: .subtitles)
        }
        .onChange(of: focusedControl) { _, control in
            if control != nil && !viewModel.hasActiveModalOverlay {
                viewModel.resetHUDTimer()
            }
        }
        .onChange(of: viewModel.hasActiveModalOverlay) { _, isModalOpen in
            if isModalOpen {
                viewModel.pauseHUDTimer()
                focusedControl = nil
            } else {
                applyRequestedHUDFocus(fallback: viewModel.lastOpenedModalControl ?? .subtitles)
            }
        }
        .onChange(of: viewModel.focusRestoreNonce) { _, _ in
            guard !viewModel.hasActiveModalOverlay else { return }
            applyRequestedHUDFocus(fallback: viewModel.requestedHUDFocusControl ?? .subtitles)
        }
    }

    private func applyRequestedHUDFocus(fallback: HUDFocusTarget) {
        let target = viewModel.requestedHUDFocusControl ?? fallback
        focusedControl = target
        DispatchQueue.main.async {
            guard !viewModel.hasActiveModalOverlay else { return }
            focusedControl = target
            if viewModel.requestedHUDFocusControl == target {
                viewModel.requestedHUDFocusControl = nil
            }
        }
    }
}

// MARK: - Top Bar (Plain Value Props — Zero Observation Subscriptions)

private struct PlayerHUDTopBar: View {
    let title: String
    let mediaType: String
    let tmdbId: Int
    var logoPath: String? = nil
    let seasonNumber: Int?
    let episodeNumber: Int?
    let episodeTitle: String?

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                gradient: Gradient(colors: [Color.black.opacity(0.84), .clear]),
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 170)

            VStack(alignment: .leading, spacing: 8) {
                if tmdbId > 0 {
                    TitleLogoView(
                        title: title,
                        mediaType: mediaType == "series" ? "tv" : mediaType,
                        tmdbId: tmdbId,
                        preloadedLogoPath: logoPath,
                        maxWidth: 440,
                        maxHeight: 42,
                        fallbackFontSize: 36,
                        alignment: .leading
                    )
                } else {
                    Text(title.uppercased())
                        .font(.title2.bold())
                        .tracking(6)
                        .foregroundStyle(.white)
                }

                if mediaType == "series",
                   let season = seasonNumber,
                   let episode = episodeNumber {
                    HStack(spacing: 10) {
                        Text("S\(season) • E\(episode)")
                            .font(.headline)
                            .foregroundStyle(.white.opacity(0.88))

                        if let epTitle = episodeTitle, !epTitle.isEmpty {
                            Text("—")
                                .foregroundStyle(.white.opacity(0.5))
                            Text(epTitle)
                                .font(.headline.weight(.medium))
                                .foregroundStyle(.white.opacity(0.82))
                                .lineLimit(1)
                        }
                    }
                }
            }
            .padding(.horizontal, 80)
            .padding(.top, 44)
        }
    }
}

// MARK: - Bottom Action Buttons & Timeline Bar (Zero Subscriptions to Time, Subtitles, or Menu Focus)

private struct PlayerHUDBottomBar: View {
    @Bindable var viewModel: PlayerViewModel
    let isDisabled: Bool
    var focusedControl: FocusState<HUDFocusTarget?>.Binding
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var hudNamespace

    private var audioTrackBinding: Binding<Int> {
        Binding(
            get: { viewModel.selectedAudioTrackId },
            set: { trackId in
                viewModel.selectAudioTrack(trackId)
                viewModel.resetHUDTimer()
            }
        )
    }

    private var aspectRatioBinding: Binding<AspectRatioMode> {
        Binding(
            get: { viewModel.aspectRatioMode },
            set: { newMode in
                viewModel.aspectRatioMode = newMode
                viewModel.resetHUDTimer()
            }
        )
    }

    private var speedBinding: Binding<Double> {
        Binding(
            get: { viewModel.playbackRate },
            set: { newRate in
                viewModel.playbackRate = newRate
                viewModel.resetHUDTimer()
            }
        )
    }

    private var sleepTimerBinding: Binding<Int> {
        Binding(
            get: { viewModel.sleepTimerOption },
            set: { newOption in
                viewModel.setSleepTimer(option: newOption)
                viewModel.resetHUDTimer()
            }
        )
    }

    private static func sleepOptionLabel(_ option: Int) -> String {
        if option == 0 { return "Off" }
        if option == -1 { return "End of Episode" }
        return "\(option) min"
    }

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        ZStack(alignment: .bottom) {
            LinearGradient(
                gradient: Gradient(colors: [.clear, Color.black.opacity(0.82)]),
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 220)

            VStack(spacing: 28) {
                HStack {
                    Spacer()
                    GlassEffectContainer(spacing: 26) {
                        HStack(spacing: 26) {
                            PlayerHUDIconButton(
                                icon: "captions.bubble",
                                accessibilityLabel: "Subtitles",
                                control: .subtitles,
                                focusedControl: focusedControl
                            ) {
                                viewModel.lastOpenedModalControl = .subtitles
                                viewModel.pauseHUDTimer()
                                withAnimation(AuraMotion.adaptive(AuraFocusStyle.overlaySpring, reduceMotion: reduceMotion)) {
                                    viewModel.showSubtitlePicker = true
                                    viewModel.showInfoPanel = false
                                }
                            }
                            .glassEffectID("hud_subtitles", in: hudNamespace)

                            PlayerHUDIconButton(
                                textLabel: "Aa",
                                accessibilityLabel: "Subtitle Appearance",
                                control: .subtitleStyle,
                                focusedControl: focusedControl
                            ) {
                                viewModel.lastOpenedModalControl = .subtitleStyle
                                viewModel.pauseHUDTimer()
                                withAnimation(AuraMotion.adaptive(AuraFocusStyle.overlaySpring, reduceMotion: reduceMotion)) {
                                    viewModel.showSubtitleStyleSheet = true
                                    viewModel.showSubtitlePicker = false
                                    viewModel.showInfoPanel = false
                                }
                                viewModel.refreshSubtitleHUDShift()
                            }
                            .glassEffectID("hud_subtitle_style", in: hudNamespace)

                            Menu {
                                if viewModel.availableAudioTracks.isEmpty {
                                    Button {} label: {
                                        Label("Default Audio Track", systemImage: "checkmark")
                                    }
                                    .disabled(true)
                                } else {
                                    Picker("Audio Track", selection: audioTrackBinding) {
                                        ForEach(viewModel.availableAudioTracks) { track in
                                            Text(track.displayName).tag(track.id)
                                        }
                                    }
                                }

                                Divider()

                                Button {
                                    viewModel.toggleDialogueBoost()
                                    viewModel.resetHUDTimer()
                                } label: {
                                    Label(
                                        "Dialogue Boost: \(viewModel.dialogueBoostEnabled ? "On" : "Off")",
                                        systemImage: viewModel.dialogueBoostEnabled ? "checkmark.circle.fill" : "waveform.and.magnifyingglass"
                                    )
                                }
                            } label: {
                                PlayerHUDIconLabel(
                                    icon: "waveform",
                                    isSymbolPulsing: viewModel.dialogueBoostEnabled && !reduceMotion
                                )
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)
                            .tint(viewModel.dialogueBoostEnabled ? Color.white.opacity(0.26) : Color.auraDarkGlassTint)
                            .hoverEffect(.highlight)
                            .glassEffectID("hud_audio", in: hudNamespace)
                            .accessibilityLabel("Audio and Dialogue Boost")
                            .accessibilityIdentifier("hud-audio")
                            .focused(focusedControl, equals: .audio)

                            AuraHUDRoutePickerButton(
                                onWillBeginPresenting: {
                                    viewModel.lastOpenedModalControl = .airplay
                                    viewModel.pauseHUDTimer()
                                },
                                onDidEndPresenting: {
                                    viewModel.resetHUDTimer()
                                    viewModel.requestedHUDFocusControl = .airplay
                                    viewModel.focusRestoreNonce &+= 1
                                }
                            )
                            .glassEffectID("hud_airplay", in: hudNamespace)
                            .focused(focusedControl, equals: .airplay)

                            if viewModel.isPictureInPicturePossible {
                                PlayerHUDIconButton(
                                    icon: viewModel.isPictureInPictureActive ? "pip.exit" : "pip.enter",
                                    accessibilityLabel: "Picture in Picture",
                                    control: .pip,
                                    focusedControl: focusedControl
                                ) {
                                    viewModel.pauseHUDTimer()
                                    viewModel.onRequestPictureInPicture?()
                                }
                                .glassEffectID("hud_pip", in: hudNamespace)
                            }

                            Menu {
                                Menu {
                                    Picker("Aspect Ratio", selection: aspectRatioBinding) {
                                        ForEach(AspectRatioMode.allCases, id: \.self) { mode in
                                            Text(mode.rawValue).tag(mode)
                                        }
                                    }
                                } label: {
                                    Label("Aspect Ratio (\(viewModel.aspectRatioMode.rawValue))", systemImage: "aspectratio")
                                }

                                Menu {
                                    Picker("Playback Speed", selection: speedBinding) {
                                        ForEach(PlayerViewModel.speedOptions, id: \.self) { rate in
                                            Text(rate == 1.0 ? "1.0x (Normal)" : String(format: "%gx", rate)).tag(rate)
                                        }
                                    }
                                } label: {
                                    Label("Playback Speed (\(viewModel.speedDisplayText))", systemImage: "gauge.with.dots.needle.67percent")
                                }

                                Menu {
                                    Picker("Sleep Timer", selection: sleepTimerBinding) {
                                        ForEach(PlayerViewModel.sleepTimerOptions, id: \.self) { option in
                                            Text(Self.sleepOptionLabel(option)).tag(option)
                                        }
                                    }
                                } label: {
                                    Label("Sleep Timer (\(viewModel.sleepTimerDisplayText))", systemImage: "moon.zzz")
                                }

                                Divider()

                                Button {
                                    viewModel.lastOpenedModalControl = .chapters
                                    viewModel.pauseHUDTimer()
                                    viewModel.showLiveStatsHUD = true
                                } label: {
                                    Label(
                                        viewModel.showLiveStatsHUD ? "Hide Live Stats" : "Show Live Stats",
                                        systemImage: "chart.bar.xaxis"
                                    )
                                }

                                Button {
                                    viewModel.lastOpenedModalControl = .chapters
                                    viewModel.pauseHUDTimer()
                                    viewModel.showStreamPicker = true
                                } label: {
                                    Label("Switch Source / Streams", systemImage: "rectangle.stack")
                                }
                            } label: {
                                PlayerHUDIconLabel(icon: "list.bullet.rectangle")
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)
                            .tint(Color.auraDarkGlassTint)
                            .hoverEffect(.highlight)
                            .glassEffectID("hud_chapters", in: hudNamespace)
                            .accessibilityLabel("Playback Options")
                            .accessibilityIdentifier("hud-chapters")
                            .focused(focusedControl, equals: .chapters)

                            PlayerHUDIconButton(
                                icon: "info.circle",
                                accessibilityLabel: "Media Info",
                                control: .info,
                                focusedControl: focusedControl
                            ) {
                                viewModel.lastOpenedModalControl = .info
                                viewModel.pauseHUDTimer()
                                withAnimation(AuraMotion.adaptive(AuraFocusStyle.overlaySpring, reduceMotion: reduceMotion)) {
                                    viewModel.showInfoPanel = true
                                    viewModel.showSubtitlePicker = false
                                }
                            }
                            .glassEffectID("hud_info", in: hudNamespace)
                        }
                    }
                    .focusSection()
                }

                // Isolated leaf scrubber bar + playhead-tracked elapsed & fixed remaining timestamps
                PlayerTimelineScrubberBar(
                    timeline: viewModel.timeline,
                    isFocused: focusedControl.wrappedValue == .timeline,
                    focusedControl: focusedControl,
                    onTogglePlayPause: {
                        if viewModel.timeline.isScrubbing {
                            viewModel.commitScrubSeek()
                        } else {
                            viewModel.togglePlayPause()
                        }
                    },
                    onSeekBackward: { viewModel.seekBackward(seconds: 10) },
                    onSeekForward: { viewModel.seekForward(seconds: 10) },
                    onStepScrub: { direction, elapsed, delta in
                        viewModel.stepAcceleratingScrub(direction: direction, holdElapsed: elapsed, tickDelta: delta)
                    },
                    onApplyPanScrub: { deltaSeconds in
                        viewModel.applyScrubPan(deltaSeconds: deltaSeconds)
                    },
                    onCommitScrub: { viewModel.commitScrubSeek() },
                    onCancelScrub: { viewModel.cancelScrubbing() }
                )
            }
            .padding(.horizontal, 80)
            .padding(.bottom, 64)
        }
        .disabled(isDisabled)
        .allowsHitTesting(!isDisabled)
    }
}

private struct PlayerHUDIconLabel: View {
    var icon: String? = nil
    var textLabel: String? = nil
    var isSymbolPulsing: Bool = false

    var body: some View {
        let diameter: CGFloat = 66
        Group {
            if let icon {
                Image(systemName: icon)
                    .font(.title3.weight(.medium))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.pulse, isActive: isSymbolPulsing)
            } else if let textLabel {
                Text(textLabel)
                    .font(.headline.weight(.semibold))
            }
        }
        .foregroundStyle(.white)
        .frame(width: diameter, height: diameter)
    }
}

// MARK: - Native AirPlay Route Picker Pill Button

private struct AuraHUDRoutePickerButton: View {
    let onWillBeginPresenting: () -> Void
    let onDidEndPresenting: () -> Void

    var body: some View {
        AuraRoutePickerRepresentable(
            onWillBeginPresenting: onWillBeginPresenting,
            onDidEndPresenting: onDidEndPresenting
        )
        .frame(width: 66, height: 66)
        .auraLiquidGlass(in: Circle(), interactive: true)
        .hoverEffect(.highlight)
        .accessibilityLabel("AirPlay and Audio Output")
        .accessibilityIdentifier("hud-airplay")
    }
}

private struct AuraRoutePickerRepresentable: UIViewRepresentable {
    let onWillBeginPresenting: () -> Void
    let onDidEndPresenting: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onWillBeginPresenting: onWillBeginPresenting,
            onDidEndPresenting: onDidEndPresenting
        )
    }

    func makeUIView(context: Context) -> FocusableAVRoutePickerView {
        let picker = FocusableAVRoutePickerView()
        picker.prioritizesVideoDevices = true
        picker.tintColor = .white
        picker.activeTintColor = .systemBlue
        picker.backgroundColor = .clear
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIView(_ uiView: FocusableAVRoutePickerView, context: Context) {
        context.coordinator.onWillBeginPresenting = onWillBeginPresenting
        context.coordinator.onDidEndPresenting = onDidEndPresenting
    }

    @MainActor
    final class Coordinator: NSObject, AVRoutePickerViewDelegate {
        var onWillBeginPresenting: () -> Void
        var onDidEndPresenting: () -> Void

        init(onWillBeginPresenting: @escaping () -> Void, onDidEndPresenting: @escaping () -> Void) {
            self.onWillBeginPresenting = onWillBeginPresenting
            self.onDidEndPresenting = onDidEndPresenting
        }

        nonisolated func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
            MainActor.assumeIsolated {
                self.onWillBeginPresenting()
            }
        }

        nonisolated func routePickerViewDidEndPresentingRoutes(_ routePickerView: AVRoutePickerView) {
            MainActor.assumeIsolated {
                self.onDidEndPresenting()
            }
        }
    }
}

private final class FocusableAVRoutePickerView: AVRoutePickerView {
    override var canBecomeFocused: Bool {
        findInternalButton(in: self) == nil
    }

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if let button = findInternalButton(in: self) {
            return [button]
        }
        return super.preferredFocusEnvironments
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        for press in presses where press.type == .select {
            if let button = findInternalButton(in: self) {
                button.sendActions(for: .primaryActionTriggered)
                handled = true
            }
        }
        if !handled {
            super.pressesEnded(presses, with: event)
        }
    }

    private func findInternalButton(in root: UIView) -> UIButton? {
        for subview in root.subviews {
            if let button = subview as? UIButton {
                return button
            }
            if let nested = findInternalButton(in: subview) {
                return nested
            }
        }
        return nil
    }
}

private struct PlayerHUDIconButton: View {
    var icon: String? = nil
    var textLabel: String? = nil
    let accessibilityLabel: String
    let control: HUDFocusTarget
    var focusedControl: FocusState<HUDFocusTarget?>.Binding
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var triggerCount: Int = 0

    var body: some View {
        Button {
            triggerCount &+= 1
            action()
        } label: {
            let diameter: CGFloat = 66
            Group {
                if let icon {
                    Image(systemName: icon)
                        .font(.title3.weight(.medium))
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.bounce, value: reduceMotion ? 0 : triggerCount)
                } else if let textLabel {
                    Text(textLabel)
                        .font(.headline.weight(.semibold))
                }
            }
            .foregroundStyle(.white)
            .frame(width: diameter, height: diameter)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .tint(Color.auraDarkGlassTint)
        .hoverEffect(.highlight)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityIdentifier("hud-\(control)")
        .focused(focusedControl, equals: control)
    }
}

// MARK: - Native Subtitle Picker Sheet (Liquid Glass + Searchable + Timing Controls)

struct SubtitlePickerSheetView: View {
    @Bindable var viewModel: PlayerViewModel
    @Environment(\.dismiss) private var dismiss

    private var autoSyncBinding: Binding<Bool> {
        Binding(
            get: { viewModel.subtitleSyncSettings.autoSyncEnabled },
            set: { newValue in
                viewModel.subtitleSyncSettings.autoSyncEnabled = newValue
                if newValue {
                    Task {
                        await viewModel.performSyncNow()
                    }
                }
            }
        )
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Subtitles") {
                    Button {
                        Task {
                            await viewModel.selectExternalSubtitleTrack(nil, userInitiated: false)
                            viewModel.selectSubtitleTrack(-1, userInitiated: true)
                        }
                    } label: {
                        HStack {
                            Text("Off")
                            Spacer()
                            if viewModel.selectedExternalSubtitle == nil && viewModel.selectedSubtitleTrackId == -1 {
                                Image(systemName: "checkmark")
                                    .fontWeight(.bold)
                                    .contentTransition(.symbolEffect(.replace))
                            }
                        }
                    }

                    if viewModel.isFetchingSubtitles {
                        HStack(spacing: 12) {
                            ProgressView().tint(.white)
                            Text("Searching subtitles...")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(viewModel.filteredSubtitleTracks) { track in
                            Button {
                                Task {
                                    await viewModel.selectExternalSubtitleTrack(track, userInitiated: true)
                                }
                            } label: {
                                HStack {
                                    Text(Self.subtitleRowLabel(for: track))
                                        .lineLimit(1)
                                    Spacer()
                                    if viewModel.selectedExternalSubtitle?.id == track.id {
                                        Image(systemName: "checkmark")
                                            .fontWeight(.bold)
                                            .contentTransition(.symbolEffect(.replace))
                                    }
                                }
                            }
                        }
                    }

                    ForEach(viewModel.availableSubtitleTracks) { embeddedTrack in
                        Button {
                            Task {
                                await viewModel.selectExternalSubtitleTrack(nil, userInitiated: false)
                                viewModel.selectSubtitleTrack(embeddedTrack.id, userInitiated: true)
                            }
                        } label: {
                            HStack {
                                Text(embeddedTrack.displayName)
                                    .lineLimit(1)
                                Spacer()
                                if viewModel.selectedSubtitleTrackId == embeddedTrack.id && viewModel.selectedExternalSubtitle == nil {
                                    Image(systemName: "checkmark")
                                        .fontWeight(.bold)
                                        .contentTransition(.symbolEffect(.replace))
                                }
                            }
                        }
                    }
                }

                Section("Timing & Appearance") {
                    Toggle(
                        viewModel.isSyncingSubtitles ? "Auto Sync (Syncing...)" : "Auto Sync",
                        isOn: autoSyncBinding
                    )

                    PlayerMenuSubtitleOffsetRow(
                        manualOffset: viewModel.subtitleSyncSettings.manualOffset,
                        onAdjust: { delta in
                            viewModel.adjustManualSubtitleOffset(by: delta)
                        },
                        onReset: {
                            viewModel.resetManualSubtitleOffset()
                        }
                    )
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                    .listRowBackground(Color.clear)

                    Button {
                        viewModel.lastOpenedModalControl = .subtitles
                        viewModel.transitionModalSheet(to: .subtitleSync)
                    } label: {
                        Label("Subtitle Sync...", systemImage: "clock.arrow.circlepath")
                    }

                    Button {
                        viewModel.lastOpenedModalControl = .subtitles
                        viewModel.transitionModalSheet(to: .syncToLine)
                    } label: {
                        Label("Sync to a Line...", systemImage: "text.line.first.and.arrowtriangle.forward")
                    }

                    Button {
                        viewModel.lastOpenedModalControl = .subtitles
                        viewModel.transitionModalSheet(to: .subtitleStyle)
                    } label: {
                        Label("Subtitle Appearance...", systemImage: "textformat.size")
                    }
                }
            }
            .listStyle(.grouped)
            .searchable(text: $viewModel.subtitleSearchText, prompt: "Search Subtitles...")
            .onSubmit(of: .search) {
                if viewModel.externalSubtitleTracks.isEmpty {
                    Task { await viewModel.fetchSubtitles() }
                }
            }
            .navigationTitle("Subtitles")
            .auraSoftScrollEdge(.vertical)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .buttonStyle(.glass)
                    .hoverEffect(.highlight)
                }
            }
        }
        .onAppear {
            viewModel.pauseHUDTimer()
        }
    }

    private static func subtitleRowLabel(for track: SubtitleTrackItem) -> String {
        if let rel = track.releaseInfo, !rel.isEmpty {
            return "\(track.language) · \(rel)"
        }
        return track.displayName
    }
}

// MARK: - Native Stream & Media Info Sheet

struct InfoPanelSheetView: View {
    @Bindable var viewModel: PlayerViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text(viewModel.title)
                            .font(.headline)
                            .lineLimit(1)
                        Spacer()
                        BadgeView(
                            text: viewModel.selectedStream?.parsedInfo.resolution.displayName ?? viewModel.streamResolutionLabel,
                            style: .filled,
                            fontSize: 16
                        )
                    }

                    LabeledContent("Engine", value: viewModel.streamEngineLabel)
                    LabeledContent("Range", value: viewModel.streamDynamicRangeLabel)

                    if let provider = viewModel.selectedStream?.parsedInfo.providerName {
                        LabeledContent("Provider", value: provider)
                    }
                    if let size = viewModel.selectedStream?.parsedInfo.fileSize {
                        LabeledContent("Size", value: size)
                    }
                    if let audio = viewModel.selectedStream?.parsedInfo.audioCodec {
                        LabeledContent("Audio", value: audio)
                    }
                    if let sub = viewModel.selectedExternalSubtitle {
                        LabeledContent("Subtitle", value: sub.displayName)
                    }
                } header: {
                    Text("Stream Details")
                } footer: {
                    if !viewModel.overview.isEmpty {
                        Text(viewModel.overview)
                    }
                }

                Section {
                    Toggle("Live Stats HUD", isOn: $viewModel.showLiveStatsHUD)
                }
            }
            .listStyle(.grouped)
            .navigationTitle("Media Info")
            .auraSoftScrollEdge(.vertical)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .buttonStyle(.glass)
                    .hoverEffect(.highlight)
                }
            }
        }
        .onAppear {
            viewModel.pauseHUDTimer()
        }
    }
}

// MARK: - Subtitle Offset Quick Bar (GlassEffectContainer)

private struct PlayerMenuSubtitleOffsetRow: View {
    let manualOffset: Double
    let onAdjust: (Double) -> Void
    let onReset: () -> Void

    private enum OffsetPillFocus: Hashable {
        case minusHalf
        case minusQuarter
        case valueReset
        case plusQuarter
        case plusHalf
    }

    @FocusState private var focusedPill: OffsetPillFocus?
    @Namespace private var offsetNamespace

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                offsetButton(title: "-0.5s", target: .minusHalf) { onAdjust(-0.5) }
                    .glassEffectID("offset_m05", in: offsetNamespace)
                offsetButton(title: "-0.25s", target: .minusQuarter) { onAdjust(-0.25) }
                    .glassEffectID("offset_m025", in: offsetNamespace)

                Button(action: onReset) {
                    Text(SubtitleSyncEngine.formatOffset(manualOffset))
                        .font(.caption.weight(.bold).monospacedDigit())
                        .contentTransition(.numericText())
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 46, maxHeight: 46)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.roundedRectangle(radius: 10))
                .tint(Color.white.opacity(0.08))
                .hoverEffect(.highlight)
                .glassEffectID("offset_reset", in: offsetNamespace)
                .accessibilityLabel("Reset Subtitle Offset")
                .focused($focusedPill, equals: .valueReset)

                offsetButton(title: "+0.25s", target: .plusQuarter) { onAdjust(0.25) }
                    .glassEffectID("offset_p025", in: offsetNamespace)
                offsetButton(title: "+0.5s", target: .plusHalf) { onAdjust(0.5) }
                    .glassEffectID("offset_p05", in: offsetNamespace)
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 62, maxHeight: 62)
        .focusSection()
    }

    private func offsetButton(
        title: String,
        target: OffsetPillFocus,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.92))
                .padding(.horizontal, 12)
                .frame(minHeight: 46, maxHeight: 46)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.roundedRectangle(radius: 10))
        .tint(Color.white.opacity(0.10))
        .hoverEffect(.highlight)
        .focused($focusedPill, equals: target)
    }
}

// MARK: - Isolated 4Hz / 60fps-Scrub Timeline Scrubber Subview (Observed ONLY by This Leaf View)

private struct PlayerTimelineScrubberBar: View {
    @Bindable var timeline: TimelineState
    let isFocused: Bool
    var focusedControl: FocusState<HUDFocusTarget?>.Binding
    let onTogglePlayPause: () -> Void
    let onSeekBackward: () -> Void
    let onSeekForward: () -> Void
    let onStepScrub: (_ direction: Int, _ holdElapsed: TimeInterval, _ tickDelta: TimeInterval) -> Void
    let onApplyPanScrub: (_ deltaSeconds: Double) -> Void
    let onCommitScrub: () -> Void
    let onCancelScrub: () -> Void

    @State private var lastMoveDirection: Int = 0
    @State private var lastMoveTimestamp: CFAbsoluteTime = 0
    @State private var moveHoldStartTimestamp: CFAbsoluteTime = 0
    @State private var idleCommitTask: Task<Void, Never>?

    private static let timestampUIFont = UIFont.monospacedDigitSystemFont(ofSize: 24, weight: .semibold)

    private static func measureWidth(_ text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: timestampUIFont]).width)
    }

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let progress = timeline.displayProgress
            let playheadX = width * progress
            let tickX = max(0, min(width - 4, playheadX - 2))

            let elapsedText = timeline.displayCurrentTimeFormatted
            let remainingText = timeline.displayRemainingTimeFormatted
            let elapsedWidth = Self.measureWidth(elapsedText)
            let remainingWidth = Self.measureWidth(remainingText)

            let idealElapsedX = playheadX - (elapsedWidth * 0.5)
            let maxElapsedX = max(0, width - remainingWidth - elapsedWidth - 20)
            let clampedElapsedX = min(max(0, idealElapsedX), maxElapsedX)

            let pillWidth: CGFloat = max(130, elapsedWidth + 44)
            let previewClampedX = min(max(0, playheadX - (pillWidth * 0.5)), max(0, width - pillWidth))

            ZStack(alignment: .topLeading) {
                if timeline.isScrubbing {
                    ScrubTimestampPillView(timestampText: elapsedText)
                        .frame(width: pillWidth)
                        .offset(x: previewClampedX, y: -62)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .bottom)))
                }

                VStack(alignment: .leading, spacing: 12) {
                    Button(action: onTogglePlayPause) {
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(0.28))
                                .frame(height: 8)

                            if timeline.bufferedProgress > progress {
                                Capsule()
                                    .fill(Color.white.opacity(0.18))
                                    .frame(width: width * timeline.bufferedProgress, height: 8)
                            }

                            Capsule()
                                .fill(Color.white)
                                .frame(width: max(playheadX, progress > 0 ? 4 : 0), height: 8)

                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(Color.white)
                                .frame(width: 4, height: isFocused || timeline.isScrubbing ? 22 : 18)
                                .offset(x: tickX)
                        }
                        .frame(height: 22, alignment: .center)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Playback Timeline")
                    .focused(focusedControl, equals: .timeline)
                    .background(
                        HUDTimelineScrubGestureBridge(
                            isEnabled: isFocused || timeline.isScrubbing,
                            totalDuration: timeline.totalDuration,
                            onStepScrub: onStepScrub,
                            onApplyPanScrub: onApplyPanScrub,
                            onCommitScrub: onCommitScrub
                        )
                    )
                    .onMoveCommand { direction in
                        guard isFocused || timeline.isScrubbing else { return }
                        switch direction {
                        case .left:
                            handleDirectionalScrubMove(direction: -1)
                        case .right:
                            handleDirectionalScrubMove(direction: 1)
                        default:
                            break
                        }
                    }
                    .onExitCommand {
                        if timeline.isScrubbing {
                            idleCommitTask?.cancel()
                            onCancelScrub()
                        }
                    }

                    // Dynamic Type Monospaced Timestamps: Elapsed Tracks Playhead (Clamped), Remaining Fixed Right
                    ZStack(alignment: .leading) {
                        Text(elapsedText)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .contentTransition(.numericText())
                            .foregroundStyle(.white)
                            .fixedSize()
                            .offset(x: clampedElapsedX)

                        HStack {
                            Spacer()
                            Text(remainingText)
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .contentTransition(.numericText())
                                .foregroundStyle(.white)
                                .fixedSize()
                        }
                    }
                    .frame(width: width, alignment: .leading)
                }
            }
        }
        .frame(height: 64)
        .onDisappear {
            idleCommitTask?.cancel()
            idleCommitTask = nil
        }
    }

    private func handleDirectionalScrubMove(direction: Int) {
        let now = CFAbsoluteTimeGetCurrent()
        let isRapidRepeat = (lastMoveDirection == direction) && ((now - lastMoveTimestamp) < 0.38)
        if !isRapidRepeat && !timeline.isScrubbing {
            moveHoldStartTimestamp = now
            lastMoveTimestamp = now
            lastMoveDirection = direction
            if direction < 0 {
                onSeekBackward()
            } else {
                onSeekForward()
            }
            return
        }

        if !timeline.isScrubbing || lastMoveDirection != direction {
            moveHoldStartTimestamp = now
        }
        let elapsed = max(0, now - moveHoldStartTimestamp)
        let tickDelta = max(0.032, min(0.25, now - lastMoveTimestamp))
        lastMoveTimestamp = now
        lastMoveDirection = direction
        onStepScrub(direction, elapsed, tickDelta)

        idleCommitTask?.cancel()
        idleCommitTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 520_000_000)
            guard !Task.isCancelled else { return }
            onCommitScrub()
        }
    }
}

// MARK: - Live Scrub Timestamp Pill

private struct ScrubTimestampPillView: View {
    let timestampText: String

    var body: some View {
        Text(timestampText)
            .font(.callout.weight(.bold).monospacedDigit())
            .contentTransition(.numericText())
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .auraLiquidGlass(in: Capsule())
    }
}

// MARK: - Non-Focus-Stealing Hold & Pan Gesture Bridge for Timeline Scrubbing

private struct HUDTimelineScrubGestureBridge: UIViewRepresentable {
    let isEnabled: Bool
    let totalDuration: Double
    let onStepScrub: (_ direction: Int, _ holdElapsed: TimeInterval, _ tickDelta: TimeInterval) -> Void
    let onApplyPanScrub: (_ deltaSeconds: Double) -> Void
    let onCommitScrub: () -> Void

    func makeUIView(context: Context) -> BridgeView {
        let view = BridgeView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: BridgeView, context: Context) {
        context.coordinator.isEnabled = isEnabled
        context.coordinator.totalDuration = totalDuration
        context.coordinator.onStepScrub = onStepScrub
        context.coordinator.onApplyPanScrub = onApplyPanScrub
        context.coordinator.onCommitScrub = onCommitScrub
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            isEnabled: isEnabled,
            totalDuration: totalDuration,
            onStepScrub: onStepScrub,
            onApplyPanScrub: onApplyPanScrub,
            onCommitScrub: onCommitScrub
        )
    }

    final class BridgeView: UIView {
        weak var coordinator: Coordinator?
        private weak var attachedHost: UIView?

        override var canBecomeFocused: Bool { false }

        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            if superview == nil {
                coordinator?.detach(from: attachedHost)
                attachedHost = nil
            } else {
                coordinator?.attach(to: superview, previousHost: attachedHost)
                attachedHost = superview
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isEnabled: Bool
        var totalDuration: Double
        var onStepScrub: (_ direction: Int, _ holdElapsed: TimeInterval, _ tickDelta: TimeInterval) -> Void
        var onApplyPanScrub: (_ deltaSeconds: Double) -> Void
        var onCommitScrub: () -> Void

        private var holdTask: Task<Void, Never>?
        private var lastPanTranslationX: CGFloat = 0
        private var attachedRecognizers: [UIGestureRecognizer] = []

        init(
            isEnabled: Bool,
            totalDuration: Double,
            onStepScrub: @escaping (_ direction: Int, _ holdElapsed: TimeInterval, _ tickDelta: TimeInterval) -> Void,
            onApplyPanScrub: @escaping (_ deltaSeconds: Double) -> Void,
            onCommitScrub: @escaping () -> Void
        ) {
            self.isEnabled = isEnabled
            self.totalDuration = totalDuration
            self.onStepScrub = onStepScrub
            self.onApplyPanScrub = onApplyPanScrub
            self.onCommitScrub = onCommitScrub
        }

        func detach(from host: UIView?) {
            holdTask?.cancel()
            holdTask = nil
            if let host {
                for recognizer in attachedRecognizers {
                    host.removeGestureRecognizer(recognizer)
                }
            }
            attachedRecognizers.removeAll()
        }

        func attach(to host: UIView?, previousHost: UIView?) {
            detach(from: previousHost)
            guard let host else { return }

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.cancelsTouchesInView = false
            pan.delegate = self
            host.addGestureRecognizer(pan)

            let leftHold = UILongPressGestureRecognizer(target: self, action: #selector(handleLeftHold(_:)))
            leftHold.allowedPressTypes = [NSNumber(value: UIPress.PressType.leftArrow.rawValue)]
            leftHold.minimumPressDuration = 0.24
            leftHold.cancelsTouchesInView = false
            leftHold.delegate = self
            host.addGestureRecognizer(leftHold)

            let rightHold = UILongPressGestureRecognizer(target: self, action: #selector(handleRightHold(_:)))
            rightHold.allowedPressTypes = [NSNumber(value: UIPress.PressType.rightArrow.rawValue)]
            rightHold.minimumPressDuration = 0.24
            rightHold.cancelsTouchesInView = false
            rightHold.delegate = self
            host.addGestureRecognizer(rightHold)

            attachedRecognizers = [pan, leftHold, rightHold]
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            isEnabled
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        @objc private func handleLeftHold(_ recognizer: UILongPressGestureRecognizer) {
            handleHold(direction: -1, state: recognizer.state)
        }

        @objc private func handleRightHold(_ recognizer: UILongPressGestureRecognizer) {
            handleHold(direction: 1, state: recognizer.state)
        }

        private func handleHold(direction: Int, state: UIGestureRecognizer.State) {
            switch state {
            case .began:
                holdTask?.cancel()
                let start = CFAbsoluteTimeGetCurrent()
                holdTask = Task { @MainActor [weak self] in
                    var lastTick = start
                    while !Task.isCancelled {
                        guard let self, self.isEnabled else { return }
                        let now = CFAbsoluteTimeGetCurrent()
                        self.onStepScrub(direction, now - start, now - lastTick)
                        lastTick = now
                        try? await Task.sleep(nanoseconds: 33_000_000)
                    }
                }
            case .ended, .cancelled, .failed:
                holdTask?.cancel()
                holdTask = nil
                onCommitScrub()
            default:
                break
            }
        }

        @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard isEnabled else { return }
            let translation = recognizer.translation(in: recognizer.view)
            let velocity = recognizer.velocity(in: recognizer.view)
            switch recognizer.state {
            case .began:
                lastPanTranslationX = translation.x
            case .changed:
                let dx = translation.x - lastPanTranslationX
                lastPanTranslationX = translation.x
                guard abs(dx) >= 2.0 else { return }
                let width = max(recognizer.view?.bounds.width ?? 1200, 320)
                let deltaSeconds = ScrubAccelerator.panSeekDeltaSeconds(
                    translationDeltaX: dx,
                    velocityX: velocity.x,
                    surfaceWidth: width,
                    totalDuration: totalDuration
                )
                onApplyPanScrub(deltaSeconds)
            case .ended, .cancelled, .failed:
                onCommitScrub()
            default:
                break
            }
        }
    }
}
