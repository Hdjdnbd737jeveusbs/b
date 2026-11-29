import SwiftUI

extension Color {
    /// Deep dark cinema background (#090B10).
    static let auraBackground = Color(red: 9 / 255, green: 11 / 255, blue: 16 / 255)

    /// Elevated translucent surface for dark cards, settings tiles, and sheets.
    static let auraSurface = Color(red: 19 / 255, green: 22 / 255, blue: 30 / 255)

    /// High-performance 60fps dark card/modal surface (#16181F at 90% opacity, zero blur overhead).
    static let auraCardSurface = Color(red: 22 / 255, green: 24 / 255, blue: 31 / 255).opacity(0.90)

    /// Lightweight translucent dark overlay surface for video player HUD popovers/sheets (zero real-time blur).
    static let auraPlayerSurface = Color(red: 0.10, green: 0.10, blue: 0.11).opacity(0.95)

    /// Exact #18181A @ 94% solid charcoal fill for player Subtitles / Audio / Info popovers and Sync panel.
    static let auraPopoverSurface = Color(red: 24 / 255, green: 24 / 255, blue: 26 / 255).opacity(0.94)

    /// Subtle frosted glass card fill.
    static let auraGlassFill = Color.white.opacity(0.06)

    /// Subtle hairline border for glass containers.
    static let auraGlassBorder = Color.white.opacity(0.14)

    /// Accent highlight for secondary controls when needed.
    static let auraAccent = Color(red: 0.40, green: 0.44, blue: 0.90)

    /// Primary text color — pure white.
    static let auraText = Color.white

    /// Secondary text color — muted gray for metadata, subtitles, and counts.
    static let auraSecondaryText = Color(white: 0.56)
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
    static let badgeBorder = Color.white.opacity(0.20)
    static let border = Color.white.opacity(0.12)
    static let borderFocused = Color.white
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.70)
    static let textMuted = Color.white.opacity(0.48)
    static let focusedFill = Color.white
    static let focusedInk = Color.black
    static let errorInk = Color(red: 0.94, green: 0.42, blue: 0.38)
}

// MARK: - Native tvOS Focus Physics & Transition Constants (60fps Locked)

enum AuraFocusStyle {
    static let spring: Animation = .spring(response: 0.22, dampingFraction: 0.82)
    static let overlaySpring: Animation = .easeOut(duration: 0.18)
    static let crossfade: Animation = .easeInOut(duration: 0.28)
    static let cardStrokeColor = Color(red: 236 / 255, green: 236 / 255, blue: 238 / 255) // #ECECEE
    static let unfocusedStrokeColor = Color.white.opacity(0.14)
    static let cardFocusedLineWidth: CGFloat = 2.5
    static let cardScale: CGFloat = 1.06
}
