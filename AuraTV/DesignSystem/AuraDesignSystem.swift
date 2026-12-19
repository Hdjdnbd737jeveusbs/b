import SwiftUI
import UIKit
import Observation

// MARK: - Global Monochrome Color System

/// Canonical monochrome color tokens for AuraTV on tvOS 27.2.
///
/// Legacy `AppPalette` and `Color.aura*` tokens in `Color+Theme.swift` remain intact during Phase 04
/// so existing screens compile unchanged prior to Phases 05-08 migration.
enum AuraColorSystem {
    /// Primary 10-foot cinema canvas (`#000000`).
    static let canvas = Color.black

    /// Refined Dark Charcoal canvas (`#0E1016`) for Search and Settings screens.
    static let charcoalCanvas = Color(red: 14.0 / 255.0, green: 16.0 / 255.0, blue: 22.0 / 255.0)

    /// Elevated neutral charcoal container surface (`#141416`, zero chromatic tint).
    static let elevatedSurface = Color(red: 20.0 / 255.0, green: 20.0 / 255.0, blue: 22.0 / 255.0)

    /// Standard card backing surface (`#1A1A1D`).
    static let cardSurface = Color(red: 26.0 / 255.0, green: 26.0 / 255.0, blue: 29.0 / 255.0)

    /// Sheet and menu backing surface (`#1C1C1F`).
    static let popoverSurface = Color(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 31.0 / 255.0)

    /// Minimal playback chrome surface (`#0E0E10`).
    static let playerSurface = Color(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 16.0 / 255.0)

    /// Subtle hairline border for dark glass containers and cards.
    static let hairlineStroke = Color.white.opacity(0.18)

    /// Hairline stroke for technical metadata badges (`5.1`, `CC`, `SDH`, `AR`).
    static let badgeStroke = Color.white.opacity(0.56)

    /// High-contrast platinum monochrome accent backed by `Assets.xcassets/AccentColor.colorset`.
    static let monochromeAccent = Color.accentColor

    /// Adaptive primary label color that flips automatically inside native focused/prominent glass controls.
    static let adaptivePrimaryInk = Color.primary

    /// Adaptive secondary label color inside native controls and headers.
    static let adaptiveSecondaryInk = Color.secondary

    /// Fixed muted secondary text for dark canvas metadata captions.
    static let metadataGray = Color(white: 0.64)

    /// High-contrast surface fill used only when `accessibilityReduceTransparency` is enabled.
    static let reducedTransparencySurface = Color(white: 0.14)
}

