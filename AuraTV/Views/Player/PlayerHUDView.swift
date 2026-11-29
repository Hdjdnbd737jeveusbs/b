import SwiftUI

// MARK: - Player HUD View (10-Foot tvOS UI + Isolated 4Hz Clock Scrubber)

struct PlayerHUDView: View {
    @Bindable var viewModel: PlayerViewModel

    @State private var isSearchFieldActive: Bool = false
    @FocusState private var focusedControl: HUDFocusTarget?
    @FocusState private var focusedTrackId: String?

    var body: some View {
        ZStack {
            // Top bar: Clean White Title Logo ONLY (zero shadow blur over video)
            VStack {
                topBar
                Spacer()
            }
            .allowsHitTesting(false)

            // Floating Skip Intro / Skip Credits + Up Next Overlay (hidden when any modal popover is open)
            if !viewModel.hasActiveModalOverlay {
                VStack {
                    Spacer()
                    HStack(alignment: .bottom) {
                        if viewModel.showSkipIntroPill {
                            skipPill(
                                title: viewModel.skipIntroCountdownRemaining.map { "Skip Intro (\($0)s)" } ?? "Skip Intro",
                                icon: "forward.fill",
                                control: .skipIntro,
                                action: { viewModel.skipIntro() }
                            )
                        } else if viewModel.showSkipCreditsPill {
                            skipPill(
                                title: "Skip Credits",
                                icon: "forward.end.fill",
                                control: .skipIntro,
                                action: { viewModel.skipCredits() }
                            )
                        }

                        Spacer()

                        if viewModel.showUpNextOverlay, let nextEp = viewModel.nextEpisode {
                            upNextCard(episode: nextEp)
                        }
                    }
                    .padding(.horizontal, 70)
                    .padding(.bottom, 220)
                }
                .focusSection()
            }

            // Bottom Control Bar: 62pt circular buttons + isolated 4Hz timeline scrubber + 25pt timestamps
            VStack {
                Spacer()
                bottomBar
            }
            .disabled(viewModel.hasActiveModalOverlay)
            .allowsHitTesting(!viewModel.hasActiveModalOverlay)

            // Right-anchored Enlarged Popovers (580-600pt width, 72pt rows, 29pt medium font)
            if viewModel.showSubtitlePicker {
                subtitlePickerOverlay
            }

            if viewModel.showAudioPicker {
                audioPickerOverlay
            }

            if viewModel.showOptionsMenu {
                optionsMenuOverlay
            }

            if viewModel.showInfoPanel {
                infoPanelOverlay
            }
        }
        .ignoresSafeArea()
        .defaultFocus($focusedControl, Optional(viewModel.requestedHUDFocusControl ?? .subtitles))
        .onAppear {
            let target = viewModel.requestedHUDFocusControl
            viewModel.requestedHUDFocusControl = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                if viewModel.showSubtitlePicker {
                    focusedTrackId = "search_subs"
                } else if viewModel.showAudioPicker {
                    focusedTrackId = initialAudioFocusId()
                } else if viewModel.showOptionsMenu {
                    focusedTrackId = "opt_aspect"
                } else if viewModel.showInfoPanel {
                    focusedTrackId = "info_toggle_stats"
                } else if let target {
                    focusedControl = target
                } else if focusedControl == nil {
                    focusedControl = .subtitles
                }
            }
        }
        .onChange(of: focusedControl) { _, control in
            if control != nil && !viewModel.hasActiveModalOverlay {
                viewModel.showHUD()
            }
        }
        .onChange(of: focusedTrackId) { _, trackId in
            if trackId != nil {
                viewModel.pauseHUDTimer()
            }
        }
        .onChange(of: viewModel.requestedHUDFocusControl) { _, target in
            guard let target, !viewModel.hasActiveModalOverlay else { return }
            viewModel.requestedHUDFocusControl = nil
            DispatchQueue.main.async {
                focusedControl = target
            }
        }
        .onChange(of: viewModel.showSubtitlePicker) { _, isOpen in
            if isOpen {
                viewModel.pauseHUDTimer()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    focusedTrackId = "search_subs"
                }
            } else {
                isSearchFieldActive = false
                if !viewModel.hasActiveModalOverlay {
                    focusedTrackId = nil
                    focusedControl = .subtitles
                    viewModel.resetHUDTimer()
                }
            }
        }
        .onChange(of: viewModel.showAudioPicker) { _, isOpen in
            if isOpen {
                viewModel.pauseHUDTimer()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    focusedTrackId = initialAudioFocusId()
                }
            } else if !viewModel.hasActiveModalOverlay {
                focusedTrackId = nil
                focusedControl = .audio
                viewModel.resetHUDTimer()
            }
        }
        .onChange(of: viewModel.showOptionsMenu) { _, isOpen in
            if isOpen {
                viewModel.pauseHUDTimer()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    focusedTrackId = "opt_aspect"
                }
            } else if !viewModel.hasActiveModalOverlay {
                focusedTrackId = nil
                focusedControl = .chapters
                viewModel.resetHUDTimer()
            }
        }
        .onChange(of: viewModel.showInfoPanel) { _, isOpen in
            if isOpen {
                viewModel.pauseHUDTimer()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    focusedTrackId = "info_toggle_stats"
                }
            } else if !viewModel.hasActiveModalOverlay {
                focusedTrackId = nil
                focusedControl = .info
                viewModel.resetHUDTimer()
            }
        }
    }

    private func initialAudioFocusId() -> String {
        if viewModel.availableAudioTracks.contains(where: { $0.id == viewModel.selectedAudioTrackId }) {
            return "audio_\(viewModel.selectedAudioTrackId)"
        }
        if let first = viewModel.availableAudioTracks.first {
            return "audio_\(first.id)"
        }
        return "audio_empty"
    }

    // MARK: - Top Bar (Pre-Rendered Gradient Scrim + Title Logo)

    @ViewBuilder
    private var topBar: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                gradient: Gradient(colors: [Color.black.opacity(0.84), .clear]),
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 170)

            VStack(alignment: .leading, spacing: 8) {
                if viewModel.tmdbId > 0 {
                    TitleLogoView(
                        title: viewModel.title,
                        mediaType: viewModel.mediaType,
                        tmdbId: viewModel.tmdbId,
                        maxWidth: 460,
                        maxHeight: 80,
                        fallbackFontSize: 38,
                        alignment: .leading
                    )
                } else {
                    Text(viewModel.title.uppercased())
                        .font(.system(size: 38, weight: .bold))
                        .tracking(5)
                        .foregroundStyle(.white)
                }

                if viewModel.mediaType == "series",
                   let season = viewModel.seasonNumber,
                   let episode = viewModel.episodeNumber {
                    HStack(spacing: 10) {
                        Text("S\(season) • E\(episode)")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))

                        if let epTitle = viewModel.episodeTitle, !epTitle.isEmpty {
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

    // MARK: - Bottom Bar (24pt Spaced 62pt Circular Targets + Isolated 4Hz Scrubber)

    @ViewBuilder
    private var bottomBar: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(
                gradient: Gradient(colors: [.clear, Color.black.opacity(0.85)]),
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 230)

            VStack(spacing: 18) {
                // Bottom-right circular targets (62pt diameter, 28pt symbols, 24pt horizontal spacing)
                HStack {
                    Spacer()
                    HStack(spacing: 24) {
                        hudIconButton(
                            icon: focusedControl == .subtitles ? "captions.bubble.fill" : "captions.bubble",
                            control: .subtitles
                        ) {
                            viewModel.lastOpenedModalControl = .subtitles
                            viewModel.showSubtitlePicker.toggle()
                            viewModel.showAudioPicker = false
                            viewModel.showOptionsMenu = false
                            viewModel.showInfoPanel = false
                        }

                        hudIconButton(
                            textLabel: "Aa",
                            control: .subtitleStyle
                        ) {
                            viewModel.lastOpenedModalControl = .subtitleStyle
                            viewModel.pauseHUDTimer()
                            viewModel.showSubtitleStyleSheet = true
                            viewModel.showSubtitlePicker = false
                            viewModel.showAudioPicker = false
                            viewModel.showOptionsMenu = false
                            viewModel.showInfoPanel = false
                        }

                        hudIconButton(
                            icon: "waveform",
                            control: .audio
                        ) {
                            viewModel.lastOpenedModalControl = .audio
                            viewModel.showAudioPicker.toggle()
                            viewModel.showSubtitlePicker = false
                            viewModel.showOptionsMenu = false
                            viewModel.showInfoPanel = false
                        }

                        hudIconButton(
                            icon: "list.bullet.rectangle",
                            control: .chapters
                        ) {
                            viewModel.lastOpenedModalControl = .chapters
                            viewModel.showOptionsMenu.toggle()
                            viewModel.showSubtitlePicker = false
                            viewModel.showAudioPicker = false
                            viewModel.showInfoPanel = false
                        }

                        hudIconButton(
                            icon: "info.circle",
                            control: .info
                        ) {
                            viewModel.lastOpenedModalControl = .info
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
                    clock: viewModel.clock,
                    isPlaying: viewModel.isPlaying,
                    isFocused: focusedControl == .timeline,
                    focusedControl: $focusedControl,
                    onTogglePlayPause: { viewModel.togglePlayPause() },
                    onSeekBackward: { viewModel.seekBackward(seconds: 15) },
                    onSeekForward: { viewModel.seekForward(seconds: 15) }
                )
            }
            .padding(.horizontal, 70)
            .padding(.bottom, 64)
        }
    }

    // MARK: - HUD Circular Button (62pt Diameter, 28pt Symbol, Solid White Focus Fill + 1.08 Scale)

    @ViewBuilder
    private func hudIconButton(
        icon: String? = nil,
        textLabel: String? = nil,
        control: HUDFocusTarget,
        action: @escaping () -> Void
    ) -> some View {
        let isFocused = focusedControl == control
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
            .animation(.easeOut(duration: 0.14), value: isFocused)
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
        .accessibilityIdentifier("hud-\(control)")
        .focused($focusedControl, equals: control)
    }

    // MARK: - Skip Pill & Up Next Card

    @ViewBuilder
    private func skipPill(
        title: String,
        icon: String,
        control: HUDFocusTarget,
        action: @escaping () -> Void
    ) -> some View {
        let isFocused = focusedControl == control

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
            .animation(.easeOut(duration: 0.14), value: isFocused)
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
        .focused($focusedControl, equals: control)
    }

    @ViewBuilder
    private func upNextCard(episode: TMDBEpisode) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("UP NEXT")
                    .font(.system(size: 16, weight: .bold))
                    .tracking(2.2)
                    .foregroundStyle(.white.opacity(0.72))

                Spacer()

                Text("Starting in \(viewModel.upNextCountdownRemaining)s")
                    .font(.system(size: 18, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.16), in: Capsule())
            }

            Text("S\(episode.seasonNumber) • E\(episode.episodeNumber) — \(episode.name)")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)

            HStack(spacing: 16) {
                Button {
                    viewModel.playNextEpisodeNow()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                        Text("Play Next")
                    }
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 24)
                    .frame(height: 54)
                    .background(Color.white, in: Capsule())
                    .scaleEffect(focusedControl == .playNext ? 1.06 : 1.0)
                    .animation(.easeOut(duration: 0.14), value: focusedControl == .playNext)
                }
                .buttonStyle(AuraButtonStyle())
                .focusEffectDisabled()
                .focused($focusedControl, equals: .playNext)

                Button {
                    viewModel.dismissUpNext()
                } label: {
                    Text("Dismiss")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(focusedControl == .dismissUpNext ? .black : .white)
                        .padding(.horizontal, 22)
                        .frame(height: 54)
                        .background(
                            Capsule().fill(focusedControl == .dismissUpNext ? Color.white : Color.white.opacity(0.14))
                        )
                        .scaleEffect(focusedControl == .dismissUpNext ? 1.06 : 1.0)
                        .animation(.easeOut(duration: 0.14), value: focusedControl == .dismissUpNext)
                }
                .buttonStyle(AuraButtonStyle())
                .focusEffectDisabled()
                .focused($focusedControl, equals: .dismissUpNext)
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

    // MARK: - Enlarged Subtitle Picker Popover (600pt Width, 72pt Rows, 29pt Font)

    @ViewBuilder
    private var subtitlePickerOverlay: some View {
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
                            let isSearchFocused = focusedTrackId == "search_subs"
                            Button {
                                isSearchFieldActive = true
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: 24, weight: .semibold))
                                        .foregroundStyle(isSearchFocused ? Color.black : Color.white.opacity(0.9))
                                        .frame(width: 28)

                                    Text("Search Subtitles...")
                                        .font(.system(size: 28, weight: .medium))
                                        .foregroundStyle(isSearchFocused ? Color.black : Color.white)

                                    Spacer()
                                }
                                .padding(.horizontal, 20)
                                .frame(minHeight: 72)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(isSearchFocused ? Color.white : Color.clear)
                                )
                                .scaleEffect(isSearchFocused ? 1.02 : 1.0)
                                .animation(.easeOut(duration: 0.14), value: isSearchFocused)
                            }
                            .buttonStyle(AuraButtonStyle())
                            .focusEffectDisabled()
                            .accessibilityIdentifier("search-subtitles")
                            .focused($focusedTrackId, equals: "search_subs")
                        }

                        // Off row
                        trackRow(
                            id: "off",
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
                                trackRow(
                                    id: track.id,
                                    name: subtitleRowLabel(for: track),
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
                                trackRow(
                                    id: "stream_\(embeddedTrack.id)",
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

                        actionMenuRow(
                            id: "sync_action",
                            icon: "clock.arrow.circlepath",
                            title: "Subtitle Sync...",
                            showChevron: true
                        ) {
                            viewModel.lastOpenedModalControl = .subtitles
                            viewModel.pauseHUDTimer()
                            viewModel.showSubtitleSyncSheet = true
                            viewModel.showSubtitlePicker = false
                        }

                        actionMenuRow(
                            id: "sync_to_line_action",
                            icon: "text.line.first.and.arrowtriangle.forward",
                            title: "Sync to a Line...",
                            showChevron: true
                        ) {
                            viewModel.lastOpenedModalControl = .subtitles
                            viewModel.pauseHUDTimer()
                            viewModel.showSyncToLineSheet = true
                            viewModel.showSubtitlePicker = false
                        }

                        actionMenuRow(
                            id: "encoding_action",
                            icon: "textformat.size",
                            title: "Subtitle Appearance...",
                            showChevron: true
                        ) {
                            viewModel.lastOpenedModalControl = .subtitles
                            viewModel.pauseHUDTimer()
                            viewModel.showSubtitleStyleSheet = true
                            viewModel.showSubtitlePicker = false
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
        .onExitCommand {
            if isSearchFieldActive {
                isSearchFieldActive = false
                DispatchQueue.main.async {
                    focusedTrackId = "search_subs"
                }
            } else {
                viewModel.showSubtitlePicker = false
            }
        }
    }

    private func subtitleRowLabel(for track: SubtitleTrackItem) -> String {
        if let rel = track.releaseInfo, !rel.isEmpty {
            return "\(track.language) · \(rel)"
        }
        return track.displayName
    }

    // MARK: - Enlarged Audio Picker Popover (600pt Width, 72pt Rows, 29pt Font)

    @ViewBuilder
    private var audioPickerOverlay: some View {
        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 14) {
                Text("Audio Tracks")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)

                Divider().background(Color.white.opacity(0.16))

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 6) {
                        ForEach(viewModel.availableAudioTracks) { track in
                            trackRow(
                                id: "audio_\(track.id)",
                                name: track.displayName,
                                isSelected: viewModel.selectedAudioTrackId == track.id
                            ) {
                                viewModel.selectAudioTrack(track.id)
                            }
                        }

                        if viewModel.availableAudioTracks.isEmpty {
                            trackRow(
                                id: "audio_empty",
                                name: "Default Audio Track",
                                isSelected: true
                            ) {
                                viewModel.showAudioPicker = false
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 440)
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
        .onExitCommand {
            viewModel.showAudioPicker = false
        }
    }

    // MARK: - Enlarged Playback Options Popover (600pt Width, LazyVStack, 72pt Rows, 29pt Font)

    @ViewBuilder
    private var optionsMenuOverlay: some View {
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
                        optionCycleRow(
                            id: "opt_aspect",
                            icon: "aspectratio",
                            title: "Aspect Ratio",
                            value: viewModel.aspectRatioMode.rawValue
                        ) {
                            viewModel.cycleAspectRatio()
                        }

                        optionCycleRow(
                            id: "opt_speed",
                            icon: "gauge.with.dots.needle.67percent",
                            title: "Playback Speed",
                            value: viewModel.speedDisplayText
                        ) {
                            viewModel.cyclePlaybackSpeed()
                        }

                        optionCycleRow(
                            id: "opt_sleep",
                            icon: "moon.zzz",
                            title: "Sleep Timer",
                            value: viewModel.sleepTimerDisplayText
                        ) {
                            viewModel.cycleSleepTimer()
                        }

                        optionCycleRow(
                            id: "opt_stats",
                            icon: "chart.bar.xaxis",
                            title: "Live Stats",
                            value: viewModel.showLiveStatsHUD ? "On" : "Off"
                        ) {
                            viewModel.showLiveStatsHUD.toggle()
                        }

                        if !viewModel.availableStreams.isEmpty {
                            optionCycleRow(
                                id: "opt_streams",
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
        .onExitCommand {
            viewModel.showOptionsMenu = false
        }
    }

    // MARK: - Enlarged Stream & Media Info Popover (600pt Width, 72pt Rows)

    @ViewBuilder
    private var infoPanelOverlay: some View {
        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Stream Info")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    BadgeView(
                        text: viewModel.selectedStream?.parsedInfo.resolution.displayName ?? viewModel.playbackStats.resolution,
                        style: .filled,
                        fontSize: 16
                    )
                }

                Divider().background(Color.white.opacity(0.16))

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        infoItem(label: "Title", value: viewModel.title)
                        infoItem(label: "Engine", value: viewModel.playbackStats.activeEngine)
                        infoItem(label: "Range", value: viewModel.playbackStats.dynamicRange)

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

                        optionCycleRow(
                            id: "info_toggle_stats",
                            icon: "chart.bar.xaxis",
                            title: viewModel.showLiveStatsHUD ? "Hide Live Stats" : "Show Live Stats",
                            value: viewModel.showLiveStatsHUD ? "On" : "Off"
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
        .onExitCommand {
            viewModel.showInfoPanel = false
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

    // MARK: - Enlarged Menu Row Components (minHeight 72pt, 29pt Medium Font)

    @ViewBuilder
    private func actionMenuRow(
        id: String,
        icon: String,
        title: String,
        showChevron: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let isFocused = focusedTrackId == id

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
            .scaleEffect(isFocused ? 1.02 : 1.0)
            .animation(.easeOut(duration: 0.14), value: isFocused)
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
        .focused($focusedTrackId, equals: id)
    }

    @ViewBuilder
    private func optionCycleRow(
        id: String,
        icon: String,
        title: String,
        value: String,
        action: @escaping () -> Void
    ) -> some View {
        let isFocused = focusedTrackId == id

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
            .scaleEffect(isFocused ? 1.02 : 1.0)
            .animation(.easeOut(duration: 0.14), value: isFocused)
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
        .focused($focusedTrackId, equals: id)
    }

    @ViewBuilder
    private func trackRow(id: String, name: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        let isFocused = focusedTrackId == id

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
            .scaleEffect(isFocused ? 1.02 : 1.0)
            .animation(.easeOut(duration: 0.14), value: isFocused)
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
        .focused($focusedTrackId, equals: id)
    }
}

// MARK: - Isolated 4Hz Timeline Scrubber Subview (Clock Ticks Only Re-Render This Leaf View)

private struct PlayerTimelineScrubberBar: View {
    @Bindable var clock: PlaybackClockState
    let isPlaying: Bool
    let isFocused: Bool
    var focusedControl: FocusState<HUDFocusTarget?>.Binding
    let onTogglePlayPause: () -> Void
    let onSeekBackward: () -> Void
    let onSeekForward: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            let isScrubbing = isFocused || clock.isSeekingActive
            let barHeight: CGFloat = isScrubbing ? 13 : 9

            Button(action: onTogglePlayPause) {
                GeometryReader { geometry in
                    let width = max(geometry.size.width, 1)
                    let fillWidth = width * clock.progress
                    let bufferedWidth = max(fillWidth, width * clock.bufferedProgress)
                    let pillX = min(max(0, fillWidth - 62), max(0, width - 124))

                    ZStack(alignment: .leading) {
                        if clock.isSeekingActive {
                            Text(clock.currentTimeFormatted)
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
                    .animation(.easeOut(duration: 0.14), value: isScrubbing)
                }
                .frame(height: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(AuraButtonStyle())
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
                Text(clock.currentTimeFormatted)
                    .font(.system(size: 25, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white)

                Spacer()

                if !isPlaying {
                    Text("PAUSED")
                        .font(.system(size: 16, weight: .bold))
                        .tracking(1.6)
                        .foregroundStyle(.white.opacity(0.82))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.78), in: Capsule())

                    Spacer()
                }

                Text(clock.remainingTimeFormatted)
                    .font(.system(size: 25, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.88))
            }
        }
    }
}
