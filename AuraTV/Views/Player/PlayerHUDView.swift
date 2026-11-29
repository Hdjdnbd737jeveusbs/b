import SwiftUI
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
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
            }

            if viewModel.showAudioPicker {
                AudioPickerPopover(viewModel: viewModel)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
            }

            if viewModel.showOptionsMenu {
                OptionsMenuPopover(viewModel: viewModel)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
            }

            if viewModel.showInfoPanel {
                InfoPanelPopover(viewModel: viewModel)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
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
                        maxWidth: 440,
                        maxHeight: 38,
                        fallbackFontSize: 36,
                        alignment: .leading
                    )
                } else {
                    Text(title.uppercased())
                        .font(.system(size: 36, weight: .bold))
                        .tracking(6)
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
            .padding(.horizontal, 80)
            .padding(.top, 44)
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
            .animation(AuraFocusStyle.spring, value: isFocused)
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
                gradient: Gradient(colors: [.clear, Color.black.opacity(0.82)]),
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 220)

            VStack(spacing: 28) {
                HStack {
                    Spacer()
                    HStack(spacing: 26) {
                        PlayerHUDIconButton(
                            icon: "captions.bubble",
                            control: .subtitles,
                            isFocused: focusedControl.wrappedValue == .subtitles,
                            focusedControl: focusedControl
                        ) {
                            viewModel.lastOpenedModalControl = .subtitles
                            viewModel.pauseHUDTimer()
                            withAnimation(AuraFocusStyle.overlaySpring) {
                                viewModel.showSubtitlePicker.toggle()
                                viewModel.showAudioPicker = false
                                viewModel.showOptionsMenu = false
                                viewModel.showInfoPanel = false
                            }
                        }

                        PlayerHUDIconButton(
                            textLabel: "Aa",
                            control: .subtitleStyle,
                            isFocused: focusedControl.wrappedValue == .subtitleStyle,
                            focusedControl: focusedControl
                        ) {
                            viewModel.lastOpenedModalControl = .subtitleStyle
                            viewModel.pauseHUDTimer()
                            withAnimation(AuraFocusStyle.overlaySpring) {
                                viewModel.showSubtitleStyleSheet = true
                                viewModel.showSubtitlePicker = false
                                viewModel.showAudioPicker = false
                                viewModel.showOptionsMenu = false
                                viewModel.showInfoPanel = false
                            }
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
                            withAnimation(AuraFocusStyle.overlaySpring) {
                                viewModel.showAudioPicker.toggle()
                                viewModel.showSubtitlePicker = false
                                viewModel.showOptionsMenu = false
                                viewModel.showInfoPanel = false
                            }
                        }

                        PlayerHUDIconButton(
                            icon: "list.bullet.rectangle",
                            control: .chapters,
                            isFocused: focusedControl.wrappedValue == .chapters,
                            focusedControl: focusedControl
                        ) {
                            viewModel.lastOpenedModalControl = .chapters
                            viewModel.pauseHUDTimer()
                            withAnimation(AuraFocusStyle.overlaySpring) {
                                viewModel.showOptionsMenu.toggle()
                                viewModel.showSubtitlePicker = false
                                viewModel.showAudioPicker = false
                                viewModel.showInfoPanel = false
                            }
                        }

                        PlayerHUDIconButton(
                            icon: "info.circle",
                            control: .info,
                            isFocused: focusedControl.wrappedValue == .info,
                            focusedControl: focusedControl
                        ) {
                            viewModel.lastOpenedModalControl = .info
                            viewModel.pauseHUDTimer()
                            withAnimation(AuraFocusStyle.overlaySpring) {
                                viewModel.showInfoPanel.toggle()
                                viewModel.showSubtitlePicker = false
                                viewModel.showAudioPicker = false
                                viewModel.showOptionsMenu = false
                            }
                        }
                    }
                    .focusSection()
                }

                // Isolated leaf scrubber bar + playhead-tracked elapsed & fixed remaining timestamps
                PlayerTimelineScrubberBar(
                    timeline: viewModel.timeline,
                    isFocused: focusedControl.wrappedValue == .timeline,
                    focusedControl: focusedControl,
                    onTogglePlayPause: { viewModel.togglePlayPause() },
                    onSeekBackward: { viewModel.seekBackward(seconds: 15) },
                    onSeekForward: { viewModel.seekForward(seconds: 15) }
                )
            }
            .padding(.horizontal, 80)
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
        let diameter: CGFloat = 66

        Button(action: action) {
            Group {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 28, weight: .medium))
                } else if let textLabel {
                    Text(textLabel)
                        .font(.system(size: 26, weight: .semibold))
                }
            }
            .foregroundStyle(isFocused ? Color.black : Color.white)
            .frame(width: diameter, height: diameter)
            .background(
                Circle()
                    .fill(isFocused ? Color.white : Color.clear)
            )
            .scaleEffect(isFocused ? 1.06 : 1.0)
            .animation(AuraFocusStyle.spring, value: isFocused)
        }
        .buttonStyle(PlayerPlainButtonStyle())
        .focusEffectDisabled()
        .accessibilityIdentifier("hud-\(control)")
        .focused(focusedControl, equals: control)
    }
}

