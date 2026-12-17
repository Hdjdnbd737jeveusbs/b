import SwiftUI
import UIKit

// Shared clearance above the HUD row, timeline and bottom safe margin.
enum PlayerPanelLayout {
    static let bottomInset: CGFloat = 244

    // Leave a stable lane below the two subtitle preview panels without
    // changing the cue position or moving the panel for every cue.
    static let subtitlePreviewBottomInset: CGFloat = 352

    // A plain tvOS button's focused platter grows outside its layout bounds.
    // Keep that growth inside the scroll viewport instead of clipping its corners.
    static let focusRowHorizontalGutter: CGFloat = 38
    static let focusRowVerticalGutter: CGFloat = 14
}

extension View {
    func playerPanelLabel(minHeight: CGFloat) -> some View {
        frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 12, style: .continuous))
            .hoverEffect(.highlight)
    }

    func playerPanelRow() -> some View {
        buttonStyle(.borderless)
            .buttonBorderShape(.roundedRectangle(radius: 12))
            .controlSize(.small)
    }

    func playerFlatPanelLabel(minHeight: CGFloat) -> some View {
        frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
    }

    // A quiet resting surface; tvOS still owns the focus platter.
    func playerAudioTrackSurface() -> some View {
        background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    func playerDarkSubtitlePanelSurface(tint: Color = .black.opacity(0.28)) -> some View {
        background(tint, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .auraNativeMaterialContainerSurface(cornerRadius: 22)
            .environment(\.colorScheme, .dark)
    }

    // Match the native plain treatment already used for the HUD glyphs:
    // bare at rest, light system focus. Do not layer a hover effect on it.
    func playerFlatPanelRow() -> some View {
        buttonStyle(.plain)
            .buttonBorderShape(.roundedRectangle(radius: 12))
            .controlSize(.small)
    }
}

// MARK: - Player HUD

struct PlayerHUDView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var viewModel: PlayerViewModel
    var streamSheetActive = false
    @FocusState private var focusedControl: HUDFocusTarget?

    // The sheet binding clears before tvOS releases its focus environment.
    private var controlsUnavailable: Bool {
        streamSheetActive || viewModel.hasActiveModalOverlay
    }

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
            // The system sheet supplies its own title and does not cover every
            // screen edge. Hide only the underlying title through dismissal.
            if !streamSheetActive && !viewModel.showStreamPicker {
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
            }

            // Bottom Control Bar + Isolated Timeline Scrubber
            VStack {
                Spacer()
                PlayerHUDBottomBar(
                    viewModel: viewModel,
                    isDisabled: controlsUnavailable,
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
        .defaultFocus($focusedControl, Optional(viewModel.requestedHUDFocusControl ?? .subtitles))
        .onChange(of: focusedControl) { _, control in
            if control != nil, !controlsUnavailable {
                viewModel.resetHUDTimer()
            }
        }
        .onPreferenceChange(FocusedHUDButton.self) { control in
            guard let control, !controlsUnavailable,
                  viewModel.requestedHUDFocusControl == control else { return }
            viewModel.requestedHUDFocusControl = nil
        }
        // Coalesce dismissal and its request into one focus update.
        .onChange(of: controlsUnavailable ? nil : viewModel.focusRestoreNonce, initial: true) { _, nonce in
            if nonce == nil {
                viewModel.pauseHUDTimer()
                focusedControl = nil
            } else {
                focusedControl = viewModel.requestedHUDFocusControl ?? .subtitles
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
                gradient: Gradient(colors: [Color.black.opacity(0.68), .clear]),
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 148)

            VStack(alignment: .leading, spacing: 8) {
                if tmdbId > 0 {
                    TitleLogoView(
                        title: title,
                        mediaType: mediaType == "series" ? "tv" : mediaType,
                        tmdbId: tmdbId,
                        preloadedLogoPath: logoPath,
                        maxWidth: 420,
                        maxHeight: 40,
                        fallbackFontSize: 34,
                        alignment: .leading
                    )
                } else {
                    Text(title.uppercased())
                        .font(.system(size: 34, weight: .bold))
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
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("hud-title")
            .accessibilityLabel(title)
            .padding(.horizontal, 80)
            .padding(.top, 42)
        }
    }
}

// MARK: - Bottom Action Buttons & Timeline Bar (Zero Subscriptions to Time, Subtitles, or Menu Focus)

private struct PlayerHUDBottomBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let viewModel: PlayerViewModel
    let isDisabled: Bool
    var focusedControl: FocusState<HUDFocusTarget?>.Binding

    private var popoverAnimation: Animation? {
        reduceMotion ? nil : AuraFocusStyle.overlaySpring
    }

    private var hasActiveSubtitles: Bool {
        viewModel.selectedExternalSubtitle != nil || viewModel.selectedSubtitleTrackId >= 0
    }

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        ZStack(alignment: .bottom) {
            LinearGradient(
                gradient: Gradient(colors: [.clear, Color.black.opacity(0.72)]),
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 204)

            VStack(spacing: 36) {
                HStack(alignment: .center) {
                    Spacer()

                    // Approved exact 5-control right cluster order:
                    // 1. Subtitles  2. Subtitle Style (Aa)  3. Audio  4. Chapters/Options  5. Source Information (i)
                    HStack(spacing: 34) {
                        PlayerHUDIconButton(
                            icon: "captions.bubble",
                            accessibilityLabel: "Subtitles",
                            accessibilityValue: hasActiveSubtitles ? "On" : "Off",
                            control: .subtitles,
                            isActive: viewModel.showSubtitlePicker || hasActiveSubtitles,
                            focusedControl: focusedControl
                        ) {
                            viewModel.lastOpenedModalControl = .subtitles
                            viewModel.pauseHUDTimer()
                            withAnimation(popoverAnimation) {
                                viewModel.showSubtitlePicker.toggle()
                                viewModel.showAudioPicker = false
                                viewModel.showOptionsMenu = false
                                viewModel.showInfoPanel = false
                            }
                        }

                        PlayerHUDIconButton(
                            textLabel: "Aa",
                            accessibilityLabel: "Subtitle Style",
                            accessibilityValue: viewModel.showSubtitleStyleSheet ? "Open" : "",
                            control: .subtitleStyle,
                            isActive: viewModel.showSubtitleStyleSheet,
                            focusedControl: focusedControl
                        ) {
                            viewModel.lastOpenedModalControl = .subtitleStyle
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

                        PlayerHUDIconButton(
                            icon: "waveform",
                            accessibilityLabel: "Audio",
                            accessibilityValue: viewModel.showAudioPicker ? "Open" : (viewModel.dialogueBoostEnabled ? "Dialogue Boost On" : ""),
                            control: .audio,
                            isActive: viewModel.showAudioPicker || viewModel.dialogueBoostEnabled,
                            focusedControl: focusedControl
                        ) {
                            viewModel.lastOpenedModalControl = .audio
                            viewModel.pauseHUDTimer()
                            withAnimation(popoverAnimation) {
                                viewModel.showAudioPicker.toggle()
                                viewModel.showSubtitlePicker = false
                                viewModel.showOptionsMenu = false
                                viewModel.showInfoPanel = false
                            }
                        }

                        PlayerHUDIconButton(
                            icon: "list.bullet.rectangle",
                            accessibilityLabel: "Chapters and Playback Options",
                            accessibilityValue: viewModel.showOptionsMenu ? "Open" : "",
                            control: .chapters,
                            isActive: viewModel.showOptionsMenu || abs(viewModel.playbackRate - 1.0) > 0.01 || viewModel.sleepTimerOption != 0,
                            focusedControl: focusedControl
                        ) {
                            viewModel.lastOpenedModalControl = .chapters
                            viewModel.pauseHUDTimer()
                            withAnimation(popoverAnimation) {
                                viewModel.showOptionsMenu.toggle()
                                viewModel.showSubtitlePicker = false
                                viewModel.showAudioPicker = false
                                viewModel.showInfoPanel = false
                            }
                        }

                        PlayerHUDIconButton(
                            icon: "info.circle",
                            accessibilityLabel: "Source Information",
                            accessibilityValue: viewModel.showInfoPanel ? "Open" : (viewModel.showLiveStatsHUD ? "Live Stats On" : ""),
                            control: .info,
                            isActive: viewModel.showInfoPanel || viewModel.showLiveStatsHUD,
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
                    isPlaying: viewModel.isPlaying,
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
            .padding(.bottom, 58)
        }
        .disabled(isDisabled)
        .allowsHitTesting(!isDisabled)
    }
}

private struct PlayerHUDIconButton: View {
    var icon: String? = nil
    var textLabel: String? = nil
    let accessibilityLabel: String
    var accessibilityValue: String = ""
    let control: HUDFocusTarget
    let isActive: Bool
    var focusedControl: FocusState<HUDFocusTarget?>.Binding
    let action: () -> Void

    var body: some View {
        AuraNativeMinimalCircleButton(
            accessibilityTitle: accessibilityLabel,
            isSelected: isActive,
            action: action
        ) {
            Group {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 22, weight: .medium))
                } else if let textLabel {
                    Text(textLabel)
                        .font(.system(size: 22, weight: .semibold))
                }
            }
            .modifier(HUDButtonFocusReporter(control: control))
        }
        .accessibilityIdentifier("hud-\(control)")
        .accessibilityValue(accessibilityValue)
        .focused(focusedControl, equals: control)
    }
}

// The native button label receives actual focus independently of writes to FocusState.
private struct HUDButtonFocusReporter: ViewModifier {
    @Environment(\.isFocused) private var isFocused
    let control: HUDFocusTarget

    func body(content: Content) -> some View {
        content.preference(key: FocusedHUDButton.self, value: isFocused ? control : nil)
    }
}

private struct FocusedHUDButton: PreferenceKey {
    static var defaultValue: HUDFocusTarget? { nil }

    static func reduce(value: inout HUDFocusTarget?, nextValue: () -> HUDFocusTarget?) {
        value = value ?? nextValue()
    }
}

// MARK: - Subtitle Selection Compact Popover (Anchored Above Bottom-Right Subtitle Control)

private struct SubtitlePickerPopover: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var viewModel: PlayerViewModel
    @State private var isSearchFieldActive: Bool = false

    private enum FocusTarget: Hashable {
        case search
        case track(TrackChoice)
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

    private enum TrackChoice: Hashable {
        case off
        case external(String)
        case embedded(Int)
    }

    private var visibleExternalTracks: [SubtitleTrackItem] {
        let matches = viewModel.filteredSubtitleTracks
        guard let selected = viewModel.selectedExternalSubtitle,
              !matches.contains(where: { $0.id == selected.id }) else {
            return matches
        }
        // Keep a legitimate menu selection when searching or fetching filters it out.
        return [selected] + matches
    }

    private var activeTrackChoice: TrackChoice {
        if let selected = viewModel.selectedExternalSubtitle {
            return .external(selected.id)
        }
        if viewModel.selectedSubtitleTrackId >= 0 {
            return .embedded(viewModel.selectedSubtitleTrackId)
        }
        return .off
    }

    private func selectTrack(_ choice: TrackChoice) {
        guard choice != activeTrackChoice else { return }
        switch choice {
        case .off:
            viewModel.turnSubtitlesOff(userInitiated: true)
        case .external(let id):
            if let track = visibleExternalTracks.first(where: { $0.id == id }) {
                viewModel.requestExternalSubtitleTrack(track, userInitiated: true)
            }
        case .embedded(let id):
            viewModel.selectSubtitleTrack(id, userInitiated: true)
        }
    }

    private struct TrackMenuName {
        let choice: TrackChoice
        let title: String
        let qualifier: String
    }

    private struct TrackMenuLabel {
        let visible: String
        let full: String
    }

    private func trackMenuLabels() -> [TrackChoice: TrackMenuLabel] {
        // Number collisions against the whole inventory, not just current search results.
        // A selected item can temporarily be outside the fetched inventory.
        var external = viewModel.externalSubtitleTracks
        if let selected = viewModel.selectedExternalSubtitle,
           !external.contains(where: { $0.id == selected.id }) {
            external.append(selected)
        }

        var names = external.map { track in
            TrackMenuName(choice: .external(track.id),
                          title: Self.subtitleRowLabel(for: track) + (track.hearingImpaired ? " · HI" : ""),
                          qualifier: track.source.badgeName)
        }
        names += viewModel.availableSubtitleTracks.map { track in
            TrackMenuName(choice: .embedded(track.id),
                          title: Self.embeddedTrackLabel(for: track),
                          qualifier: String(localized: "Embedded"))
        }

        func identity(_ title: String) -> String {
            title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        }
        let offKey = identity(String(localized: "Off"))
        let titleGroups = Dictionary(grouping: names) { identity($0.title) }
        let candidates = names.map { name in
            let key = identity(name.title)
            let needsQualifier = key == offKey || (titleGroups[key]?.count ?? 0) > 1
            return needsQualifier ? name.title + " · " + name.qualifier : name.title
        }
        let candidateGroups = Dictionary(grouping: candidates, by: identity)
        let reserved = Set(candidateGroups.keys).union([offKey])
        var allocated = Set<String>()
        var labels: [TrackChoice: TrackMenuLabel] = [:]
        for (name, candidate) in zip(names, candidates) {
            let key = identity(candidate)
            var visible = candidate
            var suffix = ""
            if key == offKey || (candidateGroups[key]?.count ?? 0) > 1 {
                var number = 1
                repeat {
                    suffix = " (\(number))"
                    visible = candidate + suffix
                    number += 1
                } while reserved.contains(identity(visible)) || allocated.contains(identity(visible))
            }
            allocated.insert(identity(visible))
            labels[name.choice] = TrackMenuLabel(
                visible: visible,
                full: name.title + " · " + name.qualifier + suffix
            )
        }
        // The native menu owns line wrapping. Give long provider releases a
        // measured one-line display variant; the full name remains the AX label.
        var externalTitles: [(TrackChoice, SubtitleTrackItem, String)] = []
        var emittedExternal = Set<TrackChoice>()
        for track in external {
            let choice = TrackChoice.external(track.id)
            guard emittedExternal.insert(choice).inserted, let label = labels[choice] else { continue }
            externalTitles.append((choice, track, Self.compactExternalMenuTitle(label.visible, track: track)))
        }
        let reservedCompact = Set(externalTitles.map { identity($0.2) })
        var usedCompact: Set<String> = [offKey]
        for (choice, label) in labels {
            if case .embedded = choice {
                usedCompact.insert(identity(label.visible))
            }
        }
        for (choice, track, initial) in externalTitles {
            guard let label = labels[choice] else { continue }
            var visible = initial
            var accessibilitySuffix = ""
            if usedCompact.contains(identity(visible)) {
                var number = 2
                repeat {
                    accessibilitySuffix = " (\(number))"
                    visible = Self.compactExternalMenuTitle(label.visible, track: track, suffix: accessibilitySuffix)
                    number += 1
                } while usedCompact.contains(identity(visible)) || reservedCompact.contains(identity(visible))
            }
            usedCompact.insert(identity(visible))
            labels[choice] = TrackMenuLabel(visible: visible, full: label.full + accessibilitySuffix)
        }
        return labels
    }

    private static func compactExternalMenuTitle(
        _ title: String,
        track: SubtitleTrackItem,
        suffix: String = ""
    ) -> String {
        // #266's menu is about 450 pt wide in 1080p units. Reserve the
        // platform checkmark, separator and edge insets rather than sizing
        // the system menu or testing a fixed number of Unicode characters.
        let budget: CGFloat = 318
        let font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 25))
        func fits(_ value: String) -> Bool {
            (value as NSString).size(withAttributes: [.font: font]).width <= budget
        }
        func fitWithSuffix(_ value: String) -> Bool { fits(value + suffix) }
        guard !fitWithSuffix(title) else { return title + suffix }

        let separator = " · "
        let release = (track.releaseInfo ?? track.name).trimmingCharacters(in: .whitespacesAndNewlines)
        let rawLead = release.components(separatedBy: separator).first ?? release
        let lead = rawLead.trimmingCharacters(in: .whitespacesAndNewlines)
        let quality = release.range(of: #"\b(?:[0-9]{3,4}p|[248]k)\b"#, options: [.regularExpression, .caseInsensitive])
            .map { String(release[$0]) } ?? ""
        let hearing = track.hearingImpaired ? separator + "HI" : ""
        let languageCode = track.languageCode.uppercased()

        func joined(_ language: String, includeQuality: Bool) -> String {
            var parts = [language, lead]
            if includeQuality && !quality.isEmpty
                && lead.range(of: quality, options: .caseInsensitive) == nil {
                parts.append(quality)
            }
            return parts.filter { !$0.isEmpty }.joined(separator: separator) + hearing
        }

        let enriched = joined(track.language, includeQuality: true)
        let shortLanguage = joined(languageCode, includeQuality: true)
        let plain = joined(track.language, includeQuality: false)
        for candidate in [enriched, shortLanguage, plain] where !candidate.isEmpty && fitWithSuffix(candidate) {
            return candidate + suffix
        }

        // For raw filenames (often no release separators), keep a grapheme-safe
        // prefix and preserve a discovered resolution plus HI where possible.
        let tail = (quality.isEmpty ? "" : separator + quality) + hearing
        let prefix = (track.language.isEmpty ? "" : track.language + separator)
        var truncated = prefix
        for character in lead.isEmpty ? title : lead {
            let candidate = truncated + String(character)
            guard fitWithSuffix(candidate + "…" + tail) else { break }
            truncated = candidate
        }
        let candidate = truncated.trimmingCharacters(in: .whitespacesAndNewlines) + "…" + tail
        if fitWithSuffix(candidate) { return candidate + suffix }
        // At large accessibility sizes, prioritize identification and keep the
        // full unsqueezed name available to VoiceOver.
        return languageCode + (quality.isEmpty ? "" : separator + quality) + hearing + suffix
    }

    private var inlineTrackRows: some View {
        let externalTracks = visibleExternalTracks
        let embeddedTracks = viewModel.availableSubtitleTracks
        let labels = trackMenuLabels()
        let hasTracks = !externalTracks.isEmpty || !embeddedTracks.isEmpty || activeTrackChoice != .off
        return VStack(spacing: 4) {
            ForEach(externalTracks) { track in
                let choice = TrackChoice.external(track.id)
                let label = labels[choice]
                trackRow(choice, title: label?.visible ?? Self.subtitleRowLabel(for: track),
                         accessibilityTitle: label?.full ?? track.displayName,
                         identifier: "subtitle-ext-\(track.id)")
            }
            ForEach(embeddedTracks) { track in
                let choice = TrackChoice.embedded(track.id)
                let label = labels[choice]
                trackRow(choice, title: label?.visible ?? Self.embeddedTrackLabel(for: track),
                         accessibilityTitle: label?.full ?? Self.embeddedTrackLabel(for: track),
                         identifier: "subtitle-emb-\(track.id)")
            }
            if case .embedded(let id) = activeTrackChoice,
               !embeddedTracks.contains(where: { $0.id == id }) {
                trackRow(.embedded(id), title: String(localized: "Embedded Subtitle"),
                         accessibilityTitle: String(localized: "Embedded Subtitle"),
                         identifier: "subtitle-emb-\(id)")
            }

            if !hasTracks && !viewModel.isFetchingSubtitles {
                Text("No subtitle tracks available")
                    .modifier(AuraTypography.ScaledFont(19, .medium, relativeTo: .callout))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .playerFlatPanelLabel(minHeight: 44)
                    .accessibilityIdentifier("subtitle-tracks-empty")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("subtitle-inline-tracks")
    }

    private func trackRow(
        _ choice: TrackChoice,
        title: String,
        accessibilityTitle: String,
        identifier: String
    ) -> some View {
        let isSelected = choice == activeTrackChoice
        return Button { selectTrack(choice) } label: {
            HStack(spacing: 12) {
                Image(systemName: "checkmark")
                    .font(.system(size: 18, weight: .semibold))
                    .opacity(isSelected ? 1 : 0)
                    .frame(width: 22)
                    .accessibilityHidden(true)
                Text(title)
                    .modifier(AuraTypography.ScaledFont(22, .medium, relativeTo: .body))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .playerFlatPanelLabel(minHeight: 42)
            .background(.white.opacity(isSelected ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 12))
        }
        .playerFlatPanelRow()
        .focused($focusedRow, equals: .track(choice))
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(Text(accessibilityTitle))
        .accessibilityValue(isSelected ? Text("Selected") : Text(""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        VStack(alignment: .trailing) {
            Spacer()

            // Up-front native track rows, with search and timing kept independent.
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        if isSearchFieldActive {
                            HStack(spacing: 12) {
                                Image(systemName: "magnifyingglass")
                                    .modifier(AuraTypography.ScaledFont(20, .medium, relativeTo: .callout))
                                    .foregroundStyle(.primary)
                                    .frame(width: 24)
                                TextField("Search Subtitles...", text: $viewModel.subtitleSearchText)
                                    .modifier(AuraTypography.ScaledFont(22, .medium, relativeTo: .body))
                                    .foregroundStyle(.primary)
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
                                        .modifier(AuraTypography.ScaledFont(20, .medium, relativeTo: .callout))
                                        .foregroundStyle(.primary)
                                        .frame(width: 24)

                                    Text("Search Subtitles...")
                                        .modifier(AuraTypography.ScaledFont(22, .medium, relativeTo: .body))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)

                                    Spacer()
                                }
                                .padding(.horizontal, 4)
                                .playerFlatPanelLabel(minHeight: 42)
                            }
                            .playerFlatPanelRow()
                            .focused($focusedRow, equals: .search)
                            .accessibilityIdentifier("search-subtitles")
                        }

                        inlineTrackRows

                        if viewModel.isFetchingSubtitles {
                            HStack(spacing: 12) {
                                ProgressView().tint(.white)
                                Text("Searching subtitles...")
                                    .modifier(AuraTypography.ScaledFont(21, .medium, relativeTo: .body))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 46)
                        }
                    }
                    Divider()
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
                        // Behind the settings actions, separate from the visible track list.
                        // Leave mounted across toggles so focus does not jump when turned off.
                        if !visibleExternalTracks.isEmpty || !viewModel.availableSubtitleTracks.isEmpty || activeTrackChoice != .off {
                            Button { selectTrack(.off) } label: {
                                Text("Turn Subtitles Off")
                                    .modifier(AuraTypography.ScaledFont(18, .medium, relativeTo: .callout))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .playerFlatPanelLabel(minHeight: 40)
                            }
                            .playerFlatPanelRow()
                            .focused($focusedRow, equals: .track(.off))
                            .accessibilityIdentifier("subtitle-track-off")
                            .accessibilityValue(activeTrackChoice == .off ? Text("Off") : Text("On"))
                        }
                    }
                }
                .padding(.horizontal, PlayerPanelLayout.focusRowHorizontalGutter)
                .padding(.vertical, PlayerPanelLayout.focusRowVerticalGutter)
            }
            .frame(maxHeight: 540)
            .padding(12)
            .frame(width: 560)
            .playerDarkSubtitlePanelSurface()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("subtitle-popover")
            .reportPlayerCaptionObstruction()
            .padding(.trailing, 80)
            // Keep the longer inline track list above the timeline and caption lane.
            .padding(.bottom, PlayerPanelLayout.subtitlePreviewBottomInset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .defaultFocus($focusedRow, .search)
        .onAppear {
            viewModel.pauseHUDTimer()
            focusedRow = .search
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
                    .modifier(AuraTypography.ScaledFont(20, .medium, relativeTo: .callout))
                    .foregroundStyle(.primary)
                    .frame(width: 24)

                Text(title)
                    .modifier(AuraTypography.ScaledFont(22, .medium, relativeTo: .body))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 10)

                if let value, !value.isEmpty {
                    Text(value)
                        .modifier(AuraTypography.ScaledFont(19, .medium, relativeTo: .callout)).monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if showChevron {
                    Image(systemName: "chevron.right")
                        .modifier(AuraTypography.ScaledFont(16, .semibold, relativeTo: .caption))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)
            .playerFlatPanelLabel(minHeight: 42)
        }
        .playerFlatPanelRow()
        .focused($focusedRow, equals: target)
        .accessibilityIdentifier(identifier)
        .accessibilityValue(value ?? "")
    }

    private static func subtitleRowLabel(for track: SubtitleTrackItem) -> String {
        if let rel = track.releaseInfo, !rel.isEmpty {
            return "\(track.language) · \(rel)"
        }
        return track.displayName
    }

    private static func embeddedTrackLabel(for track: MediaTrack) -> String {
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
        let listHeight = min(410, CGFloat(trackCount) * 68 + 110)

        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "waveform")
                        .modifier(AuraTypography.ScaledFont(18, .semibold, relativeTo: .callout))
                        .foregroundStyle(.secondary)

                    Text("Audio")
                        .modifier(AuraTypography.ScaledFont(22, .semibold, relativeTo: .body))
                        .foregroundStyle(.primary)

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
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(primaryTitle)
                                                .modifier(AuraTypography.ScaledFont(23, .medium, relativeTo: .body))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                                .truncationMode(.tail)

                                            if let techSubtitle {
                                                Text(techSubtitle)
                                                    .modifier(AuraTypography.ScaledFont(17, .regular, relativeTo: .caption))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                                    .truncationMode(.tail)
                                            }
                                        }

                                        Spacer(minLength: 8)
                                        Image(systemName: "checkmark")
                                            .modifier(AuraTypography.ScaledFont(20, .bold, relativeTo: .callout))
                                            .foregroundStyle(.primary)
                                            .frame(width: 24)
                                            .opacity(isSelected ? 1 : 0)
                                            .accessibilityHidden(true)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 6)
                                    .playerFlatPanelLabel(minHeight: 46)
                                    .playerAudioTrackSurface()
                                }
                                .playerFlatPanelRow()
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
                                        Text("Default Audio")
                                            .modifier(AuraTypography.ScaledFont(23, .medium, relativeTo: .body))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)

                                        Spacer(minLength: 8)
                                        Image(systemName: "checkmark")
                                            .modifier(AuraTypography.ScaledFont(20, .bold, relativeTo: .callout))
                                            .foregroundStyle(.primary)
                                            .frame(width: 24)
                                            .accessibilityHidden(true)
                                    }
                                    .padding(.horizontal, 14)
                                    .playerFlatPanelLabel(minHeight: 46)
                                    .playerAudioTrackSurface()
                                }
                                .playerFlatPanelRow()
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
                                        .modifier(AuraTypography.ScaledFont(20, .medium, relativeTo: .callout))
                                        .foregroundStyle(.primary)
                                        .frame(width: 24)

                                    Text("Dialogue Boost")
                                        .modifier(AuraTypography.ScaledFont(23, .medium, relativeTo: .body))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)

                                    Spacer(minLength: 12)

                                    Text(viewModel.dialogueBoostEnabled ? "On" : "Off")
                                        .modifier(AuraTypography.ScaledFont(21, .medium, relativeTo: .body))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 4)
                                .playerFlatPanelLabel(minHeight: 46)
                            }
                            .playerFlatPanelRow()
                            .focused($focusedRow, equals: .dialogueBoost)
                            .accessibilityIdentifier("audio-dialogue-boost")
                            .accessibilityValue(viewModel.dialogueBoostEnabled ? "On" : "Off")
                        }
                        .padding(.horizontal, PlayerPanelLayout.focusRowHorizontalGutter)
                        .padding(.vertical, PlayerPanelLayout.focusRowVerticalGutter)
                    }
                    .frame(maxHeight: listHeight)
                    .onAppear {
                        if case let .track(id) = preferredInitialFocus {
                            proxy.scrollTo(id, anchor: .center)
                        }
                        focusedRow = preferredInitialFocus
                    }
                }
            }
            .padding(18)
            .frame(width: 540)
            .auraNativeMaterialContainerSurface(cornerRadius: 22)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("audio-popover")
            .reportPlayerCaptionObstruction()
            .padding(.trailing, 80)
            .padding(.bottom, PlayerPanelLayout.bottomInset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .defaultFocus($focusedRow, preferredInitialFocus)
        .onAppear {
            viewModel.pauseHUDTimer()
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
                        .modifier(AuraTypography.ScaledFont(18, .semibold, relativeTo: .callout))
                        .foregroundStyle(.secondary)

                    Text(viewModel.availableChapters.isEmpty ? "Playback Options" : "Chapters & Options")
                        .modifier(AuraTypography.ScaledFont(22, .semibold, relativeTo: .body))
                        .foregroundStyle(.primary)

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
                                .modifier(AuraTypography.ScaledFont(16, .semibold, relativeTo: .caption))
                                .tracking(1.1)
                                .foregroundStyle(.secondary)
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
                                                .modifier(AuraTypography.ScaledFont(18, .bold, relativeTo: .callout))
                                                .foregroundStyle(.primary)
                                                .frame(width: 24)
                                        } else {
                                            Spacer().frame(width: 24)
                                        }

                                        Text(chapter.title)
                                            .modifier(AuraTypography.ScaledFont(22, .medium, relativeTo: .body))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                            .truncationMode(.tail)

                                        Spacer(minLength: 10)

                                        Text(TimelineState.formatTime(chapter.startSeconds))
                                            .modifier(AuraTypography.ScaledFont(19, .medium, relativeTo: .callout)).monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 12)
                                    .playerPanelLabel(minHeight: 46)
                                }
                                .playerPanelRow()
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
            .auraNativeMaterialContainerSurface(cornerRadius: 22)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("options-popover")
            .reportPlayerCaptionObstruction()
            .padding(.trailing, 80)
            .padding(.bottom, PlayerPanelLayout.bottomInset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .defaultFocus($focusedRow, .aspectRatio)
        .onAppear {
            viewModel.pauseHUDTimer()
            focusedRow = .aspectRatio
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
                    .modifier(AuraTypography.ScaledFont(20, .medium, relativeTo: .callout))
                    .foregroundStyle(.primary)
                    .frame(width: 24)

                Text(title)
                    .modifier(AuraTypography.ScaledFont(23, .medium, relativeTo: .body))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 12)

                Text(value)
                    .modifier(AuraTypography.ScaledFont(21, .medium, relativeTo: .body))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .playerPanelLabel(minHeight: 46)
        }
        .playerPanelRow()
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
                        .modifier(AuraTypography.ScaledFont(18, .semibold, relativeTo: .callout))
                        .foregroundStyle(.secondary)

                    Text("Source Information")
                        .modifier(AuraTypography.ScaledFont(22, .semibold, relativeTo: .body))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    if let badge = snapshot.headerBadge {
                        Text(badge)
                            .modifier(AuraTypography.ScaledFont(16, .semibold, relativeTo: .caption))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.14), in: Capsule())
                    }

                    if let engine = snapshot.activeEngine {
                        Text(engine)
                            .modifier(AuraTypography.ScaledFont(16, .semibold, relativeTo: .caption))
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
                                        .modifier(AuraTypography.ScaledFont(16, .semibold, relativeTo: .caption))
                                        .tracking(1.1)
                                        .foregroundStyle(.secondary)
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
                                        .modifier(AuraTypography.ScaledFont(16, .semibold, relativeTo: .caption))
                                        .tracking(1.1)
                                        .foregroundStyle(.secondary)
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
                                    .modifier(AuraTypography.ScaledFont(21, .semibold, relativeTo: .body))
                                    .foregroundStyle(.secondary)
                                Text("Runtime media properties and stream metadata are not available for this playback session.")
                                    .modifier(AuraTypography.ScaledFont(17, .regular, relativeTo: .caption))
                                    .foregroundStyle(.secondary)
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
                                .modifier(AuraTypography.ScaledFont(20, .medium, relativeTo: .callout))
                                .foregroundStyle(.primary)
                                .frame(width: 24)

                            Text(viewModel.showLiveStatsHUD ? "Hide Live Stats" : "Show Live Stats")
                                .modifier(AuraTypography.ScaledFont(22, .medium, relativeTo: .body))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            Spacer(minLength: 12)

                            Text(viewModel.showLiveStatsHUD ? "On" : "Off")
                                .modifier(AuraTypography.ScaledFont(20, .medium, relativeTo: .callout))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 12)
                        .playerFlatPanelLabel(minHeight: 44)
                    }
                    .playerFlatPanelRow()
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
                                    .modifier(AuraTypography.ScaledFont(20, .medium, relativeTo: .callout))
                                    .foregroundStyle(.primary)
                                    .frame(width: 24)

                                Text("Switch Stream")
                                    .modifier(AuraTypography.ScaledFont(22, .medium, relativeTo: .body))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                Spacer(minLength: 12)

                                Image(systemName: "chevron.right")
                                    .modifier(AuraTypography.ScaledFont(16, .semibold, relativeTo: .caption))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .playerFlatPanelLabel(minHeight: 44)
                        }
                        .playerFlatPanelRow()
                        .focused($focusedAction, equals: .switchStream)
                        .accessibilityIdentifier("source-info-switch-stream")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
            .padding(18)
            .frame(width: 560)
            .auraNativeMaterialContainerSurface(cornerRadius: 22)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("source-info-popover")
            .reportPlayerCaptionObstruction()
            .padding(.trailing, 80)
            .padding(.bottom, PlayerPanelLayout.bottomInset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .defaultFocus($focusedAction, .liveStats)
        .onAppear {
            viewModel.pauseHUDTimer()
            focusedAction = .liveStats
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
                .modifier(AuraTypography.ScaledFont(19, .medium, relativeTo: .callout))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 172, alignment: .leading)
            Text(value)
                .modifier(AuraTypography.ScaledFont(19, .medium, relativeTo: .callout)).monospacedDigit()
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 2)
    }
}

