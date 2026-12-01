import SwiftUI

// MARK: - Loading Overlay View (Pure Black + Centered ClearLogo Only)

/// Clean pre-play loading overlay shown over pure black with ONLY the centered official ClearLogo
/// (falling back to crisp title text when no ClearLogo exists) until video playback starts.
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

            if tmdbId > 0 {
                TitleLogoView(
                    title: title,
                    mediaType: mediaType == "series" ? "tv" : mediaType,
                    tmdbId: tmdbId,
                    preloadedLogoPath: logoPath,
                    maxWidth: 520,
                    maxHeight: 140,
                    fallbackFontSize: 48,
                    alignment: .center
                )
                .padding(.horizontal, 80)
            } else {
                Text(title.uppercased())
                    .font(.system(size: 48, weight: .bold))
                    .tracking(8)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 80)
            }
        }
        .ignoresSafeArea()
    }
}
