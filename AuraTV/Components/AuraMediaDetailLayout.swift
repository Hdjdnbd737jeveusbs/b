import SwiftUI
import AVKit

// MARK: - Detail Hero Stagger Reveal & Zoom Transition Helpers

private struct AuraDetailHeroRevealStageKey: EnvironmentKey {
    static let defaultValue: Int = 3
}

private struct AuraDetailArtworkHarmonyKey: EnvironmentKey {
    static let defaultValue: AuraArtworkColorHarmony = .midnightDefault
}

extension EnvironmentValues {
    var auraDetailHeroRevealStage: Int {
        get { self[AuraDetailHeroRevealStageKey.self] }
        set { self[AuraDetailHeroRevealStageKey.self] = newValue }
    }

    var auraDetailArtworkHarmony: AuraArtworkColorHarmony {
        get { self[AuraDetailArtworkHarmonyKey.self] }
        set { self[AuraDetailArtworkHarmonyKey.self] = newValue }
    }
}

extension View {
    @ViewBuilder
    func auraZoomNavigationTransition<ID: Hashable>(
        sourceID: ID,
        in namespace: Namespace.ID?,
        reduceMotion: Bool
    ) -> some View {
        if let namespace, !reduceMotion {
            self.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            self
        }
    }
}

// MARK: - Shared Detail Focus Targets

enum AuraDetailFocusButton: Hashable {
    case play
    case watchlist
    case watched
    case more

    static var launchFocusArgument: String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-detailFocus"), args.indices.contains(idx + 1) {
            return args[idx + 1].lowercased()
        }
        #endif
        return nil
    }

    static var initialButtonFromLaunchArguments: AuraDetailFocusButton? {
        #if DEBUG
        switch launchFocusArgument {
        case "watchlist": return .watchlist
        case "watched": return .watched
        case "artwork", "rewatch", "more": return .more
        case "season", "episode", "cast": return nil
        default: break
        }
        #endif
        return .play
    }
}

enum AuraDetailHeroLayoutStyle: Equatable, Sendable {
    /// Full-viewport 100% hero with bottom-left anchored identity + 4-button bar; shelves start below the fold.
    case fullViewportBottomAnchored
    /// Lower-third hero positioned above the horizontal season selector and peeking episode shelf.
    case lowerThirdWithPeekingShelf
}

// MARK: - Unified Movie & Series Detail Shell (Approved Golden References)

struct AuraMediaDetailShell<HeroContent: View, SectionsContent: View>: View {
    let title: String
    let mediaType: String
    let tmdbId: Int
    let logoPath: String?
    let yearText: String?
    let rating: Double?
    let backdropPath: String?
    let posterPath: String?
    let ambientGlowColor: Color?
    let backgroundStyle: String
    let detailEntered: Bool
    let reduceMotion: Bool
    var heroLayoutStyle: AuraDetailHeroLayoutStyle = .fullViewportBottomAnchored
    @ViewBuilder var heroContent: () -> HeroContent
    @ViewBuilder var sectionsContent: () -> SectionsContent

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var themeCoordinator = AppThemeCoordinator.shared
    @State private var scrollBackdropProgress: CGFloat = 0
    @State private var headerBlurProgress: CGFloat = 0
    @State private var heroRevealStage: Int = 0
    @State private var revealTask: Task<Void, Never>?
    @State private var resolvedBackdropState: AuraArtworkResolvedState?

    private struct DetailScrollMetrics: Equatable, Sendable {
        let backdropProgress: CGFloat
        let headerProgress: CGFloat
    }

    private var backdropPresentationIdentity: String {
        "detail:\(mediaType.lowercased()):\(tmdbId):\(backdropPath ?? posterPath ?? "none")"
    }

    private var backdropCandidateURLs: [URL] {
        AuraArtworkURLBuilder.candidateURLs(
            paths: [backdropPath, posterPath],
            role: .detailBackdrop
        )
    }

    private var artworkHarmony: AuraArtworkColorHarmony {
        guard backgroundStyle != "OLED Black" else {
            return AuraArtworkColorHarmony.resolve(from: nil, reduceTransparency: true)
        }
        let source: Color? = {
            if let ambientGlowColor, ambientGlowColor != .clear {
                return ambientGlowColor
            }
            let coordinated = themeCoordinator.focusedGlowColor
            return coordinated == .clear ? nil : coordinated
        }()
        return AuraArtworkColorHarmony.resolve(from: source, reduceTransparency: reduceTransparency)
    }

