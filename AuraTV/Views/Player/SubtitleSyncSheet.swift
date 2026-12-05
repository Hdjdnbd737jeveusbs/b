import SwiftUI

// MARK: - Subtitle Sync Panel (820pt Width, #18181A @ 0.94, Exact Pill & Grouped Row Spec)

struct SubtitleSyncSheet: View {
    @Binding var settings: SubtitleSyncSettings
    var isSyncing: Bool = false
    var statusMessage: String? = nil
    let onSyncNow: () -> Void
    let onDismiss: () -> Void

    private static let innerGroupFill = Color(red: 36 / 255, green: 36 / 255, blue: 38 / 255) // #242426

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
        if let statusMessage, !statusMessage.isEmpty {
            return statusMessage
        }
        return isSyncing
            ? "Fetching English reference..."
            : "Uses embedded English text or fetches an English reference"
    }

    private var referenceCaptionText: String {
        "Matches the video's English subtitle timing: offset, frame rate and cuts"
    }

    var body: some View {
        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 18) {
                // Header block: Title + 54pt Offset + 2-line Stacked Description
                VStack(alignment: .leading, spacing: 12) {
                    Text("Subtitle Sync")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)

                    HStack(alignment: .center, spacing: 24) {
                        Text(SubtitleSyncEngine.formatOffset(settings.manualOffset))
                            .font(.system(size: 54, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .fixedSize()

                        VStack(alignment: .leading, spacing: 4) {
                            Text(offsetDescriptionText)
                                .font(.system(size: 20, weight: .regular))
                                .foregroundStyle(Color.white.opacity(0.85))
                                .lineLimit(1)

                            Text("Saved for this file and subtitle. Playback keeps going.")
                                .font(.system(size: 17, weight: .regular))
                                .foregroundStyle(Color.white.opacity(0.45))
                                .lineLimit(1)
                        }
                    }
                }

                // Native Liquid Glass Quick-Adjust Row
                AuraNativeGlassActionGroup(spacing: 12) {
                    SubtitleSyncPillButton(title: "− Earlier 0.1 s", autoFocusOnAppear: true) {
                        settings.manualOffset = SubtitleSyncEngine.adjustOffset(current: settings.manualOffset, delta: -0.1)
                    }
                    SubtitleSyncPillButton(title: "+ Later 0.1 s") {
                        settings.manualOffset = SubtitleSyncEngine.adjustOffset(current: settings.manualOffset, delta: 0.1)
                    }
                    SubtitleSyncPillButton(title: "−1 s") {
                        settings.manualOffset = SubtitleSyncEngine.adjustOffset(current: settings.manualOffset, delta: -1.0)
                    }
                    SubtitleSyncPillButton(title: "+1 s") {
                        settings.manualOffset = SubtitleSyncEngine.adjustOffset(current: settings.manualOffset, delta: 1.0)
                    }
                    SubtitleSyncPillButton(title: "↺ Reset", isDisabled: isResetDisabled) {
                        settings.manualOffset = SubtitleSyncEngine.resetOffset()
                    }
                }

                // Group 1 (#242426, cornerRadius 18): Auto Sync & Sync Now
                VStack(spacing: 0) {
                    SubtitleSyncToggleRow(
                        title: "Auto Sync",
                        subtitle: "For this title only: align a subtitle that is early, late or drifting",
                        icon: "wand.and.stars",
                        isOn: $settings.autoSyncEnabled
                    )

                    Divider()
                        .background(Color.white.opacity(0.06))
                        .padding(.horizontal, 18)

                    SubtitleSyncActionRow(
                        title: isSyncing ? "Syncing..." : "Sync Now",
                        subtitle: syncNowSubtitleText,
                        icon: "wand.and.stars",
                        isBusy: isSyncing,
                        action: onSyncNow
                    )
                }
                .background(Self.innerGroupFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                // Muted helper caption between groups
                Text(referenceCaptionText)
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.48))
                    .lineLimit(1)
                    .padding(.horizontal, 4)

                // Group 2 (#242426, cornerRadius 18): Fix RTL & Fix Reversed Punctuation
                VStack(spacing: 0) {
                    SubtitleSyncToggleRow(
                        title: "Fix RTL",
                        subtitle: "For this title only: punctuation at the end of Arabic lines, as Subtitle Edit fix...",
                        icon: "text.alignright",
                        isOn: $settings.fixRTL
                    )

                    Divider()
                        .background(Color.white.opacity(0.06))
                        .padding(.horizontal, 18)

                    SubtitleSyncToggleRow(
                        title: "Fix Reversed Punctuation",
                        subtitle: "For this title only: punctuation typed at the wrong end of Arabic lines...",
                        icon: "arrow.left.arrow.right",
                        isOn: $settings.fixReversedPunctuation
                    )
                }
                .background(Self.innerGroupFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                // Bottom-left Done button
                HStack {
                    SubtitleSyncDoneButton(onDismiss: onDismiss)
                    Spacer()
                }
                .padding(.top, 2)
            }
            .padding(28)
            .frame(width: 820)
            .background(Color.auraPopoverSurface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
            .padding(.trailing, 80)
            .padding(.bottom, 48)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .onExitCommand {
            onDismiss()
        }
    }
}

// MARK: - Sync Leaf Controls (Genuine Native Liquid Glass & System Toggles)

private struct SubtitleSyncPillButton: View {
    let title: String
    var isDisabled: Bool = false
    var autoFocusOnAppear: Bool = false
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(AuraTypography.cardSubtitle.weight(.medium))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(minHeight: 28)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .disabled(isDisabled)
        .focused($isFocused)
        .onAppear {
            if autoFocusOnAppear && !isDisabled {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
    }
}

private struct SubtitleSyncToggleRow: View {
    let title: String
    let subtitle: String
    let icon: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 32)

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(subtitle)
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 76)
    }
}

private struct SubtitleSyncActionRow: View {
    let title: String
    let subtitle: String
    let icon: String
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                if isBusy {
                    ProgressView()
                        .frame(width: 32)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(.primary)
                        .frame(width: 32)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(subtitle)
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 16)

                Image(systemName: "arrow.right")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.roundedRectangle)
    }
}

private struct SubtitleSyncDoneButton: View {
    let onDismiss: () -> Void

    var body: some View {
        AuraNativeCapsuleButton(title: "Done", action: onDismiss)
            .controlSize(.small)
    }
}
