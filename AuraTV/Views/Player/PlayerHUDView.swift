import SwiftUI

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
                    seasonNumber: viewModel.seasonNumber,
                    episodeNumber: viewModel.episodeNumber,
                    episodeTitle: viewModel.episodeTitle
                )
                Spacer()
            }
            .allowsHitTesting(false)

            // Skip Intro / Skip Credits + Up Next (unmounted whenever a modal popover is open)
            if !viewModel.hasActiveModalOverlay {
                PlayerHUDSkipAndUpNextLayer(
                    viewModel: viewModel,
                    focusedControl: $focusedControl
                )
            }

            // Bottom Control Bar + Isolated Timeline Scrubber
            VStack {
                Spacer()
                PlayerHUDBottomBar(
                    viewModel: viewModel,
                    isDisabled: viewModel.hasActiveModalOverlay,
                    focusedControl: $focusedControl
                )
            }

            // Right-anchored Enlarged Popovers (each manages row focus internally via leaf @FocusState)
            if viewModel.showSubtitlePicker {
                SubtitlePickerPopover(viewModel: viewModel)
            }

            if viewModel.showAudioPicker {
                AudioPickerPopover(viewModel: viewModel)
            }

            if viewModel.showOptionsMenu {
                OptionsMenuPopover(viewModel: viewModel)
            }

            if viewModel.showInfoPanel {
                InfoPanelPopover(viewModel: viewModel)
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
                        mediaType: mediaType,
                        tmdbId: tmdbId,
                        maxWidth: 460,
                        maxHeight: 80,
                        fallbackFontSize: 38,
                        alignment: .leading
                    )
                } else {
                    Text(title.uppercased())
                        .font(.system(size: 38, weight: .bold))
                        .tracking(5)
                        .foregroundStyle(.white)
                }

                if mediaType == "series",
                   let season = seasonNumber,
                   let episode = episodeNumber {
                    HStack(spacing: 10) {
                        Text("S\(season) • E\(episode)")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))

                        if let epTitle = episodeTitle, !epTitle.isEmpty {
                            Text("—")
                                .foregroundStyle(.white.opacity(0.5))
                            Text(epTitle)
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(.white.opacity(0.82))
                                .lineLimit(1)
                        }
                    }
                }
            }
            .padding(.horizontal, 70)
            .padding(.top, 46)
        }
    }
}

// MARK: - Skip Intro / Skip Credits + Up Next Layer

private struct PlayerHUDSkipAndUpNextLayer: View {
    let viewModel: PlayerViewModel
    var focusedControl: FocusState<HUDFocusTarget?>.Binding

    var body: some View {
        VStack {
            Spacer()
            HStack(alignment: .bottom) {
                if viewModel.showSkipIntroPill {
                    PlayerSkipIntroButton(
                        timeline: viewModel.timeline,
                        isDelayMode: viewModel.skipIntroMode == "Skip After Delay",
                        isFocused: focusedControl.wrappedValue == .skipIntro,
                        focusedControl: focusedControl
                    ) {
                        viewModel.skipIntro()
                    }
                } else if viewModel.showSkipCreditsPill {
                    PlayerSkipStaticPillButton(
                        title: "Skip Credits",
                        icon: "forward.end.fill",
                        control: .skipIntro,
                        isFocused: focusedControl.wrappedValue == .skipIntro,
                        focusedControl: focusedControl
                    ) {
                        viewModel.skipCredits()
                    }
                }

                Spacer()

                if viewModel.showUpNextOverlay, let nextEp = viewModel.nextEpisode {
                    PlayerUpNextCardView(
                        episode: nextEp,
                        timeline: viewModel.timeline,
                        focusedControl: focusedControl,
                        onPlayNext: { viewModel.playNextEpisodeNow() },
                        onDismiss: { viewModel.dismissUpNext() }
                    )
                }
            }
            .padding(.horizontal, 70)
            .padding(.bottom, 220)
        }
        .focusSection()
    }
}

private struct PlayerSkipIntroButton: View {
    @Bindable var timeline: TimelineState
    let isDelayMode: Bool
    let isFocused: Bool
    var focusedControl: FocusState<HUDFocusTarget?>.Binding
    let action: () -> Void

    var body: some View {
        let title = (isDelayMode ? timeline.skipIntroCountdownRemaining.map { "Skip Intro (\($0)s)" } : nil) ?? "Skip Intro"

        PlayerSkipStaticPillButton(
            title: title,
            icon: "forward.fill",
            control: .skipIntro,
            isFocused: isFocused,
            focusedControl: focusedControl,
            action: action
        )
    }
}