    private var localizedScrimTint: Color {
        guard !reduceTransparency, backgroundStyle != "OLED Black" else { return .black }
        return artworkHarmony.ambientWash
    }

    private var breadcrumbTitle: String {
        mediaType.lowercased() == "series" ? "TV Shows" : "Movies"
    }

    var body: some View {
        GeometryReader { geometry in
            let isPeekingSeriesHero = heroLayoutStyle == .lowerThirdWithPeekingShelf
            let heroMinHeight = isPeekingSeriesHero ? (geometry.size.height * 0.805) : geometry.size.height
            // Keep detail-play-button comfortably above tvOS UIScrollView's bottom focus margin so
            // initial .defaultFocus never auto-scrolls below-the-fold shelves into view.
            let heroBottomInset: CGFloat = isPeekingSeriesHero ? 10 : 108
            let sectionSpacing: CGFloat = isPeekingSeriesHero ? 20 : 44

            ZStack(alignment: .topLeading) {
                Color.black.ignoresSafeArea()

                backdropLayer(geometry: geometry)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: sectionSpacing) {
                        heroContent()
                            .environment(\.auraDetailHeroRevealStage, reduceMotion ? 3 : heroRevealStage)
                            .environment(\.auraDetailArtworkHarmony, artworkHarmony)
                            .padding(.bottom, heroBottomInset)
                            .frame(
                                maxWidth: geometry.size.width * 0.62,
                                minHeight: heroMinHeight,
                                alignment: .bottomLeading
                            )
                            .padding(.leading, AuraDesignMetrics.screenHorizontalInset)
                            .focusSection()

                        sectionsContent()

                        Spacer().frame(height: 60)
                    }
                }
                .contentMargins(.all, 0, for: .scrollContent)
                .onScrollGeometryChange(for: DetailScrollMetrics.self) { scrollGeo in
                    let offset = max(0, scrollGeo.contentOffset.y + scrollGeo.contentInsets.top)
                    let rawBackdrop = min(max(offset / 420.0, 0.0), 1.0)
                    let rawHeader = min(max((offset - 260.0) / 140.0, 0.0), 1.0)
                    return DetailScrollMetrics(
                        backdropProgress: (rawBackdrop * 60.0).rounded() / 60.0,
                        headerProgress: (rawHeader * 50.0).rounded() / 50.0
                    )
                } action: { _, metrics in
                    scrollBackdropProgress = metrics.backdropProgress
                    headerBlurProgress = metrics.headerProgress
                }

                // Subtle top-left breadcrumb/back indicator matching Movie.webp & Seires.webp
                breadcrumbHeader
                    .opacity(max(0.0, 1.0 - (headerBlurProgress * 1.4)))
                    .allowsHitTesting(false)

                if headerBlurProgress > 0.02 {
                    stickyHeaderBar
                        .opacity(headerBlurProgress)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            startStaggeredHeroReveal()
        }
        .onDisappear {
            revealTask?.cancel()
            revealTask = nil
        }
        .overlay(alignment: .topLeading) {
            AuraUITestArtworkProbeView(
                identifier: "hero-artwork-probe-detail",
                state: resolvedBackdropState
            )
        }
    }

    private func startStaggeredHeroReveal() {
        revealTask?.cancel()
        if reduceMotion {
            heroRevealStage = 3
            return
        }
        guard heroRevealStage < 3 else { return }
        heroRevealStage = 0
        revealTask = Task { @MainActor in
            // Brief clean artwork arrival before staggered spring reveal
            try? await Task.sleep(for: .milliseconds(55))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.45, bounce: 0)) {
                heroRevealStage = 1
            }