/// Reusable cinematic gradient scrims for keeping left-aligned white typography legible over artwork.
enum AuraCinematicScrim {
    /// Left-to-right readability gradient over full-bleed detail backdrops.
    static var detailLeftScrim: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: Color.black.opacity(0.92), location: 0.0),
                .init(color: Color.black.opacity(0.76), location: 0.34),
                .init(color: Color.black.opacity(0.28), location: 0.62),
                .init(color: .clear, location: 1.0)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    /// Top-to-bottom readability scrim for bottom card wordmarks and progress bars.
    static var bottomCardScrim: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0.32),
                .init(color: Color.black.opacity(0.62), location: 0.72),
                .init(color: Color.black.opacity(0.88), location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

// MARK: - Semantic Typography System

/// Global semantic typography tokens for tvOS 27.2.
///
/// Artwork wordmarks (`TitleLogoView`), technical logos (`DolbyVisionBadgeView`), and user-configurable
/// ASS/SRT Arabic subtitle fonts (`SubtitleStyleSheet`) intentionally preserve independent typography.
enum AuraTypography {
    /// Allowed Dynamic Type clamp applied once at the app root while legacy fixed-width shelves still use
    /// fixed container frames prior to Phase 07-08 responsive shelf migration.
    static let legacyRootDynamicTypeRange: ClosedRange<DynamicTypeSize> = .small ... .large

    /// Section title (`Continue Watching`, `Trending`, `Cast`).
    static let sectionTitle = Font.title3.weight(.bold)

    /// Primary card and row title.
    static let cardTitle = Font.callout.weight(.semibold)

    /// Secondary card caption (year, rating, genre, remaining time).
    static let cardSubtitle = Font.caption.weight(.medium)

    /// Hero fallback title when no ClearLogo artwork exists.
    static let heroFallbackTitle = Font.largeTitle.weight(.bold)

    /// Detail metadata line (`2012 · PG-13 · 2h 23m · Action, Adventure`).
    static let detailMetadata = Font.callout.weight(.medium)

    /// Detail plot synopsis (left-aligned, compact multi-line block).
    static let synopsis = Font.callout

    /// Native capsule and pill control label inside action bars (`25pt` compact tvOS scale).
    static let actionLabel = Font.caption.weight(.semibold)

    /// Tabular numeric readout for ratings, remaining time, and frame diagnostics.
    static let tabularMetric = Font.caption.weight(.semibold).monospacedDigit()

    /// Compact technical badge label (`4K`, `5.1`, `CC`, `SDH`, `AR`).
    static let badge = Font.caption2.weight(.bold)
}

// MARK: - Spacing, Layout & Control Geometry Tokens

/// Canonical layout metrics anchored to Apple tvOS 27.2 10-foot viewing ergonomics and reference proportions.
enum AuraDesignMetrics {
    /// Horizontal outer safe-area margin shared across shelves and headers.
    static let screenHorizontalInset: CGFloat = 80

    /// Vertical separation between shelves on Home and Detail screens.
    static let sectionVerticalSpacing: CGFloat = 44

    /// Gap between a shelf header and its horizontally scrolling cards.
    static let shelfHeaderSpacing: CGFloat = 14

    /// Horizontal gap between adjacent shelf cards.
    static let shelfCardSpacing: CGFloat = 32

    /// Verified intrinsic unfocused height of compact native `.glass` controls at `.controlSize(.small)`.
    static let detailActionIntrinsicHeight: CGFloat = 52

    /// Verified focus-lifted height of compact native `.glass` controls on tvOS 27.2.
    static let detailActionFocusedHeight: CGFloat = 60

    /// Vertical headroom reserved around grouped action bars so `52 -> 60pt` native focus lift never clips.
    static let detailActionFocusClearancePadding: CGFloat = 10

    /// Gap between adjacent buttons inside a `GlassEffectContainer` detail action bar.
    static let detailActionSpacing: CGFloat = 16

    /// Inline progress indicator dimensions inside the primary resume capsule (`1h 43m`).
    static let detailProgressTrackWidth: CGFloat = 44
    static let detailProgressTrackHeight: CGFloat = 5

    /// Logo artwork bounds on Hero & Detail screens.
    static let heroLogoMaxWidth: CGFloat = 500
    static let heroLogoMaxHeight: CGFloat = 120

    /// Standard 2:3 portrait poster card geometry.
    static let posterCardSize = CGSize(width: 268, height: 402)

    /// Standard 16:9 Home Continue Watching and shelf card geometry (~5 cards across 1920pt).
    static let homeShelfCardSize = CGSize(width: 336, height: 189)

    /// Horizontal gap between adjacent Home shelf cards so ~5 cards fit across 1920pt.
    static let homeShelfCardSpacing: CGFloat = 28

    /// Standard 16:9 landscape card geometry.
    static let landscapeCardSize = CGSize(width: 400, height: 225)

    /// Shared Detail screen episode & recommendation 16:9 card geometry (5 cards visible across 1920pt).
    static let detailShelfCardSize = CGSize(width: 336, height: 189)
    static let detailShelfCardSpacing: CGFloat = 28

    /// Shared Detail screen vertical top content offset & section rhythm aligning Movie and Series heroes.
    static let detailHeroTopInset: CGFloat = 112
    static let detailSectionSpacing: CGFloat = 28
    /// Approved A4-2-52 icon-only Play label minimum width (renders compact ~112×52pt unfocused capsule).
    static let detailPlayIconCapsuleMinWidth: CGFloat = 52
    /// Approved A1-6 nominal label geometry for minimal `.plain` circular controls (prepared for Stage D HUD).
    static let minimalCircleLabelSize: CGFloat = 32
    /// Approved A5-3 nominal inter-capsule spacing token (~22pt).
    static let detailSeasonSpacing: CGFloat = 22
    /// Text-to-text spacing between bare `.plain` capsule season tabs accounting for tvOS 27.2's
    /// outward `.plain` focus capsule projection so adjacent focus frames never overlap.
    static let detailSeasonTextSpacing: CGFloat = 62
    static let detailCastAvatarSize: CGFloat = 150

    /// Featured 16:9 Continue Watching card geometry aligned with Home shelves.
    static let continueWatchingCardSize = CGSize(width: 336, height: 189)

    /// Shared 4-column catalog grid layout constants (Movies, Series, Collections).
    static let catalogGridColumns: Int = 4
    static let catalogGridSpacing: CGFloat = 32
    static let catalogRowVerticalSpacing: CGFloat = 34
    static let catalogHeroHeaderHeight: CGFloat = 780
    static let catalogGridTopOffset: CGFloat = 532

    /// Computes exact 16:9 pixel-aligned card size for a fixed column count inside available content width.
    static func catalogGridCardSize(
        forAvailableWidth availableWidth: CGFloat,
        spacing: CGFloat = catalogGridSpacing,
        columns: Int = catalogGridColumns
    ) -> CGSize {
        let safeColumns = max(columns, 1)
        let totalSpacing = spacing * CGFloat(max(safeColumns - 1, 0))
        let rawWidth = max(256, floor((availableWidth - totalSpacing) / CGFloat(safeColumns)))
        let snappedWidth = max(256, floor(rawWidth / 16.0) * 16.0)
        let exactHeight = snappedWidth * 9.0 / 16.0
        return CGSize(width: snappedWidth, height: exactHeight)
    }

    /// Corner radii across cards and floating containers.
    static let cardCornerRadius: CGFloat = 14
    static let wideCardCornerRadius: CGFloat = 16
    static let sidebarCornerRadius: CGFloat = 28

    /// Top padding inside native safe-area-aware catalog headers (`Home` Spotlight, `Movies`, `Series`, `Collections`)
    /// so controls clear the collapsed tvOS `.sidebarAdaptable` pill (~82pt from screen top) atop the native 60pt top safe area.
    static let catalogHeaderTopPadding: CGFloat = 28

    /// Consistent vertical spacing between Home hero, Continue Watching, and media shelves.
    static let homeSectionSpacing: CGFloat = 26

    /// Bottom scroll breathing room below the final Home shelf.
    static let homeBottomMargin: CGFloat = 72

    /// Legacy top offset inherited from the historical top navigation pill.
    /// Removed from Home, Movies, Series, and Collections in Phase 07; retained on `PersonDetailView` until Phase 08.
    static let legacyFloatingHeaderTopOffset: CGFloat = 114

    /// Compact legacy offset used when `PersonDetailView` is presented over player chrome.
    static let legacyCompactHeaderTopOffset: CGFloat = 64
}

// MARK: - Standardized SF Symbols Catalog

/// Verified monochrome SF Symbol identifiers used by the global design system.
enum AuraSymbols {
    static let play = "play.fill"
    static let pause = "pause.fill"
    static let rewatch = "arrow.counterclockwise"
    static let checkmark = "checkmark"
    static let watchedFill = "checkmark.circle.fill"
    static let add = "plus"
    static let artwork = "paintpalette"
    static let more = "ellipsis"
    static let trailer = "film"
    static let search = "magnifyingglass"
    static let home = "house.fill"
    static let series = "tv"
    static let movies = "film.stack"
    static let collections = "rectangle.stack.fill"
    static let settings = "gearshape.fill"
    static let subtitles = "captions.bubble"
    static let audio = "speaker.wave.2.fill"
    static let rating = "star.fill"
    static let info = "info.circle"
    static let skipBackward = "gobackward.15"
    static let skipForward = "goforward.15"
    static let chevronRight = "chevron.right"
    static let dismiss = "xmark"
}

// MARK: - Accessibility Policy Helpers

/// Runtime accessibility adaptations synchronized with tvOS Accessibility preferences.
enum AuraAccessibility {
    /// Returns `nil` when Reduce Motion is active so transitions degrade gracefully to cross-dissolves or immediate states.
    static func effectiveAnimation(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }

    /// Returns a crisp hairline opacity that increases legibility when Increase Contrast is active.
    static func hairlineOpacity(increasedContrast: Bool) -> Double {
        increasedContrast ? 0.42 : 0.18
    }
}

// MARK: - Native tvOS 27.2 Control Primitives (Gallery & Phase 05 Ready)

/// Groups horizontally adjacent native Liquid Glass controls so focused/unfocused materials morph cohesively.
struct AuraNativeGlassActionGroup<Content: View>: View {
    var spacing: CGFloat = AuraDesignMetrics.detailActionSpacing
    @ViewBuilder var content: () -> Content

    var body: some View {
        GlassEffectContainer(spacing: spacing) {
            HStack(spacing: spacing) {
                content()
            }
        }
        .controlSize(.small)
        .padding(.vertical, AuraDesignMetrics.detailActionFocusClearancePadding)
        .scrollClipDisabled()
    }
}

/// Genuine native capsule button delegating focus, lift, shape, and Liquid Glass material to tvOS 27.2 SwiftUI.
struct AuraNativeCapsuleButton: View {
    let title: String
    var systemImage: String? = nil
    var prominent: Bool = false
    var isSelected: Bool = false
    let action: () -> Void

    var body: some View {
        Group {
            if prominent {
                Button(action: action) {
                    labelView
                }
                .buttonStyle(.glassProminent)
            } else {
                Button(action: action) {
                    labelView
                }
                .buttonStyle(.glass)
            }
        }
        .buttonBorderShape(.capsule)
        .accessibilityLabel(title)
        .accessibilityValue(isSelected ? "Selected" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var labelView: some View {
        HStack(spacing: 10) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(AuraTypography.actionLabel)
            }
            Text(title)
                .font(AuraTypography.actionLabel)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 32)
    }
}

/// Genuine native primary Play/Resume capsule button with approved A4-2-52 compact icon-only Play mode,
/// optional inline progress track, and long-press stream picker support.
struct AuraNativePlayCapsuleButton: View {
    let title: String
    var progress: Double? = nil
    var iconOnly: Bool = false
    var prominentHeroSize: Bool = false
    var glassTint: Color? = nil
    var onLongPress: (() -> Void)? = nil
    let action: () -> Void

    @Environment(\.isFocused) private var isFocused
    @State private var suppressTapUntil: CFAbsoluteTime = 0

    var body: some View {
        Group {
            if let glassTint {
                playButton
                    .buttonStyle(.glassProminent)
                    .tint(glassTint)
            } else {
                playButton
                    .buttonStyle(.glass)
            }
        }
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .accessibilityLabel(title)
        .accessibilityHint("Starts playback. Press and hold to choose another stream.")
        .onPlayPauseCommand {
            action()
        }
    }

    private var playButton: some View {
        Button {
            guard CFAbsoluteTimeGetCurrent() >= suppressTapUntil else { return }
            action()
        } label: {
            labelContent
                .background {
                    if let onLongPress {
                        TvOSPlayLongPressBridge(isEnabled: isFocused) {
                            suppressTapUntil = CFAbsoluteTimeGetCurrent() + 1.1
                            onLongPress()
                        }
                    }
                }
        }
    }

    @ViewBuilder
    private var labelContent: some View {
        let minHeight: CGFloat = prominentHeroSize ? 46 : 32
        if let progress, progress > 0 && progress < 0.90 {
            AuraNativePlayProgressLabel(remainingTimeText: title, progress: progress)
                .padding(.horizontal, prominentHeroSize ? 20 : 14)
                .frame(minHeight: minHeight)
        } else if iconOnly {
            Image(systemName: AuraSymbols.play)
                .font(prominentHeroSize ? .system(size: 26, weight: .bold) : AuraTypography.actionLabel)
                .frame(
                    minWidth: prominentHeroSize ? 104 : AuraDesignMetrics.detailPlayIconCapsuleMinWidth,
                    minHeight: minHeight
                )
        } else {
            HStack(spacing: 10) {
                Image(systemName: AuraSymbols.play)
                    .font(prominentHeroSize ? .system(size: 24, weight: .bold) : AuraTypography.actionLabel)
                Text(title)
                    .font(AuraTypography.actionLabel)
                    .lineLimit(1)
            }
            .padding(.horizontal, prominentHeroSize ? 20 : 14)
            .frame(minHeight: minHeight)
        }
    }
}

/// Genuine native circular icon-only Liquid Glass button matching tvOS 27.2 action bar ergonomics.
struct AuraNativeCircleButton: View {
    let systemImage: String
    let accessibilityTitle: String
    var accessibilityHintText: String? = nil
    var isSelected: Bool = false
    var prominent: Bool = false
    var prominentHeroSize: Bool = false
    var glassTint: Color? = nil
    let action: () -> Void

    var body: some View {
        Group {
            if let glassTint {
                Button(action: action) {
                    iconLabel
                }
                .buttonStyle(.glassProminent)
                .tint(glassTint)
            } else if prominent {
                Button(action: action) {
                    iconLabel
                }
                .buttonStyle(.glassProminent)
            } else {
                Button(action: action) {
                    iconLabel
                }
                .buttonStyle(.glass)
            }
        }
        .buttonBorderShape(.circle)
        .controlSize(.small)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityHint(accessibilityHintText ?? "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var iconLabel: some View {
        let diameter: CGFloat = prominentHeroSize ? 46 : 32
        return Image(systemName: systemImage)
            .font(prominentHeroSize ? .system(size: 22, weight: .semibold) : AuraTypography.actionLabel)
            .frame(width: diameter, height: diameter)
    }
}

/// Default SF Symbol content for `AuraNativeMinimalCircleButton` matching approved Lab A1-6 glyph sizing.
struct AuraNativeMinimalSymbolIcon: View {
    let systemImage: String
    var font: Font = .system(size: 22, weight: .semibold)

    var body: some View {
        Image(systemName: systemImage)
            .font(font)
    }
}

/// Approved A1-6 minimal circular tvOS 27.2 control primitive (`.plain` + `.circle` + `.small`, nominal 32×32 label).
/// Renders a bare unfocused glyph and genuine native white circular focus treatment; prepared for Stage D HUD controls
/// without altering Liquid Glass circular buttons (`AuraNativeCircleButton`) used in detail action bars.
struct AuraNativeMinimalCircleButton<LabelContent: View>: View {
    let accessibilityTitle: String
    var accessibilityHintText: String? = nil
    var isSelected: Bool = false
    let action: () -> Void
    @ViewBuilder var label: () -> LabelContent

    init(
        accessibilityTitle: String,
        accessibilityHintText: String? = nil,
        isSelected: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder label: @escaping () -> LabelContent
    ) {
        self.accessibilityTitle = accessibilityTitle
        self.accessibilityHintText = accessibilityHintText
        self.isSelected = isSelected
        self.action = action
        self.label = label
    }

    var body: some View {
        Button(action: action) {
            label()
                .frame(
                    width: AuraDesignMetrics.minimalCircleLabelSize,
                    height: AuraDesignMetrics.minimalCircleLabelSize
                )
        }
        .buttonStyle(.plain)
        .buttonBorderShape(.circle)
        .controlSize(.small)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityHint(accessibilityHintText ?? "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension AuraNativeMinimalCircleButton where LabelContent == AuraNativeMinimalSymbolIcon {
    init(
        systemImage: String,
        accessibilityTitle: String,
        accessibilityHintText: String? = nil,
        isSelected: Bool = false,
        iconFont: Font = .system(size: 22, weight: .semibold),
        action: @escaping () -> Void
    ) {
        self.accessibilityTitle = accessibilityTitle
        self.accessibilityHintText = accessibilityHintText
        self.isSelected = isSelected
        self.action = action
        self.label = {
            AuraNativeMinimalSymbolIcon(systemImage: systemImage, font: iconFont)
        }
    }
}

/// Genuine native circular `Menu` control (`•••` More Options) for detail action bars (approved A2-1).
struct AuraNativeMoreMenu<MenuContent: View>: View {
    var accessibilityTitle: String = "More Options"
    var prominentHeroSize: Bool = false
    var glassTint: Color? = nil
    @ViewBuilder var menuContent: () -> MenuContent

    var body: some View {
        Group {
            if let glassTint {
                menuControl
                    .buttonStyle(.glassProminent)
                    .tint(glassTint)
            } else {
                menuControl
                    .buttonStyle(.glass)
            }
        }
        .buttonBorderShape(.circle)
        .controlSize(.small)
        .accessibilityLabel(accessibilityTitle)
    }

    private var menuControl: some View {
        let diameter: CGFloat = prominentHeroSize ? 46 : 32
        return Menu {
            menuContent()
        } label: {
            Image(systemName: AuraSymbols.more)
                .font(prominentHeroSize ? .system(size: 22, weight: .semibold) : AuraTypography.actionLabel)
                .frame(width: diameter, height: diameter)
        }
        .menuStyle(.button)
    }
}

/// Inline resume progress track + remaining duration (`[▶ ──●─ 1h 43m]`) without custom colors overriding focus ink.
struct AuraNativePlayProgressLabel: View {
    let remainingTimeText: String
    let progress: Double

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: AuraSymbols.play)
                .font(AuraTypography.actionLabel)

            Capsule(style: .continuous)
                .fill(.secondary.opacity(0.45))
                .frame(width: AuraDesignMetrics.detailProgressTrackWidth, height: AuraDesignMetrics.detailProgressTrackHeight)
                .overlay(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(.primary)
                        .frame(
                            width: max(AuraDesignMetrics.detailProgressTrackWidth * clampedProgress, 6),
                            height: AuraDesignMetrics.detailProgressTrackHeight
                        )
                }

            Text(remainingTimeText)
                .font(AuraTypography.tabularMetric)
                .lineLimit(1)
        }
    }
}

// MARK: - Native Floating Container Surfaces (A3-3b Material & Legacy Stage D Retention)

/// Approved A3-3b custom content container surface using native `.regularMaterial` with accessibility fallbacks
/// for Reduce Transparency and Increased Contrast.
private struct AuraNativeMaterialContainerSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if reduceTransparency || contrast == .increased {
            content
                .background(AuraColorSystem.reducedTransparencySurface, in: shape)
                .overlay(
                    shape.stroke(
                        Color.white.opacity(AuraAccessibility.hairlineOpacity(increasedContrast: contrast == .increased)),
                        lineWidth: 1
                    )
                )
        } else {
            content
                .background(.regularMaterial, in: shape)
        }
    }
}

