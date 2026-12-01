import SwiftUI

// MARK: - Badge Style

enum BadgeStyle {
    case outlined
    case filled
    case translucent
    case glass
    case darkPill
}

// MARK: - Badge View

struct BadgeView: View {
    let text: String
    var style: BadgeStyle = .glass
    var fontSize: CGFloat = 16

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: style == .filled ? .heavy : .semibold))
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(backgroundView)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(borderColor, lineWidth: borderWidth)
            )
    }

    private var foregroundColor: Color {
        switch style {
        case .filled:
            return .black
        case .outlined, .translucent, .glass, .darkPill:
            return .white.opacity(0.92)
        }
    }

    @ViewBuilder
    private var backgroundView: some View {
        switch style {
        case .filled:
            Color.white.opacity(0.92)
        case .outlined:
            Color.white.opacity(0.06)
        case .translucent:
            Color.white.opacity(0.18)
        case .glass:
            ZStack {
                Color.white.opacity(0.12)
                LinearGradient(
                    colors: [Color.white.opacity(0.10), .clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        case .darkPill:
            Color.black.opacity(0.8)
        }
    }

    private var borderColor: Color {
        switch style {
        case .outlined:
            return Color.white.opacity(0.45)
        case .glass:
            return Color.white.opacity(0.24)
        case .filled, .translucent, .darkPill:
            return .clear
        }
    }

    private var borderWidth: CGFloat {
        (style == .outlined || style == .glass) ? 1 : 0
    }
}

/// Unified translucent Glass Badge row for home hero and detail technical capabilities.
struct UnifiedGlassTechBadgesRow: View {
    var badges: [String] = ["4K", "HDR10+", "Atmos"]
    var fontSize: CGFloat = 15

    var body: some View {
        HStack(spacing: 8) {
            ForEach(badges, id: \.self) { label in
                BadgeView(text: label, style: .glass, fontSize: fontSize)
            }
        }
    }
}

// MARK: - Dolby Vision Badge View (~25% Larger Reference Scale)

struct DolbyVisionBadgeView: View {
    var body: some View {
        HStack(spacing: 5) {
            HStack(spacing: 2) {
                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 4.5,
                    topTrailingRadius: 4.5
                )
                .fill(Color.white.opacity(0.92))
                .frame(width: 7.5, height: 15)

                UnevenRoundedRectangle(
                    topLeadingRadius: 4.5,
                    bottomLeadingRadius: 4.5,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 0
                )
                .fill(Color.white.opacity(0.92))
                .frame(width: 7.5, height: 15)
            }

            VStack(alignment: .leading, spacing: -1) {
                Text("Dolby")
                    .font(.system(size: 13.5, weight: .bold))
                Text("VISION")
                    .font(.system(size: 7.5, weight: .bold))
                    .tracking(0.8)
            }
            .foregroundStyle(.white.opacity(0.92))
        }
        .padding(.horizontal, 5)
    }
}

// MARK: - Isolated Detail Action Buttons (72pt Scale + Locked 60fps Leaf @FocusState)

struct DetailPlayPillButton: View {
    let title: String
    var progress: Double? = nil
    var onLongPress: (() -> Void)? = nil
    let action: () -> Void

    @Environment(\.isFocused) private var isFocused
    @State private var suppressTapUntil: CFAbsoluteTime = 0

    var body: some View {
        Button {
            guard CFAbsoluteTimeGetCurrent() >= suppressTapUntil else { return }
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "play.fill")
                    .font(.system(size: 24, weight: .bold))

                if let progress, progress > 0 && progress < 0.90 {
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.black.opacity(0.22))
                            .frame(width: 48, height: 5)
                        Capsule()
                            .fill(Color.black.opacity(0.88))
                            .frame(width: max(8, 48 * min(max(progress, 0), 1)), height: 5)
                    }
                }

                Text(title)
                    .font(.system(size: 26, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 38)
            .frame(height: 72)
            .background(Color.white)
            .foregroundStyle(.black)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(isFocused ? Color.white : .clear, lineWidth: 3.5)
                    .padding(-4)
            )
            .shadow(color: isFocused ? Color.white.opacity(0.32) : .clear, radius: isFocused ? 18 : 0, y: 6)
            .scaleEffect(isFocused ? 1.06 : 1.0)
            .animation(AuraFocusStyle.spring, value: isFocused)
            .background(
                Group {
                    if let onLongPress {
                        TvOSPlayLongPressBridge(isEnabled: isFocused) {
                            suppressTapUntil = CFAbsoluteTimeGetCurrent() + 1.1
                            onLongPress()
                        }
                    }
                }
            )
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
        .onPlayPauseCommand {
            action()
        }
    }
}

