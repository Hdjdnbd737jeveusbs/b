import SwiftUI

// MARK: - Native Compact Subtitle Sync Popover (Anchored Above Bottom-Right Subtitle Control)

struct SubtitleSyncSheet: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    let settings: SubtitleSyncSettings
    var isSyncing: Bool = false
    var syncStatusKind: SubtitleSyncStatusKind = .idle
    var statusMessage: String? = nil
    let onAdjustOffset: (Double) -> Void
    let onResetOffset: () -> Void
    let onToggleAutoSync: (Bool) -> Void
    let onSyncNow: () -> Void
    let onToggleFixRTL: (Bool) -> Void
    let onToggleFixReversedPunctuation: (Bool) -> Void
    let onDismiss: () -> Void

    private enum SyncFocusTarget: Hashable {
        case earlierPointOne
        case laterPointOne
        case earlierOne
        case laterOne
        case reset
        case autoSync
        case syncNow
        case fixRTL
        case fixPunctuation
        case done
    }

    @FocusState private var focusedControl: SyncFocusTarget?

    private var offsetDescriptionText: String {
        if abs(settings.manualOffset) < 0.005 {
            return "Subtitles are shown at their original times."
        } else if settings.manualOffset < 0 {
            return String(format: "Subtitles appear %.2f s earlier.", abs(settings.manualOffset))
        } else {
            return String(format: "Subtitles appear %.2f s later.", abs(settings.manualOffset))
        }
    }

    private var isResetDisabled: Bool {
        abs(settings.manualOffset) < 0.005
    }

    private var syncNowSubtitleText: String {
        switch syncStatusKind {
        case .syncing:
            return statusMessage ?? "Matching embedded English subtitle..."
        case .succeeded, .failed, .unavailable:
            return statusMessage ?? "Uses the video's embedded English subtitle as the reference"
        case .idle:
            return "Uses the video's embedded English subtitle as the reference"
        }
    }

    private var syncStatusCaptionText: String {
        switch syncStatusKind {
        case .syncing:
            return statusMessage ?? "Analyzing embedded reference timing..."
        case .succeeded, .failed, .unavailable:
            return statusMessage ?? "Matches the video's English subtitle: offset, frame rate and cuts"
        case .idle:
            return "Matches the video's English subtitle: offset, frame rate and cuts"
        }
    }

    private var syncAccessibilityState: String {
        switch syncStatusKind {
        case .syncing: return "Syncing"
        case .succeeded: return "Synced"
        case .failed: return "Failed"
        case .unavailable: return "Unavailable"
        case .idle: return "Ready"
        }
    }

    var body: some View {
        VStack(alignment: .trailing) {
            Spacer()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    // Header + Large Signed Offset + Compact Explanation
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Subtitle Sync")
                            .modifier(AuraTypography.ScaledFont(28, .bold, relativeTo: .title3))
                            .foregroundStyle(.primary)

                        HStack(alignment: .center, spacing: 22) {
                            Text(SubtitleSyncEngine.formatOffset(settings.manualOffset))
                                .modifier(AuraTypography.ScaledFont(48, .bold, relativeTo: .title)).monospacedDigit()
                                .foregroundStyle(.primary)
                                .fixedSize()
                                .accessibilityIdentifier("subtitle-sync-offset-value")

                            VStack(alignment: .leading, spacing: 3) {
                                Text(offsetDescriptionText)
                                    .modifier(AuraTypography.ScaledFont(19, .regular, relativeTo: .callout))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)

                                Text("Saved for this file and subtitle. Playback keeps going.")
                                    .modifier(AuraTypography.ScaledFont(16, .regular, relativeTo: .caption))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                    }

                    // Keep the five increments together for horizontal remote navigation.
                    HStack(spacing: 8) {
                        syncPillButton(
                            title: "−0.1 s",
                            target: .earlierPointOne,
                            id: "subtitle-sync-earlier-01",
                            accessibilityTitle: Text("Earlier 0.1 seconds")
                        ) {
                            onAdjustOffset(-0.1)
                        }
                        syncPillButton(
                            title: "+0.1 s",
                            target: .laterPointOne,
                            id: "subtitle-sync-later-01",
                            accessibilityTitle: Text("Later 0.1 seconds")
                        ) {
                            onAdjustOffset(0.1)
                        }
                        syncPillButton(title: "−1 s", target: .earlierOne, id: "subtitle-sync-earlier-1") {
                            onAdjustOffset(-1.0)
                        }
                        syncPillButton(title: "+1 s", target: .laterOne, id: "subtitle-sync-later-1") {
                            onAdjustOffset(1.0)
                        }
                        syncPillButton(
                            title: "↺ Reset",
                            target: .reset,
                            id: "subtitle-sync-reset",
                            isDisabled: isResetDisabled
                        ) {
                            onResetOffset()
                        }
                    }
                    .focusSection()

                    // Group 1: Auto Sync & Sync Now
                    VStack(spacing: 4) {
                        syncToggleRow(
                            title: "Auto Sync",
                            subtitle: "For this title only: align a subtitle that is early, late or drifting",
                            icon: "wand.and.stars",
                            isOn: settings.autoSyncEnabled,
                            target: .autoSync,
                            id: "subtitle-sync-auto-sync"
                        ) {
                            onToggleAutoSync(!settings.autoSyncEnabled)
                        }

                        Divider()
                            .background(Color.white.opacity(0.08))
                            .padding(.horizontal, 14)

                        Button(action: onSyncNow) {
                            HStack(spacing: 14) {
                                if isSyncing {
                                    ProgressView()
                                        .frame(width: 28)
                                } else {
                                    Image(systemName: "wand.and.stars")
                                        .modifier(AuraTypography.ScaledFont(22, .medium, relativeTo: .body))
                                        .foregroundStyle(.primary)
                                        .frame(width: 28)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(isSyncing ? "Syncing..." : "Sync Now")
                                        .modifier(AuraTypography.ScaledFont(22, .semibold, relativeTo: .body))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)

                                    Text(syncNowSubtitleText)
                                        .modifier(AuraTypography.ScaledFont(16, .regular, relativeTo: .caption))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                        .truncationMode(.tail)
                                }

                                Spacer(minLength: 12)

                                Image(systemName: "arrow.right")
                                    .modifier(AuraTypography.ScaledFont(20, .medium, relativeTo: .callout))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .playerFlatPanelLabel(minHeight: 54)
                        }
                        .playerFlatPanelRow()
                        .focused($focusedControl, equals: .syncNow)
                        .accessibilityIdentifier("subtitle-sync-now")
                        .accessibilityValue(syncAccessibilityState)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 14))
                    .focusSection()

                    // Muted reference / live status caption
                    Text(syncStatusCaptionText)
                        .modifier(AuraTypography.ScaledFont(16, .regular, relativeTo: .caption))
                    .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .padding(.horizontal, 4)
                        .accessibilityIdentifier("subtitle-sync-status-caption")
                        .accessibilityValue(syncStatusKind.rawValue)

                    // Group 2: Independent Arabic Controls (Fix RTL & Fix Reversed Punctuation)
                    VStack(spacing: 4) {
                        syncToggleRow(
                            title: "Fix RTL",
                            subtitle: "For this title only: punctuation at the end of Arabic lines, as Subtitle Edit fix...",
                            icon: "text.alignright",
                            isOn: settings.fixRTL,
                            target: .fixRTL,
                            id: "subtitle-sync-fix-rtl"
                        ) {
                            onToggleFixRTL(!settings.fixRTL)
                        }

                        Divider()
                            .background(Color.white.opacity(0.08))
                            .padding(.horizontal, 14)

                        syncToggleRow(
                            title: "Fix Reversed Punctuation",
                            subtitle: "For this title only: punctuation typed at the wrong end of Arabic lines move...",
                            icon: "arrow.left.arrow.right",
                            isOn: settings.fixReversedPunctuation,
                            target: .fixPunctuation,
                            id: "subtitle-sync-fix-punctuation"
                        ) {
                            onToggleFixReversedPunctuation(!settings.fixReversedPunctuation)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 14))
                    .focusSection()

                    // Bottom-left Done control
                    HStack {
                        AuraNativeCapsuleButton(title: "Done", action: onDismiss)
                            .controlSize(.small)
                            .focused($focusedControl, equals: .done)
                            .accessibilityIdentifier("subtitle-sync-done")
                        Spacer()
                    }
                    .focusSection()
                }
                .padding(20)
            }
            .frame(maxHeight: 640)
            .frame(width: 700)
            .playerDarkSubtitlePanelSurface(
                tint: reduceTransparency || colorSchemeContrast == .increased
                    ? .black.opacity(0.28)
                    : Color(white: 0.10).opacity(0.75)
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("subtitle-sync-popover")
            .reportPlayerCaptionObstruction()
            .padding(.trailing, 80)
            .padding(.bottom, PlayerPanelLayout.subtitlePreviewBottomInset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .defaultFocus($focusedControl, .earlierPointOne)
        .onAppear {
            focusedControl = .earlierPointOne
        }
        .onChange(of: isResetDisabled) { _, disabled in
            if disabled && focusedControl == .reset {
                focusedControl = .earlierPointOne
            }
        }
        .onExitCommand {
            onDismiss()
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: syncStatusKind)
    }

    private func syncPillButton(
        title: String,
        target: SyncFocusTarget,
        id: String,
        accessibilityTitle: Text? = nil,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .modifier(AuraTypography.ScaledFont(19, .semibold, relativeTo: .callout))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 2)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .disabled(isDisabled)
        .focused($focusedControl, equals: target)
        .accessibilityIdentifier(id)
        .accessibilityLabel(accessibilityTitle ?? Text(title))
    }

    private func syncToggleRow(
        title: String,
        subtitle: String,
        icon: String,
        isOn: Bool,
        target: SyncFocusTarget,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .modifier(AuraTypography.ScaledFont(22, .medium, relativeTo: .body))
                    .foregroundStyle(.primary)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .modifier(AuraTypography.ScaledFont(22, .semibold, relativeTo: .body))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(subtitle)
                        .modifier(AuraTypography.ScaledFont(16, .regular, relativeTo: .caption))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 12)

                Text(isOn ? "On" : "Off")
                    .modifier(AuraTypography.ScaledFont(20, .semibold, relativeTo: .callout))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .playerFlatPanelLabel(minHeight: 54)
        }
        .playerFlatPanelRow()
        .focused($focusedControl, equals: target)
        .accessibilityIdentifier(id)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
