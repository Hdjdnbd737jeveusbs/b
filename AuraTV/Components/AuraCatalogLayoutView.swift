import SwiftUI

// MARK: - Shared Catalog Card Model (Movies, Series & Collections)

struct AuraCatalogCardModel: Identifiable, Equatable, Sendable {
    let id: String
    let tmdbId: Int
    let mediaType: String
    let title: String
    let year: String?
    let rating: Double?
    let genre: String?
    let fallbackSubtitle: String
    let posterPath: String?
    let backdropPath: String?
    let accessibilityId: String
    let isWatched: Bool
    let placeholderIcon: String

    var heroImagePath: String? {
        backdropPath ?? posterPath
    }

    var orderedBackdropCandidatePaths: [String] {
        var paths: [String] = []
        if let backdropPath, !backdropPath.isEmpty {
            paths.append(backdropPath)
        }
        if let posterPath, !posterPath.isEmpty, posterPath != backdropPath {
            paths.append(posterPath)
        }
        return paths
    }

    var accessibleSubtitle: String {
        AuraMediaMetadataLineView.accessibleText(
            year: year,
            rating: rating,
            genre: genre,
            fallbackText: fallbackSubtitle,
            placement: .afterYear
        )
    }
}

// MARK: - Shared 16:9 Catalog Card View (Zero Image Overlays, Title + Neutral Gray Rating Below)

struct AuraLandscapeMediaCard<Destination: View, ExtraMenu: View>: View {
    let model: AuraCatalogCardModel
    let cardSize: CGSize
    var focusedItem: FocusState<String?>.Binding
    var zoomNamespace: Namespace.ID? = nil
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let extraMenuContent: () -> ExtraMenu
    @Environment(\.auraZoomNamespace) private var envZoomNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .callout) private var titleFontSize: CGFloat = 20
    @ScaledMetric(relativeTo: .caption) private var subtitleFontSize: CGFloat = 16

    private var isCardFocused: Bool {
        focusedItem.wrappedValue == model.id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(destination: destination()) {
                AuraCatalogCardVisualBody(model: model, cardSize: cardSize)
                    .equatable()
            }
            .auraNativeParallaxCardStyle(cornerRadius: AuraDesignMetrics.cardCornerRadius)
            .focused(focusedItem, equals: model.id)
            .auraMatchedZoomSource(
                id: AuraZoomTransitionID.catalog(tabKey: model.accessibilityId, mediaType: model.mediaType, tmdbId: model.tmdbId),
                in: zoomNamespace ?? envZoomNamespace
            )
            .accessibilityIdentifier(model.accessibilityId)
            .accessibilityLabel("\(model.title), \(model.accessibleSubtitle)")
            .accessibilityHint("Opens \(model.mediaType == "series" ? "series" : "movie") details")
            .modifier(
                MediaPosterContextMenuModifier(
                    tmdbId: model.tmdbId,
                    mediaType: model.mediaType,
                    title: model.title,
                    posterPath: model.posterPath,
                    backdropPath: model.backdropPath,
                    initialWatched: model.isWatched,
                    extraMenuContent: extraMenuContent
                )
            )

            VStack(alignment: .leading, spacing: 4) {
                Text(model.title)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(isCardFocused ? Color.white : Color.white.opacity(0.92))
                    .lineLimit(1)

                AuraMediaMetadataLineView(
                    year: model.year,
                    rating: model.rating,
                    genre: model.genre,
                    fallbackText: model.fallbackSubtitle,
                    placement: .afterYear,
                    fontSize: subtitleFontSize,
                    foregroundColor: AuraColorSystem.metadataGray,
                    starColor: AuraColorSystem.metadataGray
                )
            }
            .frame(width: cardSize.width, alignment: .leading)
            .offset(y: isCardFocused ? 12 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isCardFocused)
            .allowsHitTesting(false)
        }
    }
}

private struct AuraCatalogCardVisualBody: View, Equatable {
    let model: AuraCatalogCardModel
    let cardSize: CGSize

