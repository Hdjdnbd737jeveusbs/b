import SwiftUI
import UIKit
import GameController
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

    /// Root-level destination pushed from Hold-OK quick action menus anywhere in the app.
    var pendingContextNavigation: AuraContextNavigationTarget?
    var pendingContextTabKey: String?

    /// Root-level destination pushed from Addon catalog quick action menus when TMDB resolution falls back.
    var pendingAddonNavigation: StremioMetaPreview?
    var pendingAddonTabKey: String?

    /// Reactive indicator used by the floating sidebar overlay so pushed detail views hide the root pill.
    var hasActiveDetail: Bool = false

    /// Reactive indicator set by SettingsView whenever a nested settings form is pushed onto its stack.
    var hasActiveNestedSettings: Bool = false

    /// Incremented when returning inside a detail view or switching back cleanly.
    @ObservationIgnored var activeTabKey: String = "Home"
    @ObservationIgnored private var lastFocusedItemByTab: [String: String] = [:]
    @ObservationIgnored private var lastScrollItemByTab: [String: String] = [:]
    @ObservationIgnored private var detailDismissStack: [(id: UUID, dismiss: () -> Void)] = []
    @ObservationIgnored private var pendingRestoreTask: Task<Void, Never>?
    @ObservationIgnored private(set) var lastFocusMoveTime: CFAbsoluteTime = 0
    @ObservationIgnored private(set) var focusMoveGeneration: UInt64 = 0
    @ObservationIgnored private var focusObserverToken: NSObjectProtocol?

    private init() {
        focusObserverToken = NotificationCenter.default.addObserver(
            forName: UIFocusSystem.didUpdateNotification,
            object: nil,
            queue: .main
        ) { notification in
            let context = notification.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext
            let prev = context?.previouslyFocusedItem as AnyObject?
            let next = context?.nextFocusedItem as AnyObject?
            guard prev !== next else { return }
            MainActor.assumeIsolated {
                AuraNavigationMemory.shared.noteRealFocusMovement()
            }
        }
    }

    func noteRealFocusMovement() {
        lastFocusMoveTime = CFAbsoluteTimeGetCurrent()
        focusMoveGeneration &+= 1
    }

    @ObservationIgnored private var pendingInitialTargetByTab: [String: String] = [:]
    @ObservationIgnored private var pendingTargetExpiryTaskByTab: [String: Task<Void, Never>] = [:]

    func restoreTick(for tabKey: String) -> Int {
        restoreTickByTab[tabKey] ?? 0
    }

    /// Sets a guarded focus target and triggers restore so transient default focus (such as Home Hero) yields cleanly.
    func requestProgrammaticFocus(tab tabKey: String, itemId: String, scrollId: String? = nil) {
        pendingTargetExpiryTaskByTab[tabKey]?.cancel()
        pendingInitialTargetByTab[tabKey] = itemId
        recordFocus(tab: tabKey, itemId: itemId, scrollId: scrollId, force: true)
        requestRestoreFocus(for: tabKey)
        pendingTargetExpiryTaskByTab[tabKey] = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            AuraNavigationMemory.shared.clearPendingFocusTarget(for: tabKey, expectedItemId: itemId)
        }
    }

    /// Guards transient default focus when returning to a tab without immediately stealing focus from an open sidebar.
    func prepareTabReturnFocusGuard(tab tabKey: String) {
        guard let remembered = lastFocusedItemByTab[tabKey],
              !(tabKey == "Home" && remembered == "home_hero") else {
            return
        }
        pendingTargetExpiryTaskByTab[tabKey]?.cancel()
        pendingInitialTargetByTab[tabKey] = remembered
        pendingTargetExpiryTaskByTab[tabKey] = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            AuraNavigationMemory.shared.clearPendingFocusTarget(for: tabKey, expectedItemId: remembered)
        }
    }

    func pendingFocusTarget(for tabKey: String) -> String? {
        pendingInitialTargetByTab[tabKey]
    }

    func shouldYieldInitialFocus(tab tabKey: String, currentItemId: String) -> Bool {
        guard let pending = pendingInitialTargetByTab[tabKey] else { return false }
        return pending != currentItemId
    }

    func clearPendingFocusTarget(for tabKey: String, expectedItemId: String? = nil) {
        guard let current = pendingInitialTargetByTab[tabKey] else { return }
        if expectedItemId == nil || expectedItemId == current {
            pendingInitialTargetByTab.removeValue(forKey: tabKey)
            pendingTargetExpiryTaskByTab[tabKey]?.cancel()
            pendingTargetExpiryTaskByTab.removeValue(forKey: tabKey)
        }
    }

    /// Writes focused item IDs into non-reactive storage so leaf card focus moves NEVER re-evaluate parent grids.
    func recordFocus(tab tabKey: String, itemId: String, scrollId: String? = nil, force: Bool = false) {
        if !force, let pending = pendingInitialTargetByTab[tabKey], pending != itemId {
            return
        }
        if !force, pendingInitialTargetByTab[tabKey] == itemId {
            pendingInitialTargetByTab.removeValue(forKey: tabKey)
            pendingTargetExpiryTaskByTab[tabKey]?.cancel()
            pendingTargetExpiryTaskByTab.removeValue(forKey: tabKey)
        }
        if lastFocusedItemByTab[tabKey] != itemId {
            noteRealFocusMovement()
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
        restoreTickByTab[tabKey, default: 0] += 1
    }

    /// Prevents orphaned focus targets when a focused Watchlist or Continue Watching item is removed.
    @discardableResult
    func reconcileFocusedItem(tab tabKey: String, prefix: String, validIds: [String]) -> Bool {
        guard let current = lastFocusedItemByTab[tabKey], current.hasPrefix(prefix), !validIds.contains(current) else {
            return false
        }
        if let fallback = validIds.first {
            recordFocus(tab: tabKey, itemId: fallback)
            return true
        }
        lastFocusedItemByTab.removeValue(forKey: tabKey)
        if let scroll = lastScrollItemByTab[tabKey], scroll.hasPrefix(prefix) {
            lastScrollItemByTab.removeValue(forKey: tabKey)
        }
        return false
    }

    func pushDetail(id: UUID, dismiss: @escaping () -> Void) {
        detailDismissStack.removeAll { $0.id == id }
        detailDismissStack.append((id: id, dismiss: dismiss))
        if !hasActiveDetail {
            hasActiveDetail = true
        }
    }

    func popDetail(id: UUID) {
        let wasActive = !detailDismissStack.isEmpty
        detailDismissStack.removeAll { $0.id == id }
        if detailDismissStack.isEmpty && hasActiveDetail {
            hasActiveDetail = false
        }
        if wasActive && detailDismissStack.isEmpty {
            let tab = activeTabKey
            let expectedTarget = lastFocusedItemByTab[tab]
            if let expectedTarget {
                pendingInitialTargetByTab[tab] = expectedTarget
            }
            pendingRestoreTask?.cancel()
            pendingRestoreTask = Task { @MainActor in
                await Task.yield()
                guard !Task.isCancelled, AuraNavigationMemory.shared.detailDismissStack.isEmpty else { return }
                AuraNavigationMemory.shared.requestRestoreFocus(for: tab)
                await Task.yield()
                if !Task.isCancelled, let expectedTarget {
                    AuraNavigationMemory.shared.clearPendingFocusTarget(for: tab, expectedItemId: expectedTarget)
                }
            }
        }
    }
}

