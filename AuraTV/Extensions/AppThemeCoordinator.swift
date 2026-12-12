import Foundation
import SwiftUI
import Observation

// MARK: - Background Theme Styles (Settings > Appearance)

enum AuraBackgroundStyle: String, CaseIterable, Identifiable {
    case oledBlack = "OLED Black"
    case softGlow = "Soft Glow"
    case posterBehindPage = "Poster Behind the Page"

    var id: String { rawValue }

    init(settingValue: String) {
        switch settingValue {
        case AuraBackgroundStyle.oledBlack.rawValue:
            self = .oledBlack
        case AuraBackgroundStyle.posterBehindPage.rawValue:
            self = .posterBehindPage
        default:
            self = .softGlow
        }
    }
}

// MARK: - Focused Media Preview & Dynamic Theme Coordinator

struct HomeFocusedTrailerPreview: Equatable {
    let mediaType: String // "movie" or "series"
    let tmdbId: Int
    let title: String
    let overview: String?
    let backdropPath: String?
    let posterPath: String?
    let releaseYear: String?
    let voteAverage: Double?
    let trailerName: String?
    let trailerStreamURL: URL?
}

@Observable
@MainActor
final class HeroTrailerPreviewStore {
    static let shared = HeroTrailerPreviewStore()
    var heroTrailerPreview: HomeFocusedTrailerPreview?
    private init() {}
}

@Observable
@MainActor
final class AppThemeCoordinator {
    static let shared = AppThemeCoordinator()

    var focusedPosterURL: URL?
    var focusedBackdropURL: URL?
    var focusedGlowColor: Color = .clear

    private var artworkDebounceTask: Task<Void, Never>?
    private var glowTask: Task<Void, Never>?
    private var homeFocusDebounceTask: Task<Void, Never>?

    private init() {}

    func updateFocusedArtwork(posterPath: String?, backdropPath: String?) {
        // Reuse the canonical `.catalogBackdrop` (`w1280`) URL so ambient theme layers and glow sampling
        // read from already-cached encoded disk bytes rather than triggering extra `w500`/`w780` downloads.
        let backdropURL = AuraArtworkURLBuilder.primaryURL(path: backdropPath ?? posterPath, role: .catalogBackdrop)
        let posterURL = AuraArtworkURLBuilder.primaryURL(path: posterPath, role: .posterCard)

        if focusedPosterURL == posterURL && focusedBackdropURL == backdropURL {
            return
        }

        artworkDebounceTask?.cancel()
        artworkDebounceTask = Task { @MainActor [weak self] in
            // Coalesce rapid D-pad scrolling so intermediate cards do not trigger glow/backdrop churn.
            try? await Task.sleep(for: .milliseconds(120))
            guard let self, !Task.isCancelled else { return }

            self.focusedPosterURL = posterURL
            self.focusedBackdropURL = backdropURL

            self.glowTask?.cancel()
            guard let colorSourceURL = backdropURL ?? posterURL else {
                self.focusedGlowColor = .clear
                return
            }

            self.glowTask = Task { @MainActor [weak self] in
                let color = await AuraImageCache.shared.extractGlowColor(for: colorSourceURL)
                guard let self, !Task.isCancelled else { return }
                withAnimation(AuraMotion.atmosphericTransition) {
                    self.focusedGlowColor = color ?? .clear
                }
            }
        }
    }

    func onHomeCardFocused(
        mediaType: String,
        tmdbId: Int,
        title: String,
        overview: String?,
        posterPath: String?,
        backdropPath: String?,
        releaseYear: String?,
        voteAverage: Double?,
        autoPlayTrailers: Bool
    ) {
        updateFocusedArtwork(posterPath: posterPath, backdropPath: backdropPath)

        homeFocusDebounceTask?.cancel()
        if HeroTrailerPreviewStore.shared.heroTrailerPreview != nil {
            HeroTrailerPreviewStore.shared.heroTrailerPreview = nil
        }

        guard autoPlayTrailers else { return }

        homeFocusDebounceTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.0))
            guard !Task.isCancelled else { return }

            let trailer = await TrailerPreviewService.shared.fetchTrailer(mediaType: mediaType, tmdbId: tmdbId)
            guard !Task.isCancelled else { return }

            HeroTrailerPreviewStore.shared.heroTrailerPreview = HomeFocusedTrailerPreview(
                mediaType: mediaType,
                tmdbId: tmdbId,
                title: title,
                overview: overview,
                backdropPath: backdropPath,
                posterPath: posterPath,
                releaseYear: releaseYear,
                voteAverage: voteAverage,
                trailerName: trailer?.videoName,
                trailerStreamURL: trailer?.playableStreamURL
            )
        }
    }

    func onHomeCardBlurred(mediaType: String, tmdbId: Int) {
        homeFocusDebounceTask?.cancel()
        if let active = HeroTrailerPreviewStore.shared.heroTrailerPreview,
           active.mediaType == mediaType && active.tmdbId == tmdbId {
            HeroTrailerPreviewStore.shared.heroTrailerPreview = nil
        }
    }

    func clearHomePreview() {
        artworkDebounceTask?.cancel()
        homeFocusDebounceTask?.cancel()
        HeroTrailerPreviewStore.shared.heroTrailerPreview = nil
    }
}

// MARK: - Dynamic App Background Layer

struct AuraDynamicBackgroundView: View {
    let styleSetting: String
    var fallbackBackdropURL: URL? = nil

    @State private var coordinator = AppThemeCoordinator.shared

    private var style: AuraBackgroundStyle {
        AuraBackgroundStyle(settingValue: styleSetting)
    }

    var body: some View {
        ZStack {
            switch style {
            case .oledBlack:
                Color.black
                    .ignoresSafeArea()

            case .softGlow:
                Color.black
                    .ignoresSafeArea()

                if coordinator.focusedGlowColor != .clear {
                    RadialGradient(
                        stops: [
                            .init(color: coordinator.focusedGlowColor.opacity(0.16), location: 0.0),
                            .init(color: coordinator.focusedGlowColor.opacity(0.05), location: 0.44),
                            .init(color: .clear, location: 0.86)
                        ],
                        center: UnitPoint(x: 0.68, y: 0.10),
                        startRadius: 20,
                        endRadius: 680
                    )
                    .ignoresSafeArea()
                    .animation(AuraMotion.atmosphericTransition, value: coordinator.focusedGlowColor)
                } else if let url = coordinator.focusedBackdropURL ?? coordinator.focusedPosterURL ?? fallbackBackdropURL {
                    AuraCachedImage(
                        url: url,
                        role: .ambientThemeBackdrop,
                        targetSize: CGSize(width: 240, height: 135),
                        keepPreviousWhileLoading: true,
                        crossfadeDuration: 0.35
                    ) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .blur(radius: 44)
                            .ignoresSafeArea()
                            .opacity(0.14)
                    } placeholder: {
                        Color.clear
                    }
                }

            case .posterBehindPage:
                Color.auraBackground
                    .ignoresSafeArea()

                if let url = coordinator.focusedBackdropURL ?? coordinator.focusedPosterURL ?? fallbackBackdropURL {
                    AuraCachedImage(
                        url: url,
                        role: .ambientThemeBackdrop,
                        targetSize: CGSize(width: 480, height: 270),
                        keepPreviousWhileLoading: true,
                        crossfadeDuration: 0.28
                    ) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .ignoresSafeArea()
                            .opacity(0.24)
                            .overlay(Color.auraBackground.opacity(0.72))
                    } placeholder: {
                        Color.auraBackground.ignoresSafeArea()
                    }
                }
            }
        }
    }
}
