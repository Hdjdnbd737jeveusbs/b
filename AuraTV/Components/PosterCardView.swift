import SwiftUI
import SwiftData

// MARK: - Poster Card View (Clean 2:3 Portrait Card + Long-Press Context Menu)

struct PosterCardView: View, Equatable {
    let movie: TMDBMovie
    var overridePosterPath: String? = nil
    var isWatched: Bool = false
    var showWatchedBadge: Bool = true
    var autoPlayTrailersOnFocus: Bool = false
    var isFirstInRow: Bool = false
    var posterWidth: CGFloat = 268
    var memoryTabKey: String? = "Movies"

    @FocusState private var isFocused: Bool
    @Namespace private var zoomNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isTrailerExpanded: Bool = false
    @State private var navMemory = AuraNavigationMemory.shared
    @State private var focusRestoreTask: Task<Void, Never>?

    static func == (lhs: PosterCardView, rhs: PosterCardView) -> Bool {
        lhs.movie.id == rhs.movie.id &&
        lhs.overridePosterPath == rhs.overridePosterPath &&
        lhs.isWatched == rhs.isWatched &&
        lhs.showWatchedBadge == rhs.showWatchedBadge &&
        lhs.autoPlayTrailersOnFocus == rhs.autoPlayTrailersOnFocus &&
        lhs.isFirstInRow == rhs.isFirstInRow && lhs.posterWidth == rhs.posterWidth &&
        lhs.memoryTabKey == rhs.memoryTabKey
    }

    private var focusId: String { "movie_\(movie.id)" }

    private var accessibilityCardLabel: String {
        var parts: [String] = [movie.title]
        if let date = movie.releaseDate, date.count >= 4 {
            parts.append(String(date.prefix(4)))
        }
        if isWatched && showWatchedBadge {
            parts.append("Watched")
        }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        let isReduceMotion = reduceMotion
        NavigationLink(
            destination: MovieDetailView(
                tmdbId: movie.id,
                initialTitle: movie.title,
                initialOverview: movie.overview,
                initialPosterPath: overridePosterPath ?? movie.posterPath,
                initialBackdropPath: movie.backdropPath,
                initialYear: movie.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                initialVoteAverage: movie.voteAverage
            )
            .navigationTransition(.zoom(sourceID: focusId, in: zoomNamespace))
        ) {
            ZStack(alignment: .topTrailing) {
                if let path = overridePosterPath ?? movie.posterPath,
                   let url = TMDBService.shared.imageURL(path: path, size: "w500") {
                    AuraCachedImage(url: url, targetSize: CGSize(width: posterWidth, height: posterWidth * 1.5)) { image in
                        image
                            .resizable()
                            .aspectRatio(2 / 3, contentMode: .fill)
                            .frame(width: posterWidth, height: posterWidth * 1.5)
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
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color.black.opacity(0.75), in: Capsule())
                                .padding(10)
                            Spacer()
                        }
                        Spacer()
                    }
                    .transition(.opacity)
                }

                // Watched indicator badge (top-right circle checkmark)
                if isWatched && showWatchedBadge {
                    Image(systemName: "checkmark")
                        .font(.caption2.bold())
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(Color.black.opacity(0.65), in: Circle())
                        .overlay(
                            Circle()
                                .stroke(Color.white.opacity(0.45), lineWidth: 1)
                        )
                        .padding(10)
                }
            }
            .frame(width: posterWidth, height: posterWidth * 1.5)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(AuraFocusStyle.unfocusedStrokeColor, lineWidth: 1)
            )
            .scaleEffect(isTrailerExpanded ? 1.02 : 1.0)
            .animation(AuraMotion.adaptive(AuraMotion.smooth, reduceMotion: isReduceMotion), value: isTrailerExpanded)
        }
        .matchedTransitionSource(id: focusId, in: zoomNamespace)
        .scrollTransition { content, phase in
            content
                .opacity(phase.isIdentity || isReduceMotion ? 1.0 : 0.86)
        }
        .visualEffect { content, proxy in
            let scale: CGFloat
            if isReduceMotion {
                scale = 1.0
            } else if let bounds = proxy.bounds(of: .scrollView(axis: .horizontal)) {
                let frame = proxy.frame(in: .scrollView(axis: .horizontal))
                let edgeFade = max(0, min(1, 1.0 - max(0, (frame.minX - bounds.maxX + 60) / 220)))
                scale = 0.96 + (0.04 * edgeFade)
            } else {
                scale = 1.0
            }
            return content.scaleEffect(scale)
        }
        .buttonStyle(.card)
        .hoverEffect(.highlight)
        .accessibilityLabel(accessibilityCardLabel)
        .focused($isFocused)
        .onPlayPauseCommand {
            AuraNavigationMemory.shared.triggerContextNavigation(
                AuraContextNavigationTarget(
                    tmdbId: movie.id,
                    mediaType: "movie",
                    autoPlay: true,
                    forcePicker: false,
                    title: movie.title,
                    posterPath: overridePosterPath ?? movie.posterPath,
                    backdropPath: movie.backdropPath
                ),
                tabKey: memoryTabKey
            )
        }
        .onAppear {
            if let tabKey = memoryTabKey,
               AuraNavigationMemory.shared.shouldClaimPendingRestoreFocus(tab: tabKey, itemId: focusId) {
                claimRestoredFocusIfNeeded()
            }
        }
        .onDisappear {
            focusRestoreTask?.cancel()
            focusRestoreTask = nil
        }
        .task(id: isFocused) {
            guard isFocused else {
                isTrailerExpanded = false
                return
            }
            if let tabKey = memoryTabKey {
                AuraNavigationMemory.shared.recordFocus(tab: tabKey, itemId: focusId)
                AuraNavigationMemory.shared.markRestoreFocusClaimed(tab: tabKey, itemId: focusId)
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
            claimRestoredFocusIfNeeded()
        }
        .onChange(of: isFocused) { _, focused in
            if !focused && autoPlayTrailersOnFocus {
                isTrailerExpanded = false
                AppThemeCoordinator.shared.onHomeCardBlurred(mediaType: "movie", tmdbId: movie.id)
            }
        }
        .modifier(MediaPosterContextMenuModifier(
            tmdbId: movie.id,
            mediaType: "movie",
            title: movie.title,
            posterPath: overridePosterPath ?? movie.posterPath,
            backdropPath: movie.backdropPath,
            initialWatched: isWatched
        ))
    }

    @MainActor
    private func claimRestoredFocusIfNeeded() {
        guard let tabKey = memoryTabKey,
              AuraNavigationMemory.shared.lastFocusedId(for: tabKey) == focusId else {
            return
        }
        focusRestoreTask?.cancel()
        focusRestoreTask = Task { @MainActor in
            // Yield past ScrollViewReader.scrollTo layout so off-screen LazyVGrid cells accept focus cleanly.
            try? await Task.sleep(nanoseconds: 55_000_000)
            guard !Task.isCancelled else { return }
            isFocused = true
            try? await Task.sleep(nanoseconds: 75_000_000)
            guard !Task.isCancelled else { return }
            if !isFocused {
                isFocused = true
            }
            if isFocused {
                AuraNavigationMemory.shared.markRestoreFocusClaimed(tab: tabKey, itemId: focusId)
            }
        }
    }

    private var posterPlaceholder: some View {
        AuraShimmerPlaceholderView(cornerRadius: 14, iconName: "film")
            .frame(width: posterWidth, height: posterWidth * 1.5)
            .overlay(alignment: .bottom) {
                Text(movie.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
            }
    }
}

