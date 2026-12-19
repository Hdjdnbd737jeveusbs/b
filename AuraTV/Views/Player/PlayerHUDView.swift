import SwiftUI
import UIKit

// MARK: - Player HUD View (Zero-Blast-Radius 10-Foot tvOS HUD + Isolated Timeline & Menus)

struct PlayerHUDView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var viewModel: PlayerViewModel
    @FocusState private var focusedControl: HUDFocusTarget?

    private var popoverTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing))
    }

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        ZStack {
            // Static top scrim + crisp bold uppercase title ONLY (matching Apple TV Player HUD)
            VStack {
                PlayerHUDTopBar(title: viewModel.title)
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

            // Right-anchored Compact Popovers (each manages row focus internally via leaf @FocusState)
            if viewModel.showSubtitlePicker {
                SubtitlePickerPopover(viewModel: viewModel)
                    .transition(popoverTransition)
            }

            if viewModel.showAudioPicker {
                AudioPickerPopover(viewModel: viewModel)
                    .transition(popoverTransition)
            }

            if viewModel.showOptionsMenu {
                OptionsMenuPopover(viewModel: viewModel)
                    .transition(popoverTransition)
            }

            if viewModel.showInfoPanel {
                InfoPanelPopover(viewModel: viewModel)
                    .transition(popoverTransition)
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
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

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                gradient: Gradient(colors: [Color.black.opacity(0.58), .clear]),
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 120)

            Text(title.uppercased())
                .font(.system(size: 30, weight: .bold))
                .tracking(3.0)
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("hud-title")
                .accessibilityLabel(title)
                .padding(.horizontal, 80)
                .padding(.top, 44)
        }
    }
}

// MARK: - Bottom Action Buttons & Timeline Bar (Zero Subscriptions to Time, Subtitles, or Menu Focus)

