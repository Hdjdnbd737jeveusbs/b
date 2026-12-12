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
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let extraMenuContent: () -> ExtraMenu

    var body: some View {
        NavigationLink(destination: destination()) {
            AuraCatalogCardVisualBody(model: model, cardSize: cardSize)
                .equatable()
        }
        .buttonStyle(.borderless)
        .focused(focusedItem, equals: model.id)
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
    }
}

private struct AuraCatalogCardVisualBody: View, Equatable {
    let model: AuraCatalogCardModel
    let cardSize: CGSize

    @ScaledMetric(relativeTo: .callout) private var titleFontSize: CGFloat = 20
    @ScaledMetric(relativeTo: .caption) private var subtitleFontSize: CGFloat = 16

    static func == (lhs: AuraCatalogCardVisualBody, rhs: AuraCatalogCardVisualBody) -> Bool {
        lhs.model == rhs.model && lhs.cardSize == rhs.cardSize
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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

            VStack(alignment: .leading, spacing: 4) {
                Text(model.title)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(.white)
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
        }
    }

    private var cardPlaceholder: some View {
        AuraShimmerPlaceholderView(cornerRadius: AuraDesignMetrics.cardCornerRadius, iconName: model.placeholderIcon)
            .frame(width: cardSize.width, height: cardSize.height)
    }
}

// MARK: - Ordered Hero Artwork Fallback Resolver

enum AuraCatalogHeroFallback {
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

    @FocusState private var focusedItemId: String?
    @Namespace private var catalogFocusNamespace
    @State private var navMemory = AuraNavigationMemory.shared
    @State private var displayedBackdropPath: String?
    @State private var lastValidHeroURL: URL?
    @State private var heroUpdateTask: Task<Void, Never>?
    @State private var didApplyInitialFocus: Bool = false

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

    private var activeHeroCandidateURLs: [URL] {
        AuraCatalogHeroFallback.orderedURLs(
            activeItem: activeFocusedCatalogItem,
            displayedBackdropPath: displayedBackdropPath,
            items: items,
            lastValidHeroURL: lastValidHeroURL,
            preferredSize: AuraArtworkRole.catalogBackdrop.preferredTMDBSize,
            fallbackSize: AuraArtworkRole.catalogBackdrop.fallbackTMDBSize,
            imageURLBuilder: { TMDBService.shared.imageURL(path: $0, size: $1) }
        )
    }

    private var activeHeroBackdropURL: URL? {
        activeHeroCandidateURLs.first ?? lastValidHeroURL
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

                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        ZStack(alignment: .top) {
                            heroImageOnlyHeader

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
        }
    }

    // MARK: - Image-Only Cinematic Hero (No Text, ClearLogo, Badges, or Action Buttons)

    private var heroImageOnlyHeader: some View {
        let heroHeight = AuraDesignMetrics.catalogHeroHeaderHeight
        return Group {
            let candidateURLs = activeHeroCandidateURLs
            if let heroURL = candidateURLs.first {
                AuraCachedImage(
                    url: heroURL,
                    role: .catalogBackdrop,
                    targetSize: CGSize(width: 1920, height: heroHeight),
                    keepPreviousWhileLoading: true,
                    crossfadeDuration: 0.28,
                    fallbackURLs: Array(candidateURLs.dropFirst()),
                    onImageURLResolved: { resolvedURL in
                        if lastValidHeroURL != resolvedURL {
                            lastValidHeroURL = resolvedURL
                        }
                    }
                ) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity, minHeight: heroHeight, maxHeight: heroHeight, alignment: .top)
                } placeholder: {
                    Rectangle().fill(Color.black)
                }
            } else {
                Rectangle().fill(Color.black)
            }
        }
        .frame(maxWidth: .infinity, minHeight: heroHeight, maxHeight: heroHeight, alignment: .top)
        .clipped()
        .overlay(
            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.28), location: 0.0),
                    .init(color: .clear, location: 0.20)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .overlay(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.42),
                    .init(color: Color.black.opacity(0.56), location: 0.68),
                    .init(color: Color.black.opacity(0.92), location: 0.86),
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
                    .init(color: .white, location: 0.48),
                    .init(color: .white.opacity(0.68), location: 0.68),
                    .init(color: .white.opacity(0.18), location: 0.86),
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
            displayedBackdropPath = second.heroImagePath
            if !didApplyInitialFocus {
                didApplyInitialFocus = true
                focusedItemId = second.id
                AuraNavigationMemory.shared.recordFocus(tab: tabKey, itemId: second.id, scrollId: second.id)
            }
            AppThemeCoordinator.shared.updateFocusedArtwork(posterPath: second.posterPath, backdropPath: second.backdropPath)
            return
        }
        #endif

        if displayedBackdropPath == nil, let first = items.first {
            displayedBackdropPath = first.heroImagePath
            AppThemeCoordinator.shared.updateFocusedArtwork(posterPath: first.posterPath, backdropPath: first.backdropPath)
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
            displayedBackdropPath = item.heroImagePath
            AppThemeCoordinator.shared.updateFocusedArtwork(
                posterPath: item.posterPath,
                backdropPath: item.backdropPath
            )
        }
    }
}