private struct PlayerSkipStaticPillButton: View {
    let title: String
    let icon: String
    let control: HUDFocusTarget
    let isFocused: Bool
    var focusedControl: FocusState<HUDFocusTarget?>.Binding
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .bold))
                Text(title)
                    .font(.system(size: 24, weight: .semibold))
            }
            .foregroundStyle(isFocused ? Color.black : Color.white)
            .padding(.horizontal, 30)
            .frame(height: 60)
            .background(isFocused ? Color.white : Color.auraPlayerSurface, in: Capsule())
            .overlay(
                Capsule()
                    .stroke(Color.white.opacity(isFocused ? 1.0 : 0.28), lineWidth: isFocused ? 2 : 1)
            )
            .scaleEffect(isFocused ? 1.06 : 1.0)
            .animation(.easeOut(duration: 0.10), value: isFocused)
        }
        .buttonStyle(PlayerPlainButtonStyle())
        .focusEffectDisabled()
        .focused(focusedControl, equals: control)
    }
}

private struct PlayerUpNextCardView: View {
    let episode: TMDBEpisode
    let timeline: TimelineState
    var focusedControl: FocusState<HUDFocusTarget?>.Binding
    let onPlayNext: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let playNextFocused = focusedControl.wrappedValue == .playNext
        let dismissFocused = focusedControl.wrappedValue == .dismissUpNext

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("UP NEXT")
                    .font(.system(size: 16, weight: .bold))
                    .tracking(2.2)
                    .foregroundStyle(.white.opacity(0.72))

                Spacer()

                PlayerUpNextCountdownBadge(timeline: timeline)
            }

            Text("S\(episode.seasonNumber) • E\(episode.episodeNumber) — \(episode.name)")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)

            HStack(spacing: 16) {
                Button(action: onPlayNext) {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                        Text("Play Next")
                    }
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 24)
                    .frame(height: 54)
                    .background(Color.white, in: Capsule())
                    .scaleEffect(playNextFocused ? 1.06 : 1.0)
                    .animation(.easeOut(duration: 0.10), value: playNextFocused)
                }
                .buttonStyle(PlayerPlainButtonStyle())
                .focusEffectDisabled()
                .focused(focusedControl, equals: .playNext)

                Button(action: onDismiss) {
                    Text("Dismiss")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(dismissFocused ? .black : .white)
                        .padding(.horizontal, 22)
                        .frame(height: 54)
                        .background(
                            Capsule().fill(dismissFocused ? Color.white : Color.white.opacity(0.14))
                        )
                        .scaleEffect(dismissFocused ? 1.06 : 1.0)
                        .animation(.easeOut(duration: 0.10), value: dismissFocused)
                }
                .buttonStyle(PlayerPlainButtonStyle())
                .focusEffectDisabled()
                .focused(focusedControl, equals: .dismissUpNext)
            }
        }
        .padding(26)
        .frame(width: 500)
        .background(Color.auraPlayerSurface, in: RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(Color.white.opacity(0.16), lineWidth: 1)
        )
    }
}

private struct PlayerUpNextCountdownBadge: View {
    @Bindable var timeline: TimelineState

