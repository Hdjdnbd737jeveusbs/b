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

    /// A single label tint for supporting copy on production browsing surfaces.
    static let supportingLabel = Color(uiColor: UIColor { traits in
        let label = UIColor.label.resolvedColor(with: traits)
        return traits.accessibilityContrast == .high ? label : label.withAlphaComponent(0.82)
    })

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

    /// Keep compact tvOS baselines while scaling in the consuming view's environment.
    struct ScaledFont: ViewModifier {
        @ScaledMetric private var size: CGFloat
        private let weight: Font.Weight

        init(_ points: CGFloat, _ weight: Font.Weight, relativeTo style: Font.TextStyle) {
            _size = ScaledMetric(wrappedValue: points, relativeTo: style)
            self.weight = weight
        }

        func body(content: Content) -> some View {
            content.font(.system(size: size, weight: weight))
        }
    }

    static var shelfHeading: ScaledFont { .init(26, .bold, relativeTo: .title3) }
    static var artworkTitle: ScaledFont { .init(20, .semibold, relativeTo: .callout) }
    static let artworkMetadataSize: CGFloat = 16
    static var artworkMetadata: ScaledFont { .init(artworkMetadataSize, .medium, relativeTo: .caption) }
    static var detailSynopsis: ScaledFont { .init(24, .medium, relativeTo: .body) }
    static var compactBody: ScaledFont { .init(19, .regular, relativeTo: .body) }
    static var listSynopsis: ScaledFont { .init(artworkMetadataSize, .regular, relativeTo: .caption) }
    static var statusLabel: ScaledFont { .init(20, .medium, relativeTo: .callout) }
    static var summaryMetadata: ScaledFont { .init(detailMetadataSize, .medium, relativeTo: .callout) }
    static let detailMetadataSize: CGFloat = 23
    static let spotlightMetadataSize: CGFloat = 20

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
    static let detailActionSpacing: CGFloat = 24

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
    static let detailShelfCardSize = homeShelfCardSize
    /// At the standard 1920pt viewport, five 336pt images plus four gaps
    /// fit between the two 80pt margins; native focus can lift past that margin.
    static let detailShelfCardSpacing: CGFloat = 20

    /// Shared Detail screen vertical top content offset & section rhythm aligning Movie and Series heroes.
    static let detailHeroTopInset: CGFloat = 148
    // A minimum only: long localized metadata or synopses can expand the hero.
    static let detailHeroMinHeightFraction: CGFloat = 0.57
    static let detailHeroActionTopPadding: CGFloat = 92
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

    /// Reserve one edge of the artwork plus a small gap before the next label or tile.
    /// This is a layout allowance only. tvOS owns the actual lift, including Reduce Motion.
    static func artworkClearance(_ extent: CGFloat) -> CGFloat {
        max(10, (extent * 0.05).rounded(.up) + 4)
    }

    static let artworkMetadataSpacing: CGFloat = 4

    /// Leave room below native artwork lift without changing tile or cast geometry.
    static func artworkTitleSpacing(_ height: CGFloat) -> CGFloat {
        artworkClearance(height) + 10
    }

    /// Featured 16:9 Continue Watching card geometry aligned with Home shelves.
    static let continueWatchingCardSize = CGSize(width: 336, height: 189)

    /// Shared 4-column catalog grid layout constants (Movies, Series, Collections).
    static let catalogGridColumns: Int = 4
    static let catalogGridSpacing: CGFloat = 32
    static let catalogRowVerticalSpacing: CGFloat = 32
    static let catalogShelfRowSpacing: CGFloat = 20
    static let catalogHeroHeaderHeight: CGFloat = 740
    // Keep part of the hero outside the focus-driven scrolling viewport.
    static let catalogGridViewportTopInset: CGFloat = 206
    static let catalogGridTopOffset: CGFloat = 556
    static let catalogListTopOffset: CGFloat = 442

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
    var useWideDetailIcon: Bool = false
    var glassTint: Color? = nil
    var onLongPress: (() -> Void)? = nil
    let action: () -> Void

    @Environment(\.isFocused) private var isFocused
    @State private var suppressTapUntil: CFAbsoluteTime = 0

    var body: some View {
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
        .buttonStyle(glassStyle)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .accessibilityLabel(title)
        .accessibilityHint("Starts playback. Press and hold to choose another stream.")
        .onPlayPauseCommand {
            action()
        }
    }

    private var glassStyle: GlassButtonStyle {
        if let glassTint { return .glass(.regular.tint(glassTint)) }
        return .glass
    }

    @ViewBuilder
    private var labelContent: some View {
        if let progress, progress > 0 && progress < 0.90 {
            AuraNativePlayProgressLabel(remainingTimeText: title, progress: progress)
                .padding(.horizontal, 14)
                .frame(minHeight: 32)
        } else if iconOnly {
            Image(systemName: AuraSymbols.play)
                .font(AuraTypography.actionLabel)
                .imageScale(.large)
                .frame(
                    minWidth: useWideDetailIcon ? 160 : AuraDesignMetrics.detailPlayIconCapsuleMinWidth,
                    minHeight: useWideDetailIcon ? 46 : 36
                )
        } else {
            HStack(spacing: 10) {
                Image(systemName: AuraSymbols.play)
                    .font(AuraTypography.actionLabel)
                Text(title)
                    .font(AuraTypography.actionLabel)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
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
    var glassTint: Color? = nil
    let action: () -> Void

    var body: some View {
        Group {
            if prominent {
                Button(action: action) {
                    iconLabel
                }
                .buttonStyle(.glassProminent)
            } else {
                Button(action: action) {
                    iconLabel
                }
                .buttonStyle(glassStyle)
            }
        }
        .buttonBorderShape(.circle)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityHint(accessibilityHintText ?? "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var glassStyle: GlassButtonStyle {
        if let glassTint { return .glass(.regular.tint(glassTint)) }
        return .glass
    }

    private var iconLabel: some View {
        Image(systemName: systemImage)
            .font(AuraTypography.actionLabel)
            .frame(width: 32, height: 32)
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
    @ViewBuilder var menuContent: () -> MenuContent

    var body: some View {
        Menu {
            menuContent()
        } label: {
            Image(systemName: AuraSymbols.more)
                .font(AuraTypography.actionLabel)
                .frame(width: 32, height: 32)
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.small)
        .accessibilityLabel(accessibilityTitle)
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

    func auraShelfArtwork(size: CGSize) -> some View {
        frame(width: size.width, height: size.height)
            .auraNativeArtworkFocusShape(cornerRadius: AuraDesignMetrics.cardCornerRadius)
    }

    /// Targets native tvOS `.borderless` depth, specular highlight, and lift strictly at a clipped artwork box
    /// while leaving labels underneath un-plattered.
    func auraNativeArtworkFocusShape(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .clipShape(shape)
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

/// Labels stay outside the lifted artwork and inherit the card's accessibility grouping.
struct AuraArtworkLabels<Metadata: View>: View {
    let title: String
    let width: CGFloat
    var titleFont: AuraTypography.ScaledFont = AuraTypography.artworkTitle
    @ViewBuilder let metadata: () -> Metadata

    var body: some View {
        VStack(alignment: .leading, spacing: AuraDesignMetrics.artworkMetadataSpacing) {
            Text(title)
                .modifier(titleFont)
                .foregroundStyle(.primary)
                .lineLimit(1)

            metadata()
        }
        .frame(width: width, alignment: .leading)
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
    let genre: String?
    var fallbackText: String? = nil
    var placement: RatingPlacement = .afterYear
    var fontSize: CGFloat = AuraTypography.artworkMetadataSize
    var starSize: CGFloat? = nil
    var foregroundColor: Color = AuraColorSystem.metadataGray
    var starColor: Color = AuraColorSystem.metadataGray
    var ratingColor: Color? = nil

    @ScaledMetric(relativeTo: .caption) private var metadataScale: CGFloat = 1

    static func accessibleText(
        year: String?,
        rating: Double?,
        genre: String?,
        fallbackText: String? = nil,
        placement: RatingPlacement = .afterYear
    ) -> String {
        let cleanYear = year?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanGenre = genre?.trimmingCharacters(in: .whitespacesAndNewlines)
        let ratingString = rating.flatMap { $0 > 0 ? String(format: "%.1f", $0) : nil }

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
        return String(format: "%.1f", rating)
    }

    private var effectiveFontSize: CGFloat {
        fontSize * metadataScale
    }

    private var resolvedStarSize: CGFloat {
        (starSize ?? max(11, fontSize * 0.8)) * metadataScale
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
