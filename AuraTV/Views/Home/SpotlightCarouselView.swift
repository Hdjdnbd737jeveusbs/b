import SwiftUI
import Combine

// MARK: - Home Hero Mode

enum HomeHeroStyle: String {
    case ambient = "Ambient"
    case spotlight = "Spotlight"

    init(settingValue: String) {
        switch settingValue.lowercased() {
        case "spotlight": self = .spotlight
        default: self = .ambient
        }
    }
}

// MARK: - Home Hero Carousel (Ambient Edge-to-Edge & Spotlight Card Modes)

struct SpotlightCarouselView: View {
    let items: [TMDBMovie]
    var style: HomeHeroStyle = .ambient
    var logos: [Int: String] = [:]
    var runtimes: [Int: Int] = [:]
    var certifications: [Int: String] = [:]
    var ratings: [Int: Double] = [:]
    var customBackdrops: [Int: String] = [:]
    var showLogos: Bool = true
    var autoPlayTrailersOnFocus: Bool = false
    var scrollProgress: CGFloat = 0
    var zoomNamespace: Namespace.ID? = nil
    var focusedItem: FocusState<String?>.Binding
    var onMoveDownFromHero: (() -> Void)? = nil
    var onPlayItem: ((TMDBMovie, Bool) -> Void)? = nil
    var onPlayPreview: ((HomeFocusedTrailerPreview, Bool) -> Void)? = nil

    @State private var currentIndex: Int = 0
    @State private var kenBurnsExpanded: Bool = false
    @State private var metadataVisible: Bool = true
    @State private var metadataRevealTask: Task<Void, Never>? = nil
    @State private var heroNavigationTarget: HeroNavDestination? = nil
    @State private var previewStore = HeroTrailerPreviewStore.shared
    @State private var themeCoordinator = AppThemeCoordinator.shared
    @State private var navMemory = AuraNavigationMemory.shared
    @State private var resolvedHeroState: AuraArtworkResolvedState? = nil
    @State private var rotationTimer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    private struct HeroNavDestination: Identifiable, Hashable {
        let id = UUID()
        let tmdbId: Int
        let mediaType: String
        let title: String
        let overview: String?
        let posterPath: String?
        let backdropPath: String?
        let logoPath: String?
        let releaseYear: String?
        let voteAverage: Double?
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.auraZoomNamespace) private var envZoomNamespace
    @Environment(\.auraExpandSidebarAction) private var expandSidebarAction

    private var resolvedZoomNamespace: Namespace.ID? {
        zoomNamespace ?? envZoomNamespace
    }

    private var clampedScrollProgress: CGFloat {
        min(max(scrollProgress, 0), 1)
    }

    private static let stableAmbientHeroZoomID = "zoom_home_ambient_hero"

    private var activeHeroZoomID: String {
        if style == .ambient {
            return Self.stableAmbientHeroZoomID
        }
        if let preview = trailerPreview {
            return AuraZoomTransitionID.hero(mediaType: preview.mediaType, tmdbId: preview.tmdbId)
        }
        guard !items.isEmpty else { return "zoom_hero_empty" }
        return AuraZoomTransitionID.hero(mediaType: "movie", tmdbId: currentItem.id)
    }

    private var activeHeroAccessibilityTitle: String {
        if let preview = trailerPreview {
            return preview.title
        }
        return items.isEmpty ? "Featured" : currentItem.title
    }

    private var localizedScrimTint: Color {
        guard !reduceTransparency else { return .black }
        let extracted = themeCoordinator.focusedGlowColor
        return AuraArtworkColorHarmony.resolve(
            from: extracted == .clear ? nil : extracted,
            reduceTransparency: reduceTransparency
        ).ambientWash
    }

    private var isHeroFocused: Bool {
        focusedItem.wrappedValue == "home_hero"
    }

    private var trailerPreview: HomeFocusedTrailerPreview? {
        autoPlayTrailersOnFocus ? previewStore.heroTrailerPreview : nil
    }

