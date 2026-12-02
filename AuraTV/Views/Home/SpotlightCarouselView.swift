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
    var onPlayItem: ((TMDBMovie, Bool) -> Void)? = nil
    var onPlayPreview: ((HomeFocusedTrailerPreview, Bool) -> Void)? = nil

    @State private var currentIndex: Int = 0
    @State private var kenBurnsExpanded: Bool = false
    @State private var metadataVisible: Bool = true
    @State private var previewStore = HeroTrailerPreviewStore.shared
    @State private var navMemory = AuraNavigationMemory.shared
    @FocusState private var isHeroFocused: Bool

    private var trailerPreview: HomeFocusedTrailerPreview? {
        autoPlayTrailersOnFocus ? previewStore.heroTrailerPreview : nil
    }

    private let timer = Timer.publish(every: 8, on: .main, in: .common).autoconnect()

    var body: some View {
        if items.isEmpty && trailerPreview == nil {
            heroPlaceholder
        } else {
            Group {
                switch style {
                case .ambient:
                    ambientHero
                case .spotlight:
                    spotlightHero
                }
            }
            .onReceive(timer) { _ in
                guard !isHeroFocused, trailerPreview == nil, items.count > 1 else { return }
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
            .onChange(of: currentIndex) { _, _ in
                metadataVisible = false
                triggerKenBurnsCycle()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    withAnimation(.easeOut(duration: 0.30)) {
                        metadataVisible = true
                    }
                }
            }
        }
    }

    private func triggerKenBurnsCycle() {
        kenBurnsExpanded = false
        withAnimation(.linear(duration: 14.0)) {
            kenBurnsExpanded = true
        }
    }

    private func updateHeroAmbientTheme(for item: TMDBMovie) {
        AppThemeCoordinator.shared.onHomeCardFocused(
            mediaType: "movie",
            tmdbId: item.id,
            title: item.title,
            overview: item.overview,
            posterPath: item.posterPath,
            backdropPath: customBackdrops[item.id] ?? item.backdropPath,
            releaseYear: item.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
            voteAverage: item.voteAverage,
            autoPlayTrailers: false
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
            return TMDBService.shared.imageURL(path: path, size: "w1280")
        }
        let targetHeight: CGFloat = style == .ambient ? 690 : 490
        AuraImageCache.shared.prefetch(urls: urls, targetSize: CGSize(width: 1920, height: targetHeight))
    }

    private var currentItem: TMDBMovie {
        items[currentIndex % items.count]
    }

    private var nextItem: TMDBMovie {
        items[(currentIndex + 1) % items.count]
    }

    // MARK: - Style A: Full-Bleed Ambient Hero (Default)

    private var ambientHero: some View {
        NavigationLink(destination: activeHeroDestination) {
            ZStack(alignment: .bottomLeading) {
                // Full-bleed edge-to-edge hero backdrop (~64% of 1080pt = 690pt) dissolving smoothly into background
                heroBackdropLayer(width: nil, height: 690)
                    .frame(maxWidth: .infinity, minHeight: 690, maxHeight: 690)
                    .clipped()
                    .overlay(
                        LinearGradient(
                            stops: [
                                .init(color: Color.black.opacity(0.84), location: 0.0),
                                .init(color: Color.black.opacity(0.42), location: 0.44),
                                .init(color: Color.black.opacity(0.0), location: 0.80)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .overlay(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.35),
                                .init(color: Color.black.opacity(0.32), location: 0.62),
                                .init(color: Color.black.opacity(0.62), location: 0.82),
                                .init(color: Color.black.opacity(0.78), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .white, location: 0.0),
                                .init(color: .white, location: 0.54),
                                .init(color: .white.opacity(0.82), location: 0.68),
                                .init(color: .white.opacity(0.44), location: 0.82),
                                .init(color: .white.opacity(0.14), location: 0.93),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                // Hero Metadata Block (leading: 80pt) + Right-aligned horizontal thin bars
                HStack(alignment: .bottom, spacing: 40) {
                    VStack(alignment: .leading, spacing: 14) {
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

                        activeTitleView(maxWidth: 680, maxHeight: 150, fallbackSize: 58)
                            .opacity(metadataVisible ? 1.0 : 0.0)
                            .offset(y: metadataVisible ? 0 : 8)

                        activeMetadataRow
                            .opacity(metadataVisible ? 1.0 : 0.0)
                            .offset(y: metadataVisible ? 0 : 10)
                    }

                    Spacer()

                    if trailerPreview == nil {
                        paginationDots(activeWidth: 52, dotWidth: 24, height: 4, spacing: 10, maxDots: 6)
                            .padding(.bottom, 12)
                    }
                }
                .padding(.horizontal, 80)
                .padding(.bottom, 54)
            }
            .frame(maxWidth: .infinity, minHeight: 690, maxHeight: 690)
            .clipped()
            .scaleEffect(isHeroFocused ? 1.006 : 1.0)
            .animation(AuraFocusStyle.spring, value: isHeroFocused)
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
        .focused($isHeroFocused)
        .auraLeftEdgeSidebarTrigger()
        .onPlayPauseCommand {
            handlePlayAction(forcePicker: false)
        }
        .background {
            TvOSPlayLongPressBridge(isEnabled: isHeroFocused && (onPlayItem != nil || onPlayPreview != nil)) {
                handlePlayAction(forcePicker: true)
            }
        }
        .onChange(of: isHeroFocused) { _, focused in
            if focused {
                AuraNavigationMemory.shared.recordFocus(tab: "Home", itemId: "home_hero", scrollId: "home_top_anchor")
                AuraNavigationMemory.shared.setHomeScrolledPastHero(false)
                if !items.isEmpty {
                    updateHeroAmbientTheme(for: currentItem)
                }
            }
        }
        .onChange(of: navMemory.restoreTick(for: "Home")) { _, _ in
            if AuraNavigationMemory.shared.lastFocusedId(for: "Home") == "home_hero" {
                DispatchQueue.main.async {
                    isHeroFocused = true
                }
            }
        }
        .onChange(of: navMemory.homeScrollToTopTick) { _, _ in
            AuraNavigationMemory.shared.recordFocus(tab: "Home", itemId: "home_hero", scrollId: "home_top_anchor")
            AuraNavigationMemory.shared.setHomeScrolledPastHero(false)
            DispatchQueue.main.async {
                isHeroFocused = true
            }
        }
        .modifier(MediaPosterContextMenuModifier(
            tmdbId: trailerPreview?.tmdbId ?? currentItem.id,
            mediaType: trailerPreview?.mediaType ?? "movie",
            title: trailerPreview?.title ?? currentItem.title,
            posterPath: trailerPreview?.posterPath ?? currentItem.posterPath,
            backdropPath: trailerPreview?.backdropPath ?? currentItem.backdropPath
        ))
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
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22)
                                .stroke(
                                    isHeroFocused ? AuraFocusStyle.cardStrokeColor : AuraFocusStyle.unfocusedStrokeColor,
                                    lineWidth: isHeroFocused ? AuraFocusStyle.cardFocusedLineWidth : 1
                                )
                        )
                        .scaleEffect(isHeroFocused ? 1.015 : 1.0)
                        .animation(AuraFocusStyle.spring, value: isHeroFocused)
                    }
                    .buttonStyle(AuraButtonStyle())
                    .focusEffectDisabled()
                    .focused($isHeroFocused)
                    .auraLeftEdgeSidebarTrigger()
                    .onPlayPauseCommand {
                        handlePlayAction(forcePicker: false)
                    }
                    .background {
                        TvOSPlayLongPressBridge(isEnabled: isHeroFocused && (onPlayItem != nil || onPlayPreview != nil)) {
                            handlePlayAction(forcePicker: true)
                        }
                    }
                    .onChange(of: isHeroFocused) { _, focused in
                        if focused {
                            AuraNavigationMemory.shared.recordFocus(tab: "Home", itemId: "home_hero", scrollId: "home_top_anchor")
                            AuraNavigationMemory.shared.setHomeScrolledPastHero(false)
                            if !items.isEmpty {
                                updateHeroAmbientTheme(for: currentItem)
                            }
                        }
                    }
                    .onChange(of: navMemory.restoreTick(for: "Home")) { _, _ in
                        if AuraNavigationMemory.shared.lastFocusedId(for: "Home") == "home_hero" {
                            DispatchQueue.main.async {
                                isHeroFocused = true
                            }
                        }
                    }
                    .onChange(of: navMemory.homeScrollToTopTick) { _, _ in
                        AuraNavigationMemory.shared.recordFocus(tab: "Home", itemId: "home_hero", scrollId: "home_top_anchor")
                        AuraNavigationMemory.shared.setHomeScrolledPastHero(false)
                        DispatchQueue.main.async {
                            isHeroFocused = true
                        }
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
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22)
                                .stroke(Color.white.opacity(0.08), lineWidth: 1)
                        )
                        .opacity(0.78)
                    }
                }
                .padding(.leading, 80)
            }
            .frame(height: 500)

            // Centered pagination dots underneath Spotlight card
            paginationDots(activeWidth: 22, dotWidth: 8, height: 5)
        }
    }

    // MARK: - Subviews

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

    @ViewBuilder
    private func activeTitleView(maxWidth: CGFloat, maxHeight: CGFloat, fallbackSize: CGFloat) -> some View {
        if let preview = trailerPreview {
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
        } else {
            heroTitleView(for: currentItem, maxWidth: maxWidth, maxHeight: maxHeight, fallbackSize: fallbackSize)
        }
    }

    @ViewBuilder
    private var activeMetadataRow: some View {
        if let preview = trailerPreview {
            HStack(spacing: 10) {
                BadgeView(text: preview.mediaType == "series" ? "SERIES" : "MOVIE", style: .outlined, fontSize: 12)

                if let year = preview.releaseYear, !year.isEmpty {
                    Text("•")
                        .foregroundStyle(.white.opacity(0.5))
                    Text(year)
                }

                let displayVote = (preview.mediaType == "movie" ? ratings[preview.tmdbId] : nil) ?? preview.voteAverage
                if let vote = displayVote, vote > 0 {
                    Text("•")
                        .foregroundStyle(.white.opacity(0.5))
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                            .foregroundStyle(Color.white.opacity(0.76))
                            .font(.system(size: 14, weight: .semibold))
                        Text(String(format: "%.1f", vote))
                            .font(.system(size: 16, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.92))
                    }
                }
            }
            .font(.system(size: 20, weight: .medium))
            .foregroundStyle(.white.opacity(0.88))
        } else {
            metadataRow(for: currentItem)
        }
    }

    @ViewBuilder
    private func heroBackdropLayer(width: CGFloat?, height: CGFloat) -> some View {
        if let preview = trailerPreview {
            ZStack {
                backdropPathImage(path: preview.backdropPath ?? preview.posterPath, width: width, height: height)

                if let streamURL = preview.trailerStreamURL {
                    AuraMutedTrailerVideoView(url: streamURL)
                        .frame(maxWidth: width ?? .infinity, minHeight: height, maxHeight: height)
                        .clipped()
                }
            }
        } else {
            backdropImage(for: currentItem, width: width, height: height)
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
        let cert = certifications[item.id] ?? (item.adult == true ? "R" : "PG-13")
        let year = item.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
        let runtime = runtimes[item.id].flatMap { $0 > 0 ? formatRuntime($0) : nil }
        let genres = item.genreIds.flatMap {
            let names = TMDBGenres.movieGenreNames(for: $0).prefix(2).joined(separator: ", ")
            return names.isEmpty ? nil : names
        }
        let metaText = [year, runtime, genres].compactMap { $0 }.joined(separator: " · ")

        HStack(spacing: 12) {
            BadgeView(text: cert, style: .outlined, fontSize: 14)

            if !metaText.isEmpty {
                Text(metaText)
            }

            if let vote = (ratings[item.id] ?? item.voteAverage), vote > 0 {
                if !metaText.isEmpty {
                    Text("·")
                }
                HStack(spacing: 5) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.76))
                    Text(String(format: "%.1f", vote))
                        .font(.system(size: 20, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.92))
                }
            }
        }
        .font(.system(size: 22, weight: .medium))
        .foregroundStyle(Color.white.opacity(0.88))
    }

    @ViewBuilder
    private func backdropImage(for item: TMDBMovie, width: CGFloat?, height: CGFloat) -> some View {
        backdropPathImage(path: customBackdrops[item.id] ?? item.backdropPath ?? item.posterPath, width: width, height: height)
    }

    @ViewBuilder
    private func backdropPathImage(path: String?, width: CGFloat?, height: CGFloat) -> some View {
        let shouldKenBurns = trailerPreview?.trailerStreamURL == nil
        if let path,
           let url = TMDBService.shared.imageURL(path: path, size: "w1280") {
            AuraCachedImage(
                url: url,
                targetSize: CGSize(width: width ?? 1920, height: height),
                keepPreviousWhileLoading: true,
                crossfadeDuration: 0.28
            ) { image in
                image
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(shouldKenBurns ? (kenBurnsExpanded ? 1.05 : 1.0) : 1.0, anchor: .center)
                    .frame(maxWidth: width ?? .infinity, minHeight: height, maxHeight: height)
                    .clipped()
            } placeholder: {
                backdropPlaceholder(width: width, height: height)
            }
        } else {
            backdropPlaceholder(width: width, height: height)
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

    private func formatRuntime(_ minutes: Int) -> String {
        let hours = minutes / 60
        let mins = minutes % 60
        if hours > 0 && mins > 0 {
            return "\(hours)h \(mins)m"
        } else if hours > 0 {
            return "\(hours)h"
        }
        return "\(mins)m"
    }
}
