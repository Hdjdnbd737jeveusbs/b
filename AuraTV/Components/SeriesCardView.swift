import SwiftUI

// MARK: - Series Card View (16:9 Landscape Card with 22pt Title & 18pt Rating Underneath)

struct SeriesCardView: View, Equatable {
    let series: TMDBSeries
    var overrideBackdropPath: String? = nil
    var cardWidth: CGFloat = 400
    var isFirstInRow: Bool = false
    var memoryTabKey: String? = "Series"
    var zoomNamespace: Namespace.ID? = nil

    @FocusState private var isFocused: Bool
    @State private var navMemory = AuraNavigationMemory.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.auraZoomNamespace) private var envZoomNamespace
    @ScaledMetric(relativeTo: .callout) private var titleFontSize: CGFloat = 20
    @ScaledMetric(relativeTo: .caption) private var subtitleFontSize: CGFloat = 16

    private var cardHeight: CGFloat { (cardWidth * 9.0 / 16.0).rounded() }
    private var focusId: String { "series_\(series.id)" }

    static func == (lhs: SeriesCardView, rhs: SeriesCardView) -> Bool {
        lhs.series == rhs.series &&
        lhs.overrideBackdropPath == rhs.overrideBackdropPath &&
        lhs.cardWidth == rhs.cardWidth &&
        lhs.isFirstInRow == rhs.isFirstInRow &&
        lhs.memoryTabKey == rhs.memoryTabKey &&
        lhs.zoomNamespace == rhs.zoomNamespace
    }

    private var cardYear: String? {
        series.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
    }

    private var cardGenre: String? {
        TMDBGenres.tvGenreNames(for: series.genreIds).first
    }

    private var subtitleLine: String {
        AuraMediaMetadataLineView.accessibleText(
            year: cardYear,
            rating: series.voteAverage,
            genre: cardGenre,
            fallbackText: "TV Series",
            placement: .afterYear
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(
                destination: SeriesDetailView(
                    tmdbId: series.id,
                    initialTitle: series.name,
                    initialOverview: series.overview,
                    initialPosterPath: series.posterPath,
                    initialBackdropPath: overrideBackdropPath ?? series.backdropPath,
                    initialYear: series.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                    initialVoteAverage: series.voteAverage
                )
            ) {
                ZStack {
                    let candidateURLs = AuraArtworkURLBuilder.candidateURLs(
                        paths: [overrideBackdropPath, series.backdropPath, series.posterPath],
                        role: .catalogCard
                    )
                    if let url = candidateURLs.first {
                        AuraCachedImage(
                            url: url,
                            role: .catalogCard,
                            targetSize: CGSize(width: cardWidth, height: cardHeight),
                            fallbackURLs: Array(candidateURLs.dropFirst())
                        ) { image in
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: cardWidth, height: cardHeight, alignment: .top)
                                .clipped()
                        } placeholder: {
                            backdropPlaceholder
                        }
                    } else {
                        backdropPlaceholder
                    }
                }
                .frame(width: cardWidth, height: cardHeight)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .auraNativeParallaxCardStyle(cornerRadius: 14)
            .focused($isFocused)
            .auraMatchedZoomSource(
                id: AuraZoomTransitionID.seriesCard(tmdbId: series.id),
                in: zoomNamespace ?? envZoomNamespace
            )
            .accessibilityIdentifier("card-series-\(series.id)")
            .accessibilityLabel("\(series.name), \(subtitleLine)")
            .accessibilityHint("Opens series details")
            .modifier(MediaPosterContextMenuModifier(
                tmdbId: series.id,
                mediaType: "series",
                title: series.name,
                posterPath: series.posterPath,
                backdropPath: overrideBackdropPath ?? series.backdropPath,
                initialWatched: false
            ))

            VStack(alignment: .leading, spacing: 4) {
                Text(series.name)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(isFocused ? Color.white : Color.white.opacity(0.92))
                    .lineLimit(1)

                AuraMediaMetadataLineView(
                    year: cardYear,
                    rating: series.voteAverage,
                    genre: cardGenre,
                    fallbackText: "TV Series",
                    placement: .afterYear,
                    fontSize: subtitleFontSize,
                    foregroundColor: AuraColorSystem.metadataGray,
                    starColor: AuraColorSystem.metadataGray
                )
            }
            .frame(width: cardWidth, alignment: .leading)
            .offset(y: isFocused ? 12 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isFocused)
            .allowsHitTesting(false)
        }
        .onChange(of: isFocused) { _, focused in
            if focused {
                if let tabKey = memoryTabKey {
                    AuraNavigationMemory.shared.recordFocus(tab: tabKey, itemId: focusId)
                }
                AppThemeCoordinator.shared.updateFocusedArtwork(
                    posterPath: series.posterPath,
                    backdropPath: overrideBackdropPath ?? series.backdropPath
                )
            }
        }
        .onChange(of: navMemory.restoreTick(for: memoryTabKey ?? "")) { _, _ in
            if let tabKey = memoryTabKey,
               AuraNavigationMemory.shared.lastFocusedId(for: tabKey) == focusId {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
    }

    private var backdropPlaceholder: some View {
        AuraShimmerPlaceholderView(cornerRadius: 14, iconName: "tv")
            .frame(width: cardWidth, height: cardHeight)
    }
}
