import SwiftUI
import Observation

// MARK: - Smart Navigation, Focus & Scroll Memory (Zero Re-render During Scrolling)

struct AuraContextNavigationTarget: Identifiable, Hashable {
    let id = UUID()
    let tmdbId: Int
    let mediaType: String // "movie" or "series"
    let autoPlay: Bool
    var forcePicker: Bool = false
    var title: String? = nil
    var posterPath: String? = nil
    var backdropPath: String? = nil
    var seasonNumber: Int? = nil
    var episodeNumber: Int? = nil
    var episodeTitle: String? = nil
    var episodeStillPath: String? = nil
    var resumeTime: Double = 0
}

@Observable
@MainActor
final class AuraNavigationMemory {
    static let shared = AuraNavigationMemory()

    /// Incremented ONLY when a tab should restore focus/scroll (e.g., closing sidebar or returning from detail).
    var restoreTickByTab: [String: Int] = [:]

    /// Incremented ONLY when Home should smoothly scroll back to top on Menu/Back press.
    var homeScrollToTopTick: Int = 0

    /// Reactive detail stack depth so overlays (like ContentView's top-left pill) hide cleanly inside Detail screens.
    var detailStackDepth: Int = 0

    /// Auto-hides the floating top navigation bar when scrolled down into catalog rows, reveals smoothly on return to top.
    var isTopNavHidden: Bool = false

    /// Root-level destination pushed from Hold-OK quick action menus anywhere in the app.
    var pendingContextNavigation: AuraContextNavigationTarget?
    var pendingContextTabKey: String?

    /// Root-level destination pushed from Addon catalog quick action menus when TMDB resolution falls back.
    var pendingAddonNavigation: StremioMetaPreview?
    var pendingAddonTabKey: String?

    /// Trigger a context-menu navigation scoped cleanly to the specified or currently active tab.
    func triggerContextNavigation(_ target: AuraContextNavigationTarget, tabKey: String? = nil) {
        pendingContextTabKey = tabKey ?? activeTabKey
        pendingContextNavigation = target
    }

    func triggerAddonNavigation(_ item: StremioMetaPreview, tabKey: String? = nil) {
        pendingAddonTabKey = tabKey ?? activeTabKey
        pendingAddonNavigation = item
    }

    /// Incremented when returning inside a detail view or switching back cleanly.
    @ObservationIgnored var activeTabKey: String = "Home"
    @ObservationIgnored private var lastFocusedItemByTab: [String: String] = [:]
    @ObservationIgnored private var lastScrollItemByTab: [String: String] = [:]
    @ObservationIgnored private var isHomeScrolledPastHero: Bool = false
    @ObservationIgnored private var detailDismissStack: [(id: UUID, dismiss: () -> Void)] = []

    private init() {}

    func restoreTick(for tabKey: String) -> Int {
        restoreTickByTab[tabKey] ?? 0
    }

    /// Writes focused item IDs into non-reactive storage so leaf card focus moves NEVER re-evaluate parent grids.
    func recordFocus(tab tabKey: String, itemId: String, scrollId: String? = nil) {
        lastFocusedItemByTab[tabKey] = itemId
        if let scrollId {
            lastScrollItemByTab[tabKey] = scrollId
        } else {
            lastScrollItemByTab[tabKey] = itemId
        }
    }

    func lastFocusedId(for tabKey: String) -> String? {
        lastFocusedItemByTab[tabKey]
    }

    func lastScrollId(for tabKey: String) -> String? {
        lastScrollItemByTab[tabKey] ?? lastFocusedItemByTab[tabKey]
    }

    func requestRestoreFocus(for tabKey: String) {
        restoreTickByTab[tabKey, default: 0] += 1
    }

    func setHomeScrolledPastHero(_ scrolled: Bool) {
        isHomeScrolledPastHero = scrolled
        if isTopNavHidden != scrolled {
            isTopNavHidden = scrolled
        }
    }