private struct TvOSPlayLongPressBridge: UIViewRepresentable {
    let isEnabled: Bool
    let onLongPress: () -> Void

    func makeUIView(context: Context) -> BridgeView {
        let view = BridgeView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: BridgeView, context: Context) {
        context.coordinator.isEnabled = isEnabled
        context.coordinator.onLongPress = onLongPress
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isEnabled: isEnabled, onLongPress: onLongPress)
    }

    final class BridgeView: UIView {
        weak var coordinator: Coordinator?
        private weak var attachedHost: UIView?

        override var canBecomeFocused: Bool { false }

        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            if superview == nil {
                coordinator?.detach(from: attachedHost)
                attachedHost = nil
            } else {
                coordinator?.attach(to: superview, previousHost: attachedHost)
                attachedHost = superview
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isEnabled: Bool
        var onLongPress: () -> Void
        private var recognizer: UILongPressGestureRecognizer?

        init(isEnabled: Bool, onLongPress: @escaping () -> Void) {
            self.isEnabled = isEnabled
            self.onLongPress = onLongPress
        }

        func detach(from host: UIView?) {
            if let recognizer, let host {
                host.removeGestureRecognizer(recognizer)
            }
            recognizer = nil
        }

        func attach(to host: UIView?, previousHost: UIView?) {
            detach(from: previousHost)
            guard let host else { return }
            let lp = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            lp.allowedPressTypes = [
                NSNumber(value: UIPress.PressType.select.rawValue),
                NSNumber(value: UIPress.PressType.playPause.rawValue)
            ]
            lp.minimumPressDuration = 0.55
            lp.cancelsTouchesInView = false
            lp.delegate = self
            host.addGestureRecognizer(lp)
            recognizer = lp
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            isEnabled
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            if recognizer.state == .began {
                onLongPress()
            }
        }
    }
}

struct DetailSecondaryPillButton: View {
    let title: String
    let systemName: String
    let action: () -> Void

    @Environment(\.isFocused) private var isFocused

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemName)
                    .font(.system(size: 22, weight: .semibold))
                Text(title)
                    .font(.system(size: 24, weight: .semibold))
            }
            .padding(.horizontal, 28)
            .frame(height: 72)
            .background(isFocused ? Color.white : Color.auraCardSurface)
            .foregroundStyle(isFocused ? .black : .white)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(Color.white.opacity(isFocused ? 1.0 : 0.14), lineWidth: isFocused ? 2 : 1)
            )
            .scaleEffect(isFocused ? 1.06 : 1.0)
            .animation(AuraFocusStyle.spring, value: isFocused)
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
    }
}

struct DetailCircleGlassButton: View {
    let systemName: String
    var isActive: Bool = false
    let action: () -> Void

    @Environment(\.isFocused) private var isFocused

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 24, weight: .semibold))
                .frame(width: 72, height: 72)
                .background(isFocused ? Color.white : (isActive ? Color.white.opacity(0.24) : Color.auraCardSurface))
                .foregroundStyle(isFocused ? Color.black : Color.white)
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .stroke(Color.white.opacity(isFocused ? 1.0 : 0.14), lineWidth: isFocused ? 2 : 1)
                )
                .scaleEffect(isFocused ? 1.07 : 1.0)
                .animation(AuraFocusStyle.spring, value: isFocused)
        }
        .buttonStyle(AuraButtonStyle())
        .focusEffectDisabled()
    }
}