    var body: some View {
        Text("Starting in \(timeline.upNextCountdownRemaining)s")
            .font(.system(size: 18, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color.white.opacity(0.16), in: Capsule())
    }
}

// MARK: - Bottom Action Buttons & Timeline Bar (Zero Subscriptions to Time, Subtitles, or Menu Focus)

private struct PlayerHUDBottomBar: View {
    let viewModel: PlayerViewModel
    let isDisabled: Bool
    var focusedControl: FocusState<HUDFocusTarget?>.Binding

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        ZStack(alignment: .bottom) {
            LinearGradient(
                gradient: Gradient(colors: [.clear, Color.black.opacity(0.85)]),
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 230)

            VStack(spacing: 18) {
                HStack {
                    Spacer()
                    HStack(spacing: 24) {
                        PlayerHUDIconButton(
                            icon: focusedControl.wrappedValue == .subtitles ? "captions.bubble.fill" : "captions.bubble",
                            control: .subtitles,
                            isFocused: focusedControl.wrappedValue == .subtitles,
                            focusedControl: focusedControl
                        ) {
                            viewModel.lastOpenedModalControl = .subtitles
                            viewModel.pauseHUDTimer()
                            viewModel.showSubtitlePicker.toggle()
                            viewModel.showAudioPicker = false
                            viewModel.showOptionsMenu = false
                            viewModel.showInfoPanel = false
                        }

                        PlayerHUDIconButton(
                            textLabel: "Aa",
                            control: .subtitleStyle,
                            isFocused: focusedControl.wrappedValue == .subtitleStyle,
                            focusedControl: focusedControl
                        ) {
                            viewModel.lastOpenedModalControl = .subtitleStyle
                            viewModel.pauseHUDTimer()
                            viewModel.showSubtitleStyleSheet = true
                            viewModel.showSubtitlePicker = false
                            viewModel.showAudioPicker = false
                            viewModel.showOptionsMenu = false
                            viewModel.showInfoPanel = false
                            viewModel.refreshSubtitleHUDShift()
                        }

                        PlayerHUDIconButton(
                            icon: "waveform",
                            control: .audio,
                            isFocused: focusedControl.wrappedValue == .audio,
                            focusedControl: focusedControl
                        ) {
                            viewModel.lastOpenedModalControl = .audio
                            viewModel.pauseHUDTimer()
                            viewModel.showAudioPicker.toggle()
                            viewModel.showSubtitlePicker = false
                            viewModel.showOptionsMenu = false
                            viewModel.showInfoPanel = false
                        }

                        PlayerHUDIconButton(
                            icon: "list.bullet.rectangle",
                            control: .chapters,
                            isFocused: focusedControl.wrappedValue == .chapters,
                            focusedControl: focusedControl
                        ) {
                            viewModel.lastOpenedModalControl = .chapters
                            viewModel.pauseHUDTimer()
                            viewModel.showOptionsMenu.toggle()
                            viewModel.showSubtitlePicker = false
                            viewModel.showAudioPicker = false
                            viewModel.showInfoPanel = false
                        }

                        PlayerHUDIconButton(
                            icon: "info.circle",
                            control: .info,
                            isFocused: focusedControl.wrappedValue == .info,
                            focusedControl: focusedControl
                        ) {
                            viewModel.lastOpenedModalControl = .info
                            viewModel.pauseHUDTimer()
                            viewModel.showInfoPanel.toggle()
                            viewModel.showSubtitlePicker = false
                            viewModel.showAudioPicker = false
                            viewModel.showOptionsMenu = false
                        }
                    }
                    .focusSection()
                }

                // Isolated leaf scrubber bar + 25pt monospaced-digit elapsed / -remaining timestamps
                PlayerTimelineScrubberBar(
                    timeline: viewModel.timeline,
                    isFocused: focusedControl.wrappedValue == .timeline,
                    focusedControl: focusedControl,
                    onTogglePlayPause: { viewModel.togglePlayPause() },
                    onSeekBackward: { viewModel.seekBackward(seconds: 15) },
                    onSeekForward: { viewModel.seekForward(seconds: 15) }
                )
            }
            .padding(.horizontal, 70)
            .padding(.bottom, 64)
        }
        .disabled(isDisabled)
        .allowsHitTesting(!isDisabled)
    }
}

private struct PlayerHUDIconButton: View {
    var icon: String? = nil
    var textLabel: String? = nil
    let control: HUDFocusTarget
    let isFocused: Bool
    var focusedControl: FocusState<HUDFocusTarget?>.Binding
    let action: () -> Void

    var body: some View {
        let diameter: CGFloat = 62

        Button(action: action) {
            Group {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 28, weight: .medium))
                } else if let textLabel {
                    Text(textLabel)
                        .font(.system(size: 28, weight: .semibold))
                }
            }
            .foregroundStyle(isFocused ? Color.black : Color.white)
            .frame(width: diameter, height: diameter)
            .background(
                Circle()
                    .fill(isFocused ? Color.white : Color.black.opacity(0.78))
            )
            .overlay(
                Circle()
                    .stroke(Color.white.opacity(isFocused ? 1.0 : 0.22), lineWidth: isFocused ? 0 : 1)
            )
            .scaleEffect(isFocused ? 1.08 : 1.0)
            .animation(.easeOut(duration: 0.10), value: isFocused)
        }
        .buttonStyle(PlayerPlainButtonStyle())
        .focusEffectDisabled()
        .accessibilityIdentifier("hud-\(control)")
        .focused(focusedControl, equals: control)
    }
}

