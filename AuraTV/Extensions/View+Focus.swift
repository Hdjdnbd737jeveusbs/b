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
    @ObservationIgnored private var pendingRestoreTargetByTab: [String: (itemId: String, expiresAt: CFAbsoluteTime)] = [:]
    @ObservationIgnored private var isHomeScrolledPastHero: Bool = false
    @ObservationIgnored private var detailDismissStack: [(id: UUID, dismiss: () -> Void)] = []

    private init() {}

    func restoreTick(for tabKey: String) -> Int {
        restoreTickByTab[tabKey] ?? 0
    }

    /// Writes focused item IDs into non-reactive storage so leaf card focus moves NEVER re-evaluate parent grids.
    func recordFocus(tab tabKey: String, itemId: String, scrollId: String? = nil) {
        if let pending = pendingRestoreTargetByTab[tabKey],
           pending.expiresAt >= CFAbsoluteTimeGetCurrent() {
            if pending.itemId == itemId {
                pendingRestoreTargetByTab[tabKey] = nil
            } else {
                // Ignore transient default focus events while an off-screen cell is restoring focus.
                return
            }
        }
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
        if let targetId = lastFocusedItemByTab[tabKey] {
            pendingRestoreTargetByTab[tabKey] = (itemId: targetId, expiresAt: CFAbsoluteTimeGetCurrent() + 1.2)
        }
        restoreTickByTab[tabKey, default: 0] += 1
    }

    func shouldClaimPendingRestoreFocus(tab tabKey: String, itemId: String) -> Bool {
        guard let pending = pendingRestoreTargetByTab[tabKey],
              pending.expiresAt >= CFAbsoluteTimeGetCurrent() else {
            return false
        }
        return pending.itemId == itemId
    }

    func markRestoreFocusClaimed(tab tabKey: String, itemId: String) {
        if pendingRestoreTargetByTab[tabKey]?.itemId == itemId {
            pendingRestoreTargetByTab[tabKey] = nil
        }
    }

    func clearPendingRestoreFocus(tab tabKey: String) {
        pendingRestoreTargetByTab[tabKey] = nil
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

// MARK: - tvOS Focus & Glass Helpers

extension View {
    /// Applies a dark native tvOS translucent glass card surface with hairline border.
    func glassMaterial(cornerRadius: CGFloat = 16) -> some View {
        self.auraDarkGlass(cornerRadius: cornerRadius)
    }

    /// Applies native tvOS Liquid Glass, respecting accessibility contrast and transparency settings.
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

    /// Applies tvOS soft blurred scroll edge fade cleanly without clipping overlays.
    func auraSoftScrollEdge(_ edges: Edge.Set = .all) -> some View {
        self.scrollEdgeEffectStyle(.soft, for: edges)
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

// MARK: - Native tvOS Liquid Glass (Accessibility-Aware)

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
        } else {
            let glassStyle: Glass = interactive
                ? .regular.tint(Color.auraDarkGlassTint).interactive()
                : .regular.tint(Color.auraDarkGlassTint)
            content
                .glassEffect(glassStyle, in: shape)
        }
    }
}

/// Adapts foreground content inside native tvOS `.glass` buttons so labels stay dark on white focus pills
/// and crisp white at rest over deep smoked translucent glass.
struct AuraFocusAdaptiveForeground<Content: View>: View {
    @Environment(\.isFocused) private var isFocused
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        content(isFocused)
            .foregroundStyle(isFocused ? Color.black : Color.white)
    }
}

/// Deep glossy translucent black pill/circle button style that turns pure white with dark text on focus.
struct AuraDarkGlassButtonStyle<GlassShape: InsettableShape>: ButtonStyle {
    let shape: GlassShape
    var isActive: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, shape: shape, isActive: isActive)
    }

    private struct BodyView: View {
        let configuration: Configuration
        let shape: GlassShape
        let isActive: Bool

        @Environment(\.isFocused) private var isFocused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .foregroundStyle(isFocused ? Color.black : Color.white)
                .background {
                    if isFocused {
                        shape.fill(Color.white)
                    } else {
                        ZStack {
                            shape.fill(.ultraThinMaterial)
                            shape.fill(isActive ? Color(white: 0.14).opacity(0.84) : Color.black.opacity(0.76))
                        }
                    }
                }
                .overlay {
                    if !isFocused {
                        shape.strokeBorder(Color.white.opacity(isActive ? 0.24 : 0.14), lineWidth: 0.8)
                    }
                }
                .clipShape(shape)
                .scaleEffect(configuration.isPressed ? 0.97 : (isFocused ? 1.05 : 1.0))
                .shadow(color: isFocused ? Color.black.opacity(0.42) : .clear, radius: 14, y: 6)
                .animation(AuraMotion.adaptive(AuraMotion.quickSpring, reduceMotion: reduceMotion), value: isFocused)
                .animation(AuraMotion.adaptive(AuraMotion.quickSpring, reduceMotion: reduceMotion), value: configuration.isPressed)
        }
    }
}