private struct PlayerHUDBottomBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("auratv.player.reduceLoudSounds") private var reduceLoudSoundsEnabled: Bool = false
    let viewModel: PlayerViewModel
    let isDisabled: Bool
    var focusedControl: FocusState<HUDFocusTarget?>.Binding

    private var popoverAnimation: Animation? {
        reduceMotion ? nil : AuraFocusStyle.overlaySpring
    }

    private var hasActiveSubtitles: Bool {
        viewModel.selectedExternalSubtitle != nil || viewModel.selectedSubtitleTrackId >= 0
    }

    private var activeSubtitleLanguageLabel: String {
        if let external = viewModel.selectedExternalSubtitle {
            let trimmed = external.language.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? external.displayName : trimmed
        }
        if viewModel.selectedSubtitleTrackId >= 0,
           let embedded = viewModel.availableSubtitleTracks.first(where: { $0.id == viewModel.selectedSubtitleTrackId }) {
            if let localized = AuraAudioTrackFormatter.localizedLanguageName(for: embedded.language), !localized.isEmpty {
                return localized
            }
            let cleanName = embedded.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return cleanName.isEmpty ? "On" : cleanName
        }
        return "Off"
    }

    private var subtitleSyncSubtitleText: String {
        if abs(viewModel.subtitleSyncSettings.manualOffset) >= 0.005 {
            return SubtitleSyncEngine.formatOffset(viewModel.subtitleSyncSettings.manualOffset)
        }
        return viewModel.subtitleSyncSettings.autoSyncEnabled ? "Auto" : "0.0s"
    }

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        ZStack(alignment: .bottom) {
            LinearGradient(
                gradient: Gradient(colors: [.clear, Color.black.opacity(0.68)]),
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 172)

            VStack(spacing: 16) {
                HStack(alignment: .center) {
                    Spacer()

                    // Approved exact 5-control right cluster order directly above scrubber (zero left play/pause button):
                    // 1. Subtitles  2. Subtitle Style (Aa)  3. Audio  4. Chapters/Options  5. Source Information (i)
                    HStack(spacing: 18) {
                        subtitlesMenu

                        PlayerHUDIconButton(
                            textLabel: "Aa",
                            accessibilityLabel: "Subtitle Style",
                            accessibilityValue: viewModel.showSubtitleStyleSheet ? "Open" : "",
                            control: .subtitleStyle,
                            isActive: viewModel.showSubtitleStyleSheet,
                            isPopoverOpen: viewModel.showSubtitleStyleSheet,
                            focusedControl: focusedControl
                        ) {
                            openSubtitleStyleSheet(origin: .subtitleStyle)
                        }

                        audioMenu

                        chaptersMenu

                        PlayerHUDIconButton(
                            icon: "info.circle",
                            accessibilityLabel: "Source Information",
                            accessibilityValue: viewModel.showInfoPanel ? "Open" : (viewModel.showLiveStatsHUD ? "Live Stats On" : ""),
                            control: .info,
                            isActive: viewModel.showInfoPanel || viewModel.showLiveStatsHUD,
                            isPopoverOpen: viewModel.showInfoPanel,
                            focusedControl: focusedControl
                        ) {
                            viewModel.lastOpenedModalControl = .info
                            viewModel.pauseHUDTimer()
                            withAnimation(popoverAnimation) {
                                viewModel.showInfoPanel.toggle()
                                viewModel.showSubtitlePicker = false
                                viewModel.showAudioPicker = false
                                viewModel.showOptionsMenu = false
                            }
                        }
                    }
                }
                .focusSection()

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
                    onCancelScrub: { viewModel.cancelScrubbing() },
                    onDismissHUD: { viewModel.hideHUD(allowInPreview: true) }
                )
                .focusSection()
            }
            .padding(.horizontal, 80)
            .padding(.bottom, 48)
        }
        .disabled(isDisabled)
        .allowsHitTesting(!isDisabled)
    }

    // MARK: - Native tvOS 27.2 Floating Menus

    private var subtitlesMenu: some View {
        Menu {
            Section("Subtitles") {
                Toggle(
                    "On",
                    isOn: Binding(
                        get: { hasActiveSubtitles },
                        set: { _ in
                            enablePreferredSubtitle()
                            viewModel.resetHUDTimer()
                        }
                    )
                )
                .accessibilityIdentifier("subtitle-menu-on")

                Toggle(
                    "Off",
                    isOn: Binding(
                        get: { !hasActiveSubtitles },
                        set: { _ in
                            viewModel.turnSubtitlesOff(userInitiated: true)
                            viewModel.resetHUDTimer()
                        }
                    )
                )
                .accessibilityIdentifier("Off")
            }

            Section {
                Menu {
                    if viewModel.isFetchingSubtitles {
                        Button("Searching subtitles...") {}
                            .disabled(true)
                    }

                    if !viewModel.filteredSubtitleTracks.isEmpty {
                        Section("Online Subtitles") {
                            ForEach(viewModel.filteredSubtitleTracks) { track in
                                let isSelected = viewModel.selectedExternalSubtitle?.id == track.id
                                Toggle(
                                    PlayerHUDSubtitleFormatter.subtitleRowLabel(for: track),
                                    isOn: Binding(
                                        get: { isSelected },
                                        set: { _ in
                                            viewModel.requestExternalSubtitleTrack(track, userInitiated: true)
                                            viewModel.resetHUDTimer()
                                        }
                                    )
                                )
                                .accessibilityIdentifier("subtitle-ext-\(track.id)")
                            }
                        }
                    }

                    if !viewModel.availableSubtitleTracks.isEmpty {
                        Section("Embedded Subtitles") {
                            ForEach(viewModel.availableSubtitleTracks) { embeddedTrack in
                                let isSelected = viewModel.selectedSubtitleTrackId == embeddedTrack.id
                                    && viewModel.selectedExternalSubtitle == nil
                                Toggle(
                                    PlayerHUDSubtitleFormatter.embeddedTrackLabel(for: embeddedTrack),
                                    isOn: Binding(
                                        get: { isSelected },
                                        set: { _ in
                                            viewModel.selectSubtitleTrack(embeddedTrack.id, userInitiated: true)
                                            viewModel.resetHUDTimer()
                                        }
                                    )
                                )
                                .accessibilityIdentifier("subtitle-emb-\(embeddedTrack.id)")
                            }
                        }
                    }

                    Section {
                        Button("Search Subtitles...") {
                            viewModel.lastOpenedModalControl = .subtitles
                            viewModel.pauseHUDTimer()
                            withAnimation(popoverAnimation) {
                                viewModel.showSubtitlePicker = true
                                viewModel.showAudioPicker = false
                                viewModel.showOptionsMenu = false
                                viewModel.showInfoPanel = false
                            }
                        }
                        .accessibilityIdentifier("search-subtitles")

                        Button("Refresh Subtitles") {
                            Task { await viewModel.fetchSubtitles() }
                        }
                    }
                } label: {
                    Text("Language")
                    Text(activeSubtitleLanguageLabel)
                }

                Button {
                    openSubtitleStyleSheet(origin: .subtitles)
                } label: {
                    Text("Style")
                    Text("Customize")
                }
                .accessibilityIdentifier("subtitle-open-style")

                Button {
                    openSubtitleSyncSheet(origin: .subtitles)
                } label: {
                    Text("Sync")
                    Text(subtitleSyncSubtitleText)
                }
                .accessibilityIdentifier("subtitle-open-sync")

                Menu {
                    Toggle(
                        viewModel.isSyncingSubtitles ? "Auto Sync (Syncing...)" : "Auto Sync",
                        isOn: Binding(
                            get: { viewModel.subtitleSyncSettings.autoSyncEnabled },
                            set: { viewModel.setAutoSyncEnabled($0) }
                        )
                    )
                    .accessibilityIdentifier("subtitle-toggle-auto-sync")

                    Toggle(
                        "Fix RTL",
                        isOn: Binding(
                            get: { viewModel.subtitleSyncSettings.fixRTL },
                            set: { viewModel.setFixRTL($0) }
                        )
                    )
                    .accessibilityIdentifier("subtitle-toggle-fix-rtl")

                    Toggle(
                        "Fix Reversed Punctuation",
                        isOn: Binding(
                            get: { viewModel.subtitleSyncSettings.fixReversedPunctuation },
                            set: { viewModel.setFixReversedPunctuation($0) }
                        )
                    )
                    .accessibilityIdentifier("subtitle-toggle-fix-punctuation")

                    if !viewModel.syncableCueCandidates.isEmpty {
                        Button("Sync to a Line...") {
                            openSyncToLineSheet(origin: .subtitles)
                        }
                        .accessibilityIdentifier("subtitle-open-sync-to-line")
                    }
                } label: {
                    Text("Arabic & Auto Sync")
                    Text(viewModel.subtitleSyncSettings.autoSyncEnabled ? "Auto Sync On" : "Options")
                }
            }
        } label: {
            PlayerHUDControlGlyphLabel(
                icon: "captions.bubble",
                isFocused: focusedControl.wrappedValue == .subtitles,
                reduceMotion: reduceMotion
            )
        }
        .menuStyle(.button)
        .buttonStyle(PlayerHUDMinimalButtonStyle())
        .focusEffectDisabled()
        .accessibilityIdentifier("hud-subtitles")
        .accessibilityLabel("Subtitles")
        .accessibilityValue(hasActiveSubtitles ? "On" : "Off")
        .accessibilityAddTraits((viewModel.showSubtitlePicker || hasActiveSubtitles) ? .isSelected : [])
        .focused(focusedControl, equals: .subtitles)
    }

    private var audioMenu: some View {
        Menu {
            Section("Audio Adjustments") {
                Menu {
                    Toggle(
                        "Off",
                        isOn: Binding(
                            get: { !viewModel.dialogueBoostEnabled },
                            set: { _ in
                                if viewModel.dialogueBoostEnabled {
                                    viewModel.toggleDialogueBoost()
                                }
                                viewModel.resetHUDTimer()
                            }
                        )
                    )

                    Toggle(
                        "Enhance",
                        isOn: Binding(
                            get: { viewModel.dialogueBoostEnabled },
                            set: { _ in
                                if !viewModel.dialogueBoostEnabled {
                                    viewModel.toggleDialogueBoost()
                                }
                                viewModel.resetHUDTimer()
                            }
                        )
                    )
                } label: {
                    Text("Enhance Dialogue")
                    Text(viewModel.dialogueBoostEnabled ? "Enhance" : "Off")
                }
                .accessibilityIdentifier("audio-dialogue-boost")

                Toggle(
                    "Reduce Loud Sounds",
                    isOn: Binding(
                        get: { reduceLoudSoundsEnabled },
                        set: { newValue in
                            reduceLoudSoundsEnabled = newValue
                            if newValue && !viewModel.dialogueBoostEnabled {
                                viewModel.toggleDialogueBoost()
                            }
                            viewModel.resetHUDTimer()
                        }
                    )
                )
                .accessibilityIdentifier("audio-reduce-loud-sounds")
            }

            Section("Audio Track") {
                if viewModel.availableAudioTracks.isEmpty {
                    Toggle(
                        "Default Audio",
                        isOn: .constant(true)
                    )
                    .accessibilityIdentifier("audio-track-default")
                } else {
                    ForEach(viewModel.availableAudioTracks) { track in
                        let isSelected = viewModel.selectedAudioTrackId == track.id
                        let primaryTitle = AuraAudioTrackFormatter.primaryTitle(for: track)
                        let techSubtitle = AuraAudioTrackFormatter.technicalSubtitle(for: track)

                        Toggle(
                            isOn: Binding(
                                get: { isSelected },
                                set: { _ in
                                    viewModel.selectAudioTrack(track.id)
                                    viewModel.resetHUDTimer()
                                }
                            )
                        ) {
                            if let techSubtitle, !techSubtitle.isEmpty {
                                Text(primaryTitle)
                                Text(techSubtitle)
                            } else {
                                Text(primaryTitle)
                            }
                        }
                        .accessibilityIdentifier("audio-track-\(track.id)")
                        .accessibilityLabel(AuraAudioTrackFormatter.accessibleLabel(for: track))
                    }
                }
            }
        } label: {
            PlayerHUDControlGlyphLabel(
                icon: "waveform",
                isFocused: focusedControl.wrappedValue == .audio,
                reduceMotion: reduceMotion
            )
        }
        .menuStyle(.button)
        .buttonStyle(PlayerHUDMinimalButtonStyle())
        .focusEffectDisabled()
        .accessibilityIdentifier("hud-audio")
        .accessibilityLabel("Audio")
        .accessibilityValue(viewModel.showAudioPicker ? "Open" : (viewModel.dialogueBoostEnabled ? "Dialogue Boost On" : ""))
        .accessibilityAddTraits((viewModel.showAudioPicker || viewModel.dialogueBoostEnabled) ? .isSelected : [])
        .focused(focusedControl, equals: .audio)
    }

    private var chaptersMenu: some View {
        let activeChapterId = viewModel.activeChapterId

        return Menu {
            if !viewModel.availableChapters.isEmpty {
                Section("Chapters") {
                    ForEach(viewModel.availableChapters, id: \.id) { chapter in
                        let isCurrent = chapter.id == activeChapterId
                        Toggle(
                            isOn: Binding(
                                get: { isCurrent },
                                set: { _ in
                                    viewModel.seekToChapter(chapter)
                                    viewModel.resetHUDTimer()
                                }
                            )
                        ) {
                            Text(chapter.title)
                            Text(TimelineState.formatTime(chapter.startSeconds))
                        }
                        .accessibilityIdentifier("options-chapter-\(chapter.id)")
                    }
                }
            }

            Section("Playback Options") {
                Button {
                    viewModel.lastOpenedModalControl = .chapters
                    viewModel.pauseHUDTimer()
                    viewModel.showOptionsMenu = false
                    viewModel.showStreamPicker = true
                } label: {
                    Text("Switch Stream")
                    Text(viewModel.selectedStream?.parsedInfo.resolution.displayName ?? "Select")
                }
                .accessibilityIdentifier("options-switch-stream")

                Button {
                    viewModel.cycleAspectRatio()
                    viewModel.resetHUDTimer()
                } label: {
                    Text("Aspect Ratio")
                    Text(viewModel.aspectRatioMode.rawValue)
                }
                .accessibilityIdentifier("options-aspect-ratio")

                Button {
                    viewModel.cyclePlaybackSpeed()
                    viewModel.resetHUDTimer()
                } label: {
                    Text("Playback Speed")
                    Text(viewModel.speedDisplayText)
                }
                .accessibilityIdentifier("options-playback-speed")

                Button {
                    viewModel.cycleSleepTimer()
                    viewModel.resetHUDTimer()
                } label: {
                    Text("Sleep Timer")
                    Text(viewModel.sleepTimerDisplayText)
                }
                .accessibilityIdentifier("options-sleep-timer")

                Toggle(
                    "Live Stats",
                    isOn: Binding(
                        get: { viewModel.showLiveStatsHUD },
                        set: { newValue in
                            viewModel.showLiveStatsHUD = newValue
                            viewModel.resetHUDTimer()
                        }
                    )
                )
                .accessibilityIdentifier("options-live-stats")
            }
        } label: {
            PlayerHUDControlGlyphLabel(
                icon: "list.bullet.rectangle",
                isFocused: focusedControl.wrappedValue == .chapters,
                reduceMotion: reduceMotion
            )
        }
        .menuStyle(.button)
        .buttonStyle(PlayerHUDMinimalButtonStyle())
        .focusEffectDisabled()
        .accessibilityIdentifier("hud-chapters")
        .accessibilityLabel("Chapters and Playback Options")
        .accessibilityValue(viewModel.showOptionsMenu ? "Open" : "")
        .accessibilityAddTraits(
            (viewModel.showOptionsMenu || abs(viewModel.playbackRate - 1.0) > 0.01 || viewModel.sleepTimerOption != 0)
            ? .isSelected : []
        )
        .focused(focusedControl, equals: .chapters)
    }

    private func enablePreferredSubtitle() {
        guard !hasActiveSubtitles else { return }
        if let firstExternal = viewModel.filteredSubtitleTracks.first ?? viewModel.externalSubtitleTracks.first {
            viewModel.requestExternalSubtitleTrack(firstExternal, userInitiated: true)
        } else if let firstEmbedded = viewModel.availableSubtitleTracks.first {
            viewModel.selectSubtitleTrack(firstEmbedded.id, userInitiated: true)
        } else {
            Task { await viewModel.fetchSubtitles() }
        }
    }

    private func openSubtitleStyleSheet(origin: HUDFocusTarget) {
        viewModel.lastOpenedModalControl = origin
        viewModel.pauseHUDTimer()
        withAnimation(popoverAnimation) {
            viewModel.showSubtitleStyleSheet = true
            viewModel.showSubtitlePicker = false
            viewModel.showAudioPicker = false
            viewModel.showOptionsMenu = false
            viewModel.showInfoPanel = false
        }
        viewModel.refreshSubtitleHUDShift()
    }

    private func openSubtitleSyncSheet(origin: HUDFocusTarget) {
        viewModel.lastOpenedModalControl = origin
        viewModel.pauseHUDTimer()
        withAnimation(popoverAnimation) {
            viewModel.showSubtitleSyncSheet = true
            viewModel.showSubtitlePicker = false
            viewModel.showAudioPicker = false
            viewModel.showOptionsMenu = false
            viewModel.showInfoPanel = false
        }
        viewModel.refreshSubtitleHUDShift()
    }

    private func openSyncToLineSheet(origin: HUDFocusTarget) {
        viewModel.lastOpenedModalControl = origin
        viewModel.pauseHUDTimer()
        withAnimation(popoverAnimation) {
            viewModel.showSyncToLineSheet = true
            viewModel.showSubtitlePicker = false
            viewModel.showAudioPicker = false
            viewModel.showOptionsMenu = false
            viewModel.showInfoPanel = false
        }
        viewModel.refreshSubtitleHUDShift()
    }
}