// MARK: - Shared Poster Long-Press Context Menu Modifier

struct MediaPosterContextMenuModifier: ViewModifier {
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
                    AuraNavigationMemory.shared.triggerContextNavigation(
                        AuraContextNavigationTarget(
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
                    )
                } label: {
                    Label("Play Best Stream", systemImage: "play.fill")
                }

                Button {
                    AuraNavigationMemory.shared.triggerContextNavigation(
                        AuraContextNavigationTarget(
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
                    AuraNavigationMemory.shared.triggerContextNavigation(
                        AuraContextNavigationTarget(
                            tmdbId: tmdbId,
                            mediaType: mediaType,
                            autoPlay: false
                        )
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
        if let existing = try? modelContext.fetch(descriptor).first {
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
            modelContext.insert(entry)
            isWatchedLocal = true
        }
        try? modelContext.save()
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
        if let existing = try? modelContext.fetch(descriptor).first {
            modelContext.delete(existing)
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
            modelContext.insert(item)
            isFavoriteLocal = true
        }
        try? modelContext.save()
    }

    @MainActor
    private func applyArtworkSet() async {
        guard let response = try? await TMDBService.shared.fetchAllArtwork(mediaType: mediaType, id: tmdbId) else {
            return
        }
        let key = CustomArtwork.makeKey(tmdbId: tmdbId, mediaType: mediaType)
        let descriptor = FetchDescriptor<CustomArtwork>(
            predicate: #Predicate<CustomArtwork> { item in
                item.key == key
            }
        )
        let record: CustomArtwork
        if let existing = try? modelContext.fetch(descriptor).first {
            record = existing
        } else {
            record = CustomArtwork(key: key, tmdbId: tmdbId, mediaType: mediaType)
            modelContext.insert(record)
        }
        if let topPoster = response.posters?.first?.filePath {
            record.customPosterPath = topPoster
        }
        if let topBackdrop = response.backdrops?.first?.filePath {
            record.customBackdropPath = topBackdrop
        }
        record.customLogoPath = await TMDBService.shared.fetchBestLogoPath(mediaType: mediaType, id: tmdbId)
        record.updatedAt = Date()
        try? modelContext.save()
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