/// Legacy heavily tinted glass container retained exclusively for protected Stage D player surfaces
/// and Control Laboratory A3-4 baseline comparison until Stage D migration.
private struct AuraNativeGlassContainerSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if reduceTransparency || contrast == .increased {
            content
                .background(AuraColorSystem.reducedTransparencySurface, in: shape)
                .overlay(
                    shape.stroke(
                        Color.white.opacity(AuraAccessibility.hairlineOpacity(increasedContrast: contrast == .increased)),
                        lineWidth: 1
                    )
                )
        } else {
            content
                .glassEffect(.regular.tint(AuraColorSystem.elevatedSurface.opacity(0.76)), in: shape)
        }
    }
}

extension View {
    /// Applies the approved A3-3b native `.regularMaterial` custom content container surface with accessibility fallbacks.
    func auraNativeMaterialContainerSurface(cornerRadius: CGFloat = 16) -> some View {
        modifier(AuraNativeMaterialContainerSurfaceModifier(cornerRadius: cornerRadius))
    }

    /// Legacy tinted Liquid Glass container surface retained for protected Stage D player surfaces and Lab baseline.
    func auraNativeGlassContainerSurface(cornerRadius: CGFloat = 16) -> some View {
        modifier(AuraNativeGlassContainerSurfaceModifier(cornerRadius: cornerRadius))
    }

