import Foundation
import SwiftUI
import UIKit
import Observation

// MARK: - App-Wide Artwork Color Harmony Palette

/// Cohesive dark-glass color harmony palette derived from the active title's poster/backdrop artwork.
/// Keeps lower washes, frosted glass cards, borders, and obsidian sidebar bleed tonally unified
/// with the active film/show rather than collapsing to flat black.
struct AuraArtworkColorHarmony: Equatable, Sendable {
    let deepCanvas: Color
    let ambientWash: Color
    let cardTint: Color
    let borderTint: Color
    let sidebarBleed: Color

    /// Refined deep obsidian-slate default used before artwork color extraction finishes or for monochrome titles.
    static let midnightDefault = AuraArtworkColorHarmony(
        deepCanvas: Color(hue: 0.60, saturation: 0.14, brightness: 0.06),
        ambientWash: Color(hue: 0.60, saturation: 0.18, brightness: 0.14),
        cardTint: Color(hue: 0.60, saturation: 0.16, brightness: 0.14),
        borderTint: Color(hue: 0.60, saturation: 0.12, brightness: 0.42),
        sidebarBleed: Color(hue: 0.60, saturation: 0.22, brightness: 0.18)
    )

    static func resolve(from sourceColor: Color?, reduceTransparency: Bool = false) -> AuraArtworkColorHarmony {
        guard !reduceTransparency else {
            return AuraArtworkColorHarmony(
                deepCanvas: .black,
                ambientWash: .black,
                cardTint: AuraColorSystem.reducedTransparencySurface,
                borderTint: Color.white.opacity(0.28),
                sidebarBleed: .clear
            )
        }
        guard let sourceColor, sourceColor != .clear else {
            return .midnightDefault
        }

        let uiColor = UIColor(sourceColor)
        var hue: CGFloat = 0
        var sat: CGFloat = 0
        var bri: CGFloat = 0
        var alpha: CGFloat = 0
        guard uiColor.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &alpha), alpha > 0.05 else {
            return .midnightDefault
        }

        // Preserve lower-edge hue while keeping neutral/dark edges restrained (no neon blue/magenta boost).
        let isNearNeutral = sat < 0.10
        let resolvedHue: Double = sat < 0.05 ? 0.60 : Double(hue)
        let rawSat = Double(sat)
        let deepSat = isNearNeutral ? min(rawSat, 0.10) : min(rawSat * 0.62, 0.36)
        let washSat = isNearNeutral ? min(rawSat, 0.14) : min(rawSat * 0.72, 0.42)
        let cardSat = isNearNeutral ? min(rawSat, 0.12) : min(rawSat * 0.60, 0.34)
        let borderSat = isNearNeutral ? min(rawSat, 0.12) : min(rawSat * 0.45, 0.26)
        let bleedSat = isNearNeutral ? min(rawSat, 0.18) : min(rawSat * 0.78, 0.46)

