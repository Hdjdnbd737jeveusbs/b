import SwiftUI

// MARK: - Verified Stream Card Formatting Helper (Zero Fabricated Capabilities)

struct AuraStreamCardPresentation: Equatable, Sendable {
    let headline: String
    let detailLine: String?
    let sourceLine: String?
    let isCached: Bool
}

enum AuraStreamPresentationHelper {
    /// Derives concise 3-line stream card metadata strictly from verified parsed `StremioStream` properties.
    /// Never invents 4K, Dolby Vision, HDR, audio channels, codecs, or cache claims not present on the stream.
    static func cardPresentation(for stream: StremioStream, index: Int) -> AuraStreamCardPresentation {
        let parsed = stream.parsedInfo

        var headlineParts: [String] = []
        if parsed.resolution != .unknown {
            headlineParts.append(parsed.resolution.displayName)
        }
        if let hdr = parsed.hdrType {
            headlineParts.append(hdr.displayName)
        }

        let headline: String
        if !headlineParts.isEmpty {
            headline = headlineParts.joined(separator: " · ")
        } else {
            let fallbackTitle = cleanedTitleLine(from: stream)
            headline = fallbackTitle ?? "Stream \(index + 1)"
        }

        let detailParts = [
            parsed.audioCodec,
            parsed.releaseType,
            parsed.fileSize
        ].compactMap { value -> String? in
            guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
                return nil
            }
            return trimmed
        }
        let detailLine = detailParts.isEmpty ? nil : detailParts.joined(separator: " · ")

        var sourceParts: [String] = []
        if let provider = cleanedProviderName(from: parsed.providerName) {
            sourceParts.append(provider)
        }
        if parsed.isCached {
            sourceParts.append("Cached")
        }
        let sourceLine = sourceParts.isEmpty ? nil : sourceParts.joined(separator: " · ")

        return AuraStreamCardPresentation(
            headline: headline,
            detailLine: detailLine,
            sourceLine: sourceLine,
            isCached: parsed.isCached
        )
    }

    /// Selects the auto-preferred stream using AuraTV's existing `StreamAutoSelector` without altering source order.
    static func bestStream(in streams: [StremioStream]) -> StremioStream? {
        StreamAutoSelector.selectBestStream(from: streams)
            ?? streams.first(where: { stream in
                guard let url = stream.url?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
                return !url.isEmpty
            })
    }

    static func resolveArtworkURL(pathOrURL: String?, size: String = "w1280") -> URL? {
        guard let raw = pathOrURL?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            return URL(string: raw)
        }
        return TMDBService.shared.imageURL(path: raw, size: size)
    }

    private static func cleanedTitleLine(from stream: StremioStream) -> String? {
        for raw in [stream.title, stream.description, stream.name] {
            guard let candidate = raw?
                .components(separatedBy: .newlines)
                .first?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !candidate.isEmpty else {
                continue
            }
            return candidate
        }
        return nil
    }

    private static func cleanedProviderName(from rawProvider: String?) -> String? {
        guard let rawProvider else { return nil }
        let cleaned = rawProvider
            .replacingOccurrences(of: "⚡", with: "")
            .replacingOccurrences(of: "💾", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }
}

// MARK: - Stream Picker Sheet (Approved Hero Backdrop + Compact Floating Bottom Dock)

struct StreamPickerSheet: View {
    let title: String
    let streams: [StremioStream]
    var selectedStream: StremioStream? = nil
    var isLoadingMore: Bool = false
    var subtitle: String? = nil
    var mediaType: String = "movie"
    var tmdbId: Int? = nil
    var backdropPath: String? = nil
    var posterPath: String? = nil
    var logoPath: String? = nil
    var metadataText: String? = nil
    var contextBadgeText: String? = nil
    var errorMessage: String? = nil
    var onRetry: (() -> Void)? = nil
    let onSelect: (StremioStream) -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var focusedControl: PickerFocus?
    @State private var didApplyInitialFocus = false

    enum PickerFocus: Hashable {
        case playBest
        case close
        case retry
        case stream(Int)
    }

    private var heroArtworkURL: URL? {
        AuraStreamPresentationHelper.resolveArtworkURL(pathOrURL: backdropPath, size: "w1280")
            ?? AuraStreamPresentationHelper.resolveArtworkURL(pathOrURL: posterPath, size: "w1280")
    }

    private var bestPlayableStream: StremioStream? {
        AuraStreamPresentationHelper.bestStream(in: streams)
    }

    private var initialFocusTarget: PickerFocus? {
        if let firstPlayableIdx = streams.firstIndex(where: { !($0.url?.isEmpty ?? true) }) ?? (streams.isEmpty ? nil : 0) {
            return .stream(firstPlayableIdx)
        }
        if errorMessage != nil && onRetry != nil {
            return .retry
        }
        return .close
    }