    static func == (lhs: AuraCatalogCardVisualBody, rhs: AuraCatalogCardVisualBody) -> Bool {
        lhs.model == rhs.model && lhs.cardSize == rhs.cardSize
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            let candidateURLs = AuraArtworkURLBuilder.candidateURLs(
                paths: model.orderedBackdropCandidatePaths,
                role: .catalogCard
            )
            if let primaryURL = candidateURLs.first {
                AuraCachedImage(
                    url: primaryURL,
                    role: .catalogCard,
                    targetSize: cardSize,
                    fallbackURLs: Array(candidateURLs.dropFirst())
                ) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: cardSize.width, height: cardSize.height, alignment: .top)
                        .clipped()
                } placeholder: {
                    cardPlaceholder
                }
            } else {
                cardPlaceholder
            }

            if model.isWatched {
                Image(systemName: AuraSymbols.checkmark)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Color.black.opacity(0.65), in: Circle())
                    .padding(10)
            }
        }
        .frame(width: cardSize.width, height: cardSize.height)
        .auraNativeArtworkFocusShape(cornerRadius: AuraDesignMetrics.cardCornerRadius)
    }

    private var cardPlaceholder: some View {
        AuraShimmerPlaceholderView(cornerRadius: AuraDesignMetrics.cardCornerRadius, iconName: model.placeholderIcon)
            .frame(width: cardSize.width, height: cardSize.height)
    }
}

// MARK: - Ordered Hero Artwork Fallback Resolver (Strict Same-Item Identity + No-Selection Recovery)

struct AuraCatalogHeroCandidatePlan: Equatable, Sendable {
    let presentationIdentity: String
    let urls: [URL]
    let isNoSelectionRecovery: Bool
}

enum AuraCatalogHeroFallback {
    /// Produces a compact, identity-scoped hero candidate plan for production rendering.
    /// - When `activeItem` is present: returns ONLY `activeItem`'s own ordered artwork paths
    ///   (backdrop -> poster across role sizes, max ~4 URLs). NEVER mixes unrelated catalog items
    ///   or `lastValidHeroURL` into the selected title's candidate list, and NEVER iterates `items`
    ///   in SwiftUI `body`.
    /// - When `activeItem == nil` (no active selection yet): falls back to the first available
    ///   item's backdrop or `lastValidHeroURL` (`isNoSelectionRecovery = true`).
    static func candidatePlan(
        activeItem: AuraCatalogCardModel?,
        items: [AuraCatalogCardModel],
        lastValidHeroURL: URL?,
        preferredSize: String = AuraArtworkRole.catalogBackdrop.preferredTMDBSize,
        fallbackSizes: [String] = AuraArtworkRole.catalogBackdrop.fallbackTMDBSizes,
        imageURLBuilder: (String, String) -> URL? = { TMDBService.shared.imageURL(path: $0, size: $1) }
    ) -> AuraCatalogHeroCandidatePlan {
        func buildURLs(for paths: [String]) -> [URL] {
            var seenPaths: Set<String> = []
            var seenURLs: Set<String> = []
            var urls: [URL] = []
            for path in paths where !path.isEmpty && seenPaths.insert(path).inserted {
                if let url = imageURLBuilder(path, preferredSize), seenURLs.insert(url.absoluteString).inserted {
                    urls.append(url)
                }
                if !path.hasPrefix("http://") && !path.hasPrefix("https://") {
                    for fbSize in fallbackSizes where fbSize != preferredSize {
                        if let fbURL = imageURLBuilder(path, fbSize), seenURLs.insert(fbURL.absoluteString).inserted {
                            urls.append(fbURL)
                        }
                    }
                }
            }
            return urls
        }

        if let activeItem {
            let paths = activeItem.orderedBackdropCandidatePaths
            let identity = "\(activeItem.mediaType.lowercased()):\(activeItem.tmdbId):\(activeItem.heroImagePath ?? "none")"
            return AuraCatalogHeroCandidatePlan(
                presentationIdentity: identity,
                urls: buildURLs(for: paths),
                isNoSelectionRecovery: false
            )
        }

        // No-selection recovery path ONLY when no active catalog item is selected.
        var recoveryURLs: [URL] = []
        if let firstHealthy = items.first(where: { !$0.orderedBackdropCandidatePaths.isEmpty }) {
            recoveryURLs = buildURLs(for: firstHealthy.orderedBackdropCandidatePaths)
        }
        if let lastValidHeroURL, !recoveryURLs.contains(lastValidHeroURL) {
            recoveryURLs.append(lastValidHeroURL)
        }
        return AuraCatalogHeroCandidatePlan(
            presentationIdentity: "catalog:no-selection",
            urls: recoveryURLs,
            isNoSelectionRecovery: true
        )
    }