private struct PlayerHUDMinimalButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct PlayerHUDControlGlyphLabel: View {
    var icon: String? = nil
    var textLabel: String? = nil
    let isFocused: Bool
    var isPopoverOpen: Bool = false
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            if isFocused {
                Circle()
                    .fill(Color(white: 0.94))
                    .frame(width: 48, height: 48)
                    .shadow(color: Color.black.opacity(0.36), radius: 10, y: 4)
            } else if isPopoverOpen {
                Circle()
                    .strokeBorder(Color.white.opacity(0.45), lineWidth: 1.5)
                    .frame(width: 48, height: 48)
            }

            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 21, weight: isFocused ? .semibold : .medium))
                    .foregroundStyle(isFocused ? Color.black : Color.white.opacity(0.92))
            } else if let textLabel {
                Text(textLabel)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(isFocused ? Color.black : Color.white.opacity(0.92))
            }
        }
        .frame(width: 48, height: 48)
        .contentShape(Circle())
        .scaleEffect(isFocused && !reduceMotion ? 1.06 : 1.0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isFocused)
    }
}

private struct PlayerHUDIconButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var icon: String? = nil
    var textLabel: String? = nil
    let accessibilityLabel: String
    var accessibilityValue: String = ""
    let control: HUDFocusTarget
    let isActive: Bool
    let isPopoverOpen: Bool
    var focusedControl: FocusState<HUDFocusTarget?>.Binding
    let action: () -> Void

    private var isFocused: Bool {
        focusedControl.wrappedValue == control
    }

    var body: some View {
        Button(action: action) {
            PlayerHUDControlGlyphLabel(
                icon: icon,
                textLabel: textLabel,
                isFocused: isFocused,
                isPopoverOpen: isPopoverOpen,
                reduceMotion: reduceMotion
            )
        }
        .buttonStyle(PlayerHUDMinimalButtonStyle())
        .focusEffectDisabled()
        .accessibilityIdentifier("hud-\(control)")
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .focused(focusedControl, equals: control)
    }
}