    private var effectiveSubtitle: String {
        if let subtitle, !subtitle.isEmpty {
            return subtitle
        }
        return title
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()

            upperBackdropLayer

            bottomDockPanel
                .padding(.horizontal, 48)
                .padding(.bottom, 40)
        }
        .ignoresSafeArea()
        .defaultFocus($focusedControl, initialFocusTarget)
        .onAppear {
            guard !didApplyInitialFocus, focusedControl == nil else { return }
            didApplyInitialFocus = true
            focusedControl = initialFocusTarget
        }
        .onChange(of: streams.count) { oldCount, newCount in
            if oldCount == 0 && newCount > 0 {
                focusedControl = .stream(0)
            }
        }
        .onExitCommand {
            onDismiss()
        }
    }

    // MARK: - Upper Cinematic Hero Context

    private var upperBackdropLayer: some View {
        GeometryReader { geometry in
            let height = geometry.size.height

            ZStack(alignment: .bottomLeading) {
                if let heroArtworkURL {
                    AuraCachedImage(
                        url: heroArtworkURL,
                        targetSize: CGSize(width: 1920, height: 840),
                        cropToFill: true,
                        keepPreviousWhileLoading: true,
                        crossfadeDuration: reduceMotion ? 0.0 : 0.25
                    ) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: geometry.size.width, height: height * 0.72, alignment: .top)
                            .clipped()
                    } placeholder: {
                        Color.auraSurface
                            .frame(width: geometry.size.width, height: height * 0.72)
                    }
                } else {
                    LinearGradient(
                        colors: [Color.auraSurface, Color.black],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(width: geometry.size.width, height: height * 0.72)
                }

                AuraCinematicScrim.detailLeftScrim
                    .frame(width: geometry.size.width, height: height * 0.72)

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.22),
                        .init(color: Color.black.opacity(0.62), location: 0.54),
                        .init(color: Color.black, location: 0.78),
                        .init(color: Color.black, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 14) {
                    if let tmdbId, tmdbId > 0 {
                        TitleLogoView(
                            title: title,
                            mediaType: mediaType == "series" ? "tv" : "movie",
                            tmdbId: tmdbId,
                            preloadedLogoPath: logoPath,
                            maxWidth: 520,
                            maxHeight: 118,
                            fallbackFontSize: 52,
                            alignment: .leading
                        )
                    } else {
                        Text(title)
                            .font(.system(size: 52, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                    }

                    if let metadataText, !metadataText.isEmpty {
                        Text(metadataText)
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.78))
                            .lineLimit(1)
                    }

                    if let contextBadgeText, !contextBadgeText.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: AuraSymbols.play)
                                .font(.system(size: 14, weight: .bold))
                            Text(contextBadgeText)
                                .font(.system(size: 18, weight: .semibold))
                        }
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(
                            reduceTransparency ? AuraColorSystem.reducedTransparencySurface : Color.white.opacity(0.12),
                            in: Capsule(style: .continuous)
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.20), lineWidth: 1)
                        )
                    }
                }
                .frame(maxWidth: geometry.size.width * 0.56, alignment: .leading)
                .padding(.leading, AuraDesignMetrics.screenHorizontalInset)
                .padding(.bottom, 340)
            }
            .frame(width: geometry.size.width, height: height, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: - Compact Floating Bottom Presentation Dock Panel

    private var bottomDockPanel: some View {
        VStack(alignment: .leading, spacing: 20) {
            dockHeaderBar

            dockContentRow
        }
        .padding(.horizontal, 36)
        .padding(.vertical, 26)
        .auraNativeGlassContainerSurface(cornerRadius: 28)
    }

    private var dockHeaderBar: some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    Text("Select Stream")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.white)

                    if isLoadingMore && !streams.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                            Text("Finding more sources...")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.74))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.10), in: Capsule(style: .continuous))
                    }
                }

                Text(effectiveSubtitle)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(AuraColorSystem.metadataGray)
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 12) {
                if let best = bestPlayableStream {
                    AuraNativeCapsuleButton(title: "Play Best", prominent: false) {
                        onSelect(best)
                    }
                    .controlSize(.small)
                    .focused($focusedControl, equals: .playBest)
                    .accessibilityIdentifier("stream-picker-play-first")
                    .accessibilityLabel("Play Best")
                    .accessibilityHint("Starts the top compatible stream immediately")
                }

                Button(action: onDismiss) {
                    Image(systemName: AuraSymbols.dismiss)
                        .font(AuraTypography.actionLabel)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.small)
                .focused($focusedControl, equals: .close)
                .accessibilityIdentifier("stream-picker-close")
                .accessibilityLabel("Close")
            }
        }
        .focusSection()
    }

    @ViewBuilder
    private var dockContentRow: some View {
        if let errorMessage, streams.isEmpty && !isLoadingMore {
            HStack(spacing: 18) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.white.opacity(0.84))

                VStack(alignment: .leading, spacing: 4) {
                    Text("Unable to Load Streams")
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(.white)
                    Text(errorMessage)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(AuraColorSystem.metadataGray)
                        .lineLimit(2)
                }

                Spacer()

                if let onRetry {
                    AuraNativeCapsuleButton(title: "Retry", systemImage: AuraSymbols.rewatch, prominent: true, action: onRetry)
                        .controlSize(.small)
                        .focused($focusedControl, equals: .retry)
                        .accessibilityIdentifier("stream-picker-retry")
                }
            }
            .frame(maxWidth: .infinity, minHeight: 136, alignment: .leading)
            .padding(.horizontal, 12)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("stream-picker-error-state")
        } else if streams.isEmpty {
            if isLoadingMore {
                HStack(spacing: 18) {
                    ProgressView()
                        .scaleEffect(1.25)
                        .tint(.white)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Searching Streams...")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(.white)
                        Text("Checking configured AIOStreams and addon providers...")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(AuraColorSystem.metadataGray)
                    }

                    Spacer()
                }
                .frame(maxWidth: .infinity, minHeight: 136, alignment: .leading)
                .padding(.horizontal, 12)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("stream-picker-loading-state")
            } else {
                HStack(spacing: 18) {
                    Image(systemName: "play.slash")
                        .font(.system(size: 30))
                        .foregroundStyle(.white.opacity(0.45))

                    VStack(alignment: .leading, spacing: 4) {
                        Text("No Streams Available")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(.white)
                        Text("Configure a valid AIOStreams, Stremio, or Nuvio manifest URL in Settings → Servers & Accounts.")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(AuraColorSystem.metadataGray)
                            .lineLimit(2)
                    }

                    Spacer()

                    if let onRetry {
                        AuraNativeCapsuleButton(title: "Retry", systemImage: AuraSymbols.rewatch, action: onRetry)
                            .controlSize(.small)
                            .focused($focusedControl, equals: .retry)
                            .accessibilityIdentifier("stream-picker-retry")
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 136, alignment: .leading)
                .padding(.horizontal, 12)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("stream-picker-empty-state")
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                ScrollViewReader { proxy in
                    LazyHStack(spacing: 24) {
                        ForEach(Array(streams.enumerated()), id: \.offset) { idx, stream in
                            StreamPickerCardView(
                                index: idx,
                                stream: stream,
                                isActive: selectedStream?.id == stream.id,
                                isFocused: focusedControl == .stream(idx),
                                presentation: AuraStreamPresentationHelper.cardPresentation(for: stream, index: idx),
                                onSelect: { onSelect(stream) }
                            )
                            .equatable()
                            .focused($focusedControl, equals: .stream(idx))
                            .id(idx)
                        }
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 6)
                    .onChange(of: focusedControl) { _, target in
                        if case .stream(let idx) = target {
                            withAnimation(AuraAccessibility.effectiveAnimation(.easeInOut(duration: 0.18), reduceMotion: reduceMotion)) {
                                proxy.scrollTo(idx, anchor: .center)
                            }
                        }
                    }
                }
            }
            .scrollClipDisabled()
            .frame(height: 158)
            .focusSection()
        }
    }
}

