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

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("Continue Watching")
                    .font(.system(size: 28, weight: .bold))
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
                                item: item,
                                overrideBackdropPath: backdropOverrides[key],
                                overrideLogoPath: logoOverrides[logoKey],
                                includeLogo: includeLogos,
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
                .auraSoftScrollEdge(.horizontal)
                .focusSection()
            }
        }
    }
}

// MARK: - Continue Watching Card

private struct ContinueWatchingCard: View, Equatable {
    let item: WatchHistory
    var overrideBackdropPath: String? = nil
    var overrideLogoPath: String? = nil
    var includeLogo: Bool = true
    var hasNewEpisode: Bool = false
    var autoPlayTrailersOnFocus: Bool = false
    var isFirstInRow: Bool = false
    var onPlayItem: ((WatchHistory, Bool) -> Void)? = nil
    var onRemoveItem: ((WatchHistory) -> Void)? = nil
    var onMarkWatched: ((WatchHistory) -> Void)? = nil

    @FocusState private var isFocused: Bool
    @Namespace private var zoomNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
        lhs.overrideLogoPath == rhs.overrideLogoPath &&
        lhs.includeLogo == rhs.includeLogo &&
        lhs.hasNewEpisode == rhs.hasNewEpisode &&
        lhs.autoPlayTrailersOnFocus == rhs.autoPlayTrailersOnFocus &&
        lhs.isFirstInRow == rhs.isFirstInRow
    }

    var body: some View {
        NavigationLink(
            destination: destinationView
                .navigationTransition(.zoom(sourceID: focusId, in: zoomNamespace))
        ) {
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
                                .font(.system(size: 22, weight: .bold))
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
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(isFocused ? Color.white : AuraFocusStyle.unfocusedStrokeColor, lineWidth: isFocused ? 2.5 : 1)
                )
                .scaleEffect(isFocused ? 1.04 : 1.0)
                .shadow(color: isFocused ? Color.black.opacity(0.45) : .clear, radius: 16, y: 8)
                .hoverEffect(.highlight)
                .animation(AuraMotion.adaptive(AuraMotion.smooth, reduceMotion: reduceMotion), value: isFocused)

                // Compact S# • E# & remaining time subtitle underneath
                Text(subtitleText)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.66))
                    .lineLimit(1)
                    .frame(width: 415, alignment: .leading)
            }
        }
        .matchedTransitionSource(id: focusId, in: zoomNamespace)
        .scrollTransition { content, phase in
            content
                .opacity(phase.isIdentity || reduceMotion ? 1.0 : 0.86)
        }
        .buttonStyle(.borderless)
        .focused($isFocused)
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
            if let onPlayItem {
                Button {
                    onPlayItem(item, true)
                } label: {
                    Label("Choose Stream Source...", systemImage: "list.bullet.rectangle")
                }
            }

            if let onMarkWatched {
                Button {
                    onMarkWatched(item)
                } label: {
                    Label("Mark as Watched", systemImage: "checkmark.circle")
                }
            }

            if let onRemoveItem {
                Button(role: .destructive) {
                    onRemoveItem(item)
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