        return AuraArtworkColorHarmony(
            deepCanvas: Color(hue: resolvedHue, saturation: deepSat, brightness: 0.07),
            ambientWash: Color(hue: resolvedHue, saturation: washSat, brightness: 0.17),
            cardTint: Color(hue: resolvedHue, saturation: cardSat, brightness: 0.16),
            borderTint: Color(hue: resolvedHue, saturation: borderSat, brightness: 0.46),
            sidebarBleed: Color(hue: resolvedHue, saturation: bleedSat, brightness: 0.22)
        )
    }
}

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

    private let imageCache: AuraImageCache
    private var artworkDebounceTask: Task<Void, Never>?
    private var glowTask: Task<Void, Never>?
    private var homeFocusDebounceTask: Task<Void, Never>?
    private var requestedArtworkKey: String?
    private var focusedGlowSourceURL: URL?
    private var artworkGeneration: UInt64 = 0
    private var glowGeneration: UInt64 = 0
    private var homePreviewGeneration: UInt64 = 0

    init(imageCache: AuraImageCache? = nil) {
        self.imageCache = imageCache ?? .shared
    }

    func updateFocusedArtwork(
        posterPath: String?,
        backdropPath: String?,
        debounceNanoseconds: UInt64 = 120_000_000
    ) {
        // Reuse the lightweight `.catalogCard` (`w1280`) URL so ambient theme layers and glow sampling
        // share already-cached encoded bytes rather than triggering full `original` backdrop downloads.
        let backdropURL = AuraArtworkURLBuilder.primaryURL(path: backdropPath ?? posterPath, role: .catalogCard)
        let posterURL = AuraArtworkURLBuilder.primaryURL(path: posterPath, role: .posterCard)
        let targetKey = "\(posterURL?.absoluteString ?? "")|\(backdropURL?.absoluteString ?? "")"
        let colorSourceURL = backdropURL ?? posterURL

        // Always cancel any superseded pending debounce (fixes A -> B -> A return before 120ms).
        if requestedArtworkKey == targetKey
            && focusedPosterURL == posterURL
            && focusedBackdropURL == backdropURL
            && artworkDebounceTask == nil {
            return
        }

        requestedArtworkKey = targetKey
        artworkDebounceTask?.cancel()
        artworkDebounceTask = nil
        artworkGeneration &+= 1
        let expectedArtworkGen = artworkGeneration

        // Returning to already-published A after cancelling pending B: keep A intact and ensure glow matches A.
        if focusedPosterURL == posterURL && focusedBackdropURL == backdropURL {
            if focusedGlowSourceURL != colorSourceURL {
                scheduleGlowExtraction(for: colorSourceURL, expectedArtworkGen: expectedArtworkGen)
            }
            return
        }

        artworkDebounceTask = Task { @MainActor [weak self] in
            if debounceNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: debounceNanoseconds)
            }
            guard let self,
                  !Task.isCancelled,
                  self.artworkGeneration == expectedArtworkGen else {
                return
            }
            self.artworkDebounceTask = nil
            self.focusedPosterURL = posterURL
            self.focusedBackdropURL = backdropURL
            self.scheduleGlowExtraction(for: colorSourceURL, expectedArtworkGen: expectedArtworkGen)
        }
    }

    private func scheduleGlowExtraction(for colorSourceURL: URL?, expectedArtworkGen: UInt64) {
        glowTask?.cancel()
        glowTask = nil
        glowGeneration &+= 1
        let expectedGlowGen = glowGeneration

        guard let colorSourceURL else {
            focusedGlowSourceURL = nil
            focusedGlowColor = .clear
            return
        }

        glowTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let color = await self.imageCache.extractGlowColor(for: colorSourceURL)
            guard !Task.isCancelled,
                  self.artworkGeneration == expectedArtworkGen,
                  self.glowGeneration == expectedGlowGen else {
                return
            }
            self.focusedGlowSourceURL = colorSourceURL
            withAnimation(AuraMotion.atmosphericTransition) {
                self.focusedGlowColor = color ?? .clear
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
        homeFocusDebounceTask = nil
        homePreviewGeneration &+= 1
        let expectedPreviewGen = homePreviewGeneration

        if HeroTrailerPreviewStore.shared.heroTrailerPreview != nil {
            HeroTrailerPreviewStore.shared.heroTrailerPreview = nil
        }

        guard autoPlayTrailers else { return }

        homeFocusDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.0))
            guard let self,
                  !Task.isCancelled,
                  self.homePreviewGeneration == expectedPreviewGen else {
                return
            }

            let trailer = await TrailerPreviewService.shared.fetchTrailer(mediaType: mediaType, tmdbId: tmdbId)
            guard !Task.isCancelled,
                  self.homePreviewGeneration == expectedPreviewGen else {
                return
            }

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
        homeFocusDebounceTask = nil
        homePreviewGeneration &+= 1
        if let active = HeroTrailerPreviewStore.shared.heroTrailerPreview,
           active.mediaType == mediaType && active.tmdbId == tmdbId {
            HeroTrailerPreviewStore.shared.heroTrailerPreview = nil
        }
    }

    func clearHomePreview() {
        artworkDebounceTask?.cancel()
        artworkDebounceTask = nil
        artworkGeneration &+= 1
        glowTask?.cancel()
        glowTask = nil
        glowGeneration &+= 1
        homeFocusDebounceTask?.cancel()
        homeFocusDebounceTask = nil
        homePreviewGeneration &+= 1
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
