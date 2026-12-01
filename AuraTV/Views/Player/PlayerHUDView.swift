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

            if viewModel.showChaptersMenu {
                ChaptersPickerPopover(viewModel: viewModel)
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
                                viewModel.showChaptersMenu = false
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
                                viewModel.showChaptersMenu = false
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
                                viewModel.showChaptersMenu = false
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
                                if viewModel.showChaptersMenu {
                                    viewModel.showChaptersMenu = false
                                    viewModel.showOptionsMenu = false
                                } else {
                                    viewModel.showOptionsMenu.toggle()
                                    viewModel.showChaptersMenu = false
                                }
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
                                viewModel.showChaptersMenu = false
                            }
                        }
                    }
                    .focusSection()
                }

                // Isolated leaf scrubber bar + playhead-tracked elapsed & fixed remaining timestamps
                PlayerTimelineScrubberBar(
                    timeline: viewModel.timeline,
                    seekPreviewThumbnailsEnabled: viewModel.seekPreviewThumbnailsEnabled,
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
        let totalRows = 7 + trackRows + viewModel.availableSubtitleTracks.count // Search + Off + Auto Sync + Offset + 3 actions + tracks
        let spacingHeight = CGFloat(max(0, totalRows)) * 4
        return min(620, CGFloat(totalRows) * 62 + spacingHeight + 14)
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
                            await viewModel.selectExternalSubtitleTrack(nil, userInitiated: false)
                            viewModel.selectSubtitleTrack(-1, userInitiated: true)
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
                                    await viewModel.selectExternalSubtitleTrack(track, userInitiated: true)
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
                                    await viewModel.selectExternalSubtitleTrack(nil, userInitiated: false)
                                    viewModel.selectSubtitleTrack(embeddedTrack.id, userInitiated: true)
                                }
                            }
                        }
                    }

                    Divider()
                        .background(Color.white.opacity(0.10))
                        .padding(.vertical, 6)

                    PlayerMenuOptionRow(
                        icon: "wand.and.stars",
                        title: viewModel.isSyncingSubtitles ? "Auto Sync (Syncing...)" : "Auto Sync",
                        value: viewModel.subtitleSyncSettings.autoSyncEnabled ? "On" : "Off"
                    ) {
                        viewModel.subtitleSyncSettings.autoSyncEnabled.toggle()
                        if viewModel.subtitleSyncSettings.autoSyncEnabled {
                            Task {
                                await viewModel.performSyncNow()
                            }
                        }
                    }

                    PlayerMenuSubtitleOffsetRow(
                        manualOffset: viewModel.subtitleSyncSettings.manualOffset,
                        onAdjust: { delta in
                            viewModel.adjustManualSubtitleOffset(by: delta)
                        },
                        onReset: {
                            viewModel.resetManualSubtitleOffset()
                        }
                    )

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

        let trackCount = max(1, viewModel.availableAudioTracks.count) + 2 // Audio tracks + Divider + Dialogue Boost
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

                        Divider()
                            .background(Color.white.opacity(0.10))
                            .padding(.vertical, 6)

                        PlayerMenuOptionRow(
                            icon: "waveform.and.magnifyingglass",
                            title: "Dialogue Boost",
                            value: viewModel.dialogueBoostEnabled ? "On" : "Off"
                        ) {
                            viewModel.toggleDialogueBoost()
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

        let chapters = viewModel.sortedChapters
        let hasChapters = !chapters.isEmpty
        let hasMultipleChapters = chapters.count > 1
        let optionCount = 5 + (hasChapters ? 1 : 0) + (hasMultipleChapters ? 1 : 0)
        let listHeight = min(584, CGFloat(optionCount) * 62 + CGFloat(max(0, optionCount - 1)) * 4)

        VStack(alignment: .trailing) {
            Spacer()

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 4) {
                    if hasChapters {
                        PlayerMenuOptionRow(
                            icon: "bookmark",
                            title: "Chapters",
                            value: viewModel.activeChapterTitle ?? "\(chapters.count)",
                            autoFocusOnAppear: true
                        ) {
                            viewModel.lastOpenedModalControl = .chapters
                            viewModel.pauseHUDTimer()
                            withAnimation(AuraFocusStyle.overlaySpring) {
                                viewModel.showOptionsMenu = false
                                viewModel.showChaptersMenu = true
                            }
                        }

                        if hasMultipleChapters {
                            PlayerMenuOptionRow(
                                icon: "forward.end",
                                title: "Next Chapter",
                                value: viewModel.nextChapterTitle ?? "End"
                            ) {
                                viewModel.skipToAdjacentChapter(direction: 1)
                            }
                        }
                    }

                    PlayerMenuOptionRow(
                        icon: "aspectratio",
                        title: "Aspect Ratio",
                        value: viewModel.aspectRatioMode.rawValue,
                        autoFocusOnAppear: !hasChapters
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

                    PlayerMenuOptionRow(
                        icon: "rectangle.stack",
                        title: "Switch Source / Streams",
                        value: viewModel.selectedStream?.parsedInfo.resolution.displayName ?? "Pick"
                    ) {
                        viewModel.lastOpenedModalControl = .chapters
                        viewModel.pauseHUDTimer()
                        viewModel.showOptionsMenu = false
                        viewModel.showStreamPicker = true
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

// MARK: - Embedded Chapters Picker Popover (600pt Width, 62pt Rows, #18181A @ 0.94)

private struct ChaptersPickerPopover: View {
    let viewModel: PlayerViewModel

    var body: some View {
        let chapters = viewModel.sortedChapters
        let activeIdx = viewModel.activeChapterIndexForMenu
        let hasQuickSkip = chapters.count > 1
        let rowCount = max(1, chapters.count + (hasQuickSkip ? 1 : 0))
        let listHeight = min(584, CGFloat(rowCount) * 62 + CGFloat(max(0, rowCount - 1)) * 4)

        VStack(alignment: .trailing) {
            Spacer()

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 4) {
                    if chapters.isEmpty {
                        PlayerMenuOptionRow(
                            icon: "bookmark.slash",
                            title: "No Chapters Found",
                            value: "",
                            autoFocusOnAppear: true
                        ) {
                            viewModel.dismissHUDPopover(defaultControl: .chapters)
                        }
                    } else {
                        if hasQuickSkip {
                            PlayerMenuOptionRow(
                                icon: "forward.end",
                                title: "Jump to Next Chapter",
                                value: viewModel.nextChapterTitle ?? "End",
                                autoFocusOnAppear: activeIdx == nil
                            ) {
                                viewModel.skipToAdjacentChapter(direction: 1)
                            }
                        }

                        ForEach(Array(chapters.enumerated()), id: \.element.id) { idx, chapter in
                            let cleanTitle = chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)
                            let labelTitle = cleanTitle.isEmpty ? "Chapter \(idx + 1)" : cleanTitle
                            let timeText = TimelineState.formatTime(chapter.startSeconds)
                            PlayerMenuTrackRow(
                                name: "\(timeText)  ·  \(labelTitle)",
                                isSelected: activeIdx == idx,
                                autoFocusOnAppear: activeIdx == idx || (!hasQuickSkip && idx == 0)
                            ) {
                                viewModel.jumpToChapter(chapter)
                            }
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

    var body: some View {
        HStack(spacing: 8) {
            offsetButton(title: "-0.5s", target: .minusHalf) { onAdjust(-0.5) }
            offsetButton(title: "-0.25s", target: .minusQuarter) { onAdjust(-0.25) }

            Button(action: onReset) {
                Text(SubtitleSyncEngine.formatOffset(manualOffset))
                    .font(.system(size: 19, weight: .bold).monospacedDigit())
                    .foregroundStyle(focusedPill == .valueReset ? popoverFocusedInk : Color.white)
                    .frame(maxWidth: .infinity, minHeight: 46, maxHeight: 46)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(focusedPill == .valueReset ? popoverFocusedFill : Color.white.opacity(0.08))
                    )
            }
            .buttonStyle(PlayerPlainButtonStyle())
            .focusEffectDisabled()
            .focused($focusedPill, equals: .valueReset)

            offsetButton(title: "+0.25s", target: .plusQuarter) { onAdjust(0.25) }
            offsetButton(title: "+0.5s", target: .plusHalf) { onAdjust(0.5) }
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
        let isFocused = focusedPill == target
        return Button(action: action) {
            Text(title)
                .font(.system(size: 18, weight: .semibold).monospacedDigit())
                .foregroundStyle(isFocused ? popoverFocusedInk : Color.white.opacity(0.92))
                .padding(.horizontal, 12)
                .frame(minHeight: 46, maxHeight: 46)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isFocused ? popoverFocusedFill : Color.white.opacity(0.12))
                )
        }
        .buttonStyle(PlayerPlainButtonStyle())
        .focusEffectDisabled()
        .focused($focusedPill, equals: target)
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

// MARK: - Isolated 4Hz / 60fps-Scrub Timeline Scrubber Subview (Observed ONLY by This Leaf View)

private struct PlayerTimelineScrubberBar: View {
    @Bindable var timeline: TimelineState
    let seekPreviewThumbnailsEnabled: Bool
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

            let cardWidth: CGFloat = 280
            let previewClampedX = min(max(0, playheadX - (cardWidth * 0.5)), max(0, width - cardWidth))

            ZStack(alignment: .topLeading) {
                if timeline.isScrubbing {
                    SeekPreviewThumbnailCard(
                        timestampText: elapsedText,
                        chapterTitle: timeline.activeChapterTitle(at: timeline.scrubPreviewTime),
                        thumbnail: seekPreviewThumbnailsEnabled ? timeline.scrubThumbnailImage : nil
                    )
                    .offset(x: previewClampedX, y: -182)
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

                            if timeline.totalDuration > 0, !timeline.chapters.isEmpty {
                                ForEach(Array(timeline.chapters.enumerated()), id: \.offset) { _, chapter in
                                    let ratio = chapter.startSeconds / timeline.totalDuration
                                    if ratio > 0.01 && ratio < 0.99 {
                                        Rectangle()
                                            .fill(Color.black.opacity(0.75))
                                            .frame(width: 2.5, height: 8)
                                            .overlay(
                                                Rectangle()
                                                    .fill(Color.white.opacity(0.55))
                                                    .frame(width: 1, height: 8)
                                            )
                                            .offset(x: max(0, min(width - 2.5, width * ratio - 1.25)))
                                    }
                                }
                            }

                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(Color.white)
                                .frame(width: 4, height: isFocused || timeline.isScrubbing ? 22 : 18)
                                .offset(x: tickX)
                        }
                        .frame(height: 22, alignment: .center)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PlayerPlainButtonStyle())
                    .focusEffectDisabled()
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

// MARK: - Infuse-Style Compact 280x158 Scrub Preview Card

struct SeekPreviewThumbnailCard: View {
    let timestampText: String
    var chapterTitle: String? = nil
    let thumbnail: CGImage?

    var body: some View {
        VStack(spacing: 8) {
            if let thumbnail {
                ZStack(alignment: .bottomLeading) {
                    Image(decorative: thumbnail, scale: 1.0)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 280, height: 158)
                        .clipped()

                    LinearGradient(
                        colors: [.clear, Color.black.opacity(0.72)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                    .frame(width: 280, height: 72)

                    HStack(spacing: 8) {
                        Text(timestampText)
                            .font(.system(size: 19, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.62), in: Capsule())

                        if let chapterTitle, !chapterTitle.isEmpty {
                            Text(chapterTitle)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.black.opacity(0.54), in: Capsule())
                        }
                    }
                    .padding(10)
                }
                .frame(width: 280, height: 158)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.white.opacity(0.85), lineWidth: 2)
                )
            } else {
                // Silent clean timestamp pill fallback (when thumbnail unavailable, timed out, or disabled)
                VStack(spacing: 6) {
                    Spacer()
                    if let chapterTitle, !chapterTitle.isEmpty {
                        Text(chapterTitle)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 5)
                            .background(Color.auraPopoverSurface, in: Capsule())
                    }
                    Text(timestampText)
                        .font(.system(size: 22, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(Color.auraPopoverSurface, in: Capsule())
                        .overlay(
                            Capsule()
                                .stroke(Color.white.opacity(0.24), lineWidth: 1.5)
                        )
                }
                .frame(width: 280, height: 158)
            }
        }
        .frame(width: 280, height: 158)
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
