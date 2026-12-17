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

// MARK: - Progressive Stream Identity & Stable Focus Reconciliation

struct AuraIdentifiedStream: Equatable, Identifiable, Sendable {
    let stableId: String
    let index: Int
    let stream: StremioStream

    var id: String { stableId }
}

enum AuraStreamPickerIdentity {
    static func stableBaseKey(for stream: StremioStream) -> String {
        if let url = stream.url?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty {
            return "url:\(url)"
        }
        if let hash = stream.infoHash?.trimmingCharacters(in: .whitespacesAndNewlines), !hash.isEmpty {
            return "hash:\(hash.lowercased()):\(stream.fileIdx ?? -1)"
        }
        let name = stream.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = stream.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let desc = stream.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return "meta:\(name)|\(title)|\(desc)"
    }

    static func identify(_ streams: [StremioStream]) -> [AuraIdentifiedStream] {
        var counts: [String: Int] = [:]
        var identified: [AuraIdentifiedStream] = []
        identified.reserveCapacity(streams.count)
        for (idx, stream) in streams.enumerated() {
            let base = stableBaseKey(for: stream)
            let occurrence = (counts[base] ?? 0) + 1
            counts[base] = occurrence
            let uniqueKey = occurrence == 1 ? base : "\(base)#\(occurrence)"
            identified.append(AuraIdentifiedStream(stableId: uniqueKey, index: idx, stream: stream))
        }
        return identified
    }

    static func matchesSelected(_ candidate: StremioStream, selected: StremioStream?) -> Bool {
        guard let selected else { return false }
        return stableBaseKey(for: candidate) == stableBaseKey(for: selected)
    }
}

enum AuraStreamPickerFocusDecision: Equatable, Sendable {
    case stream(String)
    case retry
    case close
    case keepCurrent
}

enum AuraStreamPickerFocusResolver {
    static func initialFocus(
        in items: [AuraIdentifiedStream],
        selectedStream: StremioStream?,
        hasError: Bool,
        canRetry: Bool
    ) -> AuraStreamPickerFocusDecision {
        if let selected = selectedStream,
           let matched = items.first(where: { AuraStreamPickerIdentity.matchesSelected($0.stream, selected: selected) }) {
            return .stream(matched.stableId)
        }
        if let firstPlayable = items.first(where: { !($0.stream.url?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }) {
            return .stream(firstPlayable.stableId)
        }
        if let first = items.first {
            return .stream(first.stableId)
        }
        if hasError && canRetry {
            return .retry
        }
        return .close
    }

    static func reconcileFocus(
        currentFocusedStreamId: String?,
        previousItems: [AuraIdentifiedStream],
        newItems: [AuraIdentifiedStream],
        selectedStream: StremioStream?,
        hasError: Bool,
        canRetry: Bool
    ) -> AuraStreamPickerFocusDecision {
        if let currentId = currentFocusedStreamId {
            // Focus stays strictly locked on the same stream across insertions and reorderings.
            if newItems.contains(where: { $0.stableId == currentId }) {
                return .stream(currentId)
            }
            // If the previously focused stream disappeared, choose the closest surviving neighbor.
            if !newItems.isEmpty {
                if let oldIndex = previousItems.firstIndex(where: { $0.stableId == currentId }) {
                    let clampedIndex = min(oldIndex, newItems.count - 1)
                    return .stream(newItems[clampedIndex].stableId)
                }
                return initialFocus(in: newItems, selectedStream: selectedStream, hasError: hasError, canRetry: canRetry)
            }
            return (hasError && canRetry) ? .retry : .close
        }

        // First stream(s) arrived from an empty loading state.
        if previousItems.isEmpty && !newItems.isEmpty {
            return initialFocus(in: newItems, selectedStream: selectedStream, hasError: hasError, canRetry: canRetry)
        }
        return .keepCurrent
    }
}

// MARK: - Stream Picker Sheet (Cinematic Header and Full-Width Source Shelf)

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
    @State private var availablePickerWidth: CGFloat = 0
    @State private var didApplyInitialFocus = false
    @State private var lastIdentifiedStreams: [AuraIdentifiedStream] = []

    enum PickerFocus: Hashable {
        case playBest
        case close
        case retry
        case stream(String)
    }

    private var identifiedStreams: [AuraIdentifiedStream] {
        AuraStreamPickerIdentity.identify(streams)
    }

    private var heroArtworkURLs: [URL] {
        AuraArtworkURLBuilder.candidateURLs(
            paths: [backdropPath, posterPath],
            role: .streamPickerBackdrop
        )
    }

