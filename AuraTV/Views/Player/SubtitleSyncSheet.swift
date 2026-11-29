import SwiftUI

// MARK: - Enlarged 10-Foot Subtitle Sync Panel (620pt Width, 72pt Rows, 28pt Font)

struct SubtitleSyncSheet: View {
    @Binding var settings: SubtitleSyncSettings
    var isSyncing: Bool = false
    var statusMessage: String? = nil
    let onSyncNow: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center) {
                    Text("Subtitle Sync")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)

                    Spacer()

                    Text(SubtitleSyncEngine.formatOffset(settings.manualOffset))
                        .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.14), in: Capsule())
                }

                if let statusMessage, !statusMessage.isEmpty {
                    Text(statusMessage)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(2)
                }

                // Stepper Pills (2 clean 10-foot rows inside 620pt panel)
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        SubtitleSyncPillButton(title: "− 0.1 s", autoFocusOnAppear: true) {
                            settings.manualOffset = SubtitleSyncEngine.adjustOffset(current: settings.manualOffset, delta: -0.1)
                        }
                        SubtitleSyncPillButton(title: "+ 0.1 s") {
                            settings.manualOffset = SubtitleSyncEngine.adjustOffset(current: settings.manualOffset, delta: 0.1)
                        }
                        SubtitleSyncPillButton(title: "↺ Reset") {
                            settings.manualOffset = SubtitleSyncEngine.resetOffset()
                        }
                    }

                    HStack(spacing: 10) {
                        SubtitleSyncPillButton(title: "− 1.0 s") {
                            settings.manualOffset = SubtitleSyncEngine.adjustOffset(current: settings.manualOffset, delta: -1.0)
                        }
                        SubtitleSyncPillButton(title: "+ 1.0 s") {
                            settings.manualOffset = SubtitleSyncEngine.adjustOffset(current: settings.manualOffset, delta: 1.0)
                        }
                    }
                }

                Divider().background(Color.white.opacity(0.16))

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        SubtitleSyncToggleRow(
                            title: "Auto Sync",
                            icon: "sparkles",
                            isOn: $settings.autoSyncEnabled
                        )

                        SubtitleSyncActionRow(
                            title: isSyncing ? "Syncing..." : "Sync Now",
                            icon: "waveform.and.magnifyingglass",
                            isBusy: isSyncing,
                            action: onSyncNow
                        )

                        SubtitleSyncToggleRow(
                            title: "Fix RTL",
                            icon: "text.alignright",
                            isOn: $settings.fixRTL
                        )

                        SubtitleSyncToggleRow(
                            title: "Fix Punctuation",
                            icon: "arrow.left.arrow.right",
                            isOn: $settings.fixReversedPunctuation
                        )
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 330)

                SubtitleSyncDoneButton(onDismiss: onDismiss)
            }
            .padding(26)
            .frame(width: 620)
            .background(Color.auraPlayerSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
            )
            .padding(.trailing, 70)
            .padding(.bottom, 56)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .onExitCommand {
            onDismiss()
        }
    }
}

private struct SubtitleSyncPillButton: View {
    let title: String
    var autoFocusOnAppear: Bool = false
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(isFocused ? Color.black : Color.white)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 68)
                .background(
                    isFocused ? Color.white : Color.white.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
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

private struct SubtitleSyncToggleRow: View {
    let title: String
    let icon: String
    @Binding var isOn: Bool

    @FocusState private var isFocused: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(isFocused ? Color.black : Color.white.opacity(0.88))
                    .frame(width: 28)

                Text(title)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(isFocused ? Color.black : Color.white)
                    .lineLimit(1)

                Spacer(minLength: 10)

                Text(isOn ? "On" : "Off")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(isFocused ? Color.black.opacity(0.75) : Color.white.opacity(0.68))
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

private struct SubtitleSyncActionRow: View {
    let title: String
    let icon: String
    let isBusy: Bool
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if isBusy {
                    ProgressView()
                        .tint(isFocused ? .black : .white)
                        .frame(width: 28)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(isFocused ? Color.black : Color.white.opacity(0.88))
                        .frame(width: 28)
                }

                Text(title)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(isFocused ? Color.black : Color.white)
                    .lineLimit(1)

                Spacer(minLength: 10)

                Image(systemName: "arrow.right")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(isFocused ? Color.black.opacity(0.7) : Color.white.opacity(0.55))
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

private struct SubtitleSyncDoneButton: View {
    let onDismiss: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: onDismiss) {
            Text("Done")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(isFocused ? .black : .white)
                .frame(maxWidth: .infinity, minHeight: 70)
                .background(isFocused ? Color.white : Color.white.opacity(0.14), in: Capsule())
        }
        .buttonStyle(PlayerPlainButtonStyle())
        .focusEffectDisabled()
        .focused($isFocused)
    }
}
