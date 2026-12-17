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
    var focusedItem: FocusState<String?>.Binding
    var onPlayItem: ((TMDBMovie, Bool) -> Void)? = nil
    var onPlayPreview: ((HomeFocusedTrailerPreview, Bool) -> Void)? = nil

    @State private var currentIndex: Int = 0
    @State private var kenBurnsExpanded: Bool = false
    @State private var metadataVisible: Bool = true
    @State private var hasSeenHomeContentFocus = false
    @State private var metadataRevealTask: Task<Void, Never>? = nil
    @State private var heroNavigationTarget: HeroNavDestination? = nil
    @State private var previewStore = HeroTrailerPreviewStore.shared
    @State private var resolvedHeroState: AuraArtworkResolvedState? = nil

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

    private var isHeroFocused: Bool {
        focusedItem.wrappedValue == "home_hero"
    }

    private var holdsOpeningArtwork: Bool {
        style == .ambient && !items.isEmpty
            && focusedItem.wrappedValue?.hasPrefix("cw_") == true
    }

    private var trailerPreview: HomeFocusedTrailerPreview? {
        autoPlayTrailersOnFocus && !holdsOpeningArtwork ? previewStore.heroTrailerPreview : nil
    }

    private let timer = Timer.publish(every: 8, on: .main, in: .common).autoconnect()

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
                        initialVoteAverage: target.voteAverage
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
                        initialVoteAverage: target.voteAverage
                    )
                }
            }
            .onReceive(timer) { _ in
                guard !isHeroFocused, !holdsOpeningArtwork, trailerPreview == nil, items.count > 1 else { return }
                let nextIdx = (currentIndex + 1) % items.count
                withAnimation(.easeInOut(duration: 0.65)) {
                    currentIndex = nextIdx
                }
                prefetchUpcomingSlides(from: nextIdx)
                updateHeroAmbientTheme(for: items[nextIdx])
            }
            .onAppear {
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
        kenBurnsExpanded = false
        guard !reduceMotion else { return }
        withAnimation(.linear(duration: 14.0)) {
            kenBurnsExpanded = true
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
        AuraImageCache.shared.prefetch(urls: urls, role: .homeBackdrop, limit: 2)
    }

    private var currentItem: TMDBMovie {
        items[holdsOpeningArtwork ? 0 : currentIndex % items.count]
    }

    private var nextItem: TMDBMovie {
        items[(currentIndex + 1) % items.count]
    }

    // MARK: - Style A: Full-Bleed Ambient Hero (Approved Clean Hero: ClearLogo + Compact Metadata)

    private var ambientHero: some View {
        Button {
            heroNavigationTarget = makeHeroNavDestination()
        } label: {
            ZStack(alignment: .bottomLeading) {
                Color.black

                // Full-bleed edge-to-edge hero backdrop dissolving smoothly into pure black canvas
                heroBackdropLayer(width: nil, height: 690)
                    .frame(maxWidth: .infinity, minHeight: 690, maxHeight: 690)
                    .clipped()
                    .overlay(
                        LinearGradient(
                            stops: [
                                .init(color: Color.black.opacity(0.62), location: 0.0),
                                .init(color: Color.black.opacity(0.26), location: 0.44),
                                .init(color: Color.black.opacity(0.0), location: 0.78)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .overlay(
                        LinearGradient(
                            stops: [
                                .init(color: Color.black.opacity(0.24), location: 0.0),
                                .init(color: .clear, location: 0.24),
                                .init(color: Color.black.opacity(0.28), location: 0.54),
                                .init(color: Color.black.opacity(0.68), location: 0.78),
                                .init(color: Color.black.opacity(0.94), location: 0.92),
                                .init(color: .black, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                // Lower-Left Hero Identity Block (ClearLogo + Compact Metadata with Gray Star)
                VStack(alignment: .leading, spacing: 12) {
                    if let preview = trailerPreview {
                        HStack(spacing: 8) {
                            Image(systemName: preview.trailerStreamURL != nil ? "speaker.slash.fill" : "play.tv.fill")
                                .font(.system(size: 12, weight: .bold))
                            Text(preview.trailerName.map { "TRAILER PREVIEW · \($0.uppercased())" } ?? "TRAILER PREVIEW")
                                .font(.system(size: 13, weight: .bold))
                                .tracking(2.4)
                                .lineLimit(1)
                        }
                        .foregroundStyle(AuraColorSystem.metadataGray)
                    }

                    activeTitleView(maxWidth: 540, maxHeight: 112, fallbackSize: 54)
                        .opacity(metadataVisible ? 1.0 : 0.0)
                        .offset(y: metadataVisible ? 0 : 8)

                    activeMetadataRow
                        .opacity(metadataVisible ? 1.0 : 0.0)
                        .offset(y: metadataVisible ? 0 : 10)
                }
                .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                .padding(.bottom, 44)
                // The ambient label belongs to Home content, not the system sidebar.
                // Preserve the layout and art when focus leaves the Home content scope.
                .opacity(hasSeenHomeContentFocus && focusedItem.wrappedValue == nil ? 0 : 1)
            }
            .frame(maxWidth: .infinity, minHeight: 690, maxHeight: 690)
            .contentShape(Rectangle())
            .clipped()
        }
        // Platter-free custom ButtonStyle prevents tvOS .plain white focus highlight behind the ambient hero.
        .buttonStyle(AuraHeroClearButtonStyle())
        .focusEffectDisabled()
        .focused(focusedItem, equals: "home_hero")
        .accessibilityIdentifier("home-ambient-hero")
        .onChange(of: focusedItem.wrappedValue, initial: true) { _, target in
            if target != nil { hasSeenHomeContentFocus = true }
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

    // MARK: - Style B: Spotlight Rounded Carousel (With Peeking Next Card)

    private var spotlightHero: some View {
        VStack(spacing: 18) {
            GeometryReader { geometry in
                let cardWidth = max(geometry.size.width - 200, 960)
                let cardHeight: CGFloat = 490

                HStack(spacing: 28) {
                    // Main Active Hero Card
                    NavigationLink(destination: activeHeroDestination) {
                        ZStack(alignment: .bottomLeading) {
                            heroBackdropLayer(width: cardWidth, height: cardHeight)

                            LinearGradient(
                                stops: [
                                    .init(color: Color.black.opacity(0.88), location: 0.0),
                                    .init(color: Color.black.opacity(0.52), location: 0.42),
                                    .init(color: .clear, location: 0.88)
                                ],
                                startPoint: .bottomLeading,
                                endPoint: .topTrailing
                            )

                            LinearGradient(
                                colors: [Color.black.opacity(0.92), .clear],
                                startPoint: .bottom,
                                endPoint: .center
                            )

                            VStack(alignment: .leading, spacing: 12) {
                                if let preview = trailerPreview {
                                    HStack(spacing: 8) {
                                        Image(systemName: preview.trailerStreamURL != nil ? "speaker.slash.fill" : "play.tv.fill")
                                            .font(.system(size: 12, weight: .bold))
                                        Text(preview.trailerName.map { "TRAILER PREVIEW · \($0.uppercased())" } ?? "TRAILER PREVIEW")
                                            .font(.system(size: 13, weight: .bold))
                                            .tracking(2.4)
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(Color.auraAccent)
                                }

                                activeTitleView(maxWidth: 520, maxHeight: 130, fallbackSize: 54)
                                    .opacity(metadataVisible ? 1.0 : 0.0)
                                    .offset(y: metadataVisible ? 0 : 8)

                                activeMetadataRow
                                    .opacity(metadataVisible ? 1.0 : 0.0)
                                    .offset(y: metadataVisible ? 0 : 10)
                            }
                            .padding(.horizontal, 52)
                            .padding(.bottom, 38)
                        }
                        .frame(width: cardWidth, height: cardHeight)
                        .auraNativeArtworkFocusShape(cornerRadius: 22)
                    }
                    .buttonStyle(.borderless)
                    .focused(focusedItem, equals: "home_hero")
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
                                colors: [Color.black.opacity(0.88), .clear],
                                startPoint: .bottom,
                                endPoint: .top
                            )

                            VStack(alignment: .leading, spacing: 8) {
                                heroTitleView(for: nextItem, maxWidth: 360, maxHeight: 80, fallbackSize: 36)
                            }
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

            // Centered pagination dots underneath Spotlight card
            paginationDots(activeWidth: 22, dotWidth: 8, height: 5)
        }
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
    private var activeMetadataRow: some View {
        switch activePresentation {
        case .preview(let preview):
            let displayVote = (preview.mediaType == "movie" ? ratings[preview.tmdbId] : nil) ?? preview.voteAverage
            AuraMediaMetadataLineView(
                year: preview.releaseYear,
                rating: displayVote,
                genre: preview.mediaType == "series" ? "Series" : "Movie",
                placement: .trailing,
                fontSize: AuraTypography.spotlightMetadataSize,
                starSize: 15,
                foregroundColor: AuraColorSystem.supportingLabel,
                ratingColor: .primary
            )
        case .spotlight(let movie):
            metadataRow(for: movie)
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
    private func metadataRow(for item: TMDBMovie) -> some View {
        let year = item.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
        let genres = item.genreIds.flatMap {
            let names = TMDBGenres.movieGenreNames(for: $0).prefix(2).joined(separator: ", ")
            return names.isEmpty ? nil : names
        }
        let vote = ratings[item.id] ?? item.voteAverage

        AuraMediaMetadataLineView(
            year: year,
            rating: vote,
            genre: genres,
            placement: .trailing,
            fontSize: AuraTypography.spotlightMetadataSize,
            starSize: 15,
            foregroundColor: AuraColorSystem.supportingLabel,
            ratingColor: .primary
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
        let shouldKenBurns = trailerPreview?.trailerStreamURL == nil
        let candidateURLs = AuraArtworkURLBuilder.candidateURLs(
            paths: paths.map { Optional($0) },
            role: .homeBackdrop
        )
        if let url = candidateURLs.first {
            AuraCachedImage(
                url: url,
                role: .homeBackdrop,
                targetSize: CGSize(width: width ?? 1920, height: height),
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
                image
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(shouldKenBurns ? (kenBurnsExpanded ? 1.05 : 1.0) : 1.0, anchor: .top)
                    .frame(maxWidth: width ?? .infinity, minHeight: height, maxHeight: height, alignment: .top)
                    .clipped()
            } placeholder: {
                backdropPlaceholder(width: width, height: height)
            }
        } else {
            backdropPlaceholder(width: width, height: height)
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

    private func paginationDots(
        activeWidth: CGFloat,
        dotWidth: CGFloat,
        height: CGFloat,
        spacing: CGFloat = 10,
        maxDots: Int = 6
    ) -> some View {
        let count = min(max(items.count, 1), maxDots)
        let activeIdx = currentIndex % count
        return HStack(spacing: spacing) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == activeIdx ? Color.white : Color.white.opacity(0.35))
                    .frame(width: index == activeIdx ? activeWidth : dotWidth, height: height)
            }
        }
    }

    private var heroPlaceholder: some View {
        Rectangle()
            .fill(Color.black)
            .frame(maxWidth: .infinity)
            .frame(height: style == .ambient ? 690 : 500)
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