    /// Applies genuine native Apple TV `.borderless` artwork button styling (zero gray `.card` chrome bezel)
    /// paired with rounded border shape so `.auraNativeArtworkFocusShape` delivers crisp 3D lift, specular
    /// sheen, and elevation drop shadow strictly on the artwork surface.
    func auraNativeParallaxCardStyle(cornerRadius: CGFloat = AuraDesignMetrics.cardCornerRadius) -> some View {
        self
            .buttonStyle(.borderless)
            .buttonBorderShape(.roundedRectangle(radius: cornerRadius))
    }

    /// Targets native tvOS `.borderless` depth, specular highlight, and elevation shadow strictly at a
    /// clipped rounded artwork surface while leaving external captions un-plattered.
    func auraNativeArtworkFocusShape(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .clipShape(shape)
            .contentShape(shape)
            .contentShape(.hoverEffect, shape)
            .hoverEffect(.highlight)
    }

    /// Targets native tvOS `.borderless` depth, specular highlight, and lift strictly at a circular portrait
    /// while leaving actor and character text underneath un-plattered.
    func auraNativeCircularArtworkFocusShape() -> some View {
        let shape = Circle()
        return self
            .clipShape(shape)
            .contentShape(shape)
            .contentShape(.hoverEffect, shape)
            .hoverEffect(.highlight)
    }
}

