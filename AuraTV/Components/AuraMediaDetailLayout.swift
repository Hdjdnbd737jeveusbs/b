import SwiftUI
import AVKit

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
        case "rewatch": return .more
        case "watched": return .watched
        case "artwork": return .more
        case "more": return .more
        case "season", "episode", "cast": return nil
        default: break
        }
        #endif
        return .play
    }
}

enum DetailScrollSection: Hashable {
    case cast
}

/// Each reader owns a single scroll axis. The task also runs when a lazy shelf
/// remounts with an outstanding request, even if its target ID hasn't changed.
struct CastReturnScroll<ID: Hashable & Sendable>: ViewModifier {
    let target: ID?

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.task(id: target) { @MainActor in
                guard let target, !Task.isCancelled else { return }
                proxy.scrollTo(target, anchor: .center)
            }
        }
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
    var restoringCast = false
    @ViewBuilder var heroContent: () -> HeroContent
    @ViewBuilder var sectionsContent: () -> SectionsContent

    @State private var headerBlurProgress: CGFloat = 0
    @State private var resolvedBackdropState: AuraArtworkResolvedState?

    private var backdropPresentationIdentity: String {
        "detail:\(mediaType.lowercased()):\(tmdbId):\(backdropPath ?? posterPath ?? "none")"
    }

    private var backdropCandidateURLs: [URL] {
        AuraArtworkURLBuilder.candidateURLs(
            paths: [backdropPath, posterPath],
            role: .detailBackdrop
        )
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Color.black.ignoresSafeArea()

                backdropLayer(geometry: geometry)

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: AuraDesignMetrics.detailSectionSpacing) {
                        Color.clear
                            .frame(height: 1)
                            .background(
                                GeometryReader { scrollGeo in
                                    let minY = scrollGeo.frame(in: .named("detailScroll")).minY
                                    Color.clear
                                        .onChange(of: minY) { _, newY in
                                            let progress = min(max((-newY - 260) / 140, 0), 1)
                                            if abs(progress - headerBlurProgress) > 0.02 {
                                                headerBlurProgress = progress
                                            }
                                        }
                                }
                            )

                        heroContent()
                            .frame(
                                maxWidth: geometry.size.width * 0.58,
                                minHeight: geometry.size.height * AuraDesignMetrics.detailHeroMinHeightFraction,
                                alignment: .topLeading
                            )
                            .padding(.leading, AuraDesignMetrics.screenHorizontalInset)
                            .focusSection()

                        sectionsContent()

                        Spacer().frame(height: 60)
                    }
                }
                .coordinateSpace(name: "detailScroll")
                .modifier(CastReturnScroll(target: restoringCast ? DetailScrollSection.cast : nil))

                if headerBlurProgress > 0.02 {
                    stickyHeaderBar
                        .opacity(headerBlurProgress)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .scaleEffect(detailEntered ? 1.0 : 0.97)
            .opacity(detailEntered ? 1.0 : 0.0)
        }
        .ignoresSafeArea()
        .overlay(alignment: .topLeading) {
            AuraUITestArtworkProbeView(
                identifier: "hero-artwork-probe-detail",
                state: resolvedBackdropState
            )
        }
    }

    @ViewBuilder
    private func backdropLayer(geometry: GeometryProxy) -> some View {
        let width = geometry.size.width
        let fullHeight = geometry.size.height
        let heroHeight = fullHeight * 0.86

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
        .overlay {
            if let ambientGlowColor, backgroundStyle != "OLED Black" {
                RadialGradient(
                    stops: [
                        .init(color: ambientGlowColor.opacity(0.14), location: 0.0),
                        .init(color: ambientGlowColor.opacity(0.04), location: 0.46),
                        .init(color: .clear, location: 0.84)
                    ],
                    center: UnitPoint(x: 0.68, y: 0.14),
                    startRadius: 20,
                    endRadius: 680
                )
                .allowsHitTesting(false)
                .animation(AuraMotion.atmosphericTransition, value: ambientGlowColor)
            }
        }
        .overlay(AuraCinematicScrim.detailLeftScrim)
        .overlay(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.34),
                    .init(color: Color.black.opacity(0.60), location: 0.58),
                    .init(color: Color.black, location: 0.80),
                    .init(color: Color.black, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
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
                        .foregroundStyle(AuraColorSystem.supportingLabel)
                }
                if let rating, rating > 0 {
                    HStack(spacing: 5) {
                        Image(systemName: AuraSymbols.rating)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AuraColorSystem.metadataGray)
                        Text(String(format: "%.1f", rating))
                            .font(.system(size: 18, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.primary)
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

/// Provider credits without verified person IDs must not navigate to a guessed person.
struct AuraAddonCastShelf: View {
    let names: [String]

    var body: some View {
        if !names.isEmpty {
            VStack(alignment: .leading, spacing: AuraDesignMetrics.shelfHeaderSpacing) {
                Text("Cast")
                    .modifier(AuraTypography.shelfHeading)
                    .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 24) {
                        ForEach(names, id: \.self) { name in
                            Text(name)
                                .font(.headline)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 16)
                                .frame(width: 210)
                                .frame(minHeight: 92)
                                .accessibilityLabel(name)
                                .focusable()
                        }
                    }
                    .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                    .padding(.vertical, 12)
                }
                .accessibilityIdentifier("addon-cast-shelf")
            }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer().frame(height: AuraDesignMetrics.detailHeroTopInset)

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
                        fontSize: AuraTypography.detailMetadataSize,
                        starSize: 16,
                        foregroundColor: AuraColorSystem.supportingLabel,
                        ratingColor: .primary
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
                            .foregroundStyle(AuraColorSystem.supportingLabel)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(AppPalette.badgeFill, in: Capsule())
                            .overlay(Capsule().stroke(AppPalette.badgeBorder, lineWidth: 1))
                    }
                }
            }

            if let overview, !overview.isEmpty {
                Text(overview)
                    .modifier(AuraTypography.detailSynopsis)
                    .foregroundStyle(.primary)
                    .lineLimit(4)
                    .lineSpacing(5)
                    .accessibilityLabel(Text(overview))
                    .frame(maxWidth: 700, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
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
    var playAvailable = true
    var artworkAvailable = true
    var trailerAvailable = true
    let focusedButton: FocusState<AuraDetailFocusButton?>.Binding
    let onPlay: (Bool) -> Void
    let onRewatch: () -> Void
    let onToggleWatched: () -> Void
    let onOpenArtwork: () -> Void
    let onToggleWatchlist: () -> Void
    let onWatchTrailer: () -> Void
    let onFocusRecorded: (AuraDetailFocusButton) -> Void
    @ViewBuilder var extraMenuContent: () -> ExtraMenuContent

    var body: some View {
        let isResuming = (resumeProgress ?? 0) > 0 && (resumeProgress ?? 0) < 0.90
        let buttonTitle = isResuming ? (resumeLabel ?? playAccessibilityLabel) : playAccessibilityLabel

        AuraNativeGlassActionGroup(spacing: AuraDesignMetrics.detailActionSpacing) {
            AuraNativePlayCapsuleButton(
                title: buttonTitle,
                progress: isResuming ? resumeProgress : nil,
                iconOnly: !isResuming,
                useWideDetailIcon: true,
                glassTint: Color(white: 0.96),
                onLongPress: {
                    onFocusRecorded(.play)
                    onPlay(true)
                }
            ) {
                onFocusRecorded(.play)
                onPlay(false)
            }
            .tint(.white)
            .focused(focusedButton, equals: .play)
            .accessibilityIdentifier("detail-play-button")
            .disabled(!playAvailable)

            AuraNativeCircleButton(
                systemImage: isWatched ? AuraSymbols.watchedFill : AuraSymbols.checkmark,
                accessibilityTitle: isWatched ? "Marked as Watched" : "Mark as Watched",
                isSelected: isWatched,
                glassTint: Color(white: 0.20)
            ) {
                onFocusRecorded(.watched)
                onToggleWatched()
            }
            .tint(.white)
            .focused(focusedButton, equals: .watched)
            .accessibilityIdentifier("detail-watched-button")

            AuraNativeMoreMenu {
                if playAvailable {
                    Button {
                        onFocusRecorded(.more)
                        onPlay(true)
                    } label: {
                        Label("Choose Stream Source...", systemImage: "list.bullet.rectangle")
                    }
                }

                if showRewatch {
                    Button {
                        onFocusRecorded(.more)
                        onRewatch()
                    } label: {
                        Label("Rewatch", systemImage: AuraSymbols.rewatch)
                    }
                }

                if trailerAvailable {
                    Button {
                        onFocusRecorded(.more)
                        onWatchTrailer()
                    } label: {
                        Label("Watch Trailer", systemImage: AuraSymbols.trailer)
                    }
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

                if artworkAvailable {
                    Button {
                        onFocusRecorded(.more)
                        onOpenArtwork()
                    } label: {
                        Label("Change Artwork...", systemImage: hasCustomArtwork ? "photo.fill" : AuraSymbols.artwork)
                    }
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

private struct AuraSelectedSeasonBoundsKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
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
                        .anchorPreference(key: AuraSelectedSeasonBoundsKey.self, value: .bounds) { bounds in
                            season.seasonNumber == selectedSeasonNumber ? bounds : nil
                        }
                        .id(season.seasonNumber)
                        .prefersDefaultFocus(season.seasonNumber == selectedSeasonNumber, in: seasonFocusNamespace)
                    }
                }
                .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                .padding(.vertical, AuraDesignMetrics.detailActionFocusClearancePadding)
                .backgroundPreferenceValue(AuraSelectedSeasonBoundsKey.self) { bounds in
                    GeometryReader { geometry in
                        if let bounds, focusedSeasonNumber.wrappedValue == nil {
                            let rect = geometry[bounds]
                            // A presentation-only indicator behind the rail, not part of any button's focus bounds.
                            Capsule()
                                .fill(.white)
                                .frame(width: max(150, rect.width + 22), height: max(48, rect.height + 10))
                                .position(x: rect.midX, y: rect.midY)
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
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

/// Keep A5-3 native focus while moving along the season rail. When the remote
/// moves to episodes or other controls, the selected season remains visible as
/// a content selection, not a second focus indicator.
private struct AuraSeasonTabButton: View {
    let title: String
    let seasonNumber: Int
    let isSelected: Bool
    var focusedSeasonNumber: FocusState<Int?>.Binding
    let action: () -> Void

    @ScaledMetric(relativeTo: .callout) private var labelFontSize: CGFloat = 20

    private var displaysCommittedSelection: Bool {
        isSelected && focusedSeasonNumber.wrappedValue == nil
    }

    private var titleInk: Color {
        if displaysCommittedSelection { return .black }
        return isSelected || focusedSeasonNumber.wrappedValue == seasonNumber
            ? AuraColorSystem.adaptivePrimaryInk : AuraColorSystem.supportingLabel
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: labelFontSize, weight: isSelected ? .bold : .medium))
                .foregroundStyle(titleInk)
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
    @ViewBuilder var destination: () -> Destination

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
        .accessibilityIdentifier(accessibilityId ?? "")
        .accessibilityLabel("\(title), \(accessibleSubtitle)")
        .accessibilityHint(isCurrentTitle ? "Current title" : "Opens details")
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: AuraDesignMetrics.artworkTitleSpacing(cardSize.height)) {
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
            .auraShelfArtwork(size: cardSize)

            AuraArtworkLabels(title: title, width: cardSize.width) {
                AuraMediaMetadataLineView(
                    year: year,
                    rating: rating,
                    genre: genre,
                    fallbackText: fallbackSubtitle,
                    placement: .afterYear,
                    foregroundColor: AuraColorSystem.supportingLabel
                )
            }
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
