import SwiftUI

// MARK: - Loading Overlay View (Blurred Backdrop + Centered ClearLogo + Subtle Indicator)

/// Cinematic pre-play loading screen shown while resolving streams or buffering playback.
/// Displays the blurred movie/series backdrop, centered ClearLogo, and subtle progress indicator.
struct LoadingOverlayView: View {
    let title: String
    let backdropPath: String?
    var tmdbId: Int = 0
    var mediaType: String = "movie"
    var logoPath: String? = nil
    var episodeSubtitle: String? = nil
    var statusText: String? = nil

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Full-bleed smoothly blurred cinema backdrop
            backdropLayer

            // Soft cinema radial & linear vignette so ClearLogo stands out crisply
            RadialGradient(
                stops: [
                    .init(color: Color.black.opacity(0.32), location: 0.0),
                    .init(color: Color.black.opacity(0.68), location: 0.65),
                    .init(color: Color.black.opacity(0.88), location: 1.0)
                ],
                center: .center,
                startRadius: 120,
                endRadius: 960
            )
            .ignoresSafeArea()

            // Centered official ClearLogo + subtle loading indicator underneath
            VStack(spacing: 24) {
                if tmdbId > 0 {
                    TitleLogoView(
                        title: title,
                        mediaType: mediaType == "series" ? "tv" : mediaType,
                        tmdbId: tmdbId,
                        preloadedLogoPath: logoPath,
                        maxWidth: 480,
                        maxHeight: 120,
                        fallbackFontSize: 46,
                        alignment: .center
                    )
                } else {
                    Text(title.uppercased())
                        .font(.system(size: 46, weight: .bold))
                        .tracking(8)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 80)
                }

                if let episodeSubtitle, !episodeSubtitle.isEmpty {
                    Text(episodeSubtitle)
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white.opacity(0.82))
                        .lineLimit(1)
                }

                HStack(spacing: 12) {
                    ProgressView()
                        .tint(.white.opacity(0.88))

                    if let statusText, !statusText.isEmpty {
                        Text(statusText)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 80)
        }
        .ignoresSafeArea()
    }

    // MARK: - Blurred Backdrop Layer

    @ViewBuilder
    private var backdropLayer: some View {
        if let path = backdropPath,
           let url = TMDBService.shared.imageURL(path: path, size: "w780") {
            AuraCachedImage(
                url: url,
                targetSize: CGSize(width: 960, height: 540),
                crossfadeDuration: 0.28
            ) { image in
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: 24)
                    .scaleEffect(1.08)
                    .ignoresSafeArea()
                    .opacity(0.55)
            } placeholder: {
                Color.black.ignoresSafeArea()
            }
        } else {
            Color.black.ignoresSafeArea()
        }
    }
}
