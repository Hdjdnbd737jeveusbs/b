import SwiftUI

// MARK: - Enlarged 10-Foot Sync to a Line Sheet (600pt Width, 74pt Rows, 28pt Font)

struct SyncToLineSheet: View {
    let cues: [AuraSubtitleCue]
    let currentTime: Double
    let currentOffset: Double
    let fixRTL: Bool
    let fixReversedPunctuation: Bool
    let onSelectCue: (AuraSubtitleCue) -> Void
    let onDismiss: () -> Void

    @FocusState private var focusedItem: LineFocusTarget?

    enum LineFocusTarget: Hashable {
        case cue(Int)
        case cancel
    }

    private var nearbyCues: [AuraSubtitleCue] {
        guard !cues.isEmpty else { return [] }
        let adjustedNow = currentTime - currentOffset
        let closestIndex = cues.enumerated().min(by: { lhs, rhs in
            abs(lhs.element.startTime - adjustedNow) < abs(rhs.element.startTime - adjustedNow)
        })?.offset ?? 0

        let start = max(0, closestIndex - 6)
        let end = min(cues.count - 1, closestIndex + 7)
        return Array(cues[start...end])
    }

    private var defaultCueId: Int? {
        let adjustedNow = currentTime - currentOffset
        return nearbyCues.min(by: {
            abs($0.startTime - adjustedNow) < abs($1.startTime - adjustedNow)
        })?.id
    }

    var body: some View {
        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Sync to a Line")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)

                    Spacer()

                    Text(formatTimestamp(currentTime))
                        .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.14), in: Capsule())
                }

                Divider().background(Color.white.opacity(0.16))

                if nearbyCues.isEmpty {
                    Text("No subtitle lines loaded for this track yet.")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                        .frame(maxWidth: .infinity, minHeight: 180, alignment: .center)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(spacing: 6) {
                                ForEach(nearbyCues) { cue in
                                    cueRow(for: cue)
                                        .id(cue.id)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .frame(maxHeight: 480)
                        .onAppear {
                            if let targetId = defaultCueId {
                                proxy.scrollTo(targetId, anchor: .center)
                            }
                        }
                    }
                }

                Divider().background(Color.white.opacity(0.14))

                HStack {
                    Button(action: onDismiss) {
                        Text("Cancel")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(focusedItem == .cancel ? Color.black : Color.white)
                            .padding(.horizontal, 28)
                            .frame(height: 68)
                            .background(
                                Capsule().fill(focusedItem == .cancel ? Color.white : Color.white.opacity(0.14))
                            )
                            .scaleEffect(focusedItem == .cancel ? 1.04 : 1.0)
                            .animation(.easeOut(duration: 0.14), value: focusedItem)
                    }
                    .buttonStyle(AuraButtonStyle())
                    .focusEffectDisabled()
                    .focused($focusedItem, equals: .cancel)

                    Spacer()

                    Text("Offset \(SubtitleSyncEngine.formatOffset(currentOffset))")
                        .font(.system(size: 22, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.65))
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
            .padding(.bottom, 64)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                if let targetId = defaultCueId {
                    focusedItem = .cue(targetId)
                } else {
                    focusedItem = .cancel
                }
            }
        }
        .onExitCommand {
            onDismiss()
        }
    }

    @ViewBuilder
    private func cueRow(for cue: AuraSubtitleCue) -> some View {
        let isFocused = focusedItem == .cue(cue.id)
        let isCurrentlyActive = cue.isActive(at: currentTime, offset: currentOffset)
        let displayLine = SubtitleProcessor.process(
            text: cue.text.replacingOccurrences(of: "\n", with: " "),
            isArabic: cue.isArabic,
            fixRTL: fixRTL,
            fixReversedPunctuation: fixReversedPunctuation
        )

        Button {
            onSelectCue(cue)
        } label: {
            HStack(alignment: .center, spacing: 14) {
                Text(formatTimestamp(cue.startTime))
                    .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(isFocused ? Color.black.opacity(0.75) : Color.white.opacity(0.68))
                    .frame(width: 82, alignment: .leading)

                Text(displayLine)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(isFocused ? Color.black : .white)
                    .lineLimit(1)
                    .multilineTextAlignment(cue.isArabic ? .trailing : .leading)
                    .frame(maxWidth: .infinity, alignment: cue.isArabic ? .trailing : .leading)
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 74)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isFocused ? Color.white : (isCurrentlyActive ? Color.white.opacity(0.14) : Color.clear))
            )
            .scaleEffect(isFocused ? 1.02 : 1.0)
            .animation(.easeOut(duration: 0.14), value: isFocused)
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
        .focused($focusedItem, equals: .cue(cue.id))
    }

    private func formatTimestamp(_ seconds: Double) -> String {
        let total = Int(max(0, seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }
}