// MARK: - Shared Subtitle Menu Label Formatter

private enum PlayerHUDSubtitleFormatter {
    static func subtitleRowLabel(for track: SubtitleTrackItem) -> String {
        if let rel = track.releaseInfo, !rel.isEmpty {
            return "\(track.language) · \(rel)"
        }
        return track.displayName
    }

    static func embeddedTrackLabel(for track: MediaTrack) -> String {
        let lang = AuraAudioTrackFormatter.localizedLanguageName(for: track.language)
        let cleanName = track.name.trimmingCharacters(in: .whitespacesAndNewlines)
        var base: String
        if let lang, !cleanName.isEmpty,
           !cleanName.lowercased().hasPrefix(lang.lowercased()) {
            base = "\(lang) · \(cleanName)"
        } else if !cleanName.isEmpty {
            base = cleanName
        } else if let lang {
            base = lang
        } else {
            base = "Subtitle \(track.id)"
        }
        if track.isHearingImpaired && !base.localizedCaseInsensitiveContains("SDH") {
            base += " · SDH"
        }
        if track.isForced && !base.localizedCaseInsensitiveContains("Forced") {
            base += " · Forced"
        }
        return base
    }
}

// MARK: - Subtitle Selection Compact Popover (Anchored Above Bottom-Right Subtitle Control)

