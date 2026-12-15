import SwiftUI

// MARK: - Title Logo Identity Helper (Testable MediaType + ID + Preloaded Resolution)

enum AuraTitleLogoIdentity {
    static func mediaKey(mediaType: String, tmdbId: Int) -> String {
        "\(mediaType.lowercased()):\(tmdbId)"
    }

    static func taskIdentityKey(mediaType: String, tmdbId: Int, preloadedLogoPath: String?) -> String {
        "\(mediaKey(mediaType: mediaType, tmdbId: tmdbId))|\(preloadedLogoPath ?? "")"
    }

    static func resolvedLogoPath(
        mediaType: String,
        tmdbId: Int,
        preloadedLogoPath: String?,
        fetchedPath: String?,
        fetchedMediaKey: String?
    ) -> String? {
        if let preloadedLogoPath, !preloadedLogoPath.isEmpty {
            return preloadedLogoPath
        }
        guard fetchedMediaKey == mediaKey(mediaType: mediaType, tmdbId: tmdbId) else {
            return nil
        }
        return fetchedPath
    }
}

// MARK: - Title Logo View (Official TMDB Transparent Logo + Stylized Fallback)

struct TitleLogoView: View {
    let title: String
    let mediaType: String
    let tmdbId: Int
    var preloadedLogoPath: String? = nil
    var maxWidth: CGFloat = 540
    var maxHeight: CGFloat = 135
    var fallbackFontSize: CGFloat = 52
    var alignment: Alignment = .leading

    @State private var fetchedPath: String?
    @State private var fetchedMediaKey: String?

    private var currentMediaKey: String {
        AuraTitleLogoIdentity.mediaKey(mediaType: mediaType, tmdbId: tmdbId)
    }

    private var taskIdentityKey: String {
        AuraTitleLogoIdentity.taskIdentityKey(
            mediaType: mediaType,
            tmdbId: tmdbId,
            preloadedLogoPath: preloadedLogoPath
        )
    }

    private var effectivePath: String? {
        AuraTitleLogoIdentity.resolvedLogoPath(
            mediaType: mediaType,
            tmdbId: tmdbId,
            preloadedLogoPath: preloadedLogoPath,
            fetchedPath: fetchedPath,
            fetchedMediaKey: fetchedMediaKey
        )
    }

    var body: some View {
        Group {
            let logoRole: AuraArtworkRole = maxWidth >= 400 ? .titleLogo : .compactTitleLogo
            let logoURLs = AuraArtworkURLBuilder.candidateURLs(paths: [effectivePath], role: logoRole)
            if let url = logoURLs.first {
                AuraCachedImage(
                    url: url,
                    role: logoRole,
                    targetSize: CGSize(width: maxWidth, height: maxHeight),
                    fallbackURLs: Array(logoURLs.dropFirst()),
                    presentationIdentity: "logo:\(taskIdentityKey)"
                ) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: maxWidth, maxHeight: maxHeight, alignment: alignment)
                } placeholder: {
                    fallbackTitleView
                        .opacity(0.85)
                }
            } else {
                fallbackTitleView
            }
        }
        .task(id: taskIdentityKey) {
            let expectedTaskKey = taskIdentityKey
            let expectedMediaKey = currentMediaKey

            // When a preloaded logo supersedes fetched state, clear stale fetched state immediately
            // so removing the override later never resurfaces an obsolete path.
            if let preloadedLogoPath, !preloadedLogoPath.isEmpty {
                fetchedPath = nil
                fetchedMediaKey = nil
                return
            }

            if fetchedMediaKey != expectedMediaKey {
                fetchedPath = nil
                fetchedMediaKey = nil
            } else if fetchedPath != nil {
                return
            }

            guard tmdbId > 0 else { return }
            let path = await TMDBService.shared.fetchBestLogoPath(mediaType: mediaType, id: tmdbId)
            guard !Task.isCancelled,
                  self.taskIdentityKey == expectedTaskKey,
                  self.preloadedLogoPath == nil else {
                return
            }
            fetchedPath = path
            fetchedMediaKey = expectedMediaKey
        }
    }

    private var fallbackTitleView: some View {
        Text(title.uppercased())
            .font(.system(size: fallbackFontSize, weight: .black))
            .tracking(3.5)
            .foregroundStyle(.white)
            .lineLimit(2)
            .minimumScaleFactor(0.65)
            .multilineTextAlignment(alignment == .center ? .center : .leading)
            .frame(maxWidth: maxWidth, alignment: alignment)
    }
}