// MARK: - Shared Monochrome Metadata Line (Neutral Gray SF Symbol Star + Year/Genre)

/// Renders compact single-line metadata with a neutral gray SF Symbol star (`star.fill`),
/// matching both the Home lower-left hero metadata (`Year · Genres · ★ Rating`)
/// and catalog below-card metadata (`Year · ★ Rating · Genre`).
struct AuraMediaMetadataLineView: View {
    enum RatingPlacement {
        case trailing
        case afterYear
    }

    let year: String?
    let rating: Double?
    var ratingScale: AuraRatingScale = .ten
    let genre: String?
    var fallbackText: String? = nil
    var placement: RatingPlacement = .afterYear
    var fontSize: CGFloat = 18
    var starSize: CGFloat? = nil
    var foregroundColor: Color = AuraColorSystem.metadataGray
    var starColor: Color = AuraColorSystem.metadataGray
    var ratingColor: Color? = nil

    @ScaledMetric(relativeTo: .caption) private var scaledTextOffset: CGFloat = 0

    static func accessibleText(
        year: String?,
        rating: Double?,
        ratingScale: AuraRatingScale = .ten,
        genre: String?,
        fallbackText: String? = nil,
        placement: RatingPlacement = .afterYear
    ) -> String {
        let cleanYear = year?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanGenre = genre?.trimmingCharacters(in: .whitespacesAndNewlines)
        let ratingString = rating.flatMap { score -> String? in
            guard score > 0 else { return nil }
            return AuraResolvedRating(value: score, scale: ratingScale).formattedScore
        }

        var parts: [String] = []
        if let cleanYear, !cleanYear.isEmpty {
            parts.append(cleanYear)
        }
        switch placement {
        case .afterYear:
            if let ratingString { parts.append("★ \(ratingString)") }
            if let cleanGenre, !cleanGenre.isEmpty { parts.append(cleanGenre) }
        case .trailing:
            if let cleanGenre, !cleanGenre.isEmpty { parts.append(cleanGenre) }
            if let ratingString { parts.append("★ \(ratingString)") }
        }
        if parts.isEmpty, let fallbackText, !fallbackText.isEmpty {
            return fallbackText
        }
        return parts.joined(separator: " · ")
    }

    private var cleanYear: String? {
        guard let trimmed = year?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private var cleanGenre: String? {
        guard let trimmed = genre?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private var formattedRating: String? {
        guard let rating, rating > 0 else { return nil }
        return AuraResolvedRating(value: rating, scale: ratingScale).formattedScore
    }

    private var effectiveFontSize: CGFloat {
        fontSize + scaledTextOffset * 0.25
    }

    private var resolvedStarSize: CGFloat {
        starSize ?? max(11, effectiveFontSize - 2)
    }

    var body: some View {
        let hasPrimaryTokens = cleanYear != nil || cleanGenre != nil || formattedRating != nil
        if !hasPrimaryTokens {
            if let fallbackText, !fallbackText.isEmpty {
                Text(fallbackText)
                    .font(.system(size: effectiveFontSize, weight: .medium))
                    .foregroundStyle(foregroundColor)
                    .lineLimit(1)
            }
        } else {
            HStack(spacing: 6) {
                if let cleanYear {
                    Text(cleanYear)
                }

                if placement == .afterYear, let formattedRating {
                    if cleanYear != nil {
                        Text("·")
                    }
                    ratingCluster(formattedRating)
                }

                if let cleanGenre {
                    if cleanYear != nil || (placement == .afterYear && formattedRating != nil) {
                        Text("·")
                    }
                    Text(cleanGenre)
                }

                if placement == .trailing, let formattedRating {
                    if cleanYear != nil || cleanGenre != nil {
                        Text("·")
                    }
                    ratingCluster(formattedRating)
                }
            }
            .font(.system(size: effectiveFontSize, weight: .medium))
            .foregroundStyle(foregroundColor)
            .lineLimit(1)
        }
    }

    private func ratingCluster(_ score: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: AuraSymbols.rating)
                .font(.system(size: resolvedStarSize, weight: .semibold))
                .foregroundStyle(starColor)
            Text(score)
                .font(.system(size: effectiveFontSize, weight: .semibold).monospacedDigit())
                .foregroundStyle(ratingColor ?? foregroundColor)
        }
    }
}