    private var bestPlayableStream: StremioStream? {
        AuraStreamPresentationHelper.bestStream(in: streams)
    }

    private var initialFocusTarget: PickerFocus? {
        pickerFocus(from: AuraStreamPickerFocusResolver.initialFocus(
            in: identifiedStreams,
            selectedStream: selectedStream,
            hasError: errorMessage != nil,
            canRetry: onRetry != nil
        ))
    }

    private var focusedStreamStableId: String? {
        if case .stream(let stableId) = focusedControl {
            return stableId
        }
        return nil
    }

    private func pickerFocus(from decision: AuraStreamPickerFocusDecision) -> PickerFocus? {
        switch decision {
        case .stream(let stableId): return .stream(stableId)
        case .retry: return .retry
        case .close: return .close
        case .keepCurrent: return focusedControl
        }
    }

    private var effectiveSubtitle: String {
        if let subtitle, !subtitle.isEmpty {
            return subtitle
        }
        return title
    }

    var body: some View {
        let currentItems = identifiedStreams
        let streamIdentitySignature = currentItems.map(\.stableId)

        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()

            upperBackdropLayer

            bottomDockPanel(items: currentItems, horizontalInset: dockHorizontalInset)
        }
        // Measure the laid-out system sheet without replacing its content's sizing behavior.
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            availablePickerWidth = width
        }
        .ignoresSafeArea()
        .defaultFocus($focusedControl, initialFocusTarget)
        .onAppear {
            lastIdentifiedStreams = currentItems
            guard !didApplyInitialFocus, focusedControl == nil else { return }
            didApplyInitialFocus = true
            focusedControl = initialFocusTarget
        }
        .onChange(of: streamIdentitySignature) { _, _ in
            let decision = AuraStreamPickerFocusResolver.reconcileFocus(
                currentFocusedStreamId: focusedStreamStableId,
                previousItems: lastIdentifiedStreams,
                newItems: currentItems,
                selectedStream: selectedStream,
                hasError: errorMessage != nil,
                canRetry: onRetry != nil
            )
            lastIdentifiedStreams = currentItems
            if decision != .keepCurrent, let resolved = pickerFocus(from: decision) {
                if focusedControl != resolved {
                    focusedControl = resolved
                }
                DispatchQueue.main.async {
                    if focusedControl != resolved {
                        focusedControl = resolved
                    }
                }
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

            ZStack(alignment: .topLeading) {
                Group {
                    if let heroArtworkURL = heroArtworkURLs.first {
                        AuraCachedImage(
                            url: heroArtworkURL,
                            role: .streamPickerBackdrop,
                            targetSize: CGSize(width: 1920, height: 1080),
                            keepPreviousWhileLoading: true,
                            crossfadeDuration: reduceMotion ? 0.0 : 0.25,
                            fallbackURLs: Array(heroArtworkURLs.dropFirst())
                        ) { image in
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: geometry.size.width, height: height * 0.82, alignment: .top)
                                .clipped()
                        } placeholder: {
                            Color.auraSurface
                                .frame(width: geometry.size.width, height: height * 0.82)
                        }
                    } else {
                        LinearGradient(
                            colors: [Color.auraSurface, Color.black],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(width: geometry.size.width, height: height * 0.82)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                AuraCinematicScrim.detailLeftScrim
                    .frame(width: geometry.size.width, height: height * 0.82)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.22),
                        .init(color: Color.black.opacity(0.46), location: 0.59),
                        .init(color: Color.black, location: 0.88),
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
                .padding(.leading, AuraDesignMetrics.screenHorizontalInset + 20)
                .padding(.top, height * 0.13)
            }
            .frame(width: geometry.size.width, height: height, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: - Full-Width, Bottom-Anchored Source Shelf

    private static let cardSpacing: CGFloat = 24

    private var dockHorizontalInset: CGFloat {
        guard availablePickerWidth > 0 else { return 86 }
        let fourCardRowWidth = 4 * StreamPickerCardView.width + 3 * Self.cardSpacing + 12
        return min(86, max(12, (availablePickerWidth - fourCardRowWidth) / 2))
    }

    private func bottomDockPanel(items: [AuraIdentifiedStream], horizontalInset: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            dockHeaderBar

            dockContentRow(items: items)
        }
        .padding(.horizontal, horizontalInset)
        .padding(.top, 36)
        .padding(.bottom, 36)
        .frame(maxWidth: .infinity, minHeight: 420, alignment: .topLeading)
        .auraNativeMaterialContainerSurface(cornerRadius: 0)
        .overlay(alignment: .top) {
            Divider()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var dockHeaderBar: some View {
        HStack(alignment: .center, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    Text("Select Stream")
                        .modifier(AuraTypography.ScaledFont(40, .bold, relativeTo: .title3))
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
                    .modifier(AuraTypography.ScaledFont(20, .medium, relativeTo: .callout))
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
    private func dockContentRow(items: [AuraIdentifiedStream]) -> some View {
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
                    LazyHStack(spacing: Self.cardSpacing) {
                        ForEach(items, id: \.stableId) { item in
                            StreamPickerCardView(
                                index: item.index,
                                stream: item.stream,
                                isActive: AuraStreamPickerIdentity.matchesSelected(item.stream, selected: selectedStream),
                                isFocused: focusedControl == .stream(item.stableId),
                                presentation: AuraStreamPresentationHelper.cardPresentation(for: item.stream, index: item.index),
                                onSelect: { onSelect(item.stream) }
                            )
                            .equatable()
                            .focused($focusedControl, equals: .stream(item.stableId))
                            .id(item.stableId)
                        }
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 6)
                    .onChange(of: focusedControl) { _, target in
                        if case .stream(let stableId) = target {
                            withAnimation(AuraAccessibility.effectiveAnimation(.easeInOut(duration: 0.18), reduceMotion: reduceMotion)) {
                                proxy.scrollTo(stableId, anchor: .center)
                            }
                        }
                    }
                    .onChange(of: items.map(\.stableId)) { _, _ in
                        if case .stream(let stableId) = focusedControl {
                            proxy.scrollTo(stableId, anchor: .center)
                        }
                    }
                }
            }
            .scrollClipDisabled()
            .frame(height: 210)
            .accessibilityIdentifier("stream-picker-source-shelf")
            .focusSection()
        }
    }
}

// MARK: - Horizontal Stream Card (4 Across Primary Dock Viewport)

private struct StreamPickerCardView: View, Equatable {
    static let width: CGFloat = 412

    let index: Int
    let stream: StremioStream
    let isActive: Bool
    let isFocused: Bool
    let presentation: AuraStreamCardPresentation
    let onSelect: () -> Void

    static func == (lhs: StreamPickerCardView, rhs: StreamPickerCardView) -> Bool {
        lhs.index == rhs.index &&
        lhs.stream == rhs.stream &&
        lhs.isActive == rhs.isActive &&
        lhs.isFocused == rhs.isFocused &&
        lhs.presentation == rhs.presentation
    }

    private var cardPrimaryInk: Color {
        isFocused ? .black : AuraColorSystem.adaptivePrimaryInk
    }

    private var cardAccessibilityLabel: String {
        [presentation.headline, presentation.detailLine, presentation.sourceLine]
            .compactMap { $0 }
            .joined(separator: ", ")
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 10) {
                // The system owns the card’s focus surface and lift. This glyph
                // identifies the pending Play action without replacing either,
                // and is separate from the checkmark for the current stream.
                Image(systemName: AuraSymbols.play)
                    .font(.system(size: 22, weight: .semibold))
                    .frame(width: 26)
                    .opacity(isFocused ? 1 : 0)
                    .accessibilityHidden(true)

                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        if isActive {
                            Image(systemName: AuraSymbols.watchedFill)
                                .font(.system(size: 15, weight: .semibold))
                        }

                        Text(presentation.headline)
                            .modifier(AuraTypography.ScaledFont(29, .bold, relativeTo: .body))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    if let detailLine = presentation.detailLine {
                        Text(detailLine)
                            .modifier(AuraTypography.ScaledFont(23, .medium, relativeTo: .callout))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    if let sourceLine = presentation.sourceLine {
                        Text(sourceLine)
                            .modifier(AuraTypography.ScaledFont(20, .regular, relativeTo: .caption))
                            .foregroundStyle(cardPrimaryInk.opacity(0.80))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity)

                // Keep the labels centered and avoid a jump when focus moves.
                Color.clear
                    .frame(width: 26, height: 1)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(cardPrimaryInk)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(width: Self.width, height: 172)
            // Only the color inside the card changes; the system still owns
            // focus, shape, lift, activation, and the card's layout bounds.
            .background {
                RoundedRectangle(cornerRadius: 18)
                    .fill(.white)
                    .opacity(isFocused ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.card)
        .buttonBorderShape(.roundedRectangle(radius: 18))
        .accessibilityIdentifier("stream-card-\(index)")
        .accessibilityLabel(cardAccessibilityLabel)
        .accessibilityValue(isActive ? "Current" : "")
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .accessibilityHint("Starts playback using this stream")
    }
}