private struct SubtitlePickerPopover: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var viewModel: PlayerViewModel
    @State private var isSearchFieldActive: Bool = false

    private enum FocusTarget: Hashable {
        case search
        case off
        case external(String)
        case embedded(Int)
        case subtitleSync
        case autoSync
        case fixRTL
        case fixPunctuation
        case subtitleStyle
        case syncToLine
    }

    @FocusState private var focusedRow: FocusTarget?

    private var dismissAnimation: Animation? {
        reduceMotion ? nil : AuraFocusStyle.overlaySpring
    }

    private var isOffSelected: Bool {
        viewModel.selectedExternalSubtitle == nil && viewModel.selectedSubtitleTrackId < 0
    }

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "captions.bubble")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.76))

                    Text("Subtitles")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)

                    Spacer()

                    if abs(viewModel.subtitleSyncSettings.manualOffset) >= 0.005 {
                        Text(SubtitleSyncEngine.formatOffset(viewModel.subtitleSyncSettings.manualOffset))
                            .font(.system(size: 15, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.76))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 2)

                Divider()
                    .background(Color.white.opacity(0.12))

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        if isSearchFieldActive {
                            HStack(spacing: 12) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 20, weight: .medium))
                                    .foregroundStyle(.white)
                                    .frame(width: 24)
                                TextField("Search Subtitles...", text: $viewModel.subtitleSearchText)
                                    .font(.system(size: 22, weight: .medium))
                                    .foregroundStyle(.white)
                                    .onSubmit {
                                        isSearchFieldActive = false
                                        if viewModel.externalSubtitleTracks.isEmpty {
                                            Task { await viewModel.fetchSubtitles() }
                                        }
                                        focusedRow = .search
                                    }
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 48)
                        } else {
                            Button {
                                isSearchFieldActive = true
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: 20, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .frame(width: 24)

                                    Text("Search Subtitles...")
                                        .font(.system(size: 22, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)

                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.roundedRectangle)
                            .controlSize(.small)
                            .focused($focusedRow, equals: .search)
                            .accessibilityIdentifier("search-subtitles")
                        }

                        subtitleTrackButton(
                            title: "Off",
                            badge: nil,
                            isSelected: isOffSelected,
                            target: .off,
                            identifier: "Off"
                        ) {
                            viewModel.turnSubtitlesOff(userInitiated: true)
                        }

                        if viewModel.isFetchingSubtitles {
                            HStack(spacing: 12) {
                                Spacer().frame(width: 24)
                                ProgressView().tint(.white)
                                Text("Searching subtitles...")
                                    .font(.system(size: 21, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.70))
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 46)
                        } else {
                            ForEach(viewModel.filteredSubtitleTracks) { track in
                                let isSelected = viewModel.selectedExternalSubtitle?.id == track.id
                                let badge = track.hearingImpaired ? "\(track.source.badgeName) · HI" : track.source.badgeName
                                subtitleTrackButton(
                                    title: Self.subtitleRowLabel(for: track),
                                    badge: badge,
                                    isSelected: isSelected,
                                    target: .external(track.id),
                                    identifier: "subtitle-ext-\(track.id)"
                                ) {
                                    viewModel.requestExternalSubtitleTrack(track, userInitiated: true)
                                }
                            }
                        }

                        if !viewModel.availableSubtitleTracks.isEmpty {
                            ForEach(viewModel.availableSubtitleTracks) { embeddedTrack in
                                let isSelected = viewModel.selectedSubtitleTrackId == embeddedTrack.id && viewModel.selectedExternalSubtitle == nil
                                subtitleTrackButton(
                                    title: Self.embeddedTrackLabel(for: embeddedTrack),
                                    badge: "Embedded",
                                    isSelected: isSelected,
                                    target: .embedded(embeddedTrack.id),
                                    identifier: "subtitle-emb-\(embeddedTrack.id)"
                                ) {
                                    viewModel.selectSubtitleTrack(embeddedTrack.id, userInitiated: true)
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 290)

                Divider()
                    .background(Color.white.opacity(0.10))
                    .padding(.vertical, 2)

                // Approved compact Subtitle settings rows pinned cleanly beneath tracks:
                // Subtitle Sync (with offset), Auto Sync, Fix RTL, Fix Reversed Punctuation, plus Subtitle Style & Sync to a Line
                VStack(alignment: .leading, spacing: 5) {
                    subtitleSettingRow(
                        icon: "clock.arrow.circlepath",
                        title: "Subtitle Sync...",
                        value: SubtitleSyncEngine.formatOffset(viewModel.subtitleSyncSettings.manualOffset),
                        showChevron: true,
                        target: .subtitleSync,
                        identifier: "subtitle-open-sync"
                    ) {
                        viewModel.lastOpenedModalControl = .subtitles
                        viewModel.pauseHUDTimer()
                        viewModel.showSubtitleSyncSheet = true
                        viewModel.showSubtitlePicker = false
                        viewModel.refreshSubtitleHUDShift()
                    }

                    subtitleSettingRow(
                        icon: "wand.and.stars",
                        title: viewModel.isSyncingSubtitles ? "Auto Sync (Syncing...)" : "Auto Sync",
                        value: viewModel.subtitleSyncSettings.autoSyncEnabled ? "On" : "Off",
                        showChevron: false,
                        target: .autoSync,
                        identifier: "subtitle-toggle-auto-sync"
                    ) {
                        viewModel.setAutoSyncEnabled(!viewModel.subtitleSyncSettings.autoSyncEnabled)
                    }

                    subtitleSettingRow(
                        icon: "text.alignright",
                        title: "Fix RTL",
                        value: viewModel.subtitleSyncSettings.fixRTL ? "On" : "Off",
                        showChevron: false,
                        target: .fixRTL,
                        identifier: "subtitle-toggle-fix-rtl"
                    ) {
                        viewModel.setFixRTL(!viewModel.subtitleSyncSettings.fixRTL)
                    }

                    subtitleSettingRow(
                        icon: "arrow.left.arrow.right",
                        title: "Fix Reversed Punctuation",
                        value: viewModel.subtitleSyncSettings.fixReversedPunctuation ? "On" : "Off",
                        showChevron: false,
                        target: .fixPunctuation,
                        identifier: "subtitle-toggle-fix-punctuation"
                    ) {
                        viewModel.setFixReversedPunctuation(!viewModel.subtitleSyncSettings.fixReversedPunctuation)
                    }

                    subtitleSettingRow(
                        icon: "textformat.size",
                        title: "Subtitle Style...",
                        value: nil,
                        showChevron: true,
                        target: .subtitleStyle,
                        identifier: "subtitle-open-style"
                    ) {
                        viewModel.lastOpenedModalControl = .subtitles
                        viewModel.pauseHUDTimer()
                        viewModel.showSubtitleStyleSheet = true
                        viewModel.showSubtitlePicker = false
                        viewModel.refreshSubtitleHUDShift()
                    }

                    if !viewModel.syncableCueCandidates.isEmpty {
                        subtitleSettingRow(
                            icon: "text.line.first.and.arrowtriangle.forward",
                            title: "Sync to a Line...",
                            value: nil,
                            showChevron: true,
                            target: .syncToLine,
                            identifier: "subtitle-open-sync-to-line"
                        ) {
                            viewModel.lastOpenedModalControl = .subtitles
                            viewModel.pauseHUDTimer()
                            viewModel.showSyncToLineSheet = true
                            viewModel.showSubtitlePicker = false
                            viewModel.refreshSubtitleHUDShift()
                        }
                    }
                }
            }
            .padding(18)
            .frame(width: 580)
            .auraNativeGlassContainerSurface(cornerRadius: 24)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("subtitle-popover")
            .padding(.trailing, 80)
            .padding(.bottom, 192)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .defaultFocus($focusedRow, .search)
        .onAppear {
            viewModel.pauseHUDTimer()
            focusedRow = .search
            DispatchQueue.main.async {
                if focusedRow == nil {
                    focusedRow = .search
                }
            }
        }
        .onExitCommand {
            if isSearchFieldActive {
                isSearchFieldActive = false
                focusedRow = .search
            } else {
                withAnimation(dismissAnimation) {
                    viewModel.dismissHUDPopover(defaultControl: .subtitles)
                }
            }
        }
    }

    private func subtitleTrackButton(
        title: String,
        badge: String?,
        isSelected: Bool,
        target: FocusTarget,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.primary)
                        .frame(width: 24)
                } else {
                    Spacer().frame(width: 24)
                }

                Text(title)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 8)

                if let badge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.roundedRectangle)
        .controlSize(.small)
        .focused($focusedRow, equals: target)
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(title)
        .accessibilityValue(isSelected ? "Selected" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func subtitleSettingRow(
        icon: String,
        title: String,
        value: String?,
        showChevron: Bool,
        target: FocusTarget,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 24)

                Text(title)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 10)

                if let value, !value.isEmpty {
                    Text(value)
                        .font(.system(size: 19, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if showChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.roundedRectangle)
        .controlSize(.small)
        .focused($focusedRow, equals: target)
        .accessibilityIdentifier(identifier)
        .accessibilityValue(value ?? "")
    }

    private static func subtitleRowLabel(for track: SubtitleTrackItem) -> String {
        PlayerHUDSubtitleFormatter.subtitleRowLabel(for: track)
    }

    private static func embeddedTrackLabel(for track: MediaTrack) -> String {
        PlayerHUDSubtitleFormatter.embeddedTrackLabel(for: track)
    }
}

