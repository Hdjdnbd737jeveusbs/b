import SwiftUI

// MARK: - Enlarged 10-Foot Subtitle Sync Panel (620pt Width, 72pt Rows, 28pt Font)

struct SubtitleSyncSheet: View {
    @Binding var settings: SubtitleSyncSettings
    var isSyncing: Bool = false
    var statusMessage: String? = nil
    let onSyncNow: () -> Void
    let onDismiss: () -> Void

    @FocusState private var focusedItem: SyncControl?

    enum SyncControl: Hashable {
        case earlierSmall
        case laterSmall
        case earlierLarge
        case laterLarge
        case reset
        case autoSync
        case syncNow
        case fixRTL
        case fixPunctuation
        case done
    }

    var body: some View {
        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 16) {
                // Header + Large Offset Readout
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
                        syncPill(title: "− 0.1 s", control: .earlierSmall) {
                            settings.manualOffset = SubtitleSyncEngine.adjustOffset(current: settings.manualOffset, delta: -0.1)
                        }
                        syncPill(title: "+ 0.1 s", control: .laterSmall) {
                            settings.manualOffset = SubtitleSyncEngine.adjustOffset(current: settings.manualOffset, delta: 0.1)
                        }
                        syncPill(title: "↺ Reset", control: .reset) {
                            settings.manualOffset = SubtitleSyncEngine.resetOffset()
                        }
                    }

                    HStack(spacing: 10) {
                        syncPill(title: "− 1.0 s", control: .earlierLarge) {
                            settings.manualOffset = SubtitleSyncEngine.adjustOffset(current: settings.manualOffset, delta: -1.0)
                        }
                        syncPill(title: "+ 1.0 s", control: .laterLarge) {
                            settings.manualOffset = SubtitleSyncEngine.adjustOffset(current: settings.manualOffset, delta: 1.0)
                        }
                    }
                }

                Divider().background(Color.white.opacity(0.16))

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        compactToggleRow(
                            title: "Auto Sync",
                            icon: "sparkles",
                            isOn: $settings.autoSyncEnabled,
                            control: .autoSync
                        )

                        compactActionRow(
                            title: isSyncing ? "Syncing..." : "Sync Now",
                            icon: "waveform.and.magnifyingglass",
                            isBusy: isSyncing,
                            control: .syncNow,
                            action: onSyncNow
                        )

                        compactToggleRow(
                            title: "Fix RTL",
                            icon: "text.alignright",
                            isOn: $settings.fixRTL,
                            control: .fixRTL
                        )

                        compactToggleRow(
                            title: "Fix Punctuation",
                            icon: "arrow.left.arrow.right",
                            isOn: $settings.fixReversedPunctuation,
                            control: .fixPunctuation
                        )
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 330)

                Button(action: onDismiss) {
                    Text("Done")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(focusedItem == .done ? .black : .white)
                        .frame(maxWidth: .infinity, minHeight: 70)
                        .background(focusedItem == .done ? Color.white : Color.white.opacity(0.14), in: Capsule())
                        .scaleEffect(focusedItem == .done ? 1.03 : 1.0)
                        .animation(.easeOut(duration: 0.14), value: focusedItem)
                }
                .buttonStyle(AuraButtonStyle())
                .focusEffectDisabled()
                .focused($focusedItem, equals: .done)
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
        .defaultFocus($focusedItem, .earlierSmall)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                focusedItem = .earlierSmall
            }
        }
        .onExitCommand {
            onDismiss()
        }
    }

    // MARK: - 10-Foot Sync Pill

    @ViewBuilder
    private func syncPill(title: String, control: SyncControl, action: @escaping () -> Void) -> some View {
        let isFocused = focusedItem == control

        Button(action: action) {
            Text(title)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(isFocused ? Color.black : Color.white)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 68)
                .background(isFocused ? Color.white : Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .scaleEffect(isFocused ? 1.04 : 1.0)
                .animation(.easeOut(duration: 0.14), value: isFocused)
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
        .focused($focusedItem, equals: control)
    }

    // MARK: - Enlarged 72pt Toggle & Action Rows

    @ViewBuilder
    private func compactToggleRow(
        title: String,
        icon: String,
        isOn: Binding<Bool>,
        control: SyncControl
    ) -> some View {
        let isFocused = focusedItem == control

        Button { isOn.wrappedValue.toggle() } label: {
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

                Text(isOn.wrappedValue ? "On" : "Off")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(isFocused ? Color.black.opacity(0.75) : Color.white.opacity(0.68))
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
        .focused($focusedItem, equals: control)
    }

    @ViewBuilder
    private func compactActionRow(
        title: String,
        icon: String,
        isBusy: Bool,
        control: SyncControl,
        action: @escaping () -> Void
    ) -> some View {
        let isFocused = focusedItem == control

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
            .scaleEffect(isFocused ? 1.02 : 1.0)
            .animation(.easeOut(duration: 0.14), value: isFocused)
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
        .focused($focusedItem, equals: control)
    }
}
