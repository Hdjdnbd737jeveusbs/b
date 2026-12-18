import SwiftUI

// MARK: - Continue Watching Row (Exact 16:9 336x189 Cards, Inset Progress Bar, Titles & Metadata Below)

struct ContinueWatchingRow: View {
    let items: [WatchHistory]
    var backdropOverrides: [String: String] = [:]
    var logoOverrides: [String: String] = [:]
    var includeLogos: Bool = true
    var newEpisodeSeriesIds: Set<Int> = []
    var autoPlayTrailersOnFocus: Bool = false
    var focusedItem: FocusState<String?>.Binding
    var onPlayItem: ((WatchHistory, Bool) -> Void)? = nil
    var onRemoveItem: ((WatchHistory) -> Void)? = nil
    var onMarkWatched: ((WatchHistory) -> Void)? = nil

    var body: some View {
        let cardSize = AuraDesignMetrics.continueWatchingCardSize
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Continue Watching")
                    .modifier(AuraTypography.ScaledFont(32, .semibold, relativeTo: .title3))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: AuraDesignMetrics.homeShelfCardSpacing) {
                        let firstItemId = items.first?.id
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                            let key = CustomArtwork.makeKey(tmdbId: item.tmdbId, mediaType: item.mediaType)
                            let logoKey = "\(item.mediaType == "series" ? "series" : "movie")_\(item.tmdbId)"
                            let hasNewEp = item.mediaType == "series" && newEpisodeSeriesIds.contains(item.tmdbId)
                            ContinueWatchingCard(
                                item: ContinueWatchingCardSnapshot(item: item),
                                overrideBackdropPath: backdropOverrides[key],
                                overrideLogoPath: logoOverrides[logoKey],
                                includeLogo: includeLogos,
                                hasNewEpisode: hasNewEp,
                                autoPlayTrailersOnFocus: autoPlayTrailersOnFocus,
                                isFirstInRow: item.id == firstItemId,
                                cardSize: cardSize,
                                focusedItem: focusedItem,
                                onPlayItem: onPlayItem.map { handler in
                                    { chooseStream in handler(item, chooseStream) }
                                },
                                onRemoveItem: onRemoveItem.map { handler in
                                    { handler(item) }
                                },
                                onMarkWatched: onMarkWatched.map { handler in
                                    { handler(item) }
                                }
                            )
                            .equatable()
                            .id("cw_\(item.mediaType)_\(item.tmdbId)")
                            .onAppear {
                                AuraImageCache.shared.prefetchWindow(
                                    items: items,
                                    currentIndex: idx,
                                    lookahead: 6,
                                    role: .shelfCard
                                ) { candidate in
                                    let candidateKey = CustomArtwork.makeKey(tmdbId: candidate.tmdbId, mediaType: candidate.mediaType)
                                    let path = candidate.episodeStillPath ?? backdropOverrides[candidateKey] ?? candidate.backdropPath ?? candidate.posterPath
                                    return AuraArtworkURLBuilder.primaryURL(path: path, role: .shelfCard)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, AuraDesignMetrics.screenHorizontalInset)
                    .padding(.vertical, 14)
                }
                .scrollClipDisabled()
                .focusSection()
                .onChange(of: items.map { "cw_\($0.mediaType)_\($0.tmdbId)" }) { _, validIds in
                    if AuraNavigationMemory.shared.reconcileFocusedItem(tab: "Home", prefix: "cw_", validIds: validIds) {
                        AuraNavigationMemory.shared.requestRestoreFocus(for: "Home")
                    }
                }
            }
        }
    }
}

// MARK: - Continue Watching Card Snapshot & View

struct ContinueWatchingCardSnapshot: Equatable, Sendable {
    let tmdbId: Int
    let mediaType: String
    let title: String
    let posterPath: String?
    let backdropPath: String?
    let currentTime: Double
    let totalDuration: Double
    let progress: Double
    let remainingTimeFormatted: String
    let seasonNumber: Int?
    let episodeNumber: Int?
    let episodeTitle: String?
    let episodeStillPath: String?
    let isCompleted: Bool

    init(
        tmdbId: Int,
        mediaType: String,
        title: String,
        posterPath: String? = nil,
        backdropPath: String? = nil,
        currentTime: Double = 0,
        totalDuration: Double = 0,
        progress: Double = 0,
        remainingTimeFormatted: String = "",
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        episodeTitle: String? = nil,
        episodeStillPath: String? = nil,
        isCompleted: Bool = false
    ) {
        self.tmdbId = tmdbId
        self.mediaType = mediaType
        self.title = title
        self.posterPath = posterPath
        self.backdropPath = backdropPath
        self.currentTime = currentTime
        self.totalDuration = totalDuration
        self.progress = progress
        self.remainingTimeFormatted = remainingTimeFormatted
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.episodeTitle = episodeTitle
        self.episodeStillPath = episodeStillPath
        self.isCompleted = isCompleted
    }