// MARK: - Horizontal Stream Card (4 Across Primary Dock Viewport)

private struct StreamPickerCardView: View, Equatable {
    let index: Int
    let stream: StremioStream
    let isActive: Bool
    let isFocused: Bool
    let presentation: AuraStreamCardPresentation
    let onSelect: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    static func == (lhs: StreamPickerCardView, rhs: StreamPickerCardView) -> Bool {
        lhs.index == rhs.index &&
        lhs.stream == rhs.stream &&
        lhs.isActive == rhs.isActive &&
        lhs.isFocused == rhs.isFocused &&
        lhs.presentation == rhs.presentation
    }

    private var primaryColor: Color {
        isFocused ? .black : .white
    }

    private var secondaryColor: Color {
        isFocused ? Color.black.opacity(0.76) : Color.white.opacity(0.84)
    }

    private var tertiaryColor: Color {
        isFocused ? Color.black.opacity(0.58) : AuraColorSystem.metadataGray
    }

    private var cardBackground: Color {
        if isFocused {
            return .white
        }
        return reduceTransparency ? AuraColorSystem.reducedTransparencySurface : Color.white.opacity(0.08)
    }

    private var borderStrokeColor: Color {
        if isFocused {
            return .clear
        }
        return Color.white.opacity(isActive ? 0.45 : 0.14)
    }

    private var cardAccessibilityLabel: String {
        [presentation.headline, presentation.detailLine, presentation.sourceLine]
            .compactMap { $0 }
            .joined(separator: ", ")
    }

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    if isActive {
                        Image(systemName: AuraSymbols.watchedFill)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(isFocused ? Color.black : Color.white)
                    }

                    Text(presentation.headline)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(primaryColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                if let detailLine = presentation.detailLine {
                    Text(detailLine)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(secondaryColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                if let sourceLine = presentation.sourceLine {
                    Text(sourceLine)
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(tertiaryColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(width: 412, height: 132)
            .background(cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(borderStrokeColor, lineWidth: isActive ? 1.5 : 1.0)
            )
            .auraNativeArtworkFocusShape(cornerRadius: 16)
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("stream-card-\(index)")
        .accessibilityLabel(cardAccessibilityLabel)
        .accessibilityValue(isActive ? "Current" : "")
        .accessibilityHint("Starts playback using this stream")
    }
}