// MARK: - Enlarged Subtitle Picker Popover (600pt Width, 72pt Rows, Isolated Row Focus)

private struct SubtitlePickerPopover: View {
    @Bindable var viewModel: PlayerViewModel
    @State private var isSearchFieldActive: Bool = false
    @State private var searchFocusNonce: UInt = 0

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 14) {
                Text("Subtitles")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)

                Divider().background(Color.white.opacity(0.16))

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        if isSearchFieldActive {
                            HStack(spacing: 14) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 24, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.85))
                                TextField("Search Subtitles...", text: $viewModel.subtitleSearchText)
                                    .font(.system(size: 28, weight: .medium))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 20)
                            .frame(minHeight: 72)
                        } else {
                            PlayerMenuSearchRow(
                                restoreFocusNonce: searchFocusNonce,
                                autoFocusOnAppear: true
                            ) {
                                isSearchFieldActive = true
                            }
                        }

                        PlayerMenuTrackRow(
                            name: "Off",
                            isSelected: viewModel.selectedExternalSubtitle == nil && viewModel.selectedSubtitleTrackId == -1
                        ) {
                            Task {
                                await viewModel.selectExternalSubtitleTrack(nil)
                                viewModel.selectSubtitleTrack(-1)
                            }
                        }

                        if viewModel.isFetchingSubtitles {
                            HStack(spacing: 14) {
                                ProgressView().tint(.white)
                                Text("Searching subtitles...")
                                    .font(.system(size: 26, weight: .medium))
                                    .foregroundStyle(Color.auraSecondaryText)
                            }
                            .padding(.horizontal, 20)
                            .frame(minHeight: 72)
                        } else {
                            ForEach(viewModel.filteredSubtitleTracks) { track in
                                PlayerMenuTrackRow(
                                    name: Self.subtitleRowLabel(for: track),
                                    isSelected: viewModel.selectedExternalSubtitle?.id == track.id
                                ) {
                                    Task {
                                        await viewModel.selectExternalSubtitleTrack(track)
                                    }
                                }
                            }
                        }

                        if !viewModel.availableSubtitleTracks.isEmpty {
                            ForEach(viewModel.availableSubtitleTracks) { embeddedTrack in
                                PlayerMenuTrackRow(
                                    name: embeddedTrack.displayName,
                                    isSelected: viewModel.selectedSubtitleTrackId == embeddedTrack.id && viewModel.selectedExternalSubtitle == nil
                                ) {
                                    Task {
                                        await viewModel.selectExternalSubtitleTrack(nil)
                                        viewModel.selectSubtitleTrack(embeddedTrack.id)
                                    }
                                }
                            }
                        }

                        Divider()
                            .background(Color.white.opacity(0.14))
                            .padding(.vertical, 4)

                        PlayerMenuActionRow(
                            icon: "clock.arrow.circlepath",
                            title: "Subtitle Sync...",
                            showChevron: true
                        ) {
                            viewModel.lastOpenedModalControl = .subtitles
                            viewModel.pauseHUDTimer()
                            viewModel.showSubtitleSyncSheet = true
                            viewModel.showSubtitlePicker = false
                            viewModel.refreshSubtitleHUDShift()
                        }

                        PlayerMenuActionRow(
                            icon: "text.line.first.and.arrowtriangle.forward",
                            title: "Sync to a Line...",
                            showChevron: true
                        ) {
                            viewModel.lastOpenedModalControl = .subtitles
                            viewModel.pauseHUDTimer()
                            viewModel.showSyncToLineSheet = true
                            viewModel.showSubtitlePicker = false
                            viewModel.refreshSubtitleHUDShift()
                        }

                        PlayerMenuActionRow(
                            icon: "textformat.size",
                            title: "Subtitle Appearance...",
                            showChevron: true
                        ) {
                            viewModel.lastOpenedModalControl = .subtitles
                            viewModel.pauseHUDTimer()
                            viewModel.showSubtitleStyleSheet = true
                            viewModel.showSubtitlePicker = false
                            viewModel.refreshSubtitleHUDShift()
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 620)
            }
            .padding(26)
            .frame(width: 600)
            .background(Color.auraPlayerSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
            )
            .padding(.trailing, 70)
            .padding(.bottom, 250)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .onAppear {
            viewModel.pauseHUDTimer()
        }
        .onExitCommand {
            if isSearchFieldActive {
                isSearchFieldActive = false
                searchFocusNonce &+= 1
            } else {
                viewModel.dismissHUDPopover(defaultControl: .subtitles)
            }
        }
    }

    private static func subtitleRowLabel(for track: SubtitleTrackItem) -> String {
        if let rel = track.releaseInfo, !rel.isEmpty {
            return "\(track.language) · \(rel)"
        }
        return track.displayName
    }
}