    init(item: WatchHistory) {
        self.init(
            tmdbId: item.tmdbId,
            mediaType: item.mediaType,
            title: item.title,
            posterPath: item.posterPath,
            backdropPath: item.backdropPath,
            currentTime: item.currentTime,
            totalDuration: item.totalDuration,
            progress: item.progress,
            remainingTimeFormatted: item.remainingTimeFormatted,
            seasonNumber: item.seasonNumber,
            episodeNumber: item.episodeNumber,
            episodeTitle: item.episodeTitle,
            episodeStillPath: item.episodeStillPath,
            isCompleted: item.isCompleted
        )
    }
}

private struct ContinueWatchingCard: View, Equatable {
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    let item: ContinueWatchingCardSnapshot
    var overrideBackdropPath: String? = nil
    var overrideLogoPath: String? = nil
    var includeLogo: Bool = true
    var hasNewEpisode: Bool = false
    var autoPlayTrailersOnFocus: Bool = false
    var isFirstInRow: Bool = false
    var cardSize: CGSize = AuraDesignMetrics.continueWatchingCardSize
    var focusedItem: FocusState<String?>.Binding
    var onPlayItem: ((Bool) -> Void)? = nil
    var onRemoveItem: (() -> Void)? = nil
    var onMarkWatched: (() -> Void)? = nil

    private var focusId: String { "cw_\(item.mediaType)_\(item.tmdbId)" }

    static func == (lhs: ContinueWatchingCard, rhs: ContinueWatchingCard) -> Bool {
        lhs.item == rhs.item &&
        lhs.overrideBackdropPath == rhs.overrideBackdropPath &&
        lhs.overrideLogoPath == rhs.overrideLogoPath &&
        lhs.includeLogo == rhs.includeLogo &&
        lhs.hasNewEpisode == rhs.hasNewEpisode &&
        lhs.autoPlayTrailersOnFocus == rhs.autoPlayTrailersOnFocus &&
        lhs.isFirstInRow == rhs.isFirstInRow &&
        lhs.cardSize == rhs.cardSize
    }

    var body: some View {
        NavigationLink(destination: destinationView) {
            VStack(alignment: .leading, spacing: AuraDesignMetrics.artworkClearance(cardSize.height)) {
                // Clean 16:9 Card Artwork + Bottom-Inset Rounded Progress Bar (Titles & Episode Info Below Card)
                ZStack(alignment: .bottomLeading) {
                    imageContent

                    if item.progress > 0 {
                        let progressBarHeight: CGFloat = 7

                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.56),
                                .init(color: Color.black.opacity(0.62), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .allowsHitTesting(false)

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.white.opacity(0.28))
                                    .frame(height: progressBarHeight)

                                Capsule()
                                    .fill(Color.white.opacity(0.96))
                                    .frame(width: max(geo.size.width * min(item.progress, 1.0), 8), height: progressBarHeight)
                            }
                        }
                        .frame(height: progressBarHeight)
                        .padding(.horizontal, 17)
                        .padding(.bottom, 12)
                    }

                    if hasNewEpisode {
                        Text("New Episode")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.95), in: Capsule())
                            .padding(10)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
                .auraShelfArtwork(size: cardSize)