// MARK: - Audio Compact Popover (Anchored Above Bottom-Right Audio Control)

private struct AudioPickerPopover: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let viewModel: PlayerViewModel

    private enum FocusTarget: Hashable {
        case track(Int)
        case emptyDefault
        case dialogueBoost
    }

    @FocusState private var focusedRow: FocusTarget?

    private var preferredInitialFocus: FocusTarget {
        if let active = viewModel.availableAudioTracks.first(where: { $0.id == viewModel.selectedAudioTrackId }) {
            return .track(active.id)
        }
        if let first = viewModel.availableAudioTracks.first {
            return .track(first.id)
        }
        return .emptyDefault
    }

    private var dismissAnimation: Animation? {
        reduceMotion ? nil : AuraFocusStyle.overlaySpring
    }

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        let trackCount = max(1, viewModel.availableAudioTracks.count)
        let listHeight = min(410, CGFloat(trackCount) * 68 + 82)

        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "waveform")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.76))

                    Text("Audio")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)

                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.top, 2)

                Divider()
                    .background(Color.white.opacity(0.12))

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(viewModel.availableAudioTracks) { track in
                                let isSelected = viewModel.selectedAudioTrackId == track.id
                                let primaryTitle = AuraAudioTrackFormatter.primaryTitle(for: track)
                                let techSubtitle = AuraAudioTrackFormatter.technicalSubtitle(for: track)

                                Button {
                                    viewModel.selectAudioTrack(track.id)
                                } label: {
                                    HStack(spacing: 12) {
                                        if isSelected {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 20, weight: .bold))
                                                .foregroundStyle(.primary)
                                                .frame(width: 24)
                                        } else {
                                            Spacer().frame(width: 24)
                                        }

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(primaryTitle)
                                                .font(.system(size: 23, weight: .medium))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                                .truncationMode(.tail)

                                            if let techSubtitle {
                                                Text(techSubtitle)
                                                    .font(.system(size: 17, weight: .regular))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                                    .truncationMode(.tail)
                                            }
                                        }

                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .frame(minHeight: 46)
                                }
                                .buttonStyle(.glass)
                                .buttonBorderShape(.roundedRectangle)
                                .controlSize(.small)
                                .focused($focusedRow, equals: .track(track.id))
                                .accessibilityIdentifier("audio-track-\(track.id)")
                                .accessibilityLabel(AuraAudioTrackFormatter.accessibleLabel(for: track))
                                .accessibilityValue(isSelected ? "Selected" : "")
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                                .id(track.id)
                            }

                            if viewModel.availableAudioTracks.isEmpty {
                                Button {
                                    withAnimation(dismissAnimation) {
                                        viewModel.dismissHUDPopover(defaultControl: .audio)
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 20, weight: .bold))
                                            .foregroundStyle(.primary)
                                            .frame(width: 24)

                                        Text("Default Audio")
                                            .font(.system(size: 23, weight: .medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)

                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 46)
                                }
                                .buttonStyle(.glass)
                                .buttonBorderShape(.roundedRectangle)
                                .controlSize(.small)
                                .focused($focusedRow, equals: .emptyDefault)
                                .accessibilityIdentifier("audio-track-default")
                                .accessibilityValue("Selected")
                                .accessibilityAddTraits(.isSelected)
                            }

                            Divider()
                                .background(Color.white.opacity(0.10))
                                .padding(.vertical, 4)

                            Button {
                                viewModel.toggleDialogueBoost()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "waveform.and.magnifyingglass")
                                        .font(.system(size: 20, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .frame(width: 24)

                                    Text("Dialogue Boost")
                                        .font(.system(size: 23, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)

                                    Spacer(minLength: 12)

                                    Text(viewModel.dialogueBoostEnabled ? "On" : "Off")
                                        .font(.system(size: 21, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 12)
                                .frame(minHeight: 46)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.roundedRectangle)
                            .controlSize(.small)
                            .focused($focusedRow, equals: .dialogueBoost)
                            .accessibilityIdentifier("audio-dialogue-boost")
                            .accessibilityValue(viewModel.dialogueBoostEnabled ? "On" : "Off")
                        }
                    }
                    .frame(maxHeight: listHeight)
                    .onAppear {
                        if case let .track(id) = preferredInitialFocus {
                            proxy.scrollTo(id, anchor: .center)
                        }
                    }
                }
            }
            .padding(18)
            .frame(width: 540)
            .auraNativeGlassContainerSurface(cornerRadius: 24)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("audio-popover")
            .padding(.trailing, 80)
            .padding(.bottom, 212)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .defaultFocus($focusedRow, preferredInitialFocus)
        .onAppear {
            viewModel.pauseHUDTimer()
            let target = preferredInitialFocus
            focusedRow = target
            DispatchQueue.main.async {
                if focusedRow == nil {
                    focusedRow = target
                }
            }
        }
        .onExitCommand {
            withAnimation(dismissAnimation) {
                viewModel.dismissHUDPopover(defaultControl: .audio)
            }
        }
    }
}

// MARK: - Chapters & Playback Options Compact Popover

