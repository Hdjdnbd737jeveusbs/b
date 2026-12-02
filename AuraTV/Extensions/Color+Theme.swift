import SwiftUI

extension Color {
    /// True Deep Obsidian / Mini-LED Cinema Base Canvas (#000000).
    static let auraBackground = Color.black

    /// Elevated obsidian surface for dark cards, placeholders, settings rows, and sheets.
    static let auraSurface = Color(white: 0.055)

    /// Neutral obsidian semi-transparent card/modal fill (zero blue-grey cast).
    static let auraCardSurface = Color(white: 0.08).opacity(0.90)

    /// Obsidian HUD panel surface for video player controls & overlays.
    static let auraPlayerSurface = Color(white: 0.075).opacity(0.94)

    /// Deep charcoal obsidian fill for player popovers and Sync sheets.
    static let auraPopoverSurface = Color(white: 0.085).opacity(0.95)

    /// Deep smoked obsidian tint layered over native tvOS `.glass` / `.glassEffect`.
    static let auraDarkGlassTint = Color.black.opacity(0.76)

    /// Smoked active tint for selected/toggled glass controls without chalky white washout.
    static let auraActiveDarkGlassTint = Color(white: 0.16).opacity(0.86)

    /// Subtle frosted glass card fill.
    static let auraGlassFill = Color.white.opacity(0.06)

    /// Subtle hairline border for dark glass containers.
    static let auraGlassBorder = Color.white.opacity(0.10)

    /// Crisp hairline stroke for slim Apple TV+ technical badges.
    static let auraBadgeBorder = Color.white.opacity(0.56)

    /// Neutral platinum accent (zero purple/blue cast).
    static let auraAccent = Color.white

    /// Primary text color — pure white.
    static let auraText = Color.white

    /// Secondary text color — muted neutral gray for metadata, subtitles, and counts.
    static let auraSecondaryText = Color(white: 0.64)
}

// MARK: - Neutral Cinema Palette (Black / Charcoal / White — Zero Blue/Navy)

enum AppPalette {
    static let background = Color.black
    static let charcoalDeep = Color(white: 0.08)
    static let charcoal = Color(white: 0.11)
    static let charcoalElevated = Color(white: 0.16)
    static let rowSurface = Color.white.opacity(0.06)
    static let fieldSurface = Color.black.opacity(0.45)
    static let badgeFill = Color(white: 0.16)
    static let badgeBorder = Color.white.opacity(0.14)
    static let border = Color.white.opacity(0.12)
    static let borderFocused = Color.white
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.70)
    static let textMuted = Color.white.opacity(0.48)
    static let focusedFill = Color.white
    static let focusedInk = Color.black
    static let errorInk = Color(red: 0.94, green: 0.42, blue: 0.38)
}

// MARK: - Native tvOS Motion & Focus Physics (120/60fps Crisp Fluidity)

enum AuraMotion {
    static let fluidSpring: Animation = .spring(response: 0.38, dampingFraction: 0.86)
    static let quickSpring: Animation = .spring(response: 0.28, dampingFraction: 0.88)
    static let smooth: Animation = .smooth(duration: 0.32)
    static let gentleCrossfade: Animation = .easeInOut(duration: 0.28)
    static let atmosphericTransition: Animation = .easeInOut(duration: 0.55)

    static func adaptive(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.14) : animation
    }
}

enum AuraFocusStyle {
    static let spring: Animation = AuraMotion.quickSpring
    static let overlaySpring: Animation = .snappy
    static let crossfade: Animation = AuraMotion.gentleCrossfade
    static let cardStrokeColor = Color.white.opacity(0.92)
    static let unfocusedStrokeColor = Color.white.opacity(0.12)
    static let cardFocusedLineWidth: CGFloat = 1.6
    static let cardScale: CGFloat = 1.055
}