    var body: some View {
        if items.isEmpty && trailerPreview == nil {
            heroPlaceholder
        } else {
            ZStack(alignment: .topLeading) {
                Group {
                    switch style {
                    case .ambient:
                        ambientHero
                    case .spotlight:
                        spotlightHero
                    }
                }
                AuraUITestArtworkProbeView(
                    identifier: "hero-artwork-probe-home",
                    state: resolvedHeroState
                )
            }
            .navigationDestination(item: $heroNavigationTarget) { target in
                if target.mediaType == "series" {
                    SeriesDetailView(
                        tmdbId: target.tmdbId,
                        initialTitle: target.title,
                        initialOverview: target.overview,
                        initialPosterPath: target.posterPath,
                        initialBackdropPath: target.backdropPath,
                        initialYear: target.releaseYear,
                        initialVoteAverage: target.voteAverage,
                        zoomSourceID: activeHeroZoomID
                    )
                } else {
                    MovieDetailView(
                        tmdbId: target.tmdbId,
                        initialTitle: target.title,
                        initialOverview: target.overview,
                        initialPosterPath: target.posterPath,
                        initialBackdropPath: target.backdropPath,
                        initialLogoPath: target.logoPath,
                        initialYear: target.releaseYear,
                        initialVoteAverage: target.voteAverage,
                        zoomSourceID: activeHeroZoomID
                    )
                }
            }
            .onReceive(rotationTimer) { _ in
                guard trailerPreview == nil,
                      items.count > 1,
                      !navMemory.hasActiveDetail,
                      navMemory.activeTabKey == "Home",
                      heroNavigationTarget == nil else {
                    return
                }
                advanceHeroSlide(by: 1, userInitiated: false)
            }
            .onAppear {
                resetAutoRotationTimer()
                prefetchUpcomingSlides(from: currentIndex)
                if !items.isEmpty {
                    updateHeroAmbientTheme(for: currentItem)
                }
                triggerKenBurnsCycle()
            }
            .onDisappear {
                metadataRevealTask?.cancel()
            }
            .onChange(of: currentIndex) { _, _ in
                metadataRevealTask?.cancel()
                triggerKenBurnsCycle()
                if reduceMotion {
                    metadataVisible = true
                    return
                }
                metadataVisible = false
                metadataRevealTask = Task { @MainActor in
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    withAnimation(.easeOut(duration: 0.30)) {
                        metadataVisible = true
                    }
                }
            }
        }
    }

    private func triggerKenBurnsCycle() {
        var resetTx = Transaction()
        resetTx.disablesAnimations = true
        withTransaction(resetTx) {
            kenBurnsExpanded = false
        }
        guard !reduceMotion else { return }
        let expectedIndex = currentIndex
        DispatchQueue.main.async {
            guard currentIndex == expectedIndex, !reduceMotion else { return }
            withAnimation(.linear(duration: 14.0)) {
                kenBurnsExpanded = true
            }
        }
    }

    private func resetAutoRotationTimer() {
        rotationTimer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()
    }

    private func advanceHeroSlide(by delta: Int, userInitiated: Bool) {
        guard items.count > 1 else { return }
        let count = items.count
        let normalizedCurrent = currentIndex % count
        let nextIdx = (normalizedCurrent + delta + count) % count
        guard nextIdx != normalizedCurrent else { return }
        // Mutate currentIndex without wrapping in withAnimation so SwiftUI never animates
        // button/container bounds; AuraCachedImage handles smooth opacity crossfade internally.
        currentIndex = nextIdx
        prefetchUpcomingSlides(from: nextIdx)
        updateHeroAmbientTheme(for: items[nextIdx])
        if userInitiated {
            resetAutoRotationTimer()
        }
    }

    private func handleHeroMoveCommand(_ direction: MoveCommandDirection) {
        guard isHeroFocused else { return }
        if direction == .down {
            AuraNavigationMemory.shared.noteRealFocusMovement()
            onMoveDownFromHero?()
            return
        }
        guard trailerPreview == nil else { return }
        guard items.count > 1 else {
            if direction == .left {
                expandSidebarAction?(.moveLeft)
            }
            return
        }
        let normalizedCurrent = currentIndex % items.count
        switch direction {
        case .right:
            AuraNavigationMemory.shared.noteRealFocusMovement()
            advanceHeroSlide(by: 1, userInitiated: true)
        case .left:
            // On slide > 0, step back cleanly without triggering ContentView's leading-edge sidebar reveal;
            // on slide 0, explicitly delegate to the leading-edge Left sidebar trigger.
            if normalizedCurrent > 0 {
                AuraNavigationMemory.shared.noteRealFocusMovement()
                advanceHeroSlide(by: -1, userInitiated: true)
            } else {
                expandSidebarAction?(.moveLeft)
            }
        default:
            break
        }
    }

