import SwiftUI
import AVKit

// MARK: - Detail Hero Stagger Reveal & Zoom Transition Helpers

private struct AuraDetailHeroRevealStageKey: EnvironmentKey {
    static let defaultValue: Int = 3
}

extension EnvironmentValues {
    var auraDetailHeroRevealStage: Int {
        get { self[AuraDetailHeroRevealStageKey.self] }
        set { self[AuraDetailHeroRevealStageKey.self] = newValue }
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
    case rewatch
    case watched
    case artwork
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
        case "rewatch": return .rewatch
        case "watched": return .watched
        case "artwork": return .artwork
        case "more": return .more
        case "season", "episode", "cast": return nil
        default: break
        }
        #endif
        return .play
    }
}

// MARK: - Unified Movie & Series Detail Shell (Approved Series Master Reference)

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

    private var localizedScrimTint: Color {
        guard !reduceTransparency, backgroundStyle != "OLED Black" else { return .black }
        if let ambientGlowColor, ambientGlowColor != .clear {
            return ambientGlowColor
        }
        let coordinated = themeCoordinator.focusedGlowColor
        return coordinated == .clear ? .black : coordinated
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Color.black.ignoresSafeArea()

                backdropLayer(geometry: geometry)

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: AuraDesignMetrics.detailSectionSpacing) {
                        heroContent()
                            .environment(\.auraDetailHeroRevealStage, reduceMotion ? 3 : heroRevealStage)
                            .frame(
                                maxWidth: geometry.size.width * 0.58,
                                minHeight: geometry.size.height * 0.50,
                                alignment: .topLeading
                            )
                            .padding(.leading, AuraDesignMetrics.screenHorizontalInset)
                            .focusSection()

                        sectionsContent()

                        Spacer().frame(height: 60)
                    }
                }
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
        let heroHeight = fullHeight * 0.88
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
        // Localized color-matched bottom-leading scrim behind Title Logo, metadata & actions
        // (keeps upper hero artwork completely clean and unobstructed)
        .overlay(alignment: .bottomLeading) {
            RadialGradient(
                stops: [
                    .init(color: Color.black.opacity(0.68), location: 0.0),
                    .init(color: scrimTint.opacity(0.42), location: 0.34),
                    .init(color: .clear, location: 0.74)
                ],
                center: UnitPoint(x: 0.06, y: 0.86),
                startRadius: 30,
                endRadius: 820
            )
            .allowsHitTesting(false)
        }
        .overlay(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .clear, location: 0.44),
                    .init(color: scrimTint.opacity(0.36), location: 0.62),
                    .init(color: Color.black.opacity(0.78), location: 0.78),
                    .init(color: Color.black.opacity(0.96), location: 0.90),
                    .init(color: Color.black, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        )
        .ignoresSafeArea()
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

// MARK: - Unified Hero Identity Column (ClearLogo, Compact Metadata, Technical Badges & Synopsis)

struct AuraDetailHeroIdentityBlock: View {
    let title: String?
    let tmdbMediaType: String // "movie" or "tv"
    let tmdbId: Int
    let logoPath: String?
    let metadataItems: [String]
    let fallbackYear: String?
    let addonMetaSourceName: String?
    let preferredRating: Double?
    let overview: String?

    @Environment(\.auraDetailHeroRevealStage) private var revealStage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var overviewFontSize: CGFloat = 22

    private var logoVisible: Bool { reduceMotion || revealStage >= 1 }
    private var metadataVisible: Bool { reduceMotion || revealStage >= 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer().frame(height: AuraDesignMetrics.detailHeroTopInset)

            Group {
                if let title, !title.isEmpty {
                    TitleLogoView(
                        title: title,
                        mediaType: tmdbMediaType,
                        tmdbId: tmdbId,
                        preloadedLogoPath: logoPath,
                        maxWidth: 540,
                        maxHeight: 124,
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
                        foregroundColor: Color.white.opacity(0.84),
                        starColor: AuraColorSystem.metadataGray,
                        ratingColor: Color.white.opacity(0.88)
                    )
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
                            .foregroundStyle(.white.opacity(0.84))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(AppPalette.badgeFill, in: Capsule())
                            .overlay(Capsule().stroke(AppPalette.badgeBorder, lineWidth: 1))
                    }
                }
                .opacity(metadataVisible ? 1.0 : 0.0)
                .offset(y: metadataVisible ? 0 : 10)
            }

            if let overview, !overview.isEmpty {
                Text(overview)
                    .font(.system(size: overviewFontSize, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.84))
                    .lineLimit(3)
                    .lineSpacing(5)
                    .frame(maxWidth: 700, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(metadataVisible ? 1.0 : 0.0)
                    .offset(y: metadataVisible ? 0 : 10)
            }
        }
    }
}

// MARK: - Unified Detail Action Bar (Icon-Only Play Pill / Resume Pill + Circle & More Controls)