    /// Legacy recovery candidate helper retained for backward compatibility and no-selection recovery tests.
    static func orderedURLs(
        activeItem: AuraCatalogCardModel?,
        displayedBackdropPath: String?,
        items: [AuraCatalogCardModel],
        lastValidHeroURL: URL?,
        preferredSize: String = "w780",
        fallbackSize: String? = nil,
        imageURLBuilder: (String, String) -> URL?
    ) -> [URL] {
        var paths: [String] = []
        if let displayedBackdropPath, !displayedBackdropPath.isEmpty {
            paths.append(displayedBackdropPath)
        }
        if let activeItem {
            paths.append(contentsOf: activeItem.orderedBackdropCandidatePaths)
        }
        for item in items {
            paths.append(contentsOf: item.orderedBackdropCandidatePaths)
        }

        var seenPaths: Set<String> = []
        var seenURLs: Set<String> = []
        var urls: [URL] = []
        for path in paths where seenPaths.insert(path).inserted {
            if let url = imageURLBuilder(path, preferredSize), seenURLs.insert(url.absoluteString).inserted {
                urls.append(url)
            }
            if let fallbackSize, fallbackSize != preferredSize,
               !path.hasPrefix("http://"), !path.hasPrefix("https://"),
               let fallback = imageURLBuilder(path, fallbackSize),
               seenURLs.insert(fallback.absoluteString).inserted {
                urls.append(fallback)
            }
        }

        if let lastValidHeroURL, !urls.contains(lastValidHeroURL) {
            if urls.isEmpty {
                urls.append(lastValidHeroURL)
            } else {
                urls.insert(lastValidHeroURL, at: min(2, urls.count))
            }
        }
        return urls
    }
}

// MARK: - Unified Catalog Layout View (Image-Only Hero + 4-Column 16:9 Landscape Grid)

struct AuraCatalogLayoutView<
    CardContent: View,
    ListContent: View,
    ExtraContent: View,
    EmptyContent: View
