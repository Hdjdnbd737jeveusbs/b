import SwiftUI

// MARK: - Live Playback Stats Overlay (Top-Right Floating Telemetry HUD)

struct PlaybackStatsOverlay: View {
    let stats: PlaybackStats
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 8, height: 8)

                Text("Playback Stats")
                    .font(.headline.bold())
                    .foregroundStyle(Color.auraText)

                Spacer()

                Text(stats.activeEngine)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.92), in: Capsule())
            }

            Divider().background(Color.white.opacity(0.14))

            statSectionHeader("VIDEO")
            statRow(label: "Codec / Res", value: "\(stats.videoCodec) · \(stats.resolution)")
            statRow(label: "Dynamic Range", value: stats.dynamicRange)
            statRow(label: "Observed FPS", value: stats.observedFPS)
            statRow(label: "Dropped Frames", value: "\(stats.droppedFrames)")
                .contentTransition(.numericText())

            Divider().background(Color.white.opacity(0.10))

            statSectionHeader("AUDIO")
            statRow(label: "Codec", value: stats.audioCodec)
            statRow(label: "Channels / Rate", value: "\(stats.audioChannels) · \(stats.audioBitrate)")

            Divider().background(Color.white.opacity(0.10))

            statSectionHeader("STREAM & SYNC")
            statRow(label: "Forward Buffer", value: stats.forwardBuffer)
            statRow(label: "Throughput", value: stats.throughput)
            statRow(label: "A/V Sync Gap", value: stats.avSyncGap)
        }
        .padding(24)
        .frame(width: 520)
        .auraDarkGlass(cornerRadius: 20, usesRegularMaterial: true)
    }

    private func statSectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption2.bold())
            .tracking(1.2)
            .foregroundStyle(Color.auraSecondaryText)
    }

    private func statRow(label: String, value: String) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white.opacity(0.6))
            Spacer()
            Text(value)
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
        }
    }
}