private struct OptionsMenuPopover: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let viewModel: PlayerViewModel

    private enum FocusTarget: Hashable {
        case aspectRatio
        case speed
        case sleepTimer
        case liveStats
        case switchStream
        case chapter(Int)
    }

    @FocusState private var focusedRow: FocusTarget?

    private var dismissAnimation: Animation? {
        reduceMotion ? nil : AuraFocusStyle.overlaySpring
    }

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        let activeChapterId = viewModel.activeChapterId

        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.76))

                    Text(viewModel.availableChapters.isEmpty ? "Playback Options" : "Chapters & Options")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)

                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.top, 2)

                Divider()
                    .background(Color.white.opacity(0.12))

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        optionButton(
                            icon: "aspectratio",
                            title: "Aspect Ratio",
                            value: viewModel.aspectRatioMode.rawValue,
                            target: .aspectRatio,
                            identifier: "options-aspect-ratio"
                        ) {
                            viewModel.cycleAspectRatio()
                        }

                        optionButton(
                            icon: "gauge.with.dots.needle.67percent",
                            title: "Playback Speed",
                            value: viewModel.speedDisplayText,
                            target: .speed,
                            identifier: "options-playback-speed"
                        ) {
                            viewModel.cyclePlaybackSpeed()
                        }

                        optionButton(
                            icon: "moon.zzz",
                            title: "Sleep Timer",
                            value: viewModel.sleepTimerDisplayText,
                            target: .sleepTimer,
                            identifier: "options-sleep-timer"
                        ) {
                            viewModel.cycleSleepTimer()
                        }

                        optionButton(
                            icon: "chart.bar.xaxis",
                            title: "Live Stats",
                            value: viewModel.showLiveStatsHUD ? "On" : "Off",
                            target: .liveStats,
                            identifier: "options-live-stats"
                        ) {
                            viewModel.showLiveStatsHUD.toggle()
                        }

                        optionButton(
                            icon: "rectangle.stack",
                            title: "Switch Source / Streams",
                            value: viewModel.selectedStream?.parsedInfo.resolution.displayName ?? "Pick",
                            target: .switchStream,
                            identifier: "options-switch-stream"
                        ) {
                            viewModel.lastOpenedModalControl = .chapters
                            viewModel.pauseHUDTimer()
                            viewModel.showOptionsMenu = false
                            viewModel.showStreamPicker = true
                        }

                        if !viewModel.availableChapters.isEmpty {
                            Divider()
                                .background(Color.white.opacity(0.10))
                                .padding(.vertical, 4)

                            Text("CHAPTERS")
                                .font(.system(size: 14, weight: .semibold))
                                .tracking(1.1)
                                .foregroundStyle(.white.opacity(0.54))
                                .padding(.horizontal, 12)

                            ForEach(viewModel.availableChapters, id: \.id) { chapter in
                                let isCurrent = chapter.id == activeChapterId
                                Button {
                                    viewModel.seekToChapter(chapter)
                                    withAnimation(dismissAnimation) {
                                        viewModel.dismissHUDPopover(defaultControl: .chapters)
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        if isCurrent {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 18, weight: .bold))
                                                .foregroundStyle(.primary)
                                                .frame(width: 24)
                                        } else {
                                            Spacer().frame(width: 24)
                                        }

                                        Text(chapter.title)
                                            .font(.system(size: 22, weight: .medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                            .truncationMode(.tail)

                                        Spacer(minLength: 10)

                                        Text(TimelineState.formatTime(chapter.startSeconds))
                                            .font(.system(size: 19, weight: .medium).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 46)
                                }
                                .buttonStyle(.glass)
                                .buttonBorderShape(.roundedRectangle)
                                .controlSize(.small)
                                .focused($focusedRow, equals: .chapter(chapter.id))
                                .accessibilityIdentifier("options-chapter-\(chapter.id)")
                                .accessibilityAddTraits(isCurrent ? .isSelected : [])
                            }
                        }
                    }
                }
                .frame(maxHeight: 470)
            }
            .padding(18)
            .frame(width: 560)
            .auraNativeGlassContainerSurface(cornerRadius: 24)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("options-popover")
            .padding(.trailing, 80)
            .padding(.bottom, 212)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .defaultFocus($focusedRow, .aspectRatio)
        .onAppear {
            viewModel.pauseHUDTimer()
            focusedRow = .aspectRatio
            DispatchQueue.main.async {
                if focusedRow == nil {
                    focusedRow = .aspectRatio
                }
            }
        }
        .onExitCommand {
            withAnimation(dismissAnimation) {
                viewModel.dismissHUDPopover(defaultControl: .chapters)
            }
        }
    }

    private func optionButton(
        icon: String,
        title: String,
        value: String,
        target: FocusTarget,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 24)

                Text(title)
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 12)

                Text(value)
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 46)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.roundedRectangle)
        .controlSize(.small)
        .focused($focusedRow, equals: target)
        .accessibilityIdentifier(identifier)
        .accessibilityValue(value)
    }
}

// MARK: - Source Information Compact Popover (Runtime Media vs Sanitized Source Metadata)

private struct InfoPanelPopover: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let viewModel: PlayerViewModel

    private enum FocusTarget: Hashable {
        case liveStats
        case switchStream
    }

    @FocusState private var focusedAction: FocusTarget?

    private var dismissAnimation: Animation? {
        reduceMotion ? nil : AuraFocusStyle.overlaySpring
    }

    private var activeAudioTrack: MediaTrack? {
        viewModel.availableAudioTracks.first(where: { $0.id == viewModel.selectedAudioTrackId })
    }

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        let snapshot = AuraSourceInfoBuilder.build(
            stream: viewModel.selectedStream,
            stats: viewModel.telemetry.stats,
            activeEngine: viewModel.streamEngineLabel,
            activeAudioTrack: activeAudioTrack
        )

        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.76))

                    Text("Source Information")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    if let badge = snapshot.headerBadge {
                        Text(badge)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.14), in: Capsule())
                    }

                    if let engine = snapshot.activeEngine {
                        Text(engine)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.90), in: Capsule())
                            .accessibilityIdentifier("source-info-engine")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 2)

                Divider()
                    .background(Color.white.opacity(0.12))

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        if snapshot.hasMediaMetadata {
                            if !snapshot.runtimeRows.isEmpty {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("RUNTIME MEDIA")
                                        .font(.system(size: 13, weight: .semibold))
                                        .tracking(1.1)
                                        .foregroundStyle(.white.opacity(0.54))
                                        .padding(.horizontal, 12)
                                        .accessibilityIdentifier("source-info-section-runtime")

                                    ForEach(snapshot.runtimeRows) { row in
                                        infoItem(label: row.label, value: row.value)
                                    }
                                }
                            }

                            if !snapshot.runtimeRows.isEmpty && !snapshot.sourceRows.isEmpty {
                                Divider()
                                    .background(Color.white.opacity(0.10))
                                    .padding(.vertical, 2)
                            }

                            if !snapshot.sourceRows.isEmpty {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("SOURCE METADATA")
                                        .font(.system(size: 13, weight: .semibold))
                                        .tracking(1.1)
                                        .foregroundStyle(.white.opacity(0.54))
                                        .padding(.horizontal, 12)
                                        .accessibilityIdentifier("source-info-section-source")

                                    ForEach(snapshot.sourceRows) { row in
                                        infoItem(label: row.label, value: row.value)
                                    }
                                }
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Source information unavailable")
                                    .font(.system(size: 21, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.90))
                                Text("Runtime media properties and stream metadata are not available for this playback session.")
                                    .font(.system(size: 17, weight: .regular))
                                    .foregroundStyle(.white.opacity(0.62))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("source-info-unavailable")
                        }
                    }
                }
                .frame(maxHeight: 380)

                Divider()
                    .background(Color.white.opacity(0.10))

                VStack(spacing: 6) {
                    Button {
                        viewModel.showLiveStatsHUD.toggle()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "chart.bar.xaxis")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(.primary)
                                .frame(width: 24)

                            Text(viewModel.showLiveStatsHUD ? "Hide Live Stats" : "Show Live Stats")
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            Spacer(minLength: 12)

                            Text(viewModel.showLiveStatsHUD ? "On" : "Off")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.roundedRectangle)
                    .controlSize(.small)
                    .focused($focusedAction, equals: .liveStats)
                    .accessibilityIdentifier("source-info-live-stats")
                    .accessibilityValue(viewModel.showLiveStatsHUD ? "On" : "Off")

                    if !viewModel.availableStreams.isEmpty || viewModel.tmdbId > 0 {
                        Button {
                            viewModel.lastOpenedModalControl = .info
                            viewModel.pauseHUDTimer()
                            viewModel.showInfoPanel = false
                            viewModel.showStreamPicker = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "rectangle.stack")
                                    .font(.system(size: 20, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .frame(width: 24)

                                Text("Switch Stream")
                                    .font(.system(size: 22, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                Spacer(minLength: 12)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.roundedRectangle)
                        .controlSize(.small)
                        .focused($focusedAction, equals: .switchStream)
                        .accessibilityIdentifier("source-info-switch-stream")
                    }
                }
            }
            .padding(18)
            .frame(width: 560)
            .auraNativeGlassContainerSurface(cornerRadius: 24)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("source-info-popover")
            .padding(.trailing, 80)
            .padding(.bottom, 212)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .defaultFocus($focusedAction, .liveStats)
        .onAppear {
            viewModel.pauseHUDTimer()
            focusedAction = .liveStats
            DispatchQueue.main.async {
                if focusedAction == nil {
                    focusedAction = .liveStats
                }
            }
        }
        .onExitCommand {
            withAnimation(dismissAnimation) {
                viewModel.dismissHUDPopover(defaultControl: .info)
            }
        }
    }

    private func infoItem(label: String, value: String) -> some View {
        HStack(spacing: 14) {
            Text(label)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(.white.opacity(0.60))
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 19, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 2)
    }
}