                AuraArtworkLabels(
                    title: item.title,
                    width: cardSize.width,
                    titleFont: AuraTypography.ScaledFont(28, .semibold, relativeTo: .callout)
                ) {
                    Text(subtitleText)
                        .modifier(AuraTypography.ScaledFont(21, .medium, relativeTo: .caption))
                        .foregroundStyle(Color.primary.opacity(colorSchemeContrast == .increased ? 0.94 : 0.69))
                        .lineLimit(1)
                }
            }
            .auraHomeOpeningShelfItemBounds(id: focusId)
        }
        .buttonStyle(.borderless)
        .focused(focusedItem, equals: focusId)
        .accessibilityIdentifier("card-cw-\(item.mediaType)-\(item.tmdbId)")
        .accessibilityLabel("\(item.title), \(subtitleText)")
        .accessibilityHint("Opens details or resumes playback")
        .onPlayPauseCommand {
            onPlayItem?(false)
        }
        .contextMenu {
            if let onPlayItem {
                Button {
                    onPlayItem(true)
                } label: {
                    Label("Choose Stream Source...", systemImage: "list.bullet.rectangle")
                }
            }

            if let onMarkWatched {
                Button {
                    onMarkWatched()
                } label: {
                    Label("Mark as Watched", systemImage: "checkmark.circle")
                }
            }

            if let onRemoveItem {
                Button(role: .destructive) {
                    onRemoveItem()
                } label: {
                    Label("Remove from Continue Watching", systemImage: "trash")
                }
            }

            Button {
                AuraLibraryRefreshCoordinator.shared.requestRefresh()
            } label: {
                Label("Refresh Library", systemImage: "arrow.clockwise")
            }
        }
    }

    private var subtitleText: String {
        if item.mediaType == "series", let s = item.seasonNumber, let e = item.episodeNumber {
            return "Continue · S\(s), E\(e)"
        }
        if !item.remainingTimeFormatted.isEmpty {
            return "Continue · \(item.remainingTimeFormatted) left"
        }
        return "Continue"
    }

    @ViewBuilder
    private var destinationView: some View {
        let fallbackBackdrop = overrideBackdropPath ?? item.backdropPath ?? item.episodeStillPath
        if item.mediaType == "series" {
            SeriesDetailView(
                tmdbId: item.tmdbId,
                initialTitle: item.title,
                initialPosterPath: item.posterPath,
                initialBackdropPath: fallbackBackdrop
            )
        } else {
            MovieDetailView(
                tmdbId: item.tmdbId,
                initialTitle: item.title,
                initialPosterPath: item.posterPath,
                initialBackdropPath: fallbackBackdrop
            )
        }
    }

    @ViewBuilder
    private var imageContent: some View {
        let candidateURLs = AuraArtworkURLBuilder.candidateURLs(
            paths: [
                item.episodeStillPath,
                overrideBackdropPath,
                item.backdropPath,
                item.posterPath
            ],
            role: .shelfCard
        )
        if let url = candidateURLs.first {
            AuraCachedImage(
                url: url,
                role: .shelfCard,
                targetSize: cardSize,
                fallbackURLs: Array(candidateURLs.dropFirst())
            ) { image in
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: cardSize.width, height: cardSize.height)
                    .clipped()
            } placeholder: {
                placeholder
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        AuraShimmerPlaceholderView(cornerRadius: AuraDesignMetrics.cardCornerRadius, iconName: "play.rectangle")
            .frame(width: cardSize.width, height: cardSize.height)
    }
}


// MARK: - Exact artwork + caption layout probe (UI test fixtures only)

#if DEBUG
private struct AuraHomeOpeningShelfBoundsKey: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] { [:] }

    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

private enum AuraHomeOpeningShelfProbeConfiguration {
    static var enabled: Bool {
        ProcessInfo.processInfo.arguments.contains("-validateHomeOpeningShelfBounds")
    }
}
#endif

private extension View {
    @ViewBuilder
    func auraHomeOpeningShelfItemBounds(id: String) -> some View {
        #if DEBUG
        if AuraHomeOpeningShelfProbeConfiguration.enabled {
            anchorPreference(key: AuraHomeOpeningShelfBoundsKey.self, value: .bounds) { [id: $0] }
        } else {
            self
        }
        #else
        self
        #endif
    }
}

struct AuraHomeOpeningShelfProbe: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        #if DEBUG
        if AuraHomeOpeningShelfProbeConfiguration.enabled {
            content.overlayPreferenceValue(AuraHomeOpeningShelfBoundsKey.self) { items in
                GeometryReader { proxy in
                    let origin = proxy.frame(in: .global).origin
                    let summary = items.keys.sorted().compactMap { id -> String? in
                        guard let anchor = items[id] else { return nil }
                        let bounds = proxy[anchor].offsetBy(dx: origin.x, dy: origin.y)
                        return "\(id):\(bounds.minX):\(bounds.minY):\(bounds.width):\(bounds.height)"
                    }.joined(separator: "|")
                    Text(summary.isEmpty ? "loading" : summary)
                        .font(.system(size: 1))
                        .lineLimit(1)
                        .frame(width: 2, height: 2)
                        .opacity(0.01)
                        .clipped()
                        .allowsHitTesting(false)
                        .accessibilityElement(children: .ignore)
                        .accessibilityIdentifier("home-opening-shelf-bounds")
                        .accessibilityLabel(summary)
                        .accessibilityValue(summary)
                }
                .allowsHitTesting(false)
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}