// MARK: - Collections Sort Order & Catalog Filter Preferences

enum CollectionsSortOrder: String, CaseIterable, Identifiable {
    case recentlyAdded = "Recently Added"
    case titleAZ = "Title (A–Z)"
    case highestRated = "Highest Rated"

    var id: String { rawValue }
}

@Observable
@MainActor
final class AuraCatalogPreferences {
    static let shared = AuraCatalogPreferences()

    var moviesCategory: MovieCategory = .popular
    var seriesCategory: SeriesCategory = .popular
    var collectionsSortOrder: CollectionsSortOrder = .recentlyAdded

    private init() {}
}

// MARK: - Native Library Refresh Coordinator (Preserves Sidebar Refresh Without Extra Tab Row)

@Observable
@MainActor
final class AuraLibraryRefreshCoordinator {
    static let shared = AuraLibraryRefreshCoordinator()

    var isRefreshing: Bool = false
    var statusMessage: String?
    private(set) var refreshRequestCount: Int = 0

    private init() {}

    func requestRefresh() {
        refreshRequestCount += 1
    }
}

// MARK: - Native Apple TV 3D Parallax Artwork Bridge (UIImageView.adjustsImageWhenAncestorFocused)

enum AuraParallaxCropAlignment: String, Sendable {
    case top
    case center
}

/// Thread-safe bounded cache producing exact-aspect rounded `UIImage` bitmaps for `UIImageView`
/// with `adjustsImageWhenAncestorFocused = true` and `clipsToBounds = false` so tvOS renders
/// unclipped 3D Siri Remote tilt parallax, specular highlight sweep, luminous rim, and deep shadow.
final class AuraParallaxCardImageCache: @unchecked Sendable {
    static let shared = AuraParallaxCardImageCache()

    private let renderedCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 72
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()

    private let placeholderCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 24
        return cache
    }()

    private init() {}

    nonisolated func cacheKey(
        sourceIdentity: String,
        size: CGSize,
        cornerRadius: CGFloat,
        alignment: AuraParallaxCropAlignment,
        displayScale: CGFloat
    ) -> NSString {
        let w = Int(size.width.rounded())
        let h = Int(size.height.rounded())
        let r = Int(cornerRadius.rounded())
        let s = Int(max(displayScale, 1.0).rounded())
        return "\(sourceIdentity)|\(w)x\(h)|r\(r)|\(alignment.rawValue)|@\(s)" as NSString
    }

    nonisolated func cachedImage(for key: NSString) -> UIImage? {
        renderedCache.object(forKey: key)
    }

    nonisolated func renderAndCache(
        source: UIImage,
        cacheKey key: NSString,
        size: CGSize,
        cornerRadius: CGFloat,
        alignment: AuraParallaxCropAlignment,
        displayScale: CGFloat
    ) -> UIImage {
        if let hit = renderedCache.object(forKey: key) {
            return hit
        }

        let scale = max(displayScale, 1.0)
        let pixelW = max(Int((size.width * scale).rounded()), 2)
        let pixelH = max(Int((size.height * scale).rounded()), 2)
        let radiusPx = min(cornerRadius * scale, min(CGFloat(pixelW), CGFloat(pixelH)) * 0.5)

        guard let cgSource = source.cgImage,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: pixelW,
                height: pixelH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              ) else {
            return source
        }

        ctx.interpolationQuality = .high
        let bounds = CGRect(x: 0, y: 0, width: CGFloat(pixelW), height: CGFloat(pixelH))
        let clipPath = CGPath(roundedRect: bounds, cornerWidth: radiusPx, cornerHeight: radiusPx, transform: nil)
        ctx.addPath(clipPath)
        ctx.clip()

        let srcW = CGFloat(cgSource.width)
        let srcH = CGFloat(cgSource.height)
        let fillScale = max(CGFloat(pixelW) / max(srcW, 1), CGFloat(pixelH) / max(srcH, 1))
        let drawW = srcW * fillScale
        let drawH = srcH * fillScale
        let drawX = (CGFloat(pixelW) - drawW) * 0.5
        // Core Graphics origin is bottom-left: y = pixelH - drawH anchors top of artwork to top edge.
        let drawY: CGFloat = (alignment == .top)
            ? (CGFloat(pixelH) - drawH)
            : ((CGFloat(pixelH) - drawH) * 0.5)

        ctx.draw(cgSource, in: CGRect(x: drawX, y: drawY, width: drawW, height: drawH))

        guard let outCG = ctx.makeImage() else {
            return source
        }
        let result = UIImage(cgImage: outCG, scale: scale, orientation: .up)
        let cost = pixelW * pixelH * 4
        renderedCache.setObject(result, forKey: key, cost: cost)
        return result
    }

    @MainActor
    func placeholderImage(
        size: CGSize,
        cornerRadius: CGFloat,
        iconName: String,
        displayScale: CGFloat
    ) -> UIImage {
        let scale = max(displayScale, 1.0)
        let key = "ph|\(Int(size.width.rounded()))x\(Int(size.height.rounded()))|r\(Int(cornerRadius.rounded()))|\(iconName)|@\(Int(scale.rounded()))" as NSString
        if let hit = placeholderCache.object(forKey: key) {
            return hit
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let image = renderer.image { ctx in
            let rect = CGRect(origin: .zero, size: size)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: cornerRadius)
            path.addClip()

            UIColor(red: 26.0 / 255.0, green: 26.0 / 255.0, blue: 29.0 / 255.0, alpha: 1.0).setFill()
            ctx.fill(rect)

            let symbolConfig = UIImage.SymbolConfiguration(pointSize: 34, weight: .regular)
            if let symbol = UIImage(systemName: iconName, withConfiguration: symbolConfig)?
                .withTintColor(UIColor.white.withAlphaComponent(0.22), renderingMode: .alwaysOriginal) {
                let symSize = symbol.size
                let origin = CGPoint(
                    x: (size.width - symSize.width) * 0.5,
                    y: (size.height - symSize.height) * 0.5
                )
                symbol.draw(at: origin)
            }
        }
        placeholderCache.setObject(image, forKey: key)
        return image
    }
}