    private func updateHeroAmbientTheme(for item: TMDBMovie) {
        AppThemeCoordinator.shared.updateFocusedArtwork(
            posterPath: item.posterPath,
            backdropPath: customBackdrops[item.id] ?? item.backdropPath
        )
    }

    private func handlePlayAction(forcePicker: Bool) {
        if let preview = trailerPreview, let onPlayPreview {
            onPlayPreview(preview, forcePicker)
        } else if !items.isEmpty {
            onPlayItem?(currentItem, forcePicker)
        }
    }

    private func prefetchUpcomingSlides(from index: Int) {
        guard items.count > 1 else { return }
        let upcomingIndices = [1, 2].map { (index + $0) % items.count }
        let urls: [URL] = upcomingIndices.compactMap { idx in
            let item = items[idx]
            let path = customBackdrops[item.id] ?? item.backdropPath ?? item.posterPath
            return AuraArtworkURLBuilder.primaryURL(path: path, role: .homeBackdrop)
        }
        AuraImageCache.shared.prefetch(
            urls: urls,
            role: .homeBackdrop,
            logicalSize: CGSize(width: 1920, height: 1080),
            limit: 2
        )
    }

    private var currentItem: TMDBMovie {
        items[currentIndex % items.count]
    }

    private var nextItem: TMDBMovie {
        items[(currentIndex + 1) % items.count]
    }

    // MARK: - Style A: Full-Bleed Ambient Hero (Clean Title Logo Only + Localized Color-Matched Scrim)