    func setTopNavHidden(_ hidden: Bool) {
        if isTopNavHidden != hidden {
            isTopNavHidden = hidden
        }
    }

    func homeScrolledPastHero() -> Bool {
        isHomeScrolledPastHero
    }

    func requestHomeScrollToTop() {
        homeScrollToTopTick += 1
    }

    func pushDetail(id: UUID, dismiss: @escaping () -> Void) {
        detailDismissStack.removeAll { $0.id == id }
        detailDismissStack.append((id: id, dismiss: dismiss))
        detailStackDepth = detailDismissStack.count
    }

    func popDetail(id: UUID) {
        let wasActive = !detailDismissStack.isEmpty
        detailDismissStack.removeAll { $0.id == id }
        detailStackDepth = detailDismissStack.count
        if wasActive && detailDismissStack.isEmpty {
            let tab = activeTabKey
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 50_000_000)
                guard AuraNavigationMemory.shared.detailDismissStack.isEmpty else { return }
                AuraNavigationMemory.shared.requestRestoreFocus(for: tab)
            }
        }
    }

    var hasActiveDetail: Bool {
        !detailDismissStack.isEmpty
    }

    @discardableResult
    func dismissTopDetail() -> Bool {
        guard let top = detailDismissStack.last else { return false }
        top.dismiss()
        return true
    }
}

// MARK: - Custom Platter-Free tvOS Button Style

/// Opts out of UIKit's default tvOS white focus platter so custom cards,
/// hero banners, and pills render strictly with their own focus borders/scales.
struct AuraButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.88 : 1.0)
    }
}

/// Lightweight platter-free player button style (.plain equivalent: zero card parallax, drop shadows, or blur).
struct PlayerPlainButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.85 : 1.0)
    }
}

// MARK: - tvOS Focus Helpers

extension View {
    /// Applies a crisp white tvOS focus border and responsive GPU spring scale lift.
    func focusableCard(cornerRadius: CGFloat = 14) -> some View {
        self.modifier(FocusableCardModifier(cornerRadius: cornerRadius))
    }

    /// Applies a dark native tvOS translucent glass card surface with hairline border.
    func glassMaterial(cornerRadius: CGFloat = 16) -> some View {
        self.modifier(GlassMaterialModifier(cornerRadius: cornerRadius))
    }

    /// Applies native tvOS Liquid Glass on tvOS 26+ (or dark translucent material on tvOS 18-25), respecting accessibility contrast/transparency.
    func auraDarkGlass(cornerRadius: CGFloat = 16, usesRegularMaterial: Bool = false) -> some View {
        self.modifier(
            AuraLiquidGlassModifier(
                shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                usesRegularMaterial: usesRegularMaterial,
                interactive: false
            )
        )
    }

    func auraLiquidGlass<S: Shape>(
        in shape: S,
        usesRegularMaterial: Bool = false,
        interactive: Bool = false
    ) -> some View {
        self.modifier(
            AuraLiquidGlassModifier(
                shape: shape,
                usesRegularMaterial: usesRegularMaterial,
                interactive: interactive
            )
        )
    }

    /// Applies tvOS 26+ soft blurred scroll edge fade cleanly without clipping overlays.
    @ViewBuilder
    func auraSoftScrollEdge(_ edges: Edge.Set = .all) -> some View {
        if #available(tvOS 26.0, *) {
            self.scrollEdgeEffectStyle(.soft, for: edges)
        } else {
            self
        }
    }

    /// Applies native tvOS 3D parallax tilt, specular sheen, soft drop shadow, and subtle color-matched glow ONLY while focused.
    func auraCardFocusPolish(
        isFocused: Bool,
        cornerRadius: CGFloat = 14,
        glowColor: Color = Color(red: 236 / 255, green: 236 / 255, blue: 238 / 255)
    ) -> some View {
        self.modifier(AuraCardFocusPolishModifier(
            isFocused: isFocused,
            cornerRadius: cornerRadius,
            glowColor: glowColor
        ))
    }

    /// Kept as pass-through: native TabView(.sidebarAdaptable) handles left-edge sidebar slide-in automatically.
    func auraLeftEdgeSidebarTrigger(_ enabled: Bool = true) -> some View {
        self
    }
}

