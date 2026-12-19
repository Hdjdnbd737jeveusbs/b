import SwiftUI

// MARK: - Episode Card View (Exact 16:9 Aspect Ratio Matching Approved Series Reference)

struct EpisodeCardView: View, Equatable {
    let episode: TMDBEpisode
    var isWatched: Bool = false
    var progress: Double? = nil
    var imdbRating: Double? = nil
    var fallbackBackdropPath: String? = nil
    var blurThumbnail: Bool = false
    var hideDescription: Bool = false
    var isSpoilerRevealed: Bool = false
    var restoreFocusToken: String? = nil
    var restoreFocusTick: Int = 0
    var onToggleWatched: (() -> Void)? = nil
    var onToggleSpoilerReveal: (() -> Void)? = nil
    var onPlay: (() -> Void)? = nil
    var onChooseSource: (() -> Void)? = nil

    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .callout) private var titleFontSize: CGFloat = 19
    @ScaledMetric(relativeTo: .caption) private var descFontSize: CGFloat = 18

    private let cardSize = AuraDesignMetrics.detailShelfCardSize

    static func == (lhs: EpisodeCardView, rhs: EpisodeCardView) -> Bool {
        lhs.episode == rhs.episode &&
        lhs.isWatched == rhs.isWatched &&
        lhs.progress == rhs.progress &&
        lhs.imdbRating == rhs.imdbRating &&
        lhs.fallbackBackdropPath == rhs.fallbackBackdropPath &&
        lhs.blurThumbnail == rhs.blurThumbnail &&
        lhs.hideDescription == rhs.hideDescription &&
        lhs.isSpoilerRevealed == rhs.isSpoilerRevealed &&
        lhs.restoreFocusTick == rhs.restoreFocusTick &&
        lhs.restoreFocusToken == rhs.restoreFocusToken
    }

    init(
        episode: TMDBEpisode,
        isWatched: Bool = false,
        progress: Double? = nil,
        imdbRating: Double? = nil,
        fallbackBackdropPath: String? = nil,
        blurThumbnail: Bool = false,
        hideDescription: Bool = false,
        isSpoilerRevealed: Bool = false,
        restoreFocusToken: String? = nil,
        restoreFocusTick: Int = 0,
        onToggleWatched: (() -> Void)? = nil,
        onToggleSpoilerReveal: (() -> Void)? = nil,
        onPlay: (() -> Void)? = nil,
        onChooseSource: (() -> Void)? = nil
    ) {
        self.episode = episode
        self.isWatched = isWatched
        self.progress = progress
        self.imdbRating = imdbRating
        self.fallbackBackdropPath = fallbackBackdropPath
        self.blurThumbnail = blurThumbnail
        self.hideDescription = hideDescription
        self.isSpoilerRevealed = isSpoilerRevealed
        self.restoreFocusToken = restoreFocusToken
        self.restoreFocusTick = restoreFocusTick
        self.onToggleWatched = onToggleWatched
        self.onToggleSpoilerReveal = onToggleSpoilerReveal
        self.onPlay = onPlay
        self.onChooseSource = onChooseSource
    }

    private var shouldBlurThumbnail: Bool {
        blurThumbnail && !isWatched && !isSpoilerRevealed && !isFocused
    }

    private var shouldHideDescription: Bool {
        hideDescription && !isWatched && !isSpoilerRevealed && !isFocused
    }

    private var stillCandidateURLs: [URL] {
        AuraArtworkURLBuilder.candidateURLs(
            paths: [episode.stillPath, fallbackBackdropPath],
            role: .episodeStill
        )
    }

    private var primarySubtitleText: String {
        if shouldHideDescription {
            return "Spoiler protected · Focus to reveal"
        }
        if let runtime = episode.runtime, runtime > 0 {
            return formatRuntime(runtime)
        }
        if let airDate = episode.airDate, airDate.count >= 4 {
            return String(airDate.prefix(4))
        }
        return "Episode \(episode.episodeNumber)"
    }

    private var validImdbRating: Double? {
        guard !shouldHideDescription, let imdbRating, imdbRating > 0 else { return nil }
        return imdbRating
    }

    private var accessibleSubtitleValue: String {
        if let validImdbRating {
            return "\(primarySubtitleText) · ★ \(String(format: "%.1f", validImdbRating))"
        }
        return primarySubtitleText
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: { onPlay?() }) {
                // Exact 16:9 336x189 native 3D parallax episode still with overlays in overlayContentView
                AuraParallaxArtworkView(
                    candidateURLs: stillCandidateURLs,
                    role: .episodeStill,
                    cardSize: cardSize,
                    cornerRadius: AuraDesignMetrics.cardCornerRadius,
                    cropAlignment: .center,
                    placeholderIcon: "play.rectangle"
                ) {
                    ZStack(alignment: .bottomLeading) {
                        Color.clear

                        if shouldBlurThumbnail {
                            RoundedRectangle(cornerRadius: AuraDesignMetrics.cardCornerRadius)
                                .fill(Color.auraCardSurface)
                                .overlay {
                                    VStack(spacing: 6) {
                                        Image(systemName: "eye.slash.fill")
                                            .font(.system(size: 20, weight: .semibold))
                                        Text("Spoiler Shield")
                                            .font(.system(size: 18, weight: .semibold))
                                    }
                                    .foregroundStyle(.white.opacity(0.9))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.white.opacity(0.10), in: Capsule())
                                }
                        } else if isFocused {
                            Circle()
                                .fill(Color.black.opacity(0.56))
                                .frame(width: 44, height: 44)
                                .overlay {
                                    Image(systemName: AuraSymbols.play)
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }

                        if isWatched {
                            VStack {
                                HStack {
                                    Spacer()
                                    Image(systemName: AuraSymbols.watchedFill)
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(5)
                                        .background(Color.black.opacity(0.65), in: Circle())
                                        .padding(8)
                                }
                                Spacer()
                            }
                        }

                        if let progress, progress > 0 && progress < 0.90 {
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
                                        .frame(height: 4)

                                    Capsule()
                                        .fill(Color.white.opacity(0.96))
                                        .frame(width: max(geo.size.width * min(progress, 1.0), 8), height: 4)
                                }
                            }
                            .frame(height: 4)
                            .padding(.horizontal, 14)
                            .padding(.bottom, 10)
                        }
                    }
                }
            }
            .auraNativeParallaxCardStyle(cornerRadius: AuraDesignMetrics.cardCornerRadius)
            .focused($isFocused)
            .accessibilityIdentifier("episode-card-S\(episode.seasonNumber)-E\(episode.episodeNumber)")
            .accessibilityLabel("Episode \(episode.episodeNumber): \(episode.name)")
            .accessibilityValue(accessibleSubtitleValue)
            .accessibilityHint(episode.overview ?? "Plays episode \(episode.episodeNumber)")
            .contextMenu {
                if let onPlay {
                    Button {
                        onPlay()
                    } label: {
                        Label("Play Episode", systemImage: "play.fill")
                    }
                }
                if let onChooseSource {
                    Button {
                        onChooseSource()
                    } label: {
                        Label("Choose Stream Source...", systemImage: "list.bullet.rectangle")
                    }
                }
                if let onToggleWatched {
                    Button {
                        onToggleWatched()
                    } label: {
                        Label(
                            isWatched ? "Mark Episode as Unwatched" : "Mark Episode as Watched",
                            systemImage: isWatched ? "checkmark.circle.fill" : "checkmark.circle"
                        )
                    }
                }
                if !isWatched, (blurThumbnail || hideDescription), let onToggleSpoilerReveal {
                    Button {
                        onToggleSpoilerReveal()
                    } label: {
                        Label(
                            isSpoilerRevealed ? "Hide Spoiler" : "Reveal Spoiler",
                            systemImage: isSpoilerRevealed ? "eye.slash" : "eye"
                        )
                    }
                }
            }

            // Episode Number · Title & Duration floating cleanly below artwork
            VStack(alignment: .leading, spacing: 3) {
                Text("S\(episode.seasonNumber), E\(episode.episodeNumber) · \(episode.name)")
                    .font(.system(size: titleFontSize, weight: .semibold))
                    .foregroundStyle(isFocused ? Color.white : Color.white.opacity(0.92))
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(primarySubtitleText)
                        .lineLimit(1)

                    if let validImdbRating {
                        Text("·")
                        HStack(spacing: 3) {
                            Image(systemName: AuraSymbols.rating)
                                .font(.system(size: descFontSize, weight: .semibold))
                            Text(String(format: "%.1f", validImdbRating))
                        }
                        .fixedSize()
                    }
                }
                .font(.system(size: descFontSize, weight: .medium))
                .foregroundStyle(AuraColorSystem.metadataGray)
                .lineLimit(1)
            }
            .frame(width: cardSize.width, alignment: .leading)
            .offset(y: isFocused ? 14 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isFocused)
            .allowsHitTesting(false)
        }
        .onChange(of: restoreFocusTick) { _, _ in
            let token = "S\(episode.seasonNumber)E\(episode.episodeNumber)"
            if restoreFocusToken == token {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
    }

    private func formatRuntime(_ minutes: Int) -> String {
        let hours = minutes / 60
        let mins = minutes % 60
        if hours > 0 {
            return "\(hours)h \(mins)m"
        } else {
            return "\(mins) min"
        }
    }
}