    private var ambientHero: some View {
        let scroll = clampedScrollProgress
        let backdropBlur: CGFloat = reduceMotion ? 0 : scroll * 22
        let titleScrollOpacity = max(0.0, 1.0 - (scroll * 1.35))

        return Button {
            heroNavigationTarget = makeHeroNavDestination()
        } label: {
            GeometryReader { geometry in
                let resolvedWidth = geometry.size.width > 1 ? geometry.size.width : 1920
                let resolvedHeight = geometry.size.height > 1 ? geometry.size.height : 1080

                ZStack(alignment: .bottomLeading) {
                    Color.black

                    // Full-bleed 100% edge-to-edge 1080pt Apple TV style hero artwork with explicit pixel-locked frame
                    heroBackdropLayer(width: resolvedWidth, height: resolvedHeight)
                        .frame(width: resolvedWidth, height: resolvedHeight, alignment: .top)
                        .blur(radius: backdropBlur)
                        .clipped()
                        .overlay(Color.black.opacity(scroll * 0.56))
                        .overlay(localizedColorMatchedHeroScrim)

                    // Lower-Left Hero Identity: Title Logo ONLY (zero buttons, badges, metadata, or overview text)
                    activeTitleView(maxWidth: 560, maxHeight: 132, fallbackSize: 54)
                        .opacity(metadataVisible ? titleScrollOpacity : 0.0)
                        .offset(y: metadataVisible ? 0 : 8)
                        .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                        .padding(.bottom, 88)

                    // Subtle Apple TV-style page indicator dots centered near the bottom edge
                    if items.count > 1 && trailerPreview == nil {
                        heroPageIndicatorDots
                            .padding(.bottom, 34)
                            .frame(width: resolvedWidth, alignment: .center)
                            .opacity(titleScrollOpacity)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: resolvedWidth, height: resolvedHeight)
                .contentShape(Rectangle())
                .clipped()
            }
            .frame(maxWidth: .infinity, minHeight: 1080, maxHeight: 1080)
        }
        // Platter-free custom ButtonStyle prevents tvOS .plain white focus highlight behind the ambient hero.
        .buttonStyle(AuraHeroClearButtonStyle())
        .focusEffectDisabled()
        .focused(focusedItem, equals: "home_hero")
        .auraMatchedZoomSource(id: activeHeroZoomID, in: resolvedZoomNamespace)
        .accessibilityIdentifier("home-ambient-hero")
        .accessibilityLabel(activeHeroAccessibilityTitle)
        .accessibilityHint("Opens featured title details")
        .onMoveCommand { direction in
            handleHeroMoveCommand(direction)
        }
        .onPlayPauseCommand {
            handlePlayAction(forcePicker: false)
        }
        .modifier(MediaPosterContextMenuModifier(
            tmdbId: trailerPreview?.tmdbId ?? currentItem.id,
            mediaType: trailerPreview?.mediaType ?? "movie",
            title: trailerPreview?.title ?? currentItem.title,
            posterPath: trailerPreview?.posterPath ?? currentItem.posterPath,
            backdropPath: trailerPreview?.backdropPath ?? currentItem.backdropPath
        ) {
            Button {
                AuraLibraryRefreshCoordinator.shared.requestRefresh()
            } label: {
                Label("Refresh Library", systemImage: "arrow.clockwise")
            }
        })
    }

    private var heroPageIndicatorDots: some View {
        let dotCount = min(items.count, 8)
        let activeIdx = items.isEmpty ? 0 : (currentIndex % items.count) % dotCount
        return HStack(spacing: 8) {
            ForEach(0..<dotCount, id: \.self) { idx in
                let isCurrent = idx == activeIdx
                Circle()
                    .fill(Color.white.opacity(isCurrent ? 0.92 : 0.30))
                    .frame(width: isCurrent ? 8 : 6, height: isCurrent ? 8 : 6)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.20), value: currentIndex)
            }
        }
        .accessibilityIdentifier("home-hero-page-dots")
        .accessibilityHidden(true)
    }

    private var localizedColorMatchedHeroScrim: some View {
        ZStack(alignment: .bottomLeading) {
            // Localized color-matched bottom transition (upper 56% artwork stays clean and unobstructed, no hard black cut)
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .clear, location: 0.56),
                    .init(color: localizedScrimTint.opacity(0.30), location: 0.74),
                    .init(color: Color.black.opacity(0.64), location: 0.89),
                    .init(color: Color.black.opacity(0.90), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            // Localized color-matched radial vignette strictly behind the lower-left Title Logo
            RadialGradient(
                stops: [
                    .init(color: Color.black.opacity(0.64), location: 0.0),
                    .init(color: localizedScrimTint.opacity(0.38), location: 0.36),
                    .init(color: .clear, location: 0.78)
                ],
                center: .bottomLeading,
                startRadius: 20,
                endRadius: 620
            )
        }
        .allowsHitTesting(false)
    }

    // MARK: - Style B: Spotlight Rounded Carousel (Clean Title Logo Only, Zero Pagination Dots)

    private var spotlightHero: some View {
        let scroll = clampedScrollProgress
        let backdropBlur: CGFloat = reduceMotion ? 0 : scroll * 18

        return GeometryReader { geometry in
            let cardWidth = max(geometry.size.width - 200, 960)
            let cardHeight: CGFloat = 490

            HStack(spacing: 28) {
                // Main Active Hero Card
                NavigationLink(destination: activeHeroDestination) {
                    ZStack(alignment: .bottomLeading) {
                        heroBackdropLayer(width: cardWidth, height: cardHeight)
                            .blur(radius: backdropBlur)
                            .overlay(Color.black.opacity(scroll * 0.45))

                        localizedColorMatchedHeroScrim

                        activeTitleView(maxWidth: 520, maxHeight: 130, fallbackSize: 54)
                            .opacity(metadataVisible ? 1.0 : 0.0)
                            .offset(y: metadataVisible ? 0 : 8)
                            .padding(.horizontal, 52)
                            .padding(.bottom, 38)
                    }
                    .frame(width: cardWidth, height: cardHeight)
                    .auraNativeArtworkFocusShape(cornerRadius: 22)
                }
                .buttonStyle(.borderless)
                .focused(focusedItem, equals: "home_hero")
                .auraMatchedZoomSource(id: activeHeroZoomID, in: resolvedZoomNamespace)
                .accessibilityLabel(activeHeroAccessibilityTitle)
                .onMoveCommand { direction in
                    handleHeroMoveCommand(direction)
                }
                .onPlayPauseCommand {
                    handlePlayAction(forcePicker: false)
                }
                .modifier(MediaPosterContextMenuModifier(
                    tmdbId: trailerPreview?.tmdbId ?? currentItem.id,
                    mediaType: trailerPreview?.mediaType ?? "movie",
                    title: trailerPreview?.title ?? currentItem.title,
                    posterPath: trailerPreview?.posterPath ?? currentItem.posterPath,
                    backdropPath: trailerPreview?.backdropPath ?? currentItem.backdropPath
                ))

                // Next Peeking Card on the right edge
                if items.count > 1 {
                    ZStack(alignment: .bottomLeading) {
                        backdropImage(for: nextItem, width: cardWidth, height: cardHeight)

                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .clear, location: 0.52),
                                .init(color: Color.black.opacity(0.84), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )

                        heroTitleView(for: nextItem, maxWidth: 360, maxHeight: 80, fallbackSize: 36)
                            .padding(.leading, 36)
                            .padding(.bottom, 36)
                    }
                    .frame(width: cardWidth, height: cardHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .opacity(0.78)
                }
            }
            .padding(.leading, 80)
            .padding(.vertical, 14)
        }
        .scrollClipDisabled()
        .frame(height: 518)
    }

    // MARK: - Subviews

    private func makeHeroNavDestination() -> HeroNavDestination {
        if let preview = trailerPreview {
            return HeroNavDestination(
                tmdbId: preview.tmdbId,
                mediaType: preview.mediaType,
                title: preview.title,
                overview: preview.overview,
                posterPath: preview.posterPath,
                backdropPath: preview.backdropPath,
                logoPath: (preview.mediaType != "series" && showLogos) ? logos[preview.tmdbId] : nil,
                releaseYear: preview.releaseYear,
                voteAverage: preview.voteAverage
            )
        }
        return HeroNavDestination(
            tmdbId: currentItem.id,
            mediaType: "movie",
            title: currentItem.title,
            overview: currentItem.overview,
            posterPath: currentItem.posterPath,
            backdropPath: customBackdrops[currentItem.id] ?? currentItem.backdropPath,
            logoPath: showLogos ? logos[currentItem.id] : nil,
            releaseYear: currentItem.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
            voteAverage: currentItem.voteAverage
        )
    }

    @ViewBuilder
    private var activeHeroDestination: some View {
        if let preview = trailerPreview {
            if preview.mediaType == "series" {
                SeriesDetailView(
                    tmdbId: preview.tmdbId,
                    initialTitle: preview.title,
                    initialOverview: preview.overview,
                    initialPosterPath: preview.posterPath,
                    initialBackdropPath: preview.backdropPath,
                    initialYear: preview.releaseYear,
                    initialVoteAverage: preview.voteAverage
                )
            } else {
                MovieDetailView(
                    tmdbId: preview.tmdbId,
                    initialTitle: preview.title,
                    initialOverview: preview.overview,
                    initialPosterPath: preview.posterPath,
                    initialBackdropPath: preview.backdropPath,
                    initialLogoPath: showLogos ? logos[preview.tmdbId] : nil,
                    initialYear: preview.releaseYear,
                    initialVoteAverage: preview.voteAverage
                )
            }
        } else {
            MovieDetailView(
                tmdbId: currentItem.id,
                initialTitle: currentItem.title,
                initialOverview: currentItem.overview,
                initialPosterPath: currentItem.posterPath,
                initialBackdropPath: customBackdrops[currentItem.id] ?? currentItem.backdropPath,
                initialLogoPath: showLogos ? logos[currentItem.id] : nil,
                initialYear: currentItem.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                initialVoteAverage: currentItem.voteAverage
            )
        }
    }

    private enum ActiveHeroPresentation {
        case preview(HomeFocusedTrailerPreview)
        case spotlight(TMDBMovie)

        var presentationIdentity: String {
            switch self {
            case .preview(let preview):
                let asset = preview.backdropPath ?? preview.posterPath ?? "none"
                return "preview:\(preview.mediaType.lowercased()):\(preview.tmdbId):\(asset)"
            case .spotlight(let movie):
                return "spotlight:movie:\(movie.id)"
            }
        }
    }

    private var activePresentation: ActiveHeroPresentation {
        if let preview = trailerPreview {
            return .preview(preview)
        }
        return .spotlight(currentItem)
    }

    @ViewBuilder
    private func activeTitleView(maxWidth: CGFloat, maxHeight: CGFloat, fallbackSize: CGFloat) -> some View {
        switch activePresentation {
        case .preview(let preview):
            TitleLogoView(
                title: preview.title,
                mediaType: preview.mediaType == "series" ? "tv" : "movie",
                tmdbId: preview.tmdbId,
                preloadedLogoPath: showLogos && preview.mediaType == "movie" ? logos[preview.tmdbId] : nil,
                maxWidth: maxWidth,
                maxHeight: maxHeight,
                fallbackFontSize: fallbackSize,
                alignment: .leading
            )
        case .spotlight(let movie):
            heroTitleView(for: movie, maxWidth: maxWidth, maxHeight: maxHeight, fallbackSize: fallbackSize)
        }
    }

    @ViewBuilder
    private func heroBackdropLayer(width: CGFloat?, height: CGFloat) -> some View {
        switch activePresentation {
        case .preview(let preview):
            // Strictly scope preview backdrop candidates to the focused preview title ONLY —
            // NEVER mix `currentItem` (e.g. Skyfall) into another title's fallback list.
            let previewPaths = [preview.backdropPath, preview.posterPath].compactMap { $0 }
            let previewIdentity = activePresentation.presentationIdentity
            ZStack {
                backdropPathImage(
                    paths: previewPaths,
                    presentationIdentity: previewIdentity,
                    width: width,
                    height: height
                )

                if let streamURL = preview.trailerStreamURL {
                    AuraMutedTrailerVideoView(url: streamURL)
                        .frame(maxWidth: width ?? .infinity, minHeight: height, maxHeight: height)
                        .clipped()
                }
            }
        case .spotlight(let movie):
            backdropImage(for: movie, width: width, height: height)
        }
    }

    @ViewBuilder
    private func heroTitleView(for item: TMDBMovie, maxWidth: CGFloat, maxHeight: CGFloat, fallbackSize: CGFloat) -> some View {
        TitleLogoView(
            title: item.title,
            mediaType: "movie",
            tmdbId: item.id,
            preloadedLogoPath: showLogos ? logos[item.id] : nil,
            maxWidth: maxWidth,
            maxHeight: maxHeight,
            fallbackFontSize: fallbackSize,
            alignment: .leading
        )
    }

    @ViewBuilder
    private func backdropImage(for item: TMDBMovie, width: CGFloat?, height: CGFloat) -> some View {
        // Strictly scope spotlight backdrop candidates to `item` ONLY (override -> backdrop -> poster).
        let primaryPath = customBackdrops[item.id] ?? item.backdropPath ?? item.posterPath
        let sameTitlePaths = [customBackdrops[item.id], item.backdropPath, item.posterPath].compactMap { $0 }
        let identity = "spotlight:movie:\(item.id):\(primaryPath ?? "none")"
        backdropPathImage(
            paths: sameTitlePaths,
            presentationIdentity: identity,
            width: width,
            height: height
        )
    }

    @ViewBuilder
    private func backdropPathImage(
        paths: [String],
        presentationIdentity: String,
        width: CGFloat?,
        height: CGFloat
    ) -> some View {
        let resolvedWidth = max(width ?? 1920, 1)
        let shouldKenBurns = trailerPreview?.trailerStreamURL == nil
        let candidateURLs = AuraArtworkURLBuilder.candidateURLs(
            paths: paths.map { Optional($0) },
            role: .homeBackdrop
        )
        if let url = candidateURLs.first {
            AuraCachedImage(
                url: url,
                role: .homeBackdrop,
                targetSize: CGSize(width: resolvedWidth, height: height),
                keepPreviousWhileLoading: true,
                crossfadeDuration: 0.28,
                fallbackURLs: Array(candidateURLs.dropFirst()),
                presentationIdentity: presentationIdentity,
                onPresentationResolved: { state in
                    if resolvedHeroState != state {
                        resolvedHeroState = state
                    }
                }
            ) { image in
                // Lock the Image itself to explicit resolvedWidth × height so every slide fills 100% edge-to-edge.
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: resolvedWidth, height: height, alignment: .top)
                    .clipped()
            } placeholder: {
                backdropPlaceholder(width: resolvedWidth, height: height)
            }
            .frame(width: resolvedWidth, height: height)
            .scaleEffect(shouldKenBurns ? (kenBurnsExpanded ? 1.05 : 1.0) : 1.0, anchor: .center)
            .frame(width: resolvedWidth, height: height)
            .clipped()
        } else {
            backdropPlaceholder(width: resolvedWidth, height: height)
                .onAppear {
                    resolvedHeroState = AuraArtworkResolvedState(
                        presentationIdentity: presentationIdentity,
                        resolvedURL: nil,
                        candidateIndex: nil,
                        isProvisional: false,
                        isFinal: true,
                        isExhausted: true
                    )
                }
        }
    }

    @ViewBuilder
    private func backdropPlaceholder(width: CGFloat?, height: CGFloat) -> some View {
        AuraShimmerPlaceholderView(cornerRadius: 0, iconName: "film")
            .frame(maxWidth: width ?? .infinity, minHeight: height, maxHeight: height)
    }

    private var heroPlaceholder: some View {
        Rectangle()
            .fill(Color.black)
            .frame(maxWidth: .infinity)
            .frame(height: style == .ambient ? 1080 : 500)
            .overlay {
                ProgressView()
                    .tint(.white.opacity(0.5))
            }
    }
}

private struct AuraHeroClearButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