/// Reusable tvOS native 3D parallax artwork card view backed by `UIImageView(adjustsImageWhenAncestorFocused = true)`
/// connected directly to `AuraImageCache`. Supports optional SwiftUI overlays hosted inside `imageView.overlayContentView`
/// so inset progress bars, titles, and watched indicators lift and tilt in 3D lockstep with the artwork.
struct AuraParallaxArtworkView<Overlay: View>: View {
    let candidateURLs: [URL]
    let role: AuraArtworkRole
    let cardSize: CGSize
    var cornerRadius: CGFloat = AuraDesignMetrics.cardCornerRadius
    var cropAlignment: AuraParallaxCropAlignment = .top
    var placeholderIcon: String = "film"
    var hasOverlay: Bool = true
    @ViewBuilder let overlay: () -> Overlay

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revisionStore = AuraArtworkRevisionStore.shared
    @State private var renderedImage: UIImage?
    @State private var renderedKey: String?

    init(
        candidateURLs: [URL],
        role: AuraArtworkRole,
        cardSize: CGSize,
        cornerRadius: CGFloat = AuraDesignMetrics.cardCornerRadius,
        cropAlignment: AuraParallaxCropAlignment = .top,
        placeholderIcon: String = "film",
        hasOverlay: Bool = true,
        @ViewBuilder overlay: @escaping () -> Overlay
    ) {
        self.candidateURLs = candidateURLs
        self.role = role
        self.cardSize = cardSize
        self.cornerRadius = cornerRadius
        self.cropAlignment = cropAlignment
        self.placeholderIcon = placeholderIcon
        self.hasOverlay = hasOverlay
        self.overlay = overlay
    }

    private func buildRequest(for candidate: URL) -> AuraArtworkRequest {
        let effectiveRev = revisionStore.effectiveRevisionToken(
            for: candidate.absoluteString,
            explicit: nil
        )
        return AuraArtworkRequest.make(
            url: candidate,
            role: role,
            logicalSize: cardSize,
            displayScale: displayScale,
            cropMode: .none,
            revisionToken: effectiveRev
        )
    }

    private var requestKey: String {
        guard !candidateURLs.isEmpty else { return "empty" }
        let part = candidateURLs.map { buildRequest(for: $0).memoryCacheKey }.joined(separator: ",")
        return "\(part)|\(Int(cardSize.width.rounded()))x\(Int(cardSize.height.rounded()))|r\(Int(cornerRadius.rounded()))|\(cropAlignment.rawValue)"
    }

    private var synchronousWarmImage: UIImage? {
        if let renderedImage, renderedKey == requestKey {
            return renderedImage
        }
        for candidate in candidateURLs {
            let req = buildRequest(for: candidate)
            let renderCacheKey = AuraParallaxCardImageCache.shared.cacheKey(
                sourceIdentity: req.memoryCacheKey,
                size: cardSize,
                cornerRadius: cornerRadius,
                alignment: cropAlignment,
                displayScale: displayScale
            )
            if let hit = AuraParallaxCardImageCache.shared.cachedImage(for: renderCacheKey) {
                return hit
            }
        }
        return nil
    }

    var body: some View {
        let resolvedImage: UIImage = synchronousWarmImage
            ?? AuraParallaxCardImageCache.shared.placeholderImage(
                size: cardSize,
                cornerRadius: cornerRadius,
                iconName: placeholderIcon,
                displayScale: displayScale
            )
        let isPlaceholder = (synchronousWarmImage == nil)

        AuraNativeParallaxUIImageView(
            image: resolvedImage,
            isPlaceholder: isPlaceholder,
            cardSize: cardSize,
            cornerRadius: cornerRadius,
            reduceMotion: reduceMotion,
            hasOverlay: hasOverlay,
            overlay: overlay()
        )
        .frame(width: cardSize.width, height: cardSize.height)
        .task(id: requestKey) {
            AuraImageCache.shared.updateDisplayScale(displayScale)
            let currentKey = requestKey
            let candidates = candidateURLs
            guard !candidates.isEmpty else {
                renderedImage = nil
                renderedKey = currentKey
                return
            }

            let targetSize = cardSize
            let targetRadius = cornerRadius
            let targetAlignment = cropAlignment
            let scale = displayScale

            let resolved = await AuraImageLoadResolver.resolveOrderedWithProvisional(
                candidates: candidates,
                warmLookup: { candidate in
                    let req = buildRequest(for: candidate)
                    return AuraImageCache.shared.cachedUIImage(for: req, markPresentationAccess: true)
                },
                asyncLoader: { candidate in
                    let req = buildRequest(for: candidate)
                    return await AuraImageCache.shared.loadUIImage(for: req, isPrefetch: false)
                },
                onProvisional: { provisionalURL, _, provisionalImage in
                    guard requestKey == currentKey else { return }
                    let req = buildRequest(for: provisionalURL)
                    let renderKey = AuraParallaxCardImageCache.shared.cacheKey(
                        sourceIdentity: req.memoryCacheKey,
                        size: targetSize,
                        cornerRadius: targetRadius,
                        alignment: targetAlignment,
                        displayScale: scale
                    )
                    if let cached = AuraParallaxCardImageCache.shared.cachedImage(for: renderKey) {
                        renderedImage = cached
                        renderedKey = currentKey
                    } else {
                        let rounded = AuraParallaxCardImageCache.shared.renderAndCache(
                            source: provisionalImage,
                            cacheKey: renderKey,
                            size: targetSize,
                            cornerRadius: targetRadius,
                            alignment: targetAlignment,
                            displayScale: scale
                        )
                        renderedImage = rounded
                        renderedKey = currentKey
                    }
                }
            )

            guard !Task.isCancelled, requestKey == currentKey else { return }
            if let resolved {
                let req = buildRequest(for: resolved.url)
                let renderKey = AuraParallaxCardImageCache.shared.cacheKey(
                    sourceIdentity: req.memoryCacheKey,
                    size: targetSize,
                    cornerRadius: targetRadius,
                    alignment: targetAlignment,
                    displayScale: scale
                )
                let rounded: UIImage
                if let cached = AuraParallaxCardImageCache.shared.cachedImage(for: renderKey) {
                    rounded = cached
                } else {
                    rounded = await Task.detached(priority: .userInitiated) {
                        AuraParallaxCardImageCache.shared.renderAndCache(
                            source: resolved.image,
                            cacheKey: renderKey,
                            size: targetSize,
                            cornerRadius: targetRadius,
                            alignment: targetAlignment,
                            displayScale: scale
                        )
                    }.value
                }
                guard !Task.isCancelled, requestKey == currentKey else { return }
                renderedImage = rounded
                renderedKey = currentKey
            } else {
                renderedImage = nil
                renderedKey = currentKey
            }
        }
    }
}

