import SwiftUI

// MARK: - Verified Stream Card Formatting Helper (Zero Fabricated Capabilities)

struct AuraStreamCardPresentation: Equatable, Sendable {
    let headline: String
    let detailLine: String?
    let sourceLine: String?
    let isCached: Bool
}

struct AuraMinimalistStreamLines: Equatable, Sendable {
    let resolutionLine: String
    let detailLine: String?
}

enum AuraStreamPresentationHelper {
    /// Derives concise stream metadata strictly from verified parsed `StremioStream` properties.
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

        var providerParts: [String] = []
        if let provider = cleanedProviderName(from: parsed.providerName) {
            providerParts.append(provider)
        }
        if parsed.isCached {
            providerParts.append("Cached")
        }
        let sourceLine = providerParts.isEmpty ? nil : providerParts.joined(separator: " · ")

        return AuraStreamCardPresentation(
            headline: headline,
            detailLine: detailLine,
            sourceLine: sourceLine,
            isCached: parsed.isCached
        )
    }

    /// Formats strictly two clean lines for the minimalist cinema shelf card from verified stream metadata:
    /// - Top line: Resolution only (e.g., `4K`, `1080p`).
    /// - Bottom line: `Quality · HDR/DV · Size` (e.g., `BluRay · HDR10+ · 78.1 GB`).
    static func minimalistCardLines(for stream: StremioStream, index: Int) -> AuraMinimalistStreamLines {
        let parsed = stream.parsedInfo

        let resolutionLine: String
        if parsed.resolution != .unknown {
            resolutionLine = parsed.resolution.displayName
        } else if let fallback = cleanedTitleLine(from: stream) {
            resolutionLine = fallback
        } else {
            resolutionLine = "Stream \(index + 1)"
        }

        var bottomParts: [String] = []
        if let releaseType = parsed.releaseType?.trimmingCharacters(in: .whitespacesAndNewlines),
           !releaseType.isEmpty {
            bottomParts.append(releaseType)
        }
        if let hdrDisplay = parsed.hdrType?.displayName.trimmingCharacters(in: .whitespacesAndNewlines),
           !hdrDisplay.isEmpty {
            bottomParts.append(hdrDisplay)
        }
        if let fileSize = parsed.fileSize?.trimmingCharacters(in: .whitespacesAndNewlines),
           !fileSize.isEmpty {
            bottomParts.append(fileSize)
        }

        if bottomParts.isEmpty,
           let audio = parsed.audioCodec?.trimmingCharacters(in: .whitespacesAndNewlines),
           !audio.isEmpty {
            bottomParts.append(audio)
        }

        let detailLine = bottomParts.isEmpty ? nil : bottomParts.joined(separator: " · ")
        return AuraMinimalistStreamLines(resolutionLine: resolutionLine, detailLine: detailLine)
    }

    /// Selects the auto-preferred stream using AuraTV's existing `StreamAutoSelector` without altering ordering.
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