// MARK: - Obsidian Sidebar Trigger Environment

enum AuraSidebarExpandTrigger: Sendable {
    case moveLeft
    case menu
}

private struct AuraExpandSidebarActionKey: EnvironmentKey {
    static let defaultValue: ((AuraSidebarExpandTrigger) -> Void)? = nil
}

extension EnvironmentValues {
    var auraExpandSidebarAction: ((AuraSidebarExpandTrigger) -> Void)? {
        get { self[AuraExpandSidebarActionKey.self] }
        set { self[AuraExpandSidebarActionKey.self] = newValue }
    }
}

extension View {
    /// Attaches root-level Siri Remote triggers (Left at leading edge or Menu at stack root) to expand the Obsidian Sidebar
    /// without intercepting NavigationStack pop gestures on pushed detail or nested settings views.
    func auraSidebarRootTriggers(onExpand: @escaping (AuraSidebarExpandTrigger) -> Void) -> some View {
        self
            .onMoveCommand { direction in
                if direction == .left {
                    onExpand(.moveLeft)
                }
            }
            .onExitCommand {
                onExpand(.menu)
            }
    }
}

// MARK: - Native UIKit UIFocusGuide Bridge (Deterministic Directional Focus Routing)

/// Lightweight reusable `UIFocusGuide` wrapper enabling deterministic Siri Remote directional
/// focus routing across SwiftUI layout boundaries (e.g. Sidebar trailing exit & Hero-to-Shelf seam)
/// without `Task.sleep` hacks or stealing passive focus.
struct AuraFocusGuideBridge: UIViewRepresentable {
    let isEnabled: Bool
    let onFocusRedirect: () -> Void