// MARK: - Enlarged Audio Picker Popover (600pt Width, 72pt Rows, Isolated Row Focus)

private struct AudioPickerPopover: View {
    let viewModel: PlayerViewModel

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        let preferredFocusTrackId: Int? = {
            if viewModel.availableAudioTracks.contains(where: { $0.id == viewModel.selectedAudioTrackId }) {
                return viewModel.selectedAudioTrackId
            }
            return viewModel.availableAudioTracks.first?.id
        }()

        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 14) {
                Text("Audio Tracks")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)

                Divider().background(Color.white.opacity(0.16))

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 6) {
                            ForEach(viewModel.availableAudioTracks) { track in
                                PlayerMenuTrackRow(
                                    name: track.displayName,
                                    isSelected: viewModel.selectedAudioTrackId == track.id,
                                    autoFocusOnAppear: track.id == preferredFocusTrackId
                                ) {
                                    viewModel.selectAudioTrack(track.id)
                                }
                                .id(track.id)
                            }

                            if viewModel.availableAudioTracks.isEmpty {
                                PlayerMenuTrackRow(
                                    name: "Default Audio Track",
                                    isSelected: true,
                                    autoFocusOnAppear: true
                                ) {
                                    viewModel.dismissHUDPopover(defaultControl: .audio)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .frame(maxHeight: 440)
                    .onAppear {
                        if let preferredFocusTrackId {
                            proxy.scrollTo(preferredFocusTrackId, anchor: .center)
                        }
                    }
                }
            }
            .padding(26)
            .frame(width: 600)
            .background(Color.auraPlayerSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
            )
            .padding(.trailing, 70)
            .padding(.bottom, 250)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .onAppear {
            viewModel.pauseHUDTimer()
        }
        .onExitCommand {
            viewModel.dismissHUDPopover(defaultControl: .audio)
        }
    }
}

// MARK: - Enlarged Playback Options Popover (600pt Width, LazyVStack, 72pt Rows)

private struct OptionsMenuPopover: View {
    let viewModel: PlayerViewModel

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 14) {
                Text("Playback Options")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)

                Divider().background(Color.white.opacity(0.16))

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 6) {
                        PlayerMenuOptionRow(
                            icon: "aspectratio",
                            title: "Aspect Ratio",
                            value: viewModel.aspectRatioMode.rawValue,
                            autoFocusOnAppear: true
                        ) {
                            viewModel.cycleAspectRatio()
                        }

                        PlayerMenuOptionRow(
                            icon: "gauge.with.dots.needle.67percent",
                            title: "Playback Speed",
                            value: viewModel.speedDisplayText
                        ) {
                            viewModel.cyclePlaybackSpeed()
                        }

                        PlayerMenuOptionRow(
                            icon: "moon.zzz",
                            title: "Sleep Timer",
                            value: viewModel.sleepTimerDisplayText
                        ) {
                            viewModel.cycleSleepTimer()
                        }

                        PlayerMenuOptionRow(
                            icon: "chart.bar.xaxis",
                            title: "Live Stats",
                            value: viewModel.showLiveStatsHUD ? "On" : "Off"
                        ) {
                            viewModel.showLiveStatsHUD.toggle()
                        }

                        if !viewModel.availableStreams.isEmpty {
                            PlayerMenuOptionRow(
                                icon: "rectangle.stack",
                                title: "Streams...",
                                value: viewModel.selectedStream?.parsedInfo.resolution.displayName ?? "Switch"
                            ) {
                                viewModel.lastOpenedModalControl = .chapters
                                viewModel.pauseHUDTimer()
                                viewModel.showOptionsMenu = false
                                viewModel.showStreamPicker = true
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 460)
            }
            .padding(26)
            .frame(width: 600)
            .background(Color.auraPlayerSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
            )
            .padding(.trailing, 70)
            .padding(.bottom, 250)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .onAppear {
            viewModel.pauseHUDTimer()
        }
        .onExitCommand {
            viewModel.dismissHUDPopover(defaultControl: .chapters)
        }
    }
}