            try? await Task.sleep(for: .milliseconds(70))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.45, bounce: 0)) {
                heroRevealStage = 2
            }

            try? await Task.sleep(for: .milliseconds(70))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.45, bounce: 0)) {
                heroRevealStage = 3
            }
        }
    }

    @ViewBuilder
    private func backdropLayer(geometry: GeometryProxy) -> some View {
        let width = geometry.size.width
        let fullHeight = geometry.size.height
        let heroHeight = fullHeight
        let scroll = min(max(scrollBackdropProgress, 0), 1)
        let dynamicBlur: CGFloat = reduceMotion ? 0 : scroll * 28
        let scrimTint = localizedScrimTint

        ZStack(alignment: .top) {
            if let primaryURL = backdropCandidateURLs.first {
                AuraCachedImage(
                    url: primaryURL,
                    role: .detailBackdrop,
                    targetSize: CGSize(width: width, height: heroHeight),
                    keepPreviousWhileLoading: true,
                    crossfadeDuration: 0.28,
                    fallbackURLs: Array(backdropCandidateURLs.dropFirst()),
                    presentationIdentity: backdropPresentationIdentity,
                    onPresentationResolved: { state in
                        if resolvedBackdropState != state {
                            resolvedBackdropState = state
                        }
                    }
                ) { image in
                    image
                        .resizable()
                        .scaledToFill()
                        .frame(width: width, height: heroHeight, alignment: .top)
                        .clipped()
                        .backgroundExtensionEffect()
                } placeholder: {
                    Rectangle()
                        .fill(Color.auraSurface)
                        .frame(width: width, height: heroHeight)
                }
            } else {
                Rectangle()
                    .fill(Color.auraSurface)
                    .frame(width: width, height: heroHeight)
            }
        }
        .frame(width: width, height: fullHeight, alignment: .top)
        .blur(radius: dynamicBlur)
        .clipped()
        // Scroll-driven transition into a soft color-matched ambient canvas for lower shelves
        .overlay {
            ZStack {
                if backgroundStyle != "OLED Black" {
                    scrimTint.opacity(scroll * 0.42)
                }
                Color.black.opacity(scroll * 0.56)
            }
            .allowsHitTesting(false)
        }
        // Subtle top-edge gradient keeping top-left '< Movies' / '< TV Shows' crisp over bright skies
        .overlay(alignment: .top) {
            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.42), location: 0.0),
                    .init(color: .clear, location: 0.18)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
        // Strengthened localized bottom-leading dark scrim behind Title, metadata, action bar & seasons
        .overlay(alignment: .bottomLeading) {
            RadialGradient(
                stops: [
                    .init(color: Color.black.opacity(0.86), location: 0.0),
                    .init(color: Color.black.opacity(0.64), location: 0.34),
                    .init(color: scrimTint.opacity(0.32), location: 0.54),
                    .init(color: .clear, location: 0.82)
                ],
                center: UnitPoint(x: 0.08, y: 0.90),
                startRadius: 30,
                endRadius: 940
            )
            .allowsHitTesting(false)
        }
        // Smooth multi-stop bottom dark gradient scrim keeping white labels & season tabs legible over bright backdrops
        .overlay(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .clear, location: 0.44),
                    .init(color: Color.black.opacity(0.34), location: 0.60),
                    .init(color: Color.black.opacity(0.66), location: 0.74),
                    .init(color: Color.black.opacity(0.86), location: 0.86),
                    .init(color: Color.black.opacity(0.95), location: 0.94),
                    .init(color: Color.black, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        )
        .ignoresSafeArea()
    }

    private var breadcrumbHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: "chevron.left")
                .font(.system(size: 18, weight: .semibold))
            Text(breadcrumbTitle)
                .font(.system(size: 22, weight: .medium))
        }
        .foregroundStyle(Color.white.opacity(0.76))
        .shadow(color: .black.opacity(0.48), radius: 3, y: 1)
        .padding(.leading, AuraDesignMetrics.screenHorizontalInset)
        .padding(.top, 46)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("detail-breadcrumb-label")
        .accessibilityLabel(breadcrumbTitle)
    }

    private var stickyHeaderBar: some View {
        HStack(spacing: 18) {
            TitleLogoView(
                title: title,
                mediaType: mediaType == "series" ? "tv" : "movie",
                tmdbId: tmdbId,
                preloadedLogoPath: logoPath,
                maxWidth: 260,
                maxHeight: 54,
                fallbackFontSize: 28,
                alignment: .leading
            )

            Spacer()

            HStack(spacing: 12) {
                if let yearText, !yearText.isEmpty {
                    Text(yearText)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.84))
                }
                if let rating, rating > 0 {
                    HStack(spacing: 5) {
                        Image(systemName: AuraSymbols.rating)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AuraColorSystem.metadataGray)
                        Text(String(format: "%.1f", rating))
                            .font(.system(size: 18, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.88))
                    }
                }
            }
        }
        .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
        .frame(maxWidth: .infinity)
        .frame(height: 102)
        .background(.ultraThinMaterial)
        .background(Color.black.opacity(0.45))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(height: 1)
        }
    }
}