>: View {
    let tabKey: String
    let accessibilityId: String
    let items: [AuraCatalogCardModel]
    let backgroundStyle: String
    var useListMode: Bool = false
    var onAppearPrefetch: ([AuraCatalogCardModel], Int, CGSize) -> Void
    @ViewBuilder let cardBuilder: (AuraCatalogCardModel, Int, CGSize, FocusState<String?>.Binding) -> CardContent
    @ViewBuilder let listBuilder: (FocusState<String?>.Binding) -> ListContent
    @ViewBuilder let extraSectionsBuilder: () -> ExtraContent
    @ViewBuilder let emptyStateBuilder: () -> EmptyContent

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var focusedItemId: String?
    @Namespace private var catalogFocusNamespace
    @State private var navMemory = AuraNavigationMemory.shared
    @State private var themeCoordinator = AppThemeCoordinator.shared
    @State private var committedHeroItem: AuraCatalogCardModel?
    @State private var lastValidHeroURL: URL?
    @State private var resolvedHeroState: AuraArtworkResolvedState?
    @State private var heroUpdateTask: Task<Void, Never>?
    @State private var didApplyInitialFocus: Bool = false
    @State private var backdropScrollProgress: CGFloat = 0

    private var artworkHarmony: AuraArtworkColorHarmony {
        let extracted = themeCoordinator.focusedGlowColor
        return AuraArtworkColorHarmony.resolve(
            from: extracted == .clear ? nil : extracted,
            reduceTransparency: reduceTransparency
        )
    }

    private var localizedScrimTint: Color {
        guard !reduceTransparency else { return .black }
        return artworkHarmony.ambientWash
    }

    private static var debugCatalogFocusArgument: String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-catalogFocus"), args.indices.contains(idx + 1) {
            return args[idx + 1].lowercased()
        }
        #endif
        return nil
    }

    private var resolvedDefaultFocusId: String? {
        if let remembered = AuraNavigationMemory.shared.lastFocusedId(for: tabKey),
           items.contains(where: { $0.id == remembered }) {
            return remembered
        }
        #if DEBUG
        if Self.debugCatalogFocusArgument == "second", items.indices.contains(1) {
            return items[1].id
        }
        #endif
        return items.first?.id
    }

    private var activeFocusedCatalogItem: AuraCatalogCardModel? {
        if let focusedItemId, let matched = items.first(where: { $0.id == focusedItemId }) {
            return matched
        }
        #if DEBUG
        if Self.debugCatalogFocusArgument == "second", items.indices.contains(1) {
            return items[1]
        }
        #endif
        return items.first
    }

    private var activeHeroCandidatePlan: AuraCatalogHeroCandidatePlan {
        let targetItem: AuraCatalogCardModel?
        if let committed = committedHeroItem,
           let currentMatch = items.first(where: { $0.id == committed.id }) {
            targetItem = currentMatch
        } else {
            targetItem = activeFocusedCatalogItem
        }
        return AuraCatalogHeroFallback.candidatePlan(
            activeItem: targetItem,
            items: items,
            lastValidHeroURL: lastValidHeroURL,
            preferredSize: AuraArtworkRole.catalogBackdrop.preferredTMDBSize,
            fallbackSizes: AuraArtworkRole.catalogBackdrop.fallbackTMDBSizes,
            imageURLBuilder: { TMDBService.shared.imageURL(path: $0, size: $1) }
        )
    }

    private var activeHeroBackdropURL: URL? {
        activeHeroCandidatePlan.urls.first ?? lastValidHeroURL
    }

    var body: some View {
        GeometryReader { geometry in
            let horizontalInset = AuraDesignMetrics.screenHorizontalInset
            let spacing = AuraDesignMetrics.catalogGridSpacing
            let totalWidth = geometry.size.width + geometry.safeAreaInsets.leading + geometry.safeAreaInsets.trailing
            let availableWidth = max(totalWidth - (horizontalInset * 2), 320)
            let cardSize = AuraDesignMetrics.catalogGridCardSize(
                forAvailableWidth: availableWidth,
                spacing: spacing,
                columns: AuraDesignMetrics.catalogGridColumns
            )
            let gridColumns = Array(
                repeating: GridItem(.fixed(cardSize.width), spacing: spacing),
                count: AuraDesignMetrics.catalogGridColumns
            )

            ZStack(alignment: .top) {
                Color.black.ignoresSafeArea()

                if backgroundStyle != AuraBackgroundStyle.oledBlack.rawValue {
                    AuraDynamicBackgroundView(
                        styleSetting: backgroundStyle,
                        fallbackBackdropURL: activeHeroBackdropURL
                    )
                }

                // Scroll-driven dynamic cinematic top backdrop melting cleanly into the dark grid canvas
                heroImageOnlyHeader

                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 36) {
                            if items.isEmpty {
                                emptyStateBuilder()
                                    .padding(.top, 120)
                                    .focusSection()
                            } else if useListMode {
                                listBuilder($focusedItemId)
                                    .padding(.horizontal, horizontalInset)
                                    .padding(.bottom, 64)
                            } else {
                                LazyVGrid(
                                    columns: gridColumns,
                                    spacing: AuraDesignMetrics.catalogRowVerticalSpacing
                                ) {
                                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                        cardBuilder(item, index, cardSize, $focusedItemId)
                                            .id(item.id)
                                            .onAppear {
                                                onAppearPrefetch(items, index, cardSize)
                                            }
                                    }
                                }
                                .accessibilityIdentifier(accessibilityId)
                                .padding(.horizontal, horizontalInset)
                                .padding(.bottom, 64)
                            }

                            extraSectionsBuilder()
                        }
                        .padding(.top, AuraDesignMetrics.catalogGridTopOffset)
                    }
                    .onScrollGeometryChange(for: CGFloat.self) { scrollGeo in
                        let offset = max(0, scrollGeo.contentOffset.y + scrollGeo.contentInsets.top)
                        let normalized = min(max(offset / 380.0, 0.0), 1.0)
                        return (normalized * 60.0).rounded() / 60.0
                    } action: { _, newProgress in
                        backdropScrollProgress = newProgress
                    }
                    .scrollClipDisabled()
                    .focusSection()
                    .onChange(of: navMemory.restoreTick(for: tabKey)) { _, _ in
                        if let scrollTarget = AuraNavigationMemory.shared.lastScrollId(for: tabKey) {
                            scrollProxy.scrollTo(scrollTarget, anchor: .center)
                        }
                        if let focusTarget = AuraNavigationMemory.shared.lastFocusedId(for: tabKey),
                           items.contains(where: { $0.id == focusTarget }) {
                            focusedItemId = focusTarget
                        }
                    }
                }
            }
        }
        .ignoresSafeArea(.container, edges: [.top, .horizontal])
        .focusScope(catalogFocusNamespace)
        .defaultFocus($focusedItemId, resolvedDefaultFocusId)
        .onAppear {
            syncInitialBackdropAndFocusIfNeeded()
        }
        .task(id: items.first?.id) {
            syncInitialBackdropAndFocusIfNeeded()
        }
        .onChange(of: focusedItemId) { _, newId in
            guard let newId, let matched = items.first(where: { $0.id == newId }) else { return }
            AuraNavigationMemory.shared.recordFocus(tab: tabKey, itemId: newId, scrollId: newId)
            scheduleDebouncedHeroUpdate(for: matched)
        }
        .onDisappear {
            heroUpdateTask?.cancel()
            heroUpdateTask = nil
        }
        .overlay(alignment: .topLeading) {
            AuraUITestArtworkProbeView(
                identifier: "hero-artwork-probe-\(tabKey.lowercased())",
                state: resolvedHeroState
            )
        }
    }

    // MARK: - Image-Only Cinematic Hero (No Text, ClearLogo, Badges, or Action Buttons)

    private var heroImageOnlyHeader: some View {
        let heroHeight = AuraDesignMetrics.catalogHeroHeaderHeight
        let topOverscanInset: CGFloat = 32
        let artworkHeight = max(heroHeight - topOverscanInset, 400)
        let plan = activeHeroCandidatePlan
        let clampedScroll = min(max(backdropScrollProgress, 0), 1)
        let dynamicBlur: CGFloat = reduceMotion ? 0 : clampedScroll * 20

        return Group {
            if let heroURL = plan.urls.first {
                AuraCachedImage(
                    url: heroURL,
                    role: .catalogBackdrop,
                    targetSize: CGSize(width: 1920, height: heroHeight),
                    keepPreviousWhileLoading: true,
                    crossfadeDuration: 0.28,
                    fallbackURLs: Array(plan.urls.dropFirst()),
                    presentationIdentity: plan.presentationIdentity,
                    onImageURLResolved: { resolvedURL in
                        if lastValidHeroURL != resolvedURL {
                            lastValidHeroURL = resolvedURL
                        }
                    },
                    onPresentationResolved: { state in
                        if resolvedHeroState != state {
                            resolvedHeroState = state
                        }
                    }
                ) { image in
                    // Keep heads/faces inside TV overscan safe headroom and gently zoom out (~1660pt width)
                    // with feathered horizontal edges so portraits & wide ensembles sit cleanly above Row 1.
                    Color.clear
                        .frame(maxWidth: 1660, minHeight: artworkHeight, maxHeight: artworkHeight)
                        .overlay(alignment: .top) {
                            image
                                .resizable()
                                .scaledToFill()
                        }
                        .clipped()
                        .mask(
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.0),
                                    .init(color: .white, location: 0.08),
                                    .init(color: .white, location: 0.92),
                                    .init(color: .clear, location: 1.0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .padding(.top, topOverscanInset)
                } placeholder: {
                    Rectangle().fill(Color.black)
                }
            } else {
                Rectangle().fill(Color.black)
                    .onAppear {
                        resolvedHeroState = AuraArtworkResolvedState(
                            presentationIdentity: plan.presentationIdentity,
                            resolvedURL: nil,
                            candidateIndex: nil,
                            isProvisional: false,
                            isFinal: true,
                            isExhausted: true
                        )
                    }
            }
        }
        .frame(maxWidth: .infinity, minHeight: heroHeight, maxHeight: heroHeight, alignment: .top)
        .blur(radius: dynamicBlur)
        .clipped()
        .overlay(Color.black.opacity(clampedScroll * 0.60))
        .overlay(
            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.65), location: 0.0),
                    .init(color: .clear, location: 0.09),
                    .init(color: .clear, location: 0.58),
                    .init(color: localizedScrimTint.opacity(0.36), location: 0.70),
                    .init(color: Color.black.opacity(0.82), location: 0.82),
                    .init(color: Color.black.opacity(0.96), location: 0.92),
                    .init(color: .black, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .white, location: 0.0),
                    .init(color: .white, location: 0.60),
                    .init(color: .white.opacity(0.68), location: 0.76),
                    .init(color: .white.opacity(0.16), location: 0.90),
                    .init(color: .clear, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func syncInitialBackdropAndFocusIfNeeded() {
        #if DEBUG
        if Self.debugCatalogFocusArgument == "second", items.indices.contains(1) {
            let second = items[1]
            committedHeroItem = second
            if !didApplyInitialFocus {
                didApplyInitialFocus = true
                focusedItemId = second.id
                AuraNavigationMemory.shared.recordFocus(tab: tabKey, itemId: second.id, scrollId: second.id)
            }
            AppThemeCoordinator.shared.updateFocusedArtwork(posterPath: second.posterPath, backdropPath: second.backdropPath)
            return
        }
        #endif

        if committedHeroItem == nil, let initial = activeFocusedCatalogItem {
            committedHeroItem = initial
            AppThemeCoordinator.shared.updateFocusedArtwork(posterPath: initial.posterPath, backdropPath: initial.backdropPath)
        }

        if !didApplyInitialFocus, let target = resolvedDefaultFocusId {
            didApplyInitialFocus = true
            if focusedItemId == nil {
                focusedItemId = target
            }
        }
    }

    private func scheduleDebouncedHeroUpdate(for item: AuraCatalogCardModel) {
        heroUpdateTask?.cancel()
        heroUpdateTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            committedHeroItem = item
            AppThemeCoordinator.shared.updateFocusedArtwork(
                posterPath: item.posterPath,
                backdropPath: item.backdropPath
            )
        }
    }
}