// MARK: - Enlarged Stream & Media Info Popover (Zero Subscription to Live Stats Ticks)

private struct InfoPanelPopover: View {
    let viewModel: PlayerViewModel

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Stream Info")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    BadgeView(
                        text: viewModel.selectedStream?.parsedInfo.resolution.displayName ?? viewModel.streamResolutionLabel,
                        style: .filled,
                        fontSize: 16
                    )
                }

                Divider().background(Color.white.opacity(0.16))

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        infoItem(label: "Title", value: viewModel.title)
                        infoItem(label: "Engine", value: viewModel.streamEngineLabel)
                        infoItem(label: "Range", value: viewModel.streamDynamicRangeLabel)

                        if let provider = viewModel.selectedStream?.parsedInfo.providerName {
                            infoItem(label: "Provider", value: provider)
                        }
                        if let size = viewModel.selectedStream?.parsedInfo.fileSize {
                            infoItem(label: "Size", value: size)
                        }
                        if let audio = viewModel.selectedStream?.parsedInfo.audioCodec {
                            infoItem(label: "Audio", value: audio)
                        }
                        if let sub = viewModel.selectedExternalSubtitle {
                            infoItem(label: "Subtitle", value: sub.displayName)
                        }
                        if !viewModel.overview.isEmpty {
                            Text(viewModel.overview)
                                .font(.system(size: 22, weight: .regular))
                                .foregroundStyle(.white.opacity(0.76))
                                .lineLimit(3)
                                .padding(.top, 4)
                        }

                        Divider()
                            .background(Color.white.opacity(0.14))
                            .padding(.vertical, 4)

                        PlayerMenuOptionRow(
                            icon: "chart.bar.xaxis",
                            title: viewModel.showLiveStatsHUD ? "Hide Live Stats" : "Show Live Stats",
                            value: viewModel.showLiveStatsHUD ? "On" : "Off",
                            autoFocusOnAppear: true
                        ) {
                            viewModel.showLiveStatsHUD.toggle()
                        }
                    }
                }
                .frame(maxHeight: 540)
            }
            .padding(26)
            .frame(width: 600)
            .background(Color.auraPlayerSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
            )
            .padding(.trailing, 70)
            .padding(.bottom, 250)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .onAppear {
            viewModel.pauseHUDTimer()
        }
        .onExitCommand {
            viewModel.dismissHUDPopover(defaultControl: .info)
        }
    }

    private func infoItem(label: String, value: String) -> some View {
        HStack(spacing: 14) {
            Text(label)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.white.opacity(0.60))
            Spacer()
            Text(value)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
    }
}

// MARK: - Leaf Popover Rows (Per-Row @FocusState + PlayerPlainButtonStyle + Zero Row Animation)

private struct PlayerMenuSearchRow: View {
    let restoreFocusNonce: UInt
    var autoFocusOnAppear: Bool = false
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(isFocused ? Color.black : Color.white.opacity(0.9))
                    .frame(width: 28)

                Text("Search Subtitles...")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(isFocused ? Color.black : Color.white)

                Spacer()
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 72)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isFocused ? Color.white : Color.clear)
            )
        }
        .buttonStyle(PlayerPlainButtonStyle())
        .focusEffectDisabled()
        .accessibilityIdentifier("search-subtitles")
        .focused($isFocused)
        .onAppear {
            if autoFocusOnAppear {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
        .onChange(of: restoreFocusNonce) { _, _ in
            DispatchQueue.main.async {
                isFocused = true
            }
        }
    }
}

private struct PlayerMenuActionRow: View {
    let icon: String
    let title: String
    var showChevron: Bool = false
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(isFocused ? Color.black : Color.white.opacity(0.9))
                    .frame(width: 28)

                Text(title)
                    .font(.system(size: 29, weight: .medium))
                    .foregroundStyle(isFocused ? Color.black : Color.white)
                    .lineLimit(1)

                Spacer()

                if showChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(isFocused ? Color.black.opacity(0.65) : Color.white.opacity(0.55))
                }
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 72)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isFocused ? Color.white : Color.clear)
            )
        }
        .buttonStyle(PlayerPlainButtonStyle())
        .focusEffectDisabled()
        .focused($isFocused)
    }
}

