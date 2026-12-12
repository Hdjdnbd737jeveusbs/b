import SwiftUI

// MARK: - Post-Movie Similar Recommendations Overlay (Dark Cinema Native Focus)

struct PostMovieRecommendationsOverlay: View {
    let finishedTitle: String
    let recommendations: [TMDBMovie]
    let isLoading: Bool
    let onSelectMovie: (TMDBMovie) -> Void
    let onReplay: () -> Void
    let onClose: () -> Void

    enum PostMovieFocus: Hashable {
        case movie(Int)
        case replay
        case close
    }

    @FocusState private var focusedTarget: PostMovieFocus?

    var body: some View {
        ZStack {
            Color.black.opacity(0.86)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 34) {
                HStack(alignment: .center, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("UP NEXT")
                            .font(.system(size: 16, weight: .bold))
                            .tracking(2.4)
                            .foregroundStyle(AppPalette.textSecondary)

                        Text("More Like \(finishedTitle)")
                            .font(.system(size: 42, weight: .bold))
                            .foregroundStyle(AppPalette.textPrimary)
                            .lineLimit(1)
                    }

                    Spacer()

                    AuraNativeGlassActionGroup(spacing: 16) {
                        AuraNativeCapsuleButton(title: "Replay", systemImage: AuraSymbols.rewatch, action: onReplay)
                            .focused($focusedTarget, equals: .replay)

                        AuraNativeCapsuleButton(title: "Close", systemImage: AuraSymbols.dismiss, prominent: true, action: onClose)
                            .focused($focusedTarget, equals: .close)
                    }
                }
                .padding(.horizontal, 80)
                .focusSection()

                if !recommendations.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 28) {
                            ForEach(recommendations.prefix(5)) { movie in
                                PostMovieRecommendationCard(movie: movie) {
                                    onSelectMovie(movie)
                                }
                                .focused($focusedTarget, equals: .movie(movie.id))
                            }
                        }
                        .padding(.horizontal, 80)
                        .padding(.vertical, 16)
                    }
                    .scrollClipDisabled()
                    .focusSection()
                } else if isLoading {
                    HStack(spacing: 14) {
                        ProgressView()
                            .tint(.white)
                        Text("Finding recommendations...")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(AppPalette.textSecondary)
                    }
                    .padding(.horizontal, 80)
                    .frame(height: 280, alignment: .center)
                } else {
                    Text("Playback finished. Select Replay to watch again or Close to return.")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(AppPalette.textSecondary)
                        .padding(.horizontal, 80)
                        .frame(height: 160, alignment: .leading)
                }
            }
            .padding(.vertical, 60)
        }
        .defaultFocus($focusedTarget, recommendations.first.map { PostMovieFocus.movie($0.id) } ?? PostMovieFocus.replay)
        .onAppear {
            if focusedTarget == nil {
                if let firstId = recommendations.first?.id {
                    focusedTarget = .movie(firstId)
                } else {
                    focusedTarget = .replay
                }
            }
        }
        .onChange(of: recommendations.first?.id) { _, newFirst in
            if focusedTarget == nil || focusedTarget == .replay, let newFirst {
                focusedTarget = .movie(newFirst)
            }
        }
    }
}

private struct PostMovieRecommendationCard: View {
    let movie: TMDBMovie
    let action: () -> Void

    private var subtitleLine: String {
        let year = movie.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
        let rating = movie.voteAverage.flatMap { $0 > 0 ? "★ \(String(format: "%.1f", $0))" : nil }
        let parts = [year, rating].compactMap { $0 }
        return parts.isEmpty ? "Recommended" : parts.joined(separator: " · ")
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                Group {
                    let candidateURLs = AuraArtworkURLBuilder.candidateURLs(
                        paths: [movie.backdropPath, movie.posterPath],
                        role: .shelfCard
                    )
                    if let url = candidateURLs.first {
                        AuraCachedImage(
                            url: url,
                            role: .shelfCard,
                            targetSize: CGSize(width: 360, height: 202),
                            fallbackURLs: Array(candidateURLs.dropFirst())
                        ) { image in
                            image
                                .resizable()
                                .scaledToFill()
                                .frame(width: 360, height: 202)
                        } placeholder: {
                            cardPlaceholder
                        }
                    } else {
                        cardPlaceholder
                    }
                }
                .frame(width: 360, height: 202)
                .auraNativeArtworkFocusShape(cornerRadius: 18)

                VStack(alignment: .leading, spacing: 4) {
                    Text(movie.title)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(AppPalette.textPrimary)
                        .lineLimit(1)

                    Text(subtitleLine)
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(AppPalette.textSecondary)
                        .lineLimit(1)
                }
                .frame(width: 360, alignment: .leading)
            }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("\(movie.title), \(subtitleLine)")
    }

    private var cardPlaceholder: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(AppPalette.charcoal)
            .frame(width: 360, height: 202)
            .overlay {
                Image(systemName: "film")
                    .font(.system(size: 36))
                    .foregroundStyle(.white.opacity(0.25))
            }
    }
}