struct AuraDetailActionBar<ExtraMenuContent: View>: View {
    let playAccessibilityLabel: String
    let resumeLabel: String?
    let resumeProgress: Double?
    let showRewatch: Bool
    let isWatched: Bool
    let hasCustomArtwork: Bool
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var actionsVisible: Bool { reduceMotion || revealStage >= 3 }

    var body: some View {
        let isResuming = (resumeProgress ?? 0) > 0 && (resumeProgress ?? 0) < 0.90
        let buttonTitle = isResuming ? (resumeLabel ?? playAccessibilityLabel) : playAccessibilityLabel

        AuraNativeGlassActionGroup(spacing: AuraDesignMetrics.detailActionSpacing) {
            AuraNativePlayCapsuleButton(
                title: buttonTitle,
                progress: isResuming ? resumeProgress : nil,
                iconOnly: !isResuming,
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

            if showRewatch {
                AuraNativeCapsuleButton(title: "Rewatch", systemImage: AuraSymbols.rewatch) {
                    onFocusRecorded(.rewatch)
                    onRewatch()
                }
                .focused(focusedButton, equals: .rewatch)
                .accessibilityIdentifier("detail-rewatch-button")
            }

            AuraNativeCircleButton(
                systemImage: isWatched ? AuraSymbols.watchedFill : AuraSymbols.checkmark,
                accessibilityTitle: isWatched ? "Marked as Watched" : "Mark as Watched",
                isSelected: isWatched
            ) {
                onFocusRecorded(.watched)
                onToggleWatched()
            }
            .focused(focusedButton, equals: .watched)
            .accessibilityIdentifier("detail-watched-button")

            AuraNativeCircleButton(
                systemImage: AuraSymbols.artwork,
                accessibilityTitle: "Change Artwork",
                isSelected: hasCustomArtwork
            ) {
                onFocusRecorded(.artwork)
                onOpenArtwork()
            }
            .focused(focusedButton, equals: .artwork)
            .accessibilityIdentifier("detail-artwork-button")

            AuraNativeMoreMenu {
                Button {
                    onFocusRecorded(.more)
                    onPlay(true)
                } label: {
                    Label("Choose Stream Source...", systemImage: "list.bullet.rectangle")
                }

                Button {
                    onFocusRecorded(.more)
                    onWatchTrailer()
                } label: {
                    Label("Watch Trailer", systemImage: AuraSymbols.trailer)
                }

                Button {
                    onFocusRecorded(.more)
                    onToggleWatchlist()
                } label: {
                    Label(
                        isInWatchlist ? "Remove from Watchlist" : "Add to Watchlist",
                        systemImage: isInWatchlist ? "bookmark.slash" : "bookmark"
                    )
                }

                Button {
                    onFocusRecorded(.more)
                    onOpenArtwork()
                } label: {
                    Label("Change Artwork...", systemImage: AuraSymbols.artwork)
                }

                Button {
                    onFocusRecorded(.more)
                    onToggleWatched()
                } label: {
                    Label(
                        isWatched ? "Mark as Unwatched" : "Mark as Watched",
                        systemImage: isWatched ? "eye.slash" : AuraSymbols.checkmark
                    )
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
                HStack(spacing: AuraDesignMetrics.detailSeasonTextSpacing) {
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

/// Approved A5-3 compact intrinsic native `.plain` capsule season tab:
/// bare unfocused typography with stronger semantic emphasis on the selected season, and native tvOS 27.2
/// `.plain` white capsule focus without hardcoded width bloat or manual focus fills.
private struct AuraSeasonTabButton: View {
    let title: String
    let seasonNumber: Int
    let isSelected: Bool
    var focusedSeasonNumber: FocusState<Int?>.Binding
    let action: () -> Void

    @ScaledMetric(relativeTo: .callout) private var labelFontSize: CGFloat = 20

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: labelFontSize, weight: isSelected ? .bold : .medium))
                .foregroundStyle(
                    isSelected ? AuraColorSystem.adaptivePrimaryInk : AuraColorSystem.adaptiveSecondaryInk
                )
                .lineLimit(1)
        }
        .buttonStyle(.plain)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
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
        Group {
            if isCurrentTitle {
                Button {} label: {
                    cardContent
                }
            } else {
                NavigationLink(destination: destination()) {
                    cardContent
                }
            }
        }
        .buttonStyle(.borderless)
        .auraMatchedZoomSource(id: zoomSourceID ?? "", in: zoomSourceID != nil ? envZoomNamespace : nil)
        .accessibilityIdentifier(accessibilityId ?? "")
        .accessibilityLabel("\(title), \(accessibleSubtitle)")
        .accessibilityHint(isCurrentTitle ? "Current title" : "Opens details")
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 10) {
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

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(.white)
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
        }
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