// MARK: - Stream Picker Sheet (Minimalist Bottom Cinema Shelf)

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
    @State private var themeCoordinator = AppThemeCoordinator.shared
    @State private var extractedArtworkColor: Color? = nil
    @State private var didApplyInitialFocus = false
    @State private var lastIdentifiedStreams: [AuraIdentifiedStream] = []

    enum PickerFocus: Hashable {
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

    private var artworkHarmony: AuraArtworkColorHarmony {
        let source = extractedArtworkColor ?? (themeCoordinator.focusedGlowColor == .clear ? nil : themeCoordinator.focusedGlowColor)
        return AuraArtworkColorHarmony.resolve(from: source, reduceTransparency: reduceTransparency)
    }

    private var localizedScrimTint: Color {
        artworkHarmony.ambientWash
    }

    private var deepBottomCanvasColor: Color {
        artworkHarmony.deepCanvas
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

    var body: some View {
        let currentItems = identifiedStreams
        let streamIdentitySignature = currentItems.map(\.stableId)

        ZStack(alignment: .bottomLeading) {
            deepBottomCanvasColor
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()

            upperBackdropLayer
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 0) {
                topBackButton
                    .padding(.leading, AuraDesignMetrics.screenHorizontalInset)
                    .padding(.top, 50)

                Spacer(minLength: 0)

                bottomCinemaShelf(items: currentItems)
                    .padding(.bottom, 54)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .defaultFocus($focusedControl, initialFocusTarget)
        .task(id: heroArtworkURLs.first) {
            guard let url = AuraArtworkURLBuilder.candidateURLs(
                paths: [backdropPath, posterPath],
                role: .catalogCard
            ).first ?? heroArtworkURLs.first else {
                return
            }
            if let extracted = await AuraImageCache.shared.extractGlowColor(for: url), !Task.isCancelled {
                withAnimation(AuraAccessibility.effectiveAnimation(AuraMotion.atmosphericTransition, reduceMotion: reduceMotion)) {
                    extractedArtworkColor = extracted
                }
            }
        }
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

    // MARK: - Top-Left Minimal Back Label

    private var topBackButton: some View {
        Button(action: onDismiss) {
            HStack(spacing: 10) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                Text(title)
                    .font(.system(size: 22, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(focusedControl == .close ? .black : Color.white.opacity(0.78))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .focused($focusedControl, equals: .close)
        .accessibilityIdentifier("stream-picker-close")
        .accessibilityLabel("Back to \(title)")
        .focusSection()
    }

    // MARK: - Unobstructed Upper ~60% Cinematic Backdrop + Color-Matched Scrim Melt

    private var upperBackdropLayer: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let backdropHeight = height * 0.78
            let scrimTint = localizedScrimTint
            let baseDark = deepBottomCanvasColor

            ZStack(alignment: .top) {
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
                                .frame(width: width, height: backdropHeight, alignment: .top)
                                .clipped()
                        } placeholder: {
                            Color.auraSurface
                                .frame(width: width, height: backdropHeight)
                        }
                    } else {
                        LinearGradient(
                            colors: [Color.auraSurface, baseDark],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(width: width, height: backdropHeight)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                // Deep artwork-harmonized bottom melt keeping the upper ~60% artwork completely clean & unobstructed
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .clear, location: 0.46),
                        .init(color: scrimTint.opacity(0.56), location: 0.62),
                        .init(color: baseDark.opacity(0.92), location: 0.76),
                        .init(color: baseDark, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                if !reduceTransparency {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.50),
                            .init(color: scrimTint.opacity(0.42), location: 0.78),
                            .init(color: scrimTint.opacity(0.52), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
            .frame(width: width, height: height, alignment: .top)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - Minimalist Lower-Left Title + Bottom Horizontal Stream Shelf

    private func bottomCinemaShelf(items: [AuraIdentifiedStream]) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack(alignment: .center, spacing: 16) {
                Text(title.uppercased())
                    .font(.system(size: 50, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if isLoadingMore && !streams.isEmpty {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white.opacity(0.75))
                }
            }
            .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)

            shelfContentRow(items: items)
        }
    }

    @ViewBuilder
    private func shelfContentRow(items: [AuraIdentifiedStream]) -> some View {
        if let errorMessage, streams.isEmpty && !isLoadingMore {
            HStack(spacing: 18) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.white.opacity(0.84))

                VStack(alignment: .leading, spacing: 4) {
                    Text("Unable to Load Streams")
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(.white)
                    Text(errorMessage)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.68))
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
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
            .modifier(StreamShelfStatusSurfaceModifier(harmony: artworkHarmony, reduceTransparency: reduceTransparency))
            .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
            .frame(height: 140, alignment: .center)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("stream-picker-error-state")
        } else if streams.isEmpty {
            if isLoadingMore {
                HStack(spacing: 18) {
                    ProgressView()
                        .scaleEffect(1.2)
                        .tint(.white)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Searching Streams...")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(.white)
                        Text("Checking configured stream providers...")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.68))
                    }

                    Spacer()
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
                .modifier(StreamShelfStatusSurfaceModifier(harmony: artworkHarmony, reduceTransparency: reduceTransparency))
                .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                .frame(height: 140, alignment: .center)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("stream-picker-loading-state")
            } else {
                HStack(spacing: 18) {
                    Image(systemName: "play.slash")
                        .font(.system(size: 28))
                        .foregroundStyle(.white.opacity(0.5))

                    VStack(alignment: .leading, spacing: 4) {
                        Text("No Streams Available")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(.white)
                        Text("Configure a valid AIOStreams, Stremio, or Nuvio manifest URL in Settings.")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.68))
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
                .padding(.horizontal, 28)
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
                .modifier(StreamShelfStatusSurfaceModifier(harmony: artworkHarmony, reduceTransparency: reduceTransparency))
                .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                .frame(height: 140, alignment: .center)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("stream-picker-empty-state")
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                ScrollViewReader { proxy in
                    LazyHStack(spacing: 24) {
                        ForEach(items, id: \.stableId) { item in
                            StreamPickerCardView(
                                index: item.index,
                                stream: item.stream,
                                isActive: AuraStreamPickerIdentity.matchesSelected(item.stream, selected: selectedStream),
                                isFocused: focusedControl == .stream(item.stableId),
                                lines: AuraStreamPresentationHelper.minimalistCardLines(for: item.stream, index: item.index),
                                harmony: artworkHarmony,
                                onSelect: { onSelect(item.stream) }
                            )
                            .equatable()
                            .focused($focusedControl, equals: .stream(item.stableId))
                            .id(item.stableId)
                        }
                    }
                    .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                    .padding(.vertical, 14)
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
            .frame(height: 140)
            .focusSection()
        }
    }
}

// MARK: - Translucent Status Surface Helper

private struct StreamShelfStatusSurfaceModifier: ViewModifier {
    let harmony: AuraArtworkColorHarmony
    let reduceTransparency: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        if reduceTransparency {
            content
                .background(AuraColorSystem.reducedTransparencySurface, in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
        } else {
            content
                .background(harmony.cardTint.opacity(0.66), in: shape)
                .glassEffect(.regular, in: shape)
                .overlay(shape.strokeBorder(harmony.borderTint.opacity(0.28), lineWidth: 1))
        }
    }
}

// MARK: - Minimalist 2-Line Native Liquid Glass Stream Card

private struct StreamPickerCardView: View, Equatable {
    let index: Int
    let stream: StremioStream
    let isActive: Bool
    let isFocused: Bool
    let lines: AuraMinimalistStreamLines
    let harmony: AuraArtworkColorHarmony
    let onSelect: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    static func == (lhs: StreamPickerCardView, rhs: StreamPickerCardView) -> Bool {
        lhs.index == rhs.index &&
        lhs.stream == rhs.stream &&
        lhs.isActive == rhs.isActive &&
        lhs.isFocused == rhs.isFocused &&
        lhs.lines == rhs.lines &&
        lhs.harmony == rhs.harmony
    }

    private var cardAccessibilityLabel: String {
        [lines.resolutionLine, lines.detailLine]
            .compactMap { $0 }
            .joined(separator: ", ")
    }

    var body: some View {
        let cardShape = RoundedRectangle(cornerRadius: 18, style: .continuous)

        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 6) {
                Text(lines.resolutionLine)
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(isFocused ? Color.black : Color.white)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let detailLine = lines.detailLine {
                    Text(detailLine)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(isFocused ? Color.black.opacity(0.68) : Color.white.opacity(0.76))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(width: 416, height: 112, alignment: .leading)
            .modifier(
                StreamCardSurfaceModifier(
                    shape: cardShape,
                    isFocused: isFocused,
                    isActive: isActive,
                    harmony: harmony,
                    reduceTransparency: reduceTransparency
                )
            )
        }
        .buttonStyle(.card)
        .buttonBorderShape(.roundedRectangle(radius: 18))
        .accessibilityIdentifier("stream-card-\(index)")
        .accessibilityLabel(cardAccessibilityLabel)
        .accessibilityValue(isActive ? "Current" : "")
        .accessibilityHint("Starts playback using this stream")
    }
}

private struct StreamCardSurfaceModifier: ViewModifier {
    let shape: RoundedRectangle
    let isFocused: Bool
    let isActive: Bool
    let harmony: AuraArtworkColorHarmony
    let reduceTransparency: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isFocused {
            content
                .background(Color.white, in: shape)
                .shadow(color: Color.white.opacity(0.24), radius: 18, y: 2)
        } else if reduceTransparency {
            content
                .background(AuraColorSystem.reducedTransparencySurface, in: shape)
                .overlay(
                    shape.strokeBorder(Color.white.opacity(isActive ? 0.42 : 0.16), lineWidth: isActive ? 1.5 : 1.0)
                )
        } else {
            content
                .background(harmony.cardTint.opacity(0.68), in: shape)
                .glassEffect(.regular, in: shape)
                .overlay(
                    shape.strokeBorder(
                        harmony.borderTint.opacity(isActive ? 0.56 : 0.30),
                        lineWidth: isActive ? 1.5 : 1.0
                    )
                )
        }
    }
}
