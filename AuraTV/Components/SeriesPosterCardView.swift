import SwiftUI

// MARK: - Series Poster Card View (Clean 2:3 Portrait Card for Home Row)

struct SeriesPosterCardView: View, Equatable {
    static let defaultMemoryTabKey: String = "Series"

    static func focusIdentifier(seriesId: Int) -> String {
        "series_\(seriesId)"
    }

    let series: TMDBSeries
    var overridePosterPath: String? = nil
    var isWatched: Bool = false
    var showWatchedBadge: Bool = true
    var autoPlayTrailersOnFocus: Bool = false
    var isFirstInRow: Bool = false
    var posterWidth: CGFloat = 268
    var memoryTabKey: String? = SeriesPosterCardView.defaultMemoryTabKey

    @FocusState private var isFocused: Bool
    @Namespace private var zoomNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isTrailerExpanded: Bool = false
    @State private var navMemory = AuraNavigationMemory.shared
    @State private var focusRestoreTask: Task<Void, Never>?

    private var focusId: String {
        Self.focusIdentifier(seriesId: series.id)
    }

    private var accessibilityCardLabel: String {
        var parts: [String] = [series.name]
        if let date = series.firstAirDate, date.count >= 4 {
            parts.append(String(date.prefix(4)))
        }
        if isWatched && showWatchedBadge {
            parts.append("Watched")
        }
        return parts.joined(separator: ", ")
    }

    static func == (lhs: SeriesPosterCardView, rhs: SeriesPosterCardView) -> Bool {
        lhs.series.id == rhs.series.id &&
        lhs.overridePosterPath == rhs.overridePosterPath &&
        lhs.isWatched == rhs.isWatched &&
        lhs.showWatchedBadge == rhs.showWatchedBadge &&
        lhs.autoPlayTrailersOnFocus == rhs.autoPlayTrailersOnFocus &&
        lhs.isFirstInRow == rhs.isFirstInRow && lhs.posterWidth == rhs.posterWidth &&
        lhs.memoryTabKey == rhs.memoryTabKey
    }

    var body: some View {
        let isReduceMotion = reduceMotion
        NavigationLink(
            destination: SeriesDetailView(
                tmdbId: series.id,
                initialTitle: series.name,
                initialOverview: series.overview,
                initialPosterPath: overridePosterPath ?? series.posterPath,
                initialBackdropPath: series.backdropPath,
                initialYear: series.firstAirDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
                initialVoteAverage: series.voteAverage
            )
            .navigationTransition(.zoom(sourceID: focusId, in: zoomNamespace))
        ) {
            ZStack(alignment: .topTrailing) {
                if let path = overridePosterPath ?? series.posterPath ?? series.backdropPath,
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
                    tmdbId: series.id,
                    mediaType: "series",
                    autoPlay: true,
                    forcePicker: false,
                    title: series.name,
                    posterPath: overridePosterPath ?? series.posterPath,
                    backdropPath: series.backdropPath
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
                mediaType: "series",
                tmdbId: series.id,
                title: series.name,
                overview: series.overview,
                posterPath: overridePosterPath ?? series.posterPath,
                backdropPath: series.backdropPath,
                releaseYear: series.firstAirDate.map { String($0.prefix(4)) },
                voteAverage: series.voteAverage,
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
                AppThemeCoordinator.shared.onHomeCardBlurred(mediaType: "series", tmdbId: series.id)
            }
        }
        .modifier(MediaPosterContextMenuModifier(
            tmdbId: series.id,
            mediaType: "series",
            title: series.name,
            posterPath: overridePosterPath ?? series.posterPath,
            backdropPath: series.backdropPath,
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
        AuraShimmerPlaceholderView(cornerRadius: 14, iconName: "tv")
            .frame(width: posterWidth, height: posterWidth * 1.5)
            .overlay {
                Text(series.name)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .offset(y: 44)
            }
    }
}