private struct PlayerMenuOptionRow: View {
    let icon: String
    let title: String
    let value: String
    var autoFocusOnAppear: Bool = false
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(isFocused ? Color.black : Color.white.opacity(0.88))
                    .frame(width: 28)

                Text(title)
                    .font(.system(size: 29, weight: .medium))
                    .foregroundStyle(isFocused ? Color.black : Color.white)
                    .lineLimit(1)

                Spacer(minLength: 12)

                Text(value)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(isFocused ? Color.black.opacity(0.75) : Color.white.opacity(0.70))
                    .lineLimit(1)
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 72)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isFocused ? Color.white : Color.clear)
            )
        }
        .buttonStyle(PlayerPlainButtonStyle())
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear {
            if autoFocusOnAppear {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
    }
}

private struct PlayerMenuTrackRow: View {
    let name: String
    let isSelected: Bool
    var autoFocusOnAppear: Bool = false
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(isFocused ? Color.black : Color.white)
                        .frame(width: 26)
                } else {
                    Spacer().frame(width: 26)
                }

                Text(name)
                    .font(.system(size: 29, weight: .medium))
                    .foregroundStyle(isFocused ? Color.black : Color.white.opacity(0.94))
                    .lineLimit(1)

                Spacer()
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 72)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isFocused ? Color.white : Color.clear)
            )
        }
        .buttonStyle(PlayerPlainButtonStyle())
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear {
            if autoFocusOnAppear {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
    }
}

// MARK: - Isolated 4Hz Timeline Scrubber Subview (Observed ONLY by This Leaf View)

private struct PlayerTimelineScrubberBar: View {
    @Bindable var timeline: TimelineState
    let isFocused: Bool
    var focusedControl: FocusState<HUDFocusTarget?>.Binding
    let onTogglePlayPause: () -> Void
    let onSeekBackward: () -> Void
    let onSeekForward: () -> Void

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        VStack(spacing: 12) {
            let isScrubbing = isFocused || timeline.isSeekingActive
            let barHeight: CGFloat = isScrubbing ? 13 : 9

            Button(action: onTogglePlayPause) {
                GeometryReader { geometry in
                    let width = max(geometry.size.width, 1)
                    let fillWidth = width * timeline.progress
                    let bufferedWidth = max(fillWidth, width * timeline.bufferedProgress)
                    let pillX = min(max(0, fillWidth - 62), max(0, width - 124))

                    ZStack(alignment: .leading) {
                        if timeline.isSeekingActive {
                            Text(timeline.currentTimeFormatted)
                                .font(.system(size: 24, weight: .bold).monospacedDigit())
                                .foregroundStyle(.black)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 6)
                                .background(Color.white, in: Capsule())
                                .offset(x: pillX, y: -38)
                        }

                        Capsule()
                            .fill(Color.white.opacity(0.26))
                            .frame(height: barHeight)

                        if bufferedWidth > fillWidth {
                            Capsule()
                                .fill(Color.white.opacity(0.38))
                                .frame(width: bufferedWidth, height: barHeight)
                        }

                        Capsule()
                            .fill(Color.white)
                            .frame(width: max(fillWidth, isScrubbing ? 12 : 0), height: barHeight)

                        Circle()
                            .fill(Color.white)
                            .frame(width: isScrubbing ? 22 : 14, height: isScrubbing ? 22 : 14)
                            .offset(x: max(0, min(width - (isScrubbing ? 22 : 14), fillWidth - (isScrubbing ? 11 : 7))))
                    }
                    .frame(maxHeight: .infinity, alignment: .center)
                    .animation(.easeOut(duration: 0.10), value: isScrubbing)
                }
                .frame(height: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(PlayerPlainButtonStyle())
            .focusEffectDisabled()
            .focused(focusedControl, equals: .timeline)
            .onMoveCommand { direction in
                guard isFocused else { return }
                switch direction {
                case .left:
                    onSeekBackward()
                case .right:
                    onSeekForward()
                default:
                    break
                }
            }

            // 25pt Medium Monospaced Timestamps Directly Below Scrubber: Elapsed Left, -Remaining Right
            HStack(alignment: .center) {
                Text(timeline.currentTimeFormatted)
                    .font(.system(size: 25, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white)

                Spacer()

                HStack(spacing: 10) {
                    if timeline.isSeekingActive {
                        Image(systemName: "arrow.left.and.right")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    Text(timeline.remainingTimeFormatted)
                        .font(.system(size: 25, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.86))
                }
            }
        }
    }
}
