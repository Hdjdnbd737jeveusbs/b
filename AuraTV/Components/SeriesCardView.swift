import SwiftUI

// MARK: - Series Card View (16:9 Landscape Card with 22pt Title & 18pt Rating Underneath)

struct SeriesCardView: View, Equatable {
    let series: TMDBSeries
    var overrideBackdropPath: String? = nil
    var cardWidth: CGFloat = 400
    var isFirstInRow: Bool = false
    var memoryTabKey: String? = "Series"

    @FocusState private var isFocused: Bool
    @Namespace private var zoomNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var navMemory = AuraNavigationMemory.shared
    @State private var focusRestoreTask: Task<Void, Never>?

    private var cardHeight: CGFloat { (cardWidth * 9.0 / 16.0).rounded() }
    private var focusId: String { "series_\(series.id)" }

    static func == (lhs: SeriesCardView, rhs: SeriesCardView) -> Bool {
        lhs.series.id == rhs.series.id &&
        lhs.overrideBackdropPath == rhs.overrideBackdropPath &&
        lhs.cardWidth == rhs.cardWidth &&
        lhs.isFirstInRow == rhs.isFirstInRow &&
        lhs.memoryTabKey == rhs.memoryTabKey
    }

    private var subtitleLine: String {
        var parts: [String] = []
        if let date = series.firstAirDate, date.count >= 4 {
            parts.append(String(date.prefix(4)))
        }
        if let vote = series.voteAverage, vote > 0 {
            parts.append("★ \(String(format: "%.1f", vote))")
        }
        if let genre = TMDBGenres.tvGenreNames(for: series.genreIds).first {
            parts.append(genre)
        }
        return parts.isEmpty ? "TV Series" : parts.joined(separator: " · ")
    }

    var body: some View {
        let isReduceMotion = reduceMotion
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
            .navigationTransition(.zoom(sourceID: focusId, in: zoomNamespace))
        ) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    if let path = overrideBackdropPath ?? series.backdropPath ?? series.posterPath,
                       let url = TMDBService.shared.imageURL(path: path, size: "w780") {
                        AuraCachedImage(url: url, targetSize: CGSize(width: cardWidth, height: cardHeight)) { image in
                            image
                                .resizable()
                                .aspectRatio(16/9, contentMode: .fill)
                                .frame(width: cardWidth, height: cardHeight)
                        } placeholder: {
                            backdropPlaceholder
                        }
                    } else {
                        backdropPlaceholder
                    }
                }
                .frame(width: cardWidth, height: cardHeight)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(isFocused ? Color.white : AuraFocusStyle.unfocusedStrokeColor, lineWidth: isFocused ? 2.5 : 1)
                )
                .scaleEffect(isFocused ? 1.04 : 1.0)
                .shadow(color: isFocused ? Color.black.opacity(0.45) : .clear, radius: 16, y: 8)
                .hoverEffect(.highlight)
                .animation(AuraMotion.adaptive(AuraMotion.smooth, reduceMotion: isReduceMotion), value: isFocused)

                VStack(alignment: .leading, spacing: 4) {
                    Text(series.name)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(subtitleLine)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color.auraSecondaryText)
                        .lineLimit(1)
                }
                .frame(width: cardWidth, alignment: .leading)
            }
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
        .buttonStyle(.borderless)
        .accessibilityLabel("\(series.name), \(subtitleLine)")
        .focused($isFocused)
        .onPlayPauseCommand {
            AuraNavigationMemory.shared.triggerContextNavigation(
                AuraContextNavigationTarget(
                    tmdbId: series.id,
                    mediaType: "series",
                    autoPlay: true,
                    forcePicker: false,
                    title: series.name,
                    posterPath: series.posterPath,
                    backdropPath: overrideBackdropPath ?? series.backdropPath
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
        .onChange(of: isFocused) { _, focused in
            if focused {
                if let tabKey = memoryTabKey {
                    AuraNavigationMemory.shared.recordFocus(tab: tabKey, itemId: focusId)
                    AuraNavigationMemory.shared.markRestoreFocusClaimed(tab: tabKey, itemId: focusId)
                }
                AppThemeCoordinator.shared.updateFocusedArtwork(
                    posterPath: series.posterPath,
                    backdropPath: overrideBackdropPath ?? series.backdropPath
                )
            }
        }
        .onChange(of: navMemory.restoreTick(for: memoryTabKey ?? "")) { _, _ in
            claimRestoredFocusIfNeeded()
        }
        .modifier(MediaPosterContextMenuModifier(
            tmdbId: series.id,
            mediaType: "series",
            title: series.name,
            posterPath: series.posterPath,
            backdropPath: overrideBackdropPath ?? series.backdropPath,
            initialWatched: false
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

    private var backdropPlaceholder: some View {
        AuraShimmerPlaceholderView(cornerRadius: 14, iconName: "tv")
            .frame(width: cardWidth, height: cardHeight)
    }
}
