import SwiftUI

// MARK: - Episode Card View (16:9 Aspect Ratio)

struct EpisodeCardView: View, Equatable {
    let episode: TMDBEpisode
    var isWatched: Bool = false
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

    static func == (lhs: EpisodeCardView, rhs: EpisodeCardView) -> Bool {
        lhs.episode.id == rhs.episode.id &&
        lhs.episode.stillPath == rhs.episode.stillPath &&
        lhs.isWatched == rhs.isWatched &&
        lhs.blurThumbnail == rhs.blurThumbnail &&
        lhs.hideDescription == rhs.hideDescription &&
        lhs.isSpoilerRevealed == rhs.isSpoilerRevealed &&
        lhs.restoreFocusTick == rhs.restoreFocusTick &&
        lhs.restoreFocusToken == rhs.restoreFocusToken
    }

    init(
        episode: TMDBEpisode,
        isWatched: Bool = false,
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

    private var accessibilityCardLabel: String {
        var parts = ["Episode \(episode.episodeNumber): \(episode.name)"]
        if let runtime = episode.runtime, runtime > 0 {
            parts.append(formatRuntime(runtime))
        }
        if isWatched {
            parts.append("Watched")
        }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        let isReduceMotion = reduceMotion
        Button(action: { onPlay?() }) {
            VStack(alignment: .leading, spacing: 10) {
                // Episode still image (16:9 400x225)
                ZStack(alignment: .bottomTrailing) {
                    Group {
                        if let path = episode.stillPath,
                           let url = TMDBService.shared.imageURL(path: path, size: "w780") {
                            AuraCachedImage(url: url, targetSize: CGSize(width: 400, height: 225)) { image in
                                image
                                    .resizable()
                                    .aspectRatio(16/9, contentMode: .fill)
                                    .frame(width: 400, height: 225)
                            } placeholder: {
                                episodePlaceholder
                            }
                        } else {
                            episodePlaceholder
                        }
                    }
                    .frame(width: 400, height: 225)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay {
                        if shouldBlurThumbnail {
                            RoundedRectangle(cornerRadius: 14)
                                .fill(Color.auraCardSurface)
                                .overlay {
                                    VStack(spacing: 6) {
                                        Image(systemName: "eye.slash.fill")
                                            .font(.headline.weight(.semibold))
                                        Text("Spoiler Shield")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .foregroundStyle(.white.opacity(0.9))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Color.white.opacity(0.10), in: Capsule())
                                }
                        }
                    }

                    // Top-right watched badge & bottom-right runtime badge
                    if isWatched {
                        VStack {
                            HStack {
                                Spacer()
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.subheadline.bold())
                                    .contentTransition(.symbolEffect(.replace))
                                    .foregroundStyle(.white)
                                    .padding(6)
                                    .background(Color.black.opacity(0.65), in: Circle())
                                    .padding(8)
                            }
                            Spacer()
                        }
                    }

                    if let runtime = episode.runtime, runtime > 0 {
                        Text(formatRuntime(runtime))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 5))
                            .padding(8)
                    }
                }
                .frame(width: 400, height: 225)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(isFocused ? Color.white : AuraFocusStyle.unfocusedStrokeColor, lineWidth: isFocused ? 2.5 : 1)
                )
                .scaleEffect(isFocused ? 1.04 : 1.0)
                .shadow(color: isFocused ? Color.black.opacity(0.45) : .clear, radius: 16, y: 8)
                .hoverEffect(.highlight)
                .animation(AuraMotion.adaptive(AuraMotion.smooth, reduceMotion: isReduceMotion), value: isFocused)

                // Episode Metadata
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text("E\(episode.episodeNumber)")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(Color.auraAccent)

                        Text(episode.name)
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }

                    if shouldHideDescription {
                        Text("Synopsis hidden · Focus or mark watched to reveal")
                            .font(.system(size: 17, weight: .regular))
                            .foregroundStyle(.white.opacity(0.45))
                            .italic()
                            .lineLimit(2)
                    } else if let overview = episode.overview, !overview.isEmpty {
                        Text(overview)
                            .font(.system(size: 17, weight: .regular))
                            .foregroundStyle(Color.auraSecondaryText)
                            .lineLimit(2)
                            .lineSpacing(2)
                    }
                }
                .frame(width: 400, alignment: .leading)
            }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(accessibilityCardLabel)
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
        .animation(AuraMotion.adaptive(AuraMotion.smooth, reduceMotion: isReduceMotion), value: isFocused)
        .focused($isFocused)
        .onPlayPauseCommand {
            onPlay?()
        }
        .onChange(of: restoreFocusTick) { _, _ in
            let token = "S\(episode.seasonNumber)E\(episode.episodeNumber)"
            if restoreFocusToken == token {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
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
    }

    private var episodePlaceholder: some View {
        AuraShimmerPlaceholderView(cornerRadius: 14, iconName: "play.rectangle")
            .frame(width: 400, height: 225)
            .overlay(alignment: .bottom) {
                Text("Episode \(episode.episodeNumber)")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.35))
                    .padding(.bottom, 16)
            }
    }

    private func formatRuntime(_ minutes: Int) -> String {
        let hours = minutes / 60
        let mins = minutes % 60
        if hours > 0 {
            return "\(hours)h \(mins)m"
        } else {
            return "\(mins)m"
        }
    }
}
