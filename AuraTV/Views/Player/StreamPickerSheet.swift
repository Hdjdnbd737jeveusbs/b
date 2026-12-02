import SwiftUI

// MARK: - Stream Picker Sheet (Dark Cinema Glassmorphic Stream Selector)

struct StreamPickerSheet: View {
    let title: String
    let streams: [StremioStream]
    var selectedStream: StremioStream? = nil
    var preferredQuality: String = "4K"
    var isLoadingMore: Bool = false
    let onSelect: (StremioStream) -> Void
    let onDismiss: () -> Void

    @FocusState private var focusedControl: PickerFocus?

    enum PickerFocus: Hashable {
        case autoBest
        case stream(String)
        case cancel
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 26) {
                // Header + Quick Play Best Preferred Quality CTA
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 16) {
                            Text("Select Stream")
                                .font(.system(size: 48, weight: .bold))
                                .foregroundStyle(.white)

                            if isLoadingMore {
                                HStack(spacing: 8) {
                                    ProgressView()
                                        .tint(.white)
                                    Text("Loading more addons...")
                                        .font(.system(size: 18, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.72))
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .auraLiquidGlass(in: Capsule())
                            }
                        }

                        Text(title)
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white.opacity(0.68))
                    }

                    Spacer()

                    if let first = streams.first(where: { $0.url != nil && !($0.url?.isEmpty ?? true) }) {
                        Button {
                            onSelect(first)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "bolt.fill")
                                Text("Play First Stream")
                            }
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 28)
                            .padding(.vertical, 16)
                            .background(Color.white, in: Capsule())
                            .scaleEffect(focusedControl == .autoBest ? 1.04 : 1.0)
                            .animation(.easeOut(duration: 0.10), value: focusedControl)
                        }
                        .buttonStyle(PlayerPlainButtonStyle())
                        .focusEffectDisabled()
                        .focused($focusedControl, equals: .autoBest)
                    }
                }
                .focusSection()

                // Stream list (LazyVStack + isolated leaf @FocusState for locked 60fps scrolling)
                streamsList
                    .focusSection()

                Button(action: onDismiss) {
                    Text("Close")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(focusedControl == .cancel ? .black : .white)
                        .padding(.horizontal, 40)
                        .padding(.vertical, 15)
                        .background {
                            if focusedControl == .cancel {
                                Capsule().fill(Color.white)
                            } else {
                                Color.clear.auraLiquidGlass(in: Capsule(), interactive: true)
                            }
                        }
                        .scaleEffect(focusedControl == .cancel ? 1.04 : 1.0)
                        .animation(.easeOut(duration: 0.10), value: focusedControl)
                }
                .buttonStyle(PlayerPlainButtonStyle())
                .focusEffectDisabled()
                .focused($focusedControl, equals: .cancel)
            }
            .padding(65)
        }
        .onExitCommand {
            onDismiss()
        }
    }

    @ViewBuilder
    private var streamsList: some View {
        if streams.isEmpty {
            VStack(spacing: 14) {
                if isLoadingMore {
                    Spacer()
                    ProgressView()
                        .scaleEffect(1.5)
                        .tint(.white)
                    Text("Fetching Streams...")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                } else {
                    ContentUnavailableView {
                        Label("No Streams Available", systemImage: "play.slash")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(.white)
                    } description: {
                        Text("Configure a valid AIOStreams, Stremio, or Nuvio manifest URL in Settings → Servers & Accounts.")
                            .font(.system(size: 20))
                            .foregroundStyle(Color.auraSecondaryText)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(streams.enumerated()), id: \.offset) { idx, stream in
                        StreamRowView(
                            stream: stream,
                            parsed: stream.parsedInfo,
                            isActive: selectedStream?.id == stream.id,
                            onSelect: { onSelect(stream) }
                        )
                        .equatable()
                        .id("\(idx)_\(stream.id)")
                    }
                }
            }
            .auraSoftScrollEdge(.vertical)
        }
    }
}

// MARK: - Stream Row View (Isolated Leaf @FocusState for 60fps Scrolling)

private struct StreamRowView: View, Equatable {
    let stream: StremioStream
    let parsed: ParsedStreamInfo
    let isActive: Bool
    let onSelect: () -> Void

    @FocusState private var isFocused: Bool

    static func == (lhs: StreamRowView, rhs: StreamRowView) -> Bool {
        lhs.stream.id == rhs.stream.id &&
        lhs.parsed == rhs.parsed &&
        lhs.isActive == rhs.isActive
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 18) {
                if isActive {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(isFocused ? .black : .green)
                }

                VStack(alignment: .leading, spacing: 6) {
                    if let provider = parsed.providerName, !provider.isEmpty {
                        Text(provider)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(isFocused ? Color.black : Color.white)
                            .lineLimit(1)
                    }

                    let details = stream.displayDetails
                    if !details.isEmpty {
                        Text(details)
                            .font(.system(size: 19))
                            .foregroundStyle(isFocused ? Color.black.opacity(0.75) : Color.white.opacity(0.68))
                            .lineLimit(2)
                    }
                }

                Spacer()

                HStack(spacing: 8) {
                    if parsed.resolution != .unknown {
                        BadgeView(text: parsed.resolution.displayName, style: isFocused ? .darkPill : .filled, fontSize: 13)
                    }
                    if parsed.isCached {
                        BadgeView(text: "⚡ Cached", style: isFocused ? .darkPill : .filled, fontSize: 13)
                    }
                    if let release = parsed.releaseType {
                        BadgeView(text: release, style: isFocused ? .darkPill : .outlined, fontSize: 13)
                    }
                    if let hdr = parsed.hdrType {
                        BadgeView(text: hdr.displayName, style: isFocused ? .darkPill : .outlined, fontSize: 13)
                    }
                    if let audio = parsed.audioCodec {
                        BadgeView(text: audio, style: isFocused ? .darkPill : .outlined, fontSize: 13)
                    }
                    if let size = parsed.fileSize {
                        Text(size)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(isFocused ? Color.black.opacity(0.8) : Color.white.opacity(0.65))
                    }
                }
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 18)
            .background {
                if isFocused {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.white)
                } else {
                    Color.clear.auraLiquidGlass(
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous),
                        interactive: true
                    )
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isFocused ? Color.white : Color.white.opacity(0.14), lineWidth: isFocused ? 2.5 : 1)
            )
        }
        .buttonStyle(PlayerPlainButtonStyle())
        .focusEffectDisabled()
        .focused($isFocused)
    }
}
