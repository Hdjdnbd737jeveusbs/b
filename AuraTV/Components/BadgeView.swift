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
    var style: BadgeStyle = .outlined
    var fontSize: CGFloat = 13

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: style == .filled ? .heavy : .bold))
            .tracking(0.2)
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, style == .filled ? 6.5 : 7)
            .padding(.vertical, 2.5)
            .background(backgroundView)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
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
            Color.black.opacity(0.32)
        case .translucent, .glass:
            Color.white.opacity(0.14)
        case .darkPill:
            Color.black.opacity(0.84)
        }
    }

    private var borderColor: Color {
        switch style {
        case .outlined:
            return Color.auraBadgeBorder
        case .translucent, .glass:
            return Color.auraGlassBorder
        case .filled, .darkPill:
            return .clear
        }
    }

    private var borderWidth: CGFloat {
        switch style {
        case .outlined: return 0.9
        case .translucent, .glass: return 0.8
        case .filled, .darkPill: return 0
        }
    }
}

// MARK: - Dolby Vision Badge View (Slim Apple TV+ Baseline)

struct DolbyVisionBadgeView: View {
    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: 1.5) {
                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 4,
                    topTrailingRadius: 4
                )
                .fill(Color.white.opacity(0.94))
                .frame(width: 6.5, height: 13)

                UnevenRoundedRectangle(
                    topLeadingRadius: 4,
                    bottomLeadingRadius: 4,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 0
                )
                .fill(Color.white.opacity(0.94))
                .frame(width: 6.5, height: 13)
            }

            VStack(alignment: .leading, spacing: -1.5) {
                Text("Dolby")
                    .font(.system(size: 11.5, weight: .bold))
                Text("VISION")
                    .font(.system(size: 6.5, weight: .bold))
                    .tracking(0.6)
            }
            .foregroundStyle(Color.white.opacity(0.94))
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 1)
    }
}

// MARK: - Shared Apple TV+ Technical Metadata Badge Strip

struct TechnicalMetadataBadgeStrip: View {
    var badges: [String] = ["4K", "DOLBY_VISION", "5.1", "CC", "SDH", "AR"]
    var rating: Double? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            ForEach(badges, id: \.self) { badge in
                switch badge {
                case "4K":
                    BadgeView(text: "4K", style: .filled, fontSize: 13)
                case "DOLBY_VISION":
                    DolbyVisionBadgeView()
                default:
                    BadgeView(text: badge, style: .outlined, fontSize: 13)
                }
            }

            if let rating, rating > 0 {
                HStack(spacing: 5) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.76))
                    Text(String(format: "%.1f", rating))
                        .font(.system(size: 18, weight: .semibold).monospacedDigit())
                        .contentTransition(.numericText())
                        .foregroundStyle(Color.white.opacity(0.92))
                }
                .padding(.leading, 4)
            }
        }
    }
}

// MARK: - Isolated Detail Action Buttons (72pt Scale + Locked 60fps Leaf @FocusState)

struct DetailPlayPillButton: View {
    let title: String
    var progress: Double? = nil
    var onLongPress: (() -> Void)? = nil
    let action: () -> Void

    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var suppressTapUntil: CFAbsoluteTime = 0

    var body: some View {
        Button {
            guard CFAbsoluteTimeGetCurrent() >= suppressTapUntil else { return }
            action()
        } label: {
            AuraFocusAdaptiveForeground { focusedLabel in
                HStack(spacing: 12) {
                    Image(systemName: "play.fill")
                        .font(.headline.weight(.bold))
                        .symbolEffect(.bounce, value: reduceMotion ? false : isFocused)

                    if let progress, progress > 0 && progress < 0.90 {
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(focusedLabel ? Color.black.opacity(0.22) : Color.white.opacity(0.24))
                                .frame(width: 48, height: 5)
                            Capsule()
                                .fill(focusedLabel ? Color.black.opacity(0.90) : Color.white.opacity(0.92))
                                .frame(width: max(8, 48 * min(max(progress, 0), 1)), height: 5)
                        }
                    }

                    Text(title)
                        .font(.headline.weight(.semibold))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 36)
            .frame(height: 66)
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
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .tint(Color.auraDarkGlassTint)
        .onPlayPauseCommand {
            action()
        }
    }
}

struct TvOSPlayLongPressBridge: UIViewRepresentable {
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

    var body: some View {
        Button(action: action) {
            AuraFocusAdaptiveForeground { _ in
                HStack(spacing: 10) {
                    Image(systemName: systemName)
                        .font(.headline.weight(.semibold))
                    Text(title)
                        .font(.headline.weight(.semibold))
                }
            }
            .padding(.horizontal, 26)
            .frame(height: 66)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .tint(Color.auraDarkGlassTint)
    }
}

struct DetailCircleGlassButton: View {
    let systemName: String
    var accessibilityLabel: String? = nil
    var isActive: Bool = false
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var resolvedAccessibilityLabel: String {
        if let accessibilityLabel, !accessibilityLabel.isEmpty {
            return accessibilityLabel
        }
        switch systemName {
        case "checkmark", "checkmark.circle", "checkmark.circle.fill":
            return isActive ? "Watched" : "Mark as Watched"
        case "paintpalette":
            return "Change Artwork"
        case "ellipsis":
            return "More Options"
        default:
            return systemName
        }
    }

    var body: some View {
        Button(action: action) {
            AuraFocusAdaptiveForeground { _ in
                Image(systemName: systemName)
                    .font(.title3.weight(.semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: reduceMotion ? false : isActive)
            }
            .frame(width: 66, height: 66)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .tint(isActive ? Color.auraActiveDarkGlassTint : Color.auraDarkGlassTint)
        .accessibilityLabel(resolvedAccessibilityLabel)
    }
}
