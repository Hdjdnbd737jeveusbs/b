import SwiftUI

// MARK: - Badge Style

enum BadgeStyle {
    case outlined
    case filled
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
        case .outlined, .darkPill:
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
        case .darkPill:
            Color.black.opacity(0.84)
        }
    }

    private var borderColor: Color {
        switch style {
        case .outlined:
            return Color.auraBadgeBorder
        case .filled, .darkPill:
            return .clear
        }
    }

    private var borderWidth: CGFloat {
        switch style {
        case .outlined: return 0.9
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

/// Renders technical capability badges ONLY when explicitly verified by active stream/player metadata.
/// Detail screens default to empty (`[]`) so unverified 4K/Dolby Vision/audio claims are never fabricated.
struct TechnicalMetadataBadgeStrip: View {
    var badges: [String] = []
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
                        .foregroundStyle(AuraColorSystem.metadataGray)
                    Text(String(format: "%.1f", rating))
                        .font(.system(size: 18, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.88))
                }
                .padding(.leading, 4)
            }
        }
    }
}

// MARK: - tvOS Long-Press Gesture Bridge (Starts Playback vs Stream Picker)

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