    @MainActor
    final class Coordinator {
        var onFocusRedirect: () -> Void
        init(onFocusRedirect: @escaping () -> Void) {
            self.onFocusRedirect = onFocusRedirect
        }
    }

    final class RedirectProxyView: UIView {
        var isGuideEnabled: Bool = true
        var onFocusEntered: (() -> Void)?

        override var canBecomeFocused: Bool { isGuideEnabled }

        override func didUpdateFocus(
            in context: UIFocusUpdateContext,
            with coordinator: UIFocusAnimationCoordinator
        ) {
            super.didUpdateFocus(in: context, with: coordinator)
            if context.nextFocusedView === self && isGuideEnabled {
                onFocusEntered?()
            }
        }
    }

    final class GuideHostView: UIView {
        let focusGuide = UIFocusGuide()
        let proxyView = RedirectProxyView()

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isUserInteractionEnabled = false

            proxyView.backgroundColor = .clear
            proxyView.translatesAutoresizingMaskIntoConstraints = false
            addSubview(proxyView)
            addLayoutGuide(focusGuide)

            NSLayoutConstraint.activate([
                proxyView.widthAnchor.constraint(equalToConstant: 2),
                proxyView.heightAnchor.constraint(equalToConstant: 2),
                proxyView.centerXAnchor.constraint(equalTo: centerXAnchor),
                proxyView.centerYAnchor.constraint(equalTo: centerYAnchor),
                focusGuide.leadingAnchor.constraint(equalTo: leadingAnchor),
                focusGuide.trailingAnchor.constraint(equalTo: trailingAnchor),
                focusGuide.topAnchor.constraint(equalTo: topAnchor),
                focusGuide.bottomAnchor.constraint(equalTo: bottomAnchor)
            ])
            focusGuide.preferredFocusEnvironments = [proxyView]
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onFocusRedirect: onFocusRedirect)
    }

    func makeUIView(context: Context) -> GuideHostView {
        let host = GuideHostView()
        host.focusGuide.isEnabled = isEnabled
        host.proxyView.isGuideEnabled = isEnabled
        host.proxyView.onFocusEntered = { [weak coord = context.coordinator] in
            coord?.onFocusRedirect()
        }
        return host
    }

    func updateUIView(_ uiView: GuideHostView, context: Context) {
        context.coordinator.onFocusRedirect = onFocusRedirect
        uiView.focusGuide.isEnabled = isEnabled
        uiView.proxyView.isGuideEnabled = isEnabled
        uiView.focusGuide.preferredFocusEnvironments = isEnabled ? [uiView.proxyView] : []
    }
}

// MARK: - Direct Siri Remote Input Bridge (UIPress + GCMicroGamepad)

