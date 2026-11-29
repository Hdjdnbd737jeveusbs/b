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

    private struct PreparedCueItem: Identifiable {
        let cue: AuraSubtitleCue
        let displayLine: String
        let timestampLabel: String
        let isCurrentlyActive: Bool
        var id: Int { cue.id }
    }

    @State private var preparedItems: [PreparedCueItem] = []
    @State private var defaultCueId: Int? = nil

    var body: some View {
        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Sync to a Line")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)

                    Spacer()

                    Text(Self.formatTimestamp(currentTime))
                        .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.14), in: Capsule())
                }

                Divider().background(Color.white.opacity(0.16))

                if preparedItems.isEmpty {
                    Text("No subtitle lines loaded for this track yet.")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                        .frame(maxWidth: .infinity, minHeight: 180, alignment: .center)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(spacing: 6) {
                                ForEach(preparedItems) { item in
                                    SyncToLineCueRow(
                                        timestampLabel: item.timestampLabel,
                                        displayLine: item.displayLine,
                                        isArabic: item.cue.isArabic,
                                        isCurrentlyActive: item.isCurrentlyActive,
                                        autoFocusOnAppear: item.id == defaultCueId
                                    ) {
                                        onSelectCue(item.cue)
                                    }
                                    .id(item.id)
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
                    SyncToLineCancelButton(
                        autoFocusOnAppear: preparedItems.isEmpty,
                        onDismiss: onDismiss
                    )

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
            prepareSnapshotIfNeeded()
        }
        .onExitCommand {
            onDismiss()
        }
    }

    private func prepareSnapshotIfNeeded() {
        guard preparedItems.isEmpty, !cues.isEmpty else { return }
        let adjustedNow = currentTime - currentOffset
        let closestIndex = cues.enumerated().min(by: { lhs, rhs in
            abs(lhs.element.startTime - adjustedNow) < abs(rhs.element.startTime - adjustedNow)
        })?.offset ?? 0

        let start = max(0, closestIndex - 6)
        let end = min(cues.count - 1, closestIndex + 7)
        let slice = cues[start...end]

        defaultCueId = slice.min(by: {
            abs($0.startTime - adjustedNow) < abs($1.startTime - adjustedNow)
        })?.id

        preparedItems = slice.map { cue in
            PreparedCueItem(
                cue: cue,
                displayLine: SubtitleProcessor.process(
                    text: cue.text.replacingOccurrences(of: "\n", with: " "),
                    isArabic: cue.isArabic,
                    fixRTL: fixRTL,
                    fixReversedPunctuation: fixReversedPunctuation
                ),
                timestampLabel: Self.formatTimestamp(cue.startTime),
                isCurrentlyActive: cue.isActive(at: currentTime, offset: currentOffset)
            )
        }
    }

    private static func formatTimestamp(_ seconds: Double) -> String {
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

private struct SyncToLineCueRow: View {
    let timestampLabel: String
    let displayLine: String
    let isArabic: Bool
    let isCurrentlyActive: Bool
    var autoFocusOnAppear: Bool = false
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 14) {
                Text(timestampLabel)
                    .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(isFocused ? Color.black.opacity(0.75) : Color.white.opacity(0.68))
                    .frame(width: 82, alignment: .leading)

                Text(displayLine)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(isFocused ? Color.black : .white)
                    .lineLimit(1)
                    .multilineTextAlignment(isArabic ? .trailing : .leading)
                    .frame(maxWidth: .infinity, alignment: isArabic ? .trailing : .leading)
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 74)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isFocused ? Color.white : (isCurrentlyActive ? Color.white.opacity(0.14) : Color.clear))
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

private struct SyncToLineCancelButton: View {
    var autoFocusOnAppear: Bool = false
    let onDismiss: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: onDismiss) {
            Text("Cancel")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(isFocused ? Color.black : Color.white)
                .padding(.horizontal, 28)
                .frame(height: 68)
                .background(
                    Capsule().fill(isFocused ? Color.white : Color.white.opacity(0.14))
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
