import SwiftUI

// MARK: - Continue Watching Row (16:9 Landscape Cards with Bottom Progress Bar)

struct ContinueWatchingRow: View {
    let items: [WatchHistory]
    var backdropOverrides: [String: String] = [:]
    var newEpisodeSeriesIds: Set<Int> = []
    var autoPlayTrailersOnFocus: Bool = false
    var onPlayItem: ((WatchHistory, Bool) -> Void)? = nil
    var onRemoveItem: ((WatchHistory) -> Void)? = nil
    var onMarkWatched: ((WatchHistory) -> Void)? = nil

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("Continue Watching")
                    .font(.system(size: 32, weight: .bold))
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
                            let hasNewEp = item.mediaType == "series" && newEpisodeSeriesIds.contains(item.tmdbId)
                            ContinueWatchingCard(
                                item: item,
                                overrideBackdropPath: backdropOverrides[key],
                                hasNewEpisode: hasNewEp,
                                autoPlayTrailersOnFocus: autoPlayTrailersOnFocus,
                                isFirstInRow: item.id == firstItemId,
                                onPlayItem: onPlayItem,
                                onRemoveItem: onRemoveItem,
                                onMarkWatched: onMarkWatched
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
            }
        }
    }
}

// MARK: - Continue Watching Card

private struct ContinueWatchingCard: View, Equatable {
    let item: WatchHistory
    var overrideBackdropPath: String? = nil
    var hasNewEpisode: Bool = false
    var autoPlayTrailersOnFocus: Bool = false
    var isFirstInRow: Bool = false
    var onPlayItem: ((WatchHistory, Bool) -> Void)? = nil
    var onRemoveItem: ((WatchHistory) -> Void)? = nil
    var onMarkWatched: ((WatchHistory) -> Void)? = nil

    @FocusState private var isFocused: Bool
    @State private var navMemory = AuraNavigationMemory.shared

    private var focusId: String { "cw_\(item.mediaType)_\(item.tmdbId)" }

    static func == (lhs: ContinueWatchingCard, rhs: ContinueWatchingCard) -> Bool {
        lhs.item.tmdbId == rhs.item.tmdbId &&
        lhs.item.mediaType == rhs.item.mediaType &&
        lhs.item.progress == rhs.item.progress &&
        lhs.item.title == rhs.item.title &&
        lhs.item.seasonNumber == rhs.item.seasonNumber &&
        lhs.item.episodeNumber == rhs.item.episodeNumber &&
        lhs.overrideBackdropPath == rhs.overrideBackdropPath &&
        lhs.hasNewEpisode == rhs.hasNewEpisode &&
        lhs.autoPlayTrailersOnFocus == rhs.autoPlayTrailersOnFocus &&
        lhs.isFirstInRow == rhs.isFirstInRow
    }

    var body: some View {
        NavigationLink(destination: destinationView) {
            VStack(alignment: .leading, spacing: 12) {
                // 16:9 Image container (415x233pt, cornerRadius 18pt) with slimmer rounded progress bar
                ZStack(alignment: .bottom) {
                    imageContent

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

                    if item.progress > 0 {
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(0.24))
                                .frame(height: 3)

                            Capsule()
                                .fill(Color.white.opacity(0.95))
                                .frame(width: max(391 * min(item.progress, 1.0), 10), height: 3)
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                    }
                }
                .frame(width: 415, height: 233)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(
                            isFocused ? AuraFocusStyle.cardStrokeColor : AuraFocusStyle.unfocusedStrokeColor,
                            lineWidth: isFocused ? AuraFocusStyle.cardFocusedLineWidth : 1
                        )
                )
                .auraCardFocusPolish(
                    isFocused: isFocused,
                    cornerRadius: 18,
                    glowColor: (isFocused && AppThemeCoordinator.shared.focusedGlowColor != .clear)
                        ? AppThemeCoordinator.shared.focusedGlowColor
                        : Color(red: 236 / 255, green: 236 / 255, blue: 238 / 255)
                )

                // Title & remaining time underneath (24pt Semibold / 20pt Regular)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(subtitleText)
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .lineLimit(1)
                }
                .frame(width: 415, alignment: .leading)
            }
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
        .focused($isFocused)
        .auraLeftEdgeSidebarTrigger(isFirstInRow)
        .onPlayPauseCommand {
            onPlayItem?(item, false)
        }
        .background {
            TvOSPlayLongPressBridge(isEnabled: isFocused && onPlayItem != nil) {
                onPlayItem?(item, true)
            }
        }
        .onChange(of: isFocused) { _, focused in
            if focused {
                AuraNavigationMemory.shared.recordFocus(tab: "Home", itemId: focusId)
                AuraNavigationMemory.shared.setHomeScrolledPastHero(true)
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
        .onChange(of: navMemory.restoreTick(for: "Home")) { _, _ in
            if AuraNavigationMemory.shared.lastFocusedId(for: "Home") == focusId {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
        .contextMenu {
            Button(role: .destructive) {
                onRemoveItem?(item)
            } label: {
                Label("Remove from Continue Watching", systemImage: "minus.circle")
            }

            Button {
                onMarkWatched?(item)
            } label: {
                Label("Mark as Watched", systemImage: "checkmark.circle")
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