// MARK: - Subtitle Picker Popover (600pt Width, 62pt Rows, #18181A @ 0.94, #ECECEE Focus Pill)

private struct SubtitlePickerPopover: View {
    @Bindable var viewModel: PlayerViewModel
    @State private var isSearchFieldActive: Bool = false
    @State private var searchFocusNonce: UInt = 0

    private var estimatedContentHeight: CGFloat {
        let trackRows = viewModel.isFetchingSubtitles ? 1 : viewModel.filteredSubtitleTracks.count
        let totalRows = 5 + trackRows + viewModel.availableSubtitleTracks.count // Search + Off + 3 actions + tracks
        let spacingHeight = CGFloat(max(0, totalRows)) * 4
        return min(584, CGFloat(totalRows) * 62 + spacingHeight + 14)
    }

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        VStack(alignment: .trailing) {
            Spacer()

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if isSearchFieldActive {
                        HStack(spacing: 12) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 22, weight: .medium))
                                .foregroundStyle(.white)
                                .frame(width: 24)
                            TextField("Search Subtitles...", text: $viewModel.subtitleSearchText)
                                .font(.system(size: 25, weight: .medium))
                                .foregroundStyle(.white)
                                .onSubmit {
                                    isSearchFieldActive = false
                                    if viewModel.externalSubtitleTracks.isEmpty {
                                        Task { await viewModel.fetchSubtitles() }
                                    }
                                    searchFocusNonce &+= 1
                                }
                        }
                        .padding(.horizontal, 20)
                        .frame(minHeight: 62, maxHeight: 62)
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
                        HStack(spacing: 12) {
                            Spacer().frame(width: 24)
                            ProgressView().tint(.white)
                            Text("Searching subtitles...")
                                .font(.system(size: 25, weight: .medium))
                                .foregroundStyle(.white.opacity(0.70))
                        }
                        .padding(.horizontal, 20)
                        .frame(minHeight: 62, maxHeight: 62)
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
                        .background(Color.white.opacity(0.10))
                        .padding(.vertical, 6)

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
            }
            .frame(height: estimatedContentHeight)
            .padding(18)
            .frame(width: 600)
            .frame(maxHeight: 620)
            .background(Color.auraPopoverSurface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
            .padding(.trailing, 80)
            .padding(.bottom, 240)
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
                withAnimation(AuraFocusStyle.overlaySpring) {
                    viewModel.dismissHUDPopover(defaultControl: .subtitles)
                }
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

// MARK: - Audio Picker Popover (600pt Width, 62pt Rows, #18181A @ 0.94, #ECECEE Focus Pill)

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

        let trackCount = max(1, viewModel.availableAudioTracks.count)
        let listHeight = min(584, CGFloat(trackCount) * 62 + CGFloat(max(0, trackCount - 1)) * 4)

        VStack(alignment: .trailing) {
            Spacer()

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 4) {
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
                                withAnimation(AuraFocusStyle.overlaySpring) {
                                    viewModel.dismissHUDPopover(defaultControl: .audio)
                                }
                            }
                        }
                    }
                }
                .frame(height: listHeight)
                .onAppear {
                    if let preferredFocusTrackId {
                        proxy.scrollTo(preferredFocusTrackId, anchor: .center)
                    }
                }
            }
            .padding(18)
            .frame(width: 600)
            .frame(maxHeight: 620)
            .background(Color.auraPopoverSurface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
            .padding(.trailing, 80)
            .padding(.bottom, 240)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .onAppear {
            viewModel.pauseHUDTimer()
        }
        .onExitCommand {
            withAnimation(AuraFocusStyle.overlaySpring) {
                viewModel.dismissHUDPopover(defaultControl: .audio)
            }
        }
    }
}