// MARK: - Detail Pop Environment Key

private struct AuraIsInsideDetailKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var auraIsInsideDetail: Bool {
        get { self[AuraIsInsideDetailKey.self] }
        set { self[AuraIsInsideDetailKey.self] = newValue }
    }
}

// MARK: - FocusableCardModifier

private struct FocusableCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(
                        isFocused ? AuraFocusStyle.cardStrokeColor : AuraFocusStyle.unfocusedStrokeColor,
                        lineWidth: isFocused ? AuraFocusStyle.cardFocusedLineWidth : 1
                    )
            )
            .scaleEffect(isFocused && !reduceMotion ? AuraFocusStyle.cardScale : 1.0)
            .animation(AuraMotion.adaptive(AuraFocusStyle.spring, reduceMotion: reduceMotion), value: isFocused)
    }
}

// MARK: - Native 3D Parallax, Sheen, Drop Shadow & Color-Matched Glow (Accessibility-Aware)

private struct AuraCardFocusPolishModifier: ViewModifier {
    let isFocused: Bool
    let cornerRadius: CGFloat
    let glowColor: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .overlay(
                Group {
                    if isFocused && contrast == .increased {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(Color.white, lineWidth: 2.5)
                            .allowsHitTesting(false)
                    } else if isFocused {
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.18), location: 0.0),
                                .init(color: Color.white.opacity(0.04), location: 0.34),
                                .init(color: .clear, location: 0.62)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        .allowsHitTesting(false)
                    }
                }
            )
            .rotation3DEffect(
                .degrees((isFocused && !reduceMotion) ? 1.4 : 0),
                axis: (x: 0.25, y: -1.0, z: 0),
                perspective: 0.55
            )
            .shadow(
                color: isFocused ? (glowColor == .clear ? Color.white.opacity(0.10) : glowColor.opacity(0.22)) : .clear,
                radius: isFocused ? 18 : 0,
                x: 0,
                y: isFocused ? 5 : 0
            )
            .shadow(
                color: isFocused ? Color.black.opacity(0.62) : .clear,
                radius: isFocused ? 20 : 0,
                x: 0,
                y: isFocused ? 11 : 0
            )
            .scaleEffect((isFocused && !reduceMotion) ? AuraFocusStyle.cardScale : 1.0)
            .animation(AuraMotion.adaptive(AuraMotion.quickSpring, reduceMotion: reduceMotion), value: isFocused)
    }
}

// MARK: - Native tvOS 26+ Liquid Glass / Dark Material Fallback

private struct AuraLiquidGlassModifier<GlassShape: Shape>: ViewModifier {
    let shape: GlassShape
    var usesRegularMaterial: Bool = false
    var interactive: Bool = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            content
                .background(shape.fill(Color(white: 0.11)))
                .overlay(
                    shape.stroke(Color.white.opacity(contrast == .increased ? 0.36 : 0.18), lineWidth: 1)
                )
        } else if #available(tvOS 26.0, *) {
            let glassStyle: Glass = interactive
                ? .regular.tint(Color.auraDarkGlassTint).interactive()
                : .regular.tint(Color.auraDarkGlassTint)
            content
                .glassEffect(glassStyle, in: shape)
                .overlay(
                    shape.stroke(Color.auraGlassBorder.opacity(0.65), lineWidth: 0.8)
                )
        } else {
            content
                .background {
                    shape
                        .fill(usesRegularMaterial ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(.ultraThinMaterial))
                        .environment(\.colorScheme, .dark)
                        .overlay(shape.fill(Color.auraDarkGlassTint))
                }
                .overlay(
                    shape.stroke(Color.auraGlassBorder, lineWidth: 1)
                )
        }
    }
}