// MARK: - Isolated 4Hz / 60fps-Scrub Timeline Scrubber Subview (Observed ONLY by This Leaf View)

private struct PlayerHUDTimelineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

private struct PlayerTimelineScrubberBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
    let onDismissHUD: () -> Void

    @State private var lastMoveDirection: Int = 0
    @State private var lastMoveTimestamp: CFAbsoluteTime = 0
    @State private var moveHoldStartTimestamp: CFAbsoluteTime = 0
    @State private var idleCommitTask: Task<Void, Never>?

    private static let timestampUIFont = UIFont.monospacedDigitSystemFont(ofSize: 22, weight: .semibold)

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
            let isActiveTrack = isFocused || timeline.isScrubbing
            let thumbWidth: CGFloat = isActiveTrack ? 5 : 4
            let trackHeight: CGFloat = isActiveTrack ? 10 : 6
            let thumbHeight: CGFloat = isActiveTrack ? 24 : 16
            let tickX = max(0, min(width - thumbWidth, playheadX - (thumbWidth * 0.5)))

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
                if timeline.isScrubbing && timeline.hasKnownDuration {
                    ScrubTimestampPillView(timestampText: elapsedText)
                        .frame(width: pillWidth)
                        .offset(x: previewClampedX, y: -62)
                        .allowsHitTesting(false)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94, anchor: .bottom)))
                }

                VStack(alignment: .leading, spacing: 14) {
                    Button(action: onTogglePlayPause) {
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(isActiveTrack ? 0.34 : 0.24))
                                .frame(height: trackHeight)

                            if timeline.bufferedProgress > progress {
                                Capsule()
                                    .fill(Color.white.opacity(0.20))
                                    .frame(width: width * timeline.bufferedProgress, height: trackHeight)
                            }

                            Capsule()
                                .fill(Color.white)
                                .frame(width: max(playheadX, progress > 0 ? 4 : 0), height: trackHeight)
                                .shadow(
                                    color: isActiveTrack ? Color.white.opacity(0.42) : .clear,
                                    radius: 8,
                                    y: 0
                                )

                            if timeline.hasKnownDuration {
                                Capsule(style: .continuous)
                                    .fill(Color.white)
                                    .frame(width: thumbWidth, height: thumbHeight)
                                    .shadow(
                                        color: isActiveTrack ? Color.white.opacity(0.55) : Color.black.opacity(0.35),
                                        radius: isActiveTrack ? 6 : 2,
                                        y: 0
                                    )
                                    .offset(x: tickX)
                            }
                        }
                        .frame(height: 24, alignment: .center)
                        .contentShape(Rectangle())
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isActiveTrack)
                    }
                    .buttonStyle(PlayerHUDTimelineButtonStyle())
                    .focusEffectDisabled()
                    .accessibilityIdentifier("hud-timeline")
                    .accessibilityLabel("Playback Timeline")
                    .accessibilityValue("\(elapsedText) of \(timeline.totalTimeFormatted), \(remainingText)")
                    .focused(focusedControl, equals: .timeline)
                    .background(
                        HUDTimelineScrubGestureBridge(
                            isEnabled: (isFocused || timeline.isScrubbing) && timeline.hasKnownDuration,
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
                            guard timeline.hasKnownDuration else { return }
                            handleDirectionalScrubMove(direction: -1)
                        case .right:
                            guard timeline.hasKnownDuration else { return }
                            handleDirectionalScrubMove(direction: 1)
                        case .up:
                            if timeline.isScrubbing {
                                idleCommitTask?.cancel()
                                onCommitScrub()
                            }
                            focusedControl.wrappedValue = .subtitles
                        default:
                            break
                        }
                    }
                    .onExitCommand {
                        if timeline.isScrubbing {
                            idleCommitTask?.cancel()
                            onCancelScrub()
                        } else {
                            onDismissHUD()
                        }
                    }

                    // 22pt Semibold Monospaced Timestamps: Elapsed Tracks Playhead (Clamped), Remaining Fixed Right
                    ZStack(alignment: .leading) {
                        Text(elapsedText)
                            .font(.system(size: 22, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .fixedSize()
                            .offset(x: clampedElapsedX)
                            .accessibilityIdentifier("hud-elapsed-time")

                        HStack {
                            Spacer()
                            Text(remainingText)
                                .font(.system(size: 22, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.white)
                                .fixedSize()
                                .accessibilityIdentifier("hud-remaining-time")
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
            .font(.system(size: 22, weight: .bold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .auraNativeGlassContainerSurface(cornerRadius: 20)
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