// MARK: - Unified Hero Identity Column (ClearLogo & Single-Line Metadata Only — Zero Synopsis in Hero)

struct AuraDetailHeroIdentityBlock: View {
    let title: String?
    let tmdbMediaType: String // "movie" or "tv"
    let tmdbId: Int
    let logoPath: String?
    let metadataItems: [String]
    let fallbackYear: String?
    let addonMetaSourceName: String?
    let preferredRating: Double?

    @Environment(\.auraDetailHeroRevealStage) private var revealStage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var logoVisible: Bool { reduceMotion || revealStage >= 1 }
    private var metadataVisible: Bool { reduceMotion || revealStage >= 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Group {
                if let title, !title.isEmpty {
                    TitleLogoView(
                        title: title,
                        mediaType: tmdbMediaType,
                        tmdbId: tmdbId,
                        preloadedLogoPath: logoPath,
                        maxWidth: 540,
                        maxHeight: 120,
                        fallbackFontSize: 54,
                        alignment: .leading
                    )
                } else {
                    ProgressView()
                        .tint(.white)
                }
            }
            .opacity(logoVisible ? 1.0 : 0.0)
            .offset(y: logoVisible ? 0 : 12)

            let primarySummary: String? = {
                if !metadataItems.isEmpty {
                    return metadataItems.joined(separator: " · ")
                }
                if let fallbackYear, !fallbackYear.isEmpty {
                    return fallbackYear
                }
                return nil
            }()

            if primarySummary != nil || (preferredRating ?? 0) > 0 || !(addonMetaSourceName?.isEmpty ?? true) {
                HStack(spacing: 12) {
                    AuraMediaMetadataLineView(
                        year: primarySummary,
                        rating: preferredRating,
                        genre: nil,
                        placement: .trailing,
                        fontSize: 23,
                        starSize: 16,
                        foregroundColor: Color.white.opacity(0.88),
                        starColor: AuraColorSystem.metadataGray,
                        ratingColor: Color.white.opacity(0.92)
                    )
                    .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("detail-metadata-line")
                    .accessibilityLabel(
                        AuraMediaMetadataLineView.accessibleText(
                            year: primarySummary,
                            rating: preferredRating,
                            genre: nil,
                            placement: .trailing
                        )
                    )

                    if let addonMetaSourceName, !addonMetaSourceName.isEmpty {
                        Text(addonMetaSourceName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(AppPalette.badgeFill, in: Capsule())
                            .overlay(Capsule().stroke(AppPalette.badgeBorder, lineWidth: 1))
                    }
                }
                .opacity(metadataVisible ? 1.0 : 0.0)
                .offset(y: metadataVisible ? 0 : 10)
            }
        }
    }
}

// MARK: - Below-the-Fold About / Synopsis Section (Keeps Hero Clean While Preserving Synopsis Below Fold)

struct AuraDetailSynopsisSection: View {
    let overview: String?

    @ScaledMetric(relativeTo: .title3) private var headerFontSize: CGFloat = 26
    @ScaledMetric(relativeTo: .body) private var overviewFontSize: CGFloat = 21

    var body: some View {
        if let overview, !overview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("About")
                    .font(.system(size: headerFontSize, weight: .bold))
                    .foregroundStyle(.white)

                Text(overview)
                    .font(.system(size: overviewFontSize, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.80))
                    .lineSpacing(5)
                    .frame(maxWidth: 960, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
            .accessibilityIdentifier("detail-about-section")
        }
    }
}

// MARK: - Unified 4-Button Detail Action Bar (Play Capsule + Watchlist '+' + Watched '✓' + More '⋯')

struct AuraDetailActionBar<ExtraMenuContent: View>: View {
    let playAccessibilityLabel: String
    let resumeLabel: String?
    let resumeProgress: Double?
    let showRewatch: Bool
    let isWatched: Bool
    let isInWatchlist: Bool
    let focusedButton: FocusState<AuraDetailFocusButton?>.Binding
    let onPlay: (Bool) -> Void
    let onRewatch: () -> Void
    let onToggleWatched: () -> Void
    let onOpenArtwork: () -> Void
    let onToggleWatchlist: () -> Void
    let onWatchTrailer: () -> Void
    let onFocusRecorded: (AuraDetailFocusButton) -> Void
    @ViewBuilder var extraMenuContent: () -> ExtraMenuContent