// A regular Button retains tvOS activation, focus and assistive controls.
// Opt out of the system PlainButtonStyle platter for this full-width timeline only;
// its track and playhead already grow locally when the native focus state changes.
private struct AuraTimelineTrackButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

// MARK: - Isolated 4Hz / 60fps-Scrub Timeline Scrubber Subview (Observed ONLY by This Leaf View)

private struct PlayerTimelineScrubberBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var timeline: TimelineState
    let isPlaying: Bool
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
            let thumbWidth: CGFloat = (isFocused || timeline.isScrubbing) ? 6 : 4
            let trackHeight: CGFloat = (isFocused || timeline.isScrubbing) ? 10 : 8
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
                        .reportPlayerCaptionObstruction(isTimeline: true)
                        .offset(x: previewClampedX, y: -62)
                        .allowsHitTesting(false)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94, anchor: .bottom)))
                }

                VStack(alignment: .leading, spacing: 12) {
                    Button(action: onTogglePlayPause) {
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(isFocused ? 0.36 : 0.28))
                                .frame(height: trackHeight)

                            if timeline.bufferedProgress > progress {
                                Capsule()
                                    .fill(Color.white.opacity(0.20))
                                    .frame(width: width * timeline.bufferedProgress, height: trackHeight)
                            }

                            Capsule()
                                .fill(Color.white)
                                .frame(width: max(playheadX, progress > 0 ? 4 : 0), height: trackHeight)

                            if timeline.hasKnownDuration {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(Color.white)
                                    .frame(width: thumbWidth, height: isFocused || timeline.isScrubbing ? 24 : 18)
                                    .offset(x: tickX)
                            }
                        }
                        .frame(height: 24, alignment: .center)
                        .contentShape(Rectangle())
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isFocused)
                    }
                    .buttonStyle(AuraTimelineTrackButtonStyle())
                    .focusEffectDisabled()
                    .accessibilityIdentifier("hud-timeline")
                    .accessibilityLabel("Playback Timeline")
                    .accessibilityValue("\(elapsedText) of \(timeline.totalTimeFormatted), \(remainingText), \(isPlaying ? String(localized: "Playing") : String(localized: "Paused"))")
                    .accessibilityHint("Press to play or pause, or to confirm a seek.")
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

                    // 24pt Semibold Monospaced Timestamps: Elapsed Tracks Playhead (Clamped), Remaining Fixed Right
                    ZStack(alignment: .leading) {
                        Text(elapsedText)
                            .font(.system(size: 24, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .fixedSize()
                            .offset(x: clampedElapsedX)
                            .accessibilityIdentifier("hud-elapsed-time")

                        HStack {
                            Spacer()
                            Text(remainingText)
                                .font(.system(size: 24, weight: .semibold).monospacedDigit())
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
        .reportPlayerCaptionObstruction(isTimeline: true)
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
