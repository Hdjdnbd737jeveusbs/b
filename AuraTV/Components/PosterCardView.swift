import SwiftUI
import SwiftData
import os

// MARK: - Poster Card View (16:9 Landscape Card + Long-Press Context Menu)

struct PosterCardView: View, Equatable {
    let movie: TMDBMovie
    var overridePosterPath: String? = nil
    var isWatched: Bool = false
    var showWatchedBadge: Bool = true
    var autoPlayTrailersOnFocus: Bool = false
    var isFirstInRow: Bool = false
    var posterWidth: CGFloat = 336
    var memoryTabKey: String? = "Movies"
    var zoomNamespace: Namespace.ID? = nil

    @FocusState private var isFocused: Bool
    @State private var isTrailerExpanded: Bool = false
    @State private var navMemory = AuraNavigationMemory.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.auraZoomNamespace) private var envZoomNamespace
    @ScaledMetric(relativeTo: .callout) private var titleFontSize: CGFloat = 19
    @ScaledMetric(relativeTo: .caption) private var subtitleFontSize: CGFloat = 15

    private var cardHeight: CGFloat { (posterWidth * 9.0 / 16.0).rounded() }

    static func == (lhs: PosterCardView, rhs: PosterCardView) -> Bool {
        lhs.movie == rhs.movie &&
        lhs.overridePosterPath == rhs.overridePosterPath &&
        lhs.isWatched == rhs.isWatched &&
        lhs.showWatchedBadge == rhs.showWatchedBadge &&
        lhs.autoPlayTrailersOnFocus == rhs.autoPlayTrailersOnFocus &&
        lhs.isFirstInRow == rhs.isFirstInRow && lhs.posterWidth == rhs.posterWidth &&
        lhs.memoryTabKey == rhs.memoryTabKey &&
        lhs.zoomNamespace == rhs.zoomNamespace
    }

    private var focusId: String { "movie_\(movie.id)" }

    private var cardYear: String? {
        movie.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
    }

    private var cardGenre: String? {
        TMDBGenres.movieGenreNames(for: movie.genreIds).first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(
                destination: MovieDetailView(
                    tmdbId: movie.id,
                    initialTitle: movie.title,
                    initialOverview: movie.overview,
                    initialPosterPath: overridePosterPath ?? movie.posterPath,
                    initialBackdropPath: movie.backdropPath,
                    initialYear: cardYear,
                    initialVoteAverage: movie.voteAverage
                )
            ) {
                ZStack(alignment: .topTrailing) {
                    let landscapeURLs = AuraArtworkURLBuilder.candidateURLs(
                        paths: [movie.backdropPath, overridePosterPath, movie.posterPath],
                        role: .catalogCard
                    )
                    if let url = landscapeURLs.first {
                        AuraCachedImage(
                            url: url,
                            role: .catalogCard,
                            targetSize: CGSize(width: posterWidth, height: cardHeight),
                            fallbackURLs: Array(landscapeURLs.dropFirst())
                        ) { image in
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: posterWidth, height: cardHeight, alignment: .top)
                                .clipped()
                        } placeholder: {
                            posterPlaceholder
                        }
                    } else {
                        posterPlaceholder
                    }

                    if isTrailerExpanded {
                        VStack {
                            HStack {
                                Label("Trailer", systemImage: "play.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(Color.black.opacity(0.75), in: Capsule())
                                    .padding(10)
                                Spacer()
                            }
                            Spacer()
                        }
                        .transition(reduceMotion ? .identity : .opacity)
                    }

                    // Watched indicator badge (top-right circle checkmark)
                    if isWatched && showWatchedBadge {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Color.black.opacity(0.65), in: Circle())
                            .padding(10)
                    }
                }
                .frame(width: posterWidth, height: cardHeight)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .auraNativeParallaxCardStyle(cornerRadius: 14)
            .focused($isFocused)
            .auraMatchedZoomSource(
                id: AuraZoomTransitionID.poster(tmdbId: movie.id),
                in: zoomNamespace ?? envZoomNamespace
            )
            .accessibilityIdentifier("card-poster-\(movie.id)")
            .accessibilityLabel(movie.title)
            .accessibilityHint("Opens movie details")
            .modifier(MediaPosterContextMenuModifier(
                tmdbId: movie.id,
                mediaType: "movie",
                title: movie.title,
                posterPath: overridePosterPath ?? movie.posterPath,
                backdropPath: movie.backdropPath,
                initialWatched: isWatched
            ))

            VStack(alignment: .leading, spacing: 4) {
                Text(movie.title)
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(isFocused ? Color.white : Color.white.opacity(0.92))
                    .lineLimit(1)

                AuraMediaMetadataLineView(
                    year: cardYear,
                    rating: movie.voteAverage,
                    genre: cardGenre,
                    fallbackText: "Movie",
                    placement: .afterYear,
                    fontSize: subtitleFontSize,
                    foregroundColor: AuraColorSystem.metadataGray,
                    starColor: AuraColorSystem.metadataGray
                )
            }
            .frame(width: posterWidth, alignment: .leading)
            .offset(y: isFocused ? 10 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isFocused)
            .allowsHitTesting(false)
        }
        .task(id: isFocused) {
            guard isFocused else {
                isTrailerExpanded = false
                return
            }
            if let tabKey = memoryTabKey {
                AuraNavigationMemory.shared.recordFocus(tab: tabKey, itemId: focusId)
            }
            AppThemeCoordinator.shared.onHomeCardFocused(
                mediaType: "movie",
                tmdbId: movie.id,
                title: movie.title,
                overview: movie.overview,
                posterPath: overridePosterPath ?? movie.posterPath,
                backdropPath: movie.backdropPath,
                releaseYear: movie.releaseDate.map { String($0.prefix(4)) },
                voteAverage: movie.voteAverage,
                autoPlayTrailers: autoPlayTrailersOnFocus
            )
            if autoPlayTrailersOnFocus {
                try? await Task.sleep(for: .seconds(2.0))
                if !Task.isCancelled && isFocused {
                    isTrailerExpanded = true
                }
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
        .onChange(of: isFocused) { _, focused in
            if !focused && autoPlayTrailersOnFocus {
                isTrailerExpanded = false
                AppThemeCoordinator.shared.onHomeCardBlurred(mediaType: "movie", tmdbId: movie.id)
            }
        }
    }

    private var posterPlaceholder: some View {
        AuraShimmerPlaceholderView(cornerRadius: 14, iconName: "film")
            .frame(width: posterWidth, height: cardHeight)
            .overlay(alignment: .bottom) {
                Text(movie.title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
            }
    }
}

// MARK: - Shared Poster Long-Press Context Menu Modifier

struct MediaPosterContextMenuModifier<ExtraMenu: View>: ViewModifier {
    let tmdbId: Int
    let mediaType: String // "movie" or "series"
    let title: String
    let posterPath: String?
    let backdropPath: String?
    var initialWatched: Bool = false
    var seasonNumber: Int? = nil
    var episodeNumber: Int? = nil
    var episodeTitle: String? = nil
    var episodeStillPath: String? = nil
    var resumeTime: Double = 0
    @ViewBuilder var extraMenuContent: () -> ExtraMenu

    @Environment(\.modelContext) private var modelContext
    @State private var showChangeArtwork = false
    @State private var isWatchedLocal: Bool?
    @State private var isFavoriteLocal: Bool?

    private var isWatched: Bool {
        isWatchedLocal ?? initialWatched
    }

    private var isFavorite: Bool {
        isFavoriteLocal ?? false
    }

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button {
                    AuraNavigationMemory.shared.pendingContextNavigation = AuraContextNavigationTarget(
                        tmdbId: tmdbId,
                        mediaType: mediaType,
                        autoPlay: true,
                        forcePicker: false,
                        title: title,
                        posterPath: posterPath,
                        backdropPath: backdropPath,
                        seasonNumber: seasonNumber,
                        episodeNumber: episodeNumber,
                        episodeTitle: episodeTitle,
                        episodeStillPath: episodeStillPath,
                        resumeTime: resumeTime
                    )
                } label: {
                    Label("Play Best Stream", systemImage: "play.fill")
                }

                Button {
                    AuraNavigationMemory.shared.pendingContextNavigation = AuraContextNavigationTarget(
                        tmdbId: tmdbId,
                        mediaType: mediaType,
                        autoPlay: true,
                        forcePicker: true,
                        title: title,
                        posterPath: posterPath,
                        backdropPath: backdropPath,
                        seasonNumber: seasonNumber,
                        episodeNumber: episodeNumber,
                        episodeTitle: episodeTitle,
                        episodeStillPath: episodeStillPath,
                        resumeTime: resumeTime
                    )
                } label: {
                    Label("Choose Stream Source...", systemImage: "list.bullet.rectangle")
                }

                Button {
                    toggleWatched()
                } label: {
                    Label(
                        isWatched ? "Mark as Unwatched" : "Mark as Watched",
                        systemImage: isWatched ? "checkmark.circle.fill" : "checkmark.circle"
                    )
                }

                Button {
                    toggleFavorite()
                } label: {
                    Label(
                        isFavorite ? "Remove from Collection" : "Add to Collection",
                        systemImage: isFavorite ? "bookmark.fill" : "bookmark"
                    )
                }

                Button {
                    AuraNavigationMemory.shared.pendingContextNavigation = AuraContextNavigationTarget(
                        tmdbId: tmdbId,
                        mediaType: mediaType,
                        autoPlay: false
                    )
                } label: {
                    Label("Details", systemImage: "info.circle")
                }

                Button {
                    showChangeArtwork = true
                } label: {
                    Label("Change Artwork", systemImage: "photo.on.rectangle")
                }

                Button {
                    Task { await refreshMetadata() }
                } label: {
                    Label("Refresh Metadata", systemImage: "arrow.clockwise")
                }

                extraMenuContent()
            }
            .fullScreenCover(isPresented: $showChangeArtwork) {
                ChangeArtworkView(
                    tmdbId: tmdbId,
                    mediaType: mediaType,
                    title: title,
                    defaultPosterPath: posterPath,
                    defaultBackdropPath: backdropPath,
                    defaultLogoPath: nil
                )
                .preferredColorScheme(.dark)
            }
            .onAppear {
                refreshLocalFlags()
            }
    }

    @MainActor
    private func refreshLocalFlags() {
        let id = tmdbId
        let type = mediaType
        let watchDesc = FetchDescriptor<WatchHistory>(
            predicate: #Predicate<WatchHistory> { item in
                item.tmdbId == id && item.mediaType == type
            }
        )
        if let found = try? modelContext.fetch(watchDesc).first {
            isWatchedLocal = found.isCompleted
        }

        let favDesc = FetchDescriptor<WatchlistItem>(
            predicate: #Predicate<WatchlistItem> { item in
                item.tmdbId == id && item.mediaType == type
            }
        )
        if let favs = try? modelContext.fetch(favDesc) {
            isFavoriteLocal = !favs.isEmpty
        }
    }

    @MainActor
    private func toggleWatched() {
        let id = tmdbId
        let type = mediaType
        let descriptor = FetchDescriptor<WatchHistory>(
            predicate: #Predicate<WatchHistory> { item in
                item.tmdbId == id && item.mediaType == type
            }
        )
        let previousWatched = isWatchedLocal
        let txContext = ModelContext(modelContext.container)
        txContext.autosaveEnabled = false
        do {
            if let existing = try txContext.fetch(descriptor).first {
                existing.isCompleted.toggle()
                existing.lastWatched = Date()
                isWatchedLocal = existing.isCompleted
            } else {
                let entry = WatchHistory(
                    tmdbId: tmdbId,
                    mediaType: mediaType,
                    title: title,
                    posterPath: posterPath,
                    backdropPath: backdropPath,
                    isCompleted: true
                )
                txContext.insert(entry)
                isWatchedLocal = true
            }
            try txContext.save()
        } catch {
            txContext.rollback()
            isWatchedLocal = previousWatched
            Logger(subsystem: "com.auratv.AuraTV", category: "Persistence")
                .error("Failed to persist watched toggle: \(error.localizedDescription, privacy: .public)")
        }
    }

    @MainActor
    private func toggleFavorite() {
        let id = tmdbId
        let type = mediaType
        let descriptor = FetchDescriptor<WatchlistItem>(
            predicate: #Predicate<WatchlistItem> { item in
                item.tmdbId == id && item.mediaType == type
            }
        )
        let previousFavorite = isFavoriteLocal
        let txContext = ModelContext(modelContext.container)
        txContext.autosaveEnabled = false
        do {
            if let existing = try txContext.fetch(descriptor).first {
                txContext.delete(existing)
                isFavoriteLocal = false
            } else {
                let item = WatchlistItem(
                    tmdbId: tmdbId,
                    mediaType: mediaType,
                    title: title,
                    posterPath: posterPath,
                    backdropPath: backdropPath,
                    addedDate: Date()
                )
                txContext.insert(item)
                isFavoriteLocal = true
            }
            try txContext.save()
        } catch {
            txContext.rollback()
            isFavoriteLocal = previousFavorite
            Logger(subsystem: "com.auratv.AuraTV", category: "Persistence")
                .error("Failed to persist watchlist toggle: \(error.localizedDescription, privacy: .public)")
        }
    }

    @MainActor
    private func refreshMetadata() async {
        if mediaType == "series" {
            _ = try? await TMDBService.shared.fetchSeriesDetails(id: tmdbId)
        } else {
            _ = try? await TMDBService.shared.fetchMovieDetails(id: tmdbId)
        }
        _ = await TMDBService.shared.fetchBestLogoPath(mediaType: mediaType, id: tmdbId)
    }
}

extension MediaPosterContextMenuModifier where ExtraMenu == EmptyView {
    init(
        tmdbId: Int,
        mediaType: String,
        title: String,
        posterPath: String?,
        backdropPath: String?,
        initialWatched: Bool = false,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        episodeTitle: String? = nil,
        episodeStillPath: String? = nil,
        resumeTime: Double = 0
    ) {
        self.init(
            tmdbId: tmdbId,
            mediaType: mediaType,
            title: title,
            posterPath: posterPath,
            backdropPath: backdropPath,
            initialWatched: initialWatched,
            seasonNumber: seasonNumber,
            episodeNumber: episodeNumber,
            episodeTitle: episodeTitle,
            episodeStillPath: episodeStillPath,
            resumeTime: resumeTime,
            extraMenuContent: { EmptyView() }
        )
    }
}