    @Environment(\.auraDetailHeroRevealStage) private var revealStage
    @Environment(\.auraDetailArtworkHarmony) private var artworkHarmony
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var actionsVisible: Bool { reduceMotion || revealStage >= 3 }

    var body: some View {
        let isResuming = (resumeProgress ?? 0) > 0 && (resumeProgress ?? 0) < 0.90
        let buttonTitle = isResuming ? (resumeLabel ?? playAccessibilityLabel) : playAccessibilityLabel
        // Deep lower-edge poster-harmonized glass tints: Play is slightly more luminous than secondary circles
        let primaryPlayTint = artworkHarmony.ambientWash
        let secondaryCircleTint = artworkHarmony.deepCanvas

        AuraNativeGlassActionGroup(spacing: AuraDesignMetrics.detailActionSpacing) {
            AuraNativePlayCapsuleButton(
                title: buttonTitle,
                progress: isResuming ? resumeProgress : nil,
                iconOnly: !isResuming,
                prominentHeroSize: true,
                glassTint: primaryPlayTint,
                onLongPress: {
                    onFocusRecorded(.play)
                    onPlay(true)
                }
            ) {
                onFocusRecorded(.play)
                onPlay(false)
            }
            .focused(focusedButton, equals: .play)
            .accessibilityIdentifier("detail-play-button")

            AuraNativeCircleButton(
                systemImage: isInWatchlist ? "bookmark.fill" : AuraSymbols.add,
                accessibilityTitle: isInWatchlist ? "Remove from Watchlist" : "Add to Watchlist",
                isSelected: isInWatchlist,
                prominentHeroSize: true,
                glassTint: secondaryCircleTint
            ) {
                onFocusRecorded(.watchlist)
                onToggleWatchlist()
            }
            .focused(focusedButton, equals: .watchlist)
            .accessibilityIdentifier("detail-watchlist-button")

            AuraNativeCircleButton(
                systemImage: isWatched ? AuraSymbols.watchedFill : AuraSymbols.checkmark,
                accessibilityTitle: isWatched ? "Marked as Watched" : "Mark as Watched",
                isSelected: isWatched,
                prominentHeroSize: true,
                glassTint: secondaryCircleTint
            ) {
                onFocusRecorded(.watched)
                onToggleWatched()
            }
            .focused(focusedButton, equals: .watched)
            .accessibilityIdentifier("detail-watched-button")

            AuraNativeMoreMenu(prominentHeroSize: true, glassTint: secondaryCircleTint) {
                Button {
                    onFocusRecorded(.more)
                    onPlay(true)
                } label: {
                    Label("Choose Stream Source...", systemImage: "list.bullet.rectangle")
                }

                if showRewatch {
                    Button {
                        onFocusRecorded(.more)
                        onRewatch()
                    } label: {
                        Label("Rewatch", systemImage: AuraSymbols.rewatch)
                    }
                }

                Button {
                    onFocusRecorded(.more)
                    onOpenArtwork()
                } label: {
                    Label("Change Artwork...", systemImage: AuraSymbols.artwork)
                }

                Button {
                    onFocusRecorded(.more)
                    onWatchTrailer()
                } label: {
                    Label("Watch Trailer", systemImage: AuraSymbols.trailer)
                }

                extraMenuContent()
            }
            .focused(focusedButton, equals: .more)
            .accessibilityIdentifier("detail-more-menu")
        }
        // Keep action bar at full opacity from frame 0 so tvOS UIFocusSystem always allows
        // initial .defaultFocus on detail-play-button during the staggered hero reveal.
        .offset(y: actionsVisible ? 0 : 8)
    }
}

// MARK: - Horizontal Season Selector (Approved Clean Pills: White Capsule Focused, Plain Text Unfocused)

enum AuraSeasonDisplayOrdering {
    /// Places numbered seasons (Season 1, 2, 3...) first in ascending order, preserving Specials (0) at the end.
    static func orderedSeasons(from seasons: [TMDBSeason]) -> [TMDBSeason] {
        seasons.sorted { lhs, rhs in
            if lhs.seasonNumber == 0 && rhs.seasonNumber != 0 { return false }
            if rhs.seasonNumber == 0 && lhs.seasonNumber != 0 { return true }
            return lhs.seasonNumber < rhs.seasonNumber
        }
    }

    static func label(for season: TMDBSeason) -> String {
        let trimmed = season.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return season.seasonNumber == 0 ? "Specials" : "Season \(season.seasonNumber)"
    }
}