/// Zero-latency passive `GCMicroGamepad` observer for Apple TV Siri Remote hardware buttons
/// (Play/Pause and Menu) without conflicting with SwiftUI focus movement or playback engines.
@MainActor
final class AuraMicroGamepadRemoteObserver {
    private var connectToken: NSObjectProtocol?
    private var disconnectToken: NSObjectProtocol?
    private var attachedControllers: [ObjectIdentifier: GCController] = [:]
    private var isActive: Bool = false
    private var lastPlayPauseTime: CFAbsoluteTime = 0
    private var onPlayPause: (() -> Void)?
    private var onMenu: (() -> Void)?

    func configure(
        isActive: Bool,
        onPlayPause: (() -> Void)?,
        onMenu: (() -> Void)?
    ) {
        self.isActive = isActive
        self.onPlayPause = onPlayPause
        self.onMenu = onMenu

        if isActive {
            startObservingIfNeeded()
            for controller in GCController.controllers() {
                attach(to: controller)
            }
        } else {
            detachAll()
        }
    }

    func stop() {
        isActive = false
        detachAll()
        if let connectToken {
            NotificationCenter.default.removeObserver(connectToken)
            self.connectToken = nil
        }
        if let disconnectToken {
            NotificationCenter.default.removeObserver(disconnectToken)
            self.disconnectToken = nil
        }
    }

    private func startObservingIfNeeded() {
        if connectToken == nil {
            connectToken = NotificationCenter.default.addObserver(
                forName: .GCControllerDidConnect,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let controller = notification.object as? GCController else { return }
                MainActor.assumeIsolated {
                    self?.attach(to: controller)
                }
            }
        }
        if disconnectToken == nil {
            disconnectToken = NotificationCenter.default.addObserver(
                forName: .GCControllerDidDisconnect,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let controller = notification.object as? GCController else { return }
                MainActor.assumeIsolated {
                    self?.detach(from: controller)
                }
            }
        }
    }

    private func attach(to controller: GCController) {
        guard isActive, let micro = controller.microGamepad else { return }
        let key = ObjectIdentifier(controller)
        guard attachedControllers[key] == nil else { return }
        attachedControllers[key] = controller

        if onPlayPause != nil {
            micro.buttonX.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                Task { @MainActor [weak self] in
                    guard let self, self.isActive else { return }
                    let now = CFAbsoluteTimeGetCurrent()
                    guard now - self.lastPlayPauseTime > 0.22 else { return }
                    self.lastPlayPauseTime = now
                    self.onPlayPause?()
                }
            }
        }

        if onMenu != nil {
            micro.buttonMenu.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                Task { @MainActor [weak self] in
                    guard let self, self.isActive else { return }
                    self.onMenu?()
                }
            }
        }
    }

    private func detach(from controller: GCController) {
        let key = ObjectIdentifier(controller)
        guard attachedControllers.removeValue(forKey: key) != nil else { return }
        controller.microGamepad?.buttonX.pressedChangedHandler = nil
        controller.microGamepad?.buttonMenu.pressedChangedHandler = nil
    }

    private func detachAll() {
        for controller in attachedControllers.values {
            controller.microGamepad?.buttonX.pressedChangedHandler = nil
            controller.microGamepad?.buttonMenu.pressedChangedHandler = nil
        }
        attachedControllers.removeAll()
    }
}

private struct AuraDirectSiriRemoteModifier: ViewModifier {
    let isActive: Bool
    let onPlayPause: (() -> Void)?
    let onMenu: (() -> Void)?

    @State private var observer = AuraMicroGamepadRemoteObserver()

    func body(content: Content) -> some View {
        content
            .onAppear {
                observer.configure(isActive: isActive, onPlayPause: onPlayPause, onMenu: onMenu)
            }
            .onChange(of: isActive) { _, active in
                observer.configure(isActive: active, onPlayPause: onPlayPause, onMenu: onMenu)
            }
            .onDisappear {
                observer.stop()
            }
    }
}

extension View {
    func auraDirectSiriRemoteBridge(
        isActive: Bool,
        onPlayPause: (() -> Void)? = nil,
        onMenu: (() -> Void)? = nil
    ) -> some View {
        modifier(AuraDirectSiriRemoteModifier(isActive: isActive, onPlayPause: onPlayPause, onMenu: onMenu))
    }
}