extension AuraParallaxArtworkView where Overlay == EmptyView {
    init(
        candidateURLs: [URL],
        role: AuraArtworkRole,
        cardSize: CGSize,
        cornerRadius: CGFloat = AuraDesignMetrics.cardCornerRadius,
        cropAlignment: AuraParallaxCropAlignment = .top,
        placeholderIcon: String = "film"
    ) {
        self.candidateURLs = candidateURLs
        self.role = role
        self.cardSize = cardSize
        self.cornerRadius = cornerRadius
        self.cropAlignment = cropAlignment
        self.placeholderIcon = placeholderIcon
        self.hasOverlay = false
        self.overlay = { EmptyView() }
    }
}

private final class AuraParallaxContainerView: UIView {
    let imageView = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = false
        isUserInteractionEnabled = false

        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.backgroundColor = .clear
        imageView.contentMode = .scaleToFill
        imageView.clipsToBounds = false
        imageView.adjustsImageWhenAncestorFocused = true
        imageView.isUserInteractionEnabled = false
        addSubview(imageView)

        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private struct AuraNativeParallaxUIImageView<Overlay: View>: UIViewRepresentable {
    let image: UIImage
    let isPlaceholder: Bool
    let cardSize: CGSize
    let cornerRadius: CGFloat
    let reduceMotion: Bool
    let hasOverlay: Bool
    let overlay: Overlay

    final class Coordinator {
        var lastImageID: ObjectIdentifier?
        var wasPlaceholder: Bool = true
        var overlayHostingController: UIHostingController<Overlay>?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> AuraParallaxContainerView {
        let container = AuraParallaxContainerView(frame: CGRect(origin: .zero, size: cardSize))
        container.imageView.image = image
        context.coordinator.lastImageID = ObjectIdentifier(image)
        context.coordinator.wasPlaceholder = isPlaceholder

        if hasOverlay {
            attachOverlay(to: container, coordinator: context.coordinator)
        }

        return container
    }

    private func attachOverlay(to container: AuraParallaxContainerView, coordinator: Coordinator) {
        let hosting = UIHostingController(rootView: overlay)
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        hosting.view.backgroundColor = .clear
        hosting.view.isUserInteractionEnabled = false
        hosting.view.layer.cornerRadius = cornerRadius
        hosting.view.layer.cornerCurve = .continuous
        hosting.view.layer.masksToBounds = true

        let hostOverlay = container.imageView.overlayContentView
        hostOverlay.clipsToBounds = false
        hostOverlay.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.leadingAnchor.constraint(equalTo: hostOverlay.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: hostOverlay.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: hostOverlay.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: hostOverlay.bottomAnchor)
        ])
        coordinator.overlayHostingController = hosting
    }

    func updateUIView(_ container: AuraParallaxContainerView, context: Context) {
        let currentID = ObjectIdentifier(image)
        if context.coordinator.lastImageID != currentID {
            context.coordinator.lastImageID = currentID
            context.coordinator.wasPlaceholder = isPlaceholder
            container.imageView.image = image
        }

        if hasOverlay {
            if let hosting = context.coordinator.overlayHostingController {
                hosting.rootView = overlay
                if hosting.view.layer.cornerRadius != cornerRadius {
                    hosting.view.layer.cornerRadius = cornerRadius
                }
            } else {
                attachOverlay(to: container, coordinator: context.coordinator)
            }
        } else if let hosting = context.coordinator.overlayHostingController {
            hosting.view.removeFromSuperview()
            context.coordinator.overlayHostingController = nil
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: AuraParallaxContainerView, context: Context) -> CGSize? {
        cardSize
    }
}

// MARK: - Native UIKit UIVisualEffectView System Blur Bridge (60fps tvOS Backdrop Blur)

/// Reusable `UIViewRepresentable` wrapping tvOS `UIVisualEffectView` for hardware-accelerated
/// 60fps system blur in sidebars, popovers, overlays, and modal sheets with automatic
/// `accessibilityReduceTransparency` fallback.
struct AuraNativeBlurView: View {
    var style: UIBlurEffect.Style = .dark
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if reduceTransparency {
            AuraColorSystem.reducedTransparencySurface
        } else {
            AuraNativeVisualEffectRepresentable(style: style)
        }
    }
}

private struct AuraNativeVisualEffectRepresentable: UIViewRepresentable {
    let style: UIBlurEffect.Style

    func makeUIView(context: Context) -> UIVisualEffectView {
        let view = UIVisualEffectView(effect: UIBlurEffect(style: style))
        view.isUserInteractionEnabled = false
        view.clipsToBounds = true
        return view
    }

    func updateUIView(_ uiView: UIVisualEffectView, context: Context) {
        uiView.effect = UIBlurEffect(style: style)
    }
}