struct AuraHorizontalSeasonSelector: View {
    let seasons: [TMDBSeason]
    let selectedSeasonNumber: Int
    var showSpoilerToggle: Bool = false
    var showAllSpoilers: Bool = false
    var focusedSeasonNumber: FocusState<Int?>.Binding
    var isSpoilerToggleFocused: FocusState<Bool>.Binding
    let onSelectSeason: (Int) -> Void
    var onToggleSpoilers: (() -> Void)? = nil

    @Namespace private var seasonFocusNamespace

    @ViewBuilder
    private var seasonScrollBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            ScrollViewReader { proxy in
                HStack(spacing: AuraDesignMetrics.detailSeasonSpacing) {
                    ForEach(seasons) { season in
                        AuraSeasonTabButton(
                            title: AuraSeasonDisplayOrdering.label(for: season),
                            seasonNumber: season.seasonNumber,
                            isSelected: season.seasonNumber == selectedSeasonNumber,
                            focusedSeasonNumber: focusedSeasonNumber
                        ) {
                            onSelectSeason(season.seasonNumber)
                        }
                        .id(season.seasonNumber)
                        .prefersDefaultFocus(season.seasonNumber == selectedSeasonNumber, in: seasonFocusNamespace)
                    }
                }
                .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                .padding(.vertical, AuraDesignMetrics.detailActionFocusClearancePadding)
                .onChange(of: focusedSeasonNumber.wrappedValue) { oldValue, newValue in
                    // When entering the compact season bar from above/below (e.g. a wide Resume pill),
                    // route initial focus to the currently selected season rather than an adjacent tab.
                    if oldValue == nil,
                       let entered = newValue,
                       entered != selectedSeasonNumber,
                       seasons.contains(where: { $0.seasonNumber == selectedSeasonNumber }) {
                        focusedSeasonNumber.wrappedValue = selectedSeasonNumber
                        return
                    }
                    guard let newValue else { return }
                    withAnimation(.easeInOut(duration: 0.18)) {
                        proxy.scrollTo(newValue, anchor: .center)
                    }
                }
            }
        }
        .scrollClipDisabled()
        .focusScope(seasonFocusNamespace)
        .focusSection()
    }

    var body: some View {
        if showSpoilerToggle, let onToggleSpoilers {
            HStack(alignment: .center, spacing: 18) {
                seasonScrollBar
                    .frame(maxWidth: .infinity)

                AuraNativeCapsuleButton(
                    title: showAllSpoilers ? "Hide Spoilers" : "Reveal Spoilers",
                    systemImage: showAllSpoilers ? "eye.fill" : "eye.slash.fill",
                    isSelected: showAllSpoilers,
                    action: onToggleSpoilers
                )
                .controlSize(.small)
                .focused(isSpoilerToggleFocused)
                .padding(.trailing, AuraDesignMetrics.screenHorizontalInset)
                .accessibilityIdentifier("series-spoiler-toggle")
                .accessibilityHint("Toggles visibility of unwatched episode artwork and descriptions")
            }
        } else {
            seasonScrollBar
        }
    }
}

/// Minimal text-only season selector button style:
/// renders floating typography directly over the dark backdrop with zero capsule fill, border, or shadow box.
private struct AuraSeasonPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

private struct AuraSeasonTabButton: View {
    let title: String
    let seasonNumber: Int
    let isSelected: Bool
    var focusedSeasonNumber: FocusState<Int?>.Binding
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .callout) private var labelFontSize: CGFloat = 22

    private var isFocused: Bool {
        focusedSeasonNumber.wrappedValue == seasonNumber
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: labelFontSize, weight: isFocused ? .bold : (isSelected ? .semibold : .medium)))
                .foregroundStyle(
                    isFocused || isSelected
                        ? Color.white
                        : Color.white.opacity(0.55)
                )
                .shadow(
                    color: isFocused ? Color.white.opacity(0.28) : Color.black.opacity(0.45),
                    radius: isFocused ? 6 : 2,
                    y: isFocused ? 0 : 1
                )
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
                .scaleEffect(isFocused && !reduceMotion ? 1.08 : 1.0)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isFocused)
        }
        .buttonStyle(AuraSeasonPillButtonStyle())
        .focusEffectDisabled()
        .focused(focusedSeasonNumber, equals: seasonNumber)
        .accessibilityIdentifier("series-season-pill-\(seasonNumber)")
        .accessibilityLabel(title)
        .accessibilityValue(isSelected ? "Selected" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint("Selects \(title)")
    }
}