// MARK: - Playback Options / Episodes Popover (600pt Width, 62pt Rows, #18181A @ 0.94)

private struct OptionsMenuPopover: View {
    let viewModel: PlayerViewModel

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        let optionCount = viewModel.availableStreams.isEmpty ? 4 : 5
        let listHeight = min(584, CGFloat(optionCount) * 62 + CGFloat(max(0, optionCount - 1)) * 4)

        VStack(alignment: .trailing) {
            Spacer()

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 4) {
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
            }
            .frame(height: listHeight)
            .padding(18)
            .frame(width: 600)
            .frame(maxHeight: 620)
            .background(Color.auraPopoverSurface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
            .padding(.trailing, 80)
            .padding(.bottom, 240)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .onAppear {
            viewModel.pauseHUDTimer()
        }
        .onExitCommand {
            withAnimation(AuraFocusStyle.overlaySpring) {
                viewModel.dismissHUDPopover(defaultControl: .chapters)
            }
        }
    }
}

// MARK: - Stream & Media Info Popover (600pt Width, 62pt Rows, #18181A @ 0.94)

private struct InfoPanelPopover: View {
    let viewModel: PlayerViewModel

    private var estimatedInfoHeight: CGFloat {
        let optionalRows =
            (viewModel.selectedStream?.parsedInfo.providerName != nil ? 1 : 0) +
            (viewModel.selectedStream?.parsedInfo.fileSize != nil ? 1 : 0) +
            (viewModel.selectedStream?.parsedInfo.audioCodec != nil ? 1 : 0) +
            (viewModel.selectedExternalSubtitle != nil ? 1 : 0)
        let overviewHeight: CGFloat = viewModel.overview.isEmpty ? 0 : 100
        let total = 54 + 14 + 38 * 2 + CGFloat(optionalRows) * 38 + overviewHeight + 18 + 62 + 64
        return min(584, total)
    }

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        VStack(alignment: .trailing) {
            Spacer()

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(viewModel.title)
                            .font(.system(size: 25, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer()
                        BadgeView(
                            text: viewModel.selectedStream?.parsedInfo.resolution.displayName ?? viewModel.streamResolutionLabel,
                            style: .filled,
                            fontSize: 16
                        )
                    }
                    .padding(.horizontal, 20)
                    .frame(minHeight: 54)

                    Divider()
                        .background(Color.white.opacity(0.10))
                        .padding(.vertical, 2)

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
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(3)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 4)
                    }

                    Divider()
                        .background(Color.white.opacity(0.10))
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
            .frame(height: estimatedInfoHeight)
            .padding(18)
            .frame(width: 600)
            .frame(maxHeight: 620)
            .background(Color.auraPopoverSurface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
            .padding(.trailing, 80)
            .padding(.bottom, 240)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .onAppear {
            viewModel.pauseHUDTimer()
        }
        .onExitCommand {
            withAnimation(AuraFocusStyle.overlaySpring) {
                viewModel.dismissHUDPopover(defaultControl: .info)
            }
        }
    }

