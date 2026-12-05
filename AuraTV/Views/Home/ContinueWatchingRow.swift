import SwiftUI

// MARK: - Continue Watching Row (16:9 Landscape Cards with Bottom Progress Bar)

struct ContinueWatchingRow: View {
    let items: [WatchHistory]
    var backdropOverrides: [String: String] = [:]
    var logoOverrides: [String: String] = [:]
    var includeLogos: Bool = true
    var newEpisodeSeriesIds: Set<Int> = []
    var autoPlayTrailersOnFocus: Bool = false
    var onPlayItem: ((WatchHistory, Bool) -> Void)? = nil
    var onRemoveItem: ((WatchHistory) -> Void)? = nil
    var onMarkWatched: ((WatchHistory) -> Void)? = nil
    @ScaledMetric(relativeTo: .title3) private var headerFontSize: CGFloat = 26

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("Continue Watching")
                    .font(.system(size: headerFontSize, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 80)

                let cwURLs: [URL] = items.compactMap { item in
                    let key = CustomArtwork.makeKey(tmdbId: item.tmdbId, mediaType: item.mediaType)
                    let path = item.episodeStillPath ?? backdropOverrides[key] ?? item.backdropPath ?? item.posterPath
                    return TMDBService.shared.imageURL(path: path, size: "w780")
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 32) {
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
                                    urls: cwURLs,
                                    currentIndex: idx,
                                    lookahead: 6,
                                    targetSize: CGSize(width: 415, height: 233)
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 80)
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
    let item: ContinueWatchingCardSnapshot
    var overrideBackdropPath: String? = nil
    var overrideLogoPath: String? = nil
    var includeLogo: Bool = true
    var hasNewEpisode: Bool = false
    var autoPlayTrailersOnFocus: Bool = false
    var isFirstInRow: Bool = false
    var onPlayItem: ((Bool) -> Void)? = nil
    var onRemoveItem: (() -> Void)? = nil
    var onMarkWatched: (() -> Void)? = nil

    @FocusState private var isFocused: Bool
    @State private var navMemory = AuraNavigationMemory.shared
    @ScaledMetric(relativeTo: .callout) private var titleFontSize: CGFloat = 20
    @ScaledMetric(relativeTo: .caption) private var subtitleFontSize: CGFloat = 16

    private var focusId: String { "cw_\(item.mediaType)_\(item.tmdbId)" }

    static func == (lhs: ContinueWatchingCard, rhs: ContinueWatchingCard) -> Bool {
        lhs.item == rhs.item &&
        lhs.overrideBackdropPath == rhs.overrideBackdropPath &&
        lhs.overrideLogoPath == rhs.overrideLogoPath &&
        lhs.includeLogo == rhs.includeLogo &&
        lhs.hasNewEpisode == rhs.hasNewEpisode &&
        lhs.autoPlayTrailersOnFocus == rhs.autoPlayTrailersOnFocus &&
        lhs.isFirstInRow == rhs.isFirstInRow
    }

    var body: some View {
        NavigationLink(destination: destinationView) {
            VStack(alignment: .leading, spacing: 10) {
                // Wide 16:9 Card (415x233pt, cornerRadius 18pt) with ClearLogo overlay + edge-to-edge bottom progress bar
                ZStack(alignment: .bottomLeading) {
                    imageContent

                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.32),
                            .init(color: Color.black.opacity(0.62), location: 0.72),
                            .init(color: Color.black.opacity(0.88), location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)

                    if hasNewEpisode {
                        Text("New Episode")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.95), in: Capsule())
                            .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                            .padding(12)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        if includeLogo {
                            TitleLogoView(
                                title: item.title,
                                mediaType: item.mediaType == "series" ? "tv" : "movie",
                                tmdbId: item.tmdbId,
                                preloadedLogoPath: overrideLogoPath,
                                maxWidth: 230,
                                maxHeight: 54,
                                fallbackFontSize: 22,
                                alignment: .leading
                            )
                            .shadow(color: .black.opacity(0.65), radius: 8, y: 3)
                        } else {
                            Text(item.title)
                                .font(.system(size: titleFontSize, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .shadow(color: .black.opacity(0.70), radius: 6, y: 2)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, item.progress > 0 ? 14 : 12)

                    if item.progress > 0 {
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(Color.white.opacity(0.24))
                                .frame(width: 415, height: 3.5)

                            Rectangle()
                                .fill(Color.white.opacity(0.96))
                                .frame(width: max(415 * min(item.progress, 1.0), 8), height: 3.5)
                        }
                    }
                }
                .frame(width: 415, height: 233)
                .auraNativeArtworkFocusShape(cornerRadius: 18)

                // Compact S# • E# & remaining time subtitle underneath
                Text(subtitleText)
                    .font(.system(size: subtitleFontSize, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.66))
                    .lineLimit(1)
                    .frame(width: 415, alignment: .leading)
            }
        }
        .buttonStyle(.borderless)
        .focused($isFocused)
        .accessibilityIdentifier("card-cw-\(item.mediaType)-\(item.tmdbId)")
        .accessibilityLabel("\(item.title), \(subtitleText)")
        .accessibilityHint("Opens details or resumes playback")
        .onPlayPauseCommand {
            onPlayItem?(false)
        }
        .background {
            TvOSPlayLongPressBridge(isEnabled: isFocused && onPlayItem != nil) {
                onPlayItem?(true)
            }
        }
        .onChange(of: isFocused) { _, focused in
            if focused {
                AuraNavigationMemory.shared.recordFocus(tab: "Home", itemId: focusId)
                AppThemeCoordinator.shared.onHomeCardFocused(
                    mediaType: item.mediaType,
                    tmdbId: item.tmdbId,
                    title: item.title,
                    overview: nil,
                    posterPath: item.posterPath,
                    backdropPath: overrideBackdropPath ?? item.backdropPath ?? item.episodeStillPath,
                    releaseYear: nil,
                    voteAverage: nil,
                    autoPlayTrailers: autoPlayTrailersOnFocus
                )
            } else if autoPlayTrailersOnFocus {
                AppThemeCoordinator.shared.onHomeCardBlurred(mediaType: item.mediaType, tmdbId: item.tmdbId)
            }
        }
        .task(id: navMemory.restoreTick(for: "Home")) {
            let memory = AuraNavigationMemory.shared
            guard !isFocused,
                  memory.pendingFocusTarget(for: "Home") == focusId ||
                  (navMemory.restoreTick(for: "Home") > 0 && memory.lastFocusedId(for: "Home") == focusId) else {
                return
            }
            await Task.yield()
            guard !Task.isCancelled else { return }
            if memory.pendingFocusTarget(for: "Home") == focusId || memory.lastFocusedId(for: "Home") == focusId {
                isFocused = true
            }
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
        }
    }

    private var subtitleText: String {
        if item.mediaType == "series", let s = item.seasonNumber, let e = item.episodeNumber {
            if item.currentTime > 0, !item.remainingTimeFormatted.isEmpty {
                return "S\(s) • E\(e) · \(item.remainingTimeFormatted) left"
            } else if let epTitle = item.episodeTitle, !epTitle.isEmpty {
                return "S\(s) • E\(e) · \(epTitle)"
            }
            return "S\(s) • E\(e) · Next episode"
        } else if !item.remainingTimeFormatted.isEmpty {
            return "\(item.remainingTimeFormatted) left"
        }
        return "In progress"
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
        let imagePath = item.episodeStillPath ?? overrideBackdropPath ?? item.backdropPath ?? item.posterPath
        if let path = imagePath,
           let url = TMDBService.shared.imageURL(path: path, size: "w780") {
            AuraCachedImage(url: url, targetSize: CGSize(width: 415, height: 233)) { image in
                image
                    .resizable()
                    .scaledToFill()
                    .frame(width: 415, height: 233)
            } placeholder: {
                placeholder
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        AuraShimmerPlaceholderView(cornerRadius: 18, iconName: "play.rectangle")
            .frame(width: 415, height: 233)
    }
}