// MARK: - Shared Horizontal Detail Shelf Recommendation Card (Exact 16:9 + Neutral Gray Star)

struct AuraDetailShelfRecommendationCard<Destination: View>: View {
    let title: String
    let year: String?
    let rating: Double?
    let genre: String?
    let fallbackSubtitle: String
    let backdropPath: String?
    let posterPath: String?
    var badgeText: String? = nil
    var cardSize: CGSize = AuraDesignMetrics.detailShelfCardSize
    var artworkRole: AuraArtworkRole = .shelfCard
    var isCurrentTitle: Bool = false
    var accessibilityId: String? = nil
    var zoomSourceID: String? = nil
    @ViewBuilder var destination: () -> Destination

    @Environment(\.auraZoomNamespace) private var envZoomNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isCardFocused: Bool
    @ScaledMetric(relativeTo: .callout) private var titleFontSize: CGFloat = 19
    @ScaledMetric(relativeTo: .caption) private var subtitleFontSize: CGFloat = 15

    private var candidateURLs: [URL] {
        AuraArtworkURLBuilder.candidateURLs(
            paths: [backdropPath, posterPath],
            role: artworkRole
        )
    }

    private var accessibleSubtitle: String {
        AuraMediaMetadataLineView.accessibleText(
            year: year,
            rating: rating,
            genre: genre,
            fallbackText: fallbackSubtitle,
            placement: .afterYear
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                if isCurrentTitle {
                    Button {} label: {
                        artworkContent
                    }
                } else {
                    NavigationLink(destination: destination()) {
                        artworkContent
                    }
                }
            }
            .auraNativeParallaxCardStyle(cornerRadius: AuraDesignMetrics.cardCornerRadius)
            .focused($isCardFocused)
            .auraMatchedZoomSource(id: zoomSourceID ?? "", in: zoomSourceID != nil ? envZoomNamespace : nil)
            .accessibilityIdentifier(accessibilityId ?? "")
            .accessibilityLabel("\(title), \(accessibleSubtitle)")
            .accessibilityHint(isCurrentTitle ? "Current title" : "Opens details")

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(isCardFocused ? Color.white : Color.white.opacity(0.92))
                    .lineLimit(1)

                AuraMediaMetadataLineView(
                    year: year,
                    rating: rating,
                    genre: genre,
                    fallbackText: fallbackSubtitle,
                    placement: .afterYear,
                    fontSize: subtitleFontSize,
                    foregroundColor: AuraColorSystem.metadataGray,
                    starColor: AuraColorSystem.metadataGray
                )
            }
            .frame(width: cardSize.width, alignment: .leading)
            .offset(y: isCardFocused ? 10 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isCardFocused)
            .allowsHitTesting(false)
        }
    }

    private var artworkContent: some View {
        ZStack(alignment: .topLeading) {
            if let url = candidateURLs.first {
                AuraCachedImage(
                    url: url,
                    role: artworkRole,
                    targetSize: cardSize,
                    fallbackURLs: Array(candidateURLs.dropFirst())
                ) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: cardSize.width, height: cardSize.height)
                        .clipped()
                } placeholder: {
                    AuraShimmerPlaceholderView(cornerRadius: AuraDesignMetrics.cardCornerRadius, iconName: "film")
                        .frame(width: cardSize.width, height: cardSize.height)
                }
            } else {
                AuraShimmerPlaceholderView(cornerRadius: AuraDesignMetrics.cardCornerRadius, iconName: "film")
                    .frame(width: cardSize.width, height: cardSize.height)
            }

            if let badgeText, !badgeText.isEmpty {
                Text(badgeText)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.92), in: Capsule())
                    .padding(10)
            }
        }
        .frame(width: cardSize.width, height: cardSize.height)
        .auraNativeArtworkFocusShape(cornerRadius: AuraDesignMetrics.cardCornerRadius)
    }
}

// MARK: - Native Full-Screen Trailer Sheet

struct AuraPlayableTrailer: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let streamURL: URL
}

struct AuraTrailerModalView: View {
    let trailer: AuraPlayableTrailer
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .onAppear {
            let avPlayer = AVPlayer(url: trailer.streamURL)
            player = avPlayer
            avPlayer.play()
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
        .onExitCommand {
            dismiss()
        }
    }
}