    private func infoItem(label: String, value: String) -> some View {
        HStack(spacing: 14) {
            Text(label)
                .font(.system(size: 23, weight: .medium))
                .foregroundStyle(.white.opacity(0.58))
            Spacer()
            Text(value)
                .font(.system(size: 23, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 4)
    }
}

// MARK: - Leaf Popover Rows (62pt Height, 25pt Medium, #ECECEE Focus Fill / #111111 Ink)

private let popoverFocusedFill = Color(red: 236 / 255, green: 236 / 255, blue: 238 / 255) // #ECECEE
private let popoverFocusedInk = Color(red: 17 / 255, green: 17 / 255, blue: 17 / 255)   // #111111

private struct PlayerMenuSearchRow: View {
    let restoreFocusNonce: UInt
    var autoFocusOnAppear: Bool = false
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(isFocused ? popoverFocusedInk : Color.white)
                    .frame(width: 24)

                Text("Search Subtitles...")
                    .font(.system(size: 25, weight: .medium))
                    .foregroundStyle(isFocused ? popoverFocusedInk : Color.white)
                    .lineLimit(1)

                Spacer()
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 62, maxHeight: 62)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isFocused ? popoverFocusedFill : Color.clear)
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
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(isFocused ? popoverFocusedInk : Color.white)
                    .frame(width: 24)

                Text(title)
                    .font(.system(size: 25, weight: .medium))
                    .foregroundStyle(isFocused ? popoverFocusedInk : Color.white)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer()

                if showChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(isFocused ? popoverFocusedInk.opacity(0.65) : Color.white.opacity(0.55))
                }
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 62, maxHeight: 62)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isFocused ? popoverFocusedFill : Color.clear)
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
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(isFocused ? popoverFocusedInk : Color.white)
                    .frame(width: 24)

                Text(title)
                    .font(.system(size: 25, weight: .medium))
                    .foregroundStyle(isFocused ? popoverFocusedInk : Color.white)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 12)

                Text(value)
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(isFocused ? popoverFocusedInk.opacity(0.75) : Color.white.opacity(0.70))
                    .lineLimit(1)
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 62, maxHeight: 62)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isFocused ? popoverFocusedFill : Color.clear)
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
            HStack(spacing: 12) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(isFocused ? popoverFocusedInk : Color.white)
                        .frame(width: 24)
                } else {
                    Spacer().frame(width: 24)
                }

                Text(name)
                    .font(.system(size: 25, weight: .medium))
                    .foregroundStyle(isFocused ? popoverFocusedInk : Color.white)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 62, maxHeight: 62)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isFocused ? popoverFocusedFill : Color.clear)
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
            let progress = timeline.progress
            let playheadX = width * progress
            let tickX = max(0, min(width - 4, playheadX - 2))

            let elapsedText = timeline.currentTimeFormatted
            let remainingText = timeline.remainingTimeFormatted
            let elapsedWidth = Self.measureWidth(elapsedText)
            let remainingWidth = Self.measureWidth(remainingText)

            let idealElapsedX = playheadX - (elapsedWidth * 0.5)
            let maxElapsedX = max(0, width - remainingWidth - elapsedWidth - 20)
            let clampedElapsedX = min(max(0, idealElapsedX), maxElapsedX)

            VStack(alignment: .leading, spacing: 12) {
                Button(action: onTogglePlayPause) {
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.28))
                            .frame(height: 8)

                        Capsule()
                            .fill(Color.white)
                            .frame(width: max(playheadX, progress > 0 ? 4 : 0), height: 8)

                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(Color.white)
                            .frame(width: 4, height: isFocused ? 22 : 18)
                            .offset(x: tickX)
                    }
                    .frame(height: 22, alignment: .center)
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

                // 24pt Semibold Monospaced Timestamps: Elapsed Tracks Playhead (Clamped), Remaining Fixed Right
                ZStack(alignment: .leading) {
                    Text(elapsedText)
                        .font(.system(size: 24, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .fixedSize()
                        .offset(x: clampedElapsedX)

                    HStack {
                        Spacer()
                        Text(remainingText)
                            .font(.system(size: 24, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .fixedSize()
                    }
                }
                .frame(width: width, alignment: .leading)
            }
        }
        .frame(height: 64)
    }
}
