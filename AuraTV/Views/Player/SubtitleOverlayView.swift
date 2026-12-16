import SwiftUI
import CoreGraphics
import Observation

// Frames live in the full playback viewport. Preference reduction removes a
// frame as its view disappears; no stale panel is retained between menus.
struct PlayerCaptionObstructions: Equatable, Sendable {
    var timeline: CGRect?
    var panel: CGRect?
}

struct PlayerCaptionObstructionsKey: PreferenceKey {
    static let defaultValue = PlayerCaptionObstructions()

    static func reduce(value: inout PlayerCaptionObstructions, nextValue: () -> PlayerCaptionObstructions) {
        let next = nextValue()
        if let timeline = next.timeline { value.timeline = value.timeline?.union(timeline) ?? timeline }
        if let panel = next.panel { value.panel = panel }
    }
}

@MainActor
@Observable
final class PlayerCaptionGeometry {
    var obstructions = PlayerCaptionObstructions()
}

extension View {
    func reportPlayerCaptionObstruction(isTimeline: Bool = false) -> some View {
        background {
            GeometryReader { geometry in
                let bounds = geometry.frame(in: .named(PlayerCaptionPlacement.coordinateSpace))
                Color.clear.preference(
                    key: PlayerCaptionObstructionsKey.self,
                    value: isTimeline
                        ? PlayerCaptionObstructions(timeline: bounds)
                        : PlayerCaptionObstructions(panel: bounds)
                )
            }
        }
    }
}

enum PlayerCaptionPlacement {
    static let coordinateSpace = "player-caption-viewport"
    static let contentEdge: CGFloat = 80
    static let gap: CGFloat = 18

    static func bottomPadding(
        preserving fallback: CGFloat, viewport: CGRect, timeline: CGRect?
    ) -> CGFloat {
        guard let timeline, timeline.width > 0, timeline.height > 0,
              timeline.intersects(viewport) else { return fallback }
        return max(fallback, viewport.maxY - timeline.minY + gap)
    }

    /// Restrict the lane only when the centered caption needs room.
    static func horizontalLane(viewport: CGRect, panel: CGRect?, caption: CGRect) -> ClosedRange<CGFloat> {
        let inset = min(contentEdge, max(0, (viewport.width - 1) / 2))
        let low = viewport.minX + inset
        let high = viewport.maxX - inset
        guard let panel, panel.width > 0, panel.height > 0, panel.intersects(viewport),
              caption.intersects(panel.insetBy(dx: -gap, dy: -gap)) else {
            return low...high
        }
        return low...max(low + 1, min(high, panel.minX - gap))
    }

    static func centerX(viewport: CGRect, lane: ClosedRange<CGFloat>, contentWidth: CGFloat) -> CGFloat {
        let half = min(max(0, contentWidth), lane.upperBound - lane.lowerBound) / 2
        return min(max(viewport.midX, lane.lowerBound + half), lane.upperBound - half)
    }
}

private struct PlayerCaptionLayout: Layout {
    var preservedBottomPadding: CGFloat
    var obstructions: PlayerCaptionObstructions

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let caption = subviews.first else { return }
        // Layout bounds may start at a local offset; reported frames start in the shared viewport.
        let viewport = CGRect(origin: .zero, size: bounds.size)
        let bottom = PlayerCaptionPlacement.bottomPadding(
            preserving: preservedBottomPadding, viewport: viewport, timeline: obstructions.timeline
        )
        let defaultLane = PlayerCaptionPlacement.horizontalLane(viewport: viewport, panel: nil, caption: .zero)
        let regularProposal = ProposedViewSize(width: defaultLane.upperBound - defaultLane.lowerBound, height: nil)
        let naturalSize = caption.sizeThatFits(regularProposal)
        let centeredCaption = CGRect(x: viewport.midX - naturalSize.width / 2,
                                    y: viewport.maxY - bottom - naturalSize.height,
                                    width: naturalSize.width, height: naturalSize.height)
        let lane = PlayerCaptionPlacement.horizontalLane(viewport: viewport, panel: obstructions.panel, caption: centeredCaption)
        let captionProposal = ProposedViewSize(width: lane.upperBound - lane.lowerBound, height: nil)
        let width = lane == defaultLane ? naturalSize.width : caption.sizeThatFits(captionProposal).width
        let center = PlayerCaptionPlacement.centerX(viewport: viewport, lane: lane, contentWidth: width)
        caption.place(at: CGPoint(x: bounds.minX + center, y: bounds.maxY - bottom),
                      anchor: .bottom, proposal: captionProposal)
    }
}

// MARK: - Subtitle Overlay View (Positioned Cleanly Above Scrubber Bar)

struct SubtitleOverlayView: View, Equatable {
    let currentCue: AuraSubtitleCue?
    var bitmapCue: CGImage? = nil
    let style: SubtitleStyle
    let fixRTL: Bool
    let fixReversedPunctuation: Bool
    var isHUDVisible: Bool = false
    var suppressPlainText: Bool = false
    var obstructions = PlayerCaptionObstructions()

    static func == (lhs: SubtitleOverlayView, rhs: SubtitleOverlayView) -> Bool {
        let bitmapEqual: Bool
        switch (lhs.bitmapCue, rhs.bitmapCue) {
        case (nil, nil): bitmapEqual = true
        case let (a?, b?): bitmapEqual = a === b
        default: bitmapEqual = false
        }
        return lhs.currentCue == rhs.currentCue
            && bitmapEqual
            && lhs.style == rhs.style
            && lhs.fixRTL == rhs.fixRTL
            && lhs.fixReversedPunctuation == rhs.fixReversedPunctuation
            && lhs.isHUDVisible == rhs.isHUDVisible
            && lhs.suppressPlainText == rhs.suppressPlainText
            && lhs.obstructions == rhs.obstructions
    }

    static let overlayHorizontalAlignment: Alignment = .center
    static let textHorizontalAlignment: TextAlignment = .center

    static func resolvedBottomPadding(baseOffset: Double, isHUDVisible: Bool) -> CGFloat {
        isHUDVisible ? max(CGFloat(baseOffset), 140) : CGFloat(baseOffset)
    }

    private func shadowColor(hasBackground: Bool) -> Color {
        guard !hasBackground else { return .clear }
        switch style.edgeStyle {
        case .dropShadow: return .black.opacity(0.92)
        case .outline: return .black.opacity(0.98)
        case .none: return .clear
        }
    }

    private var shadowRadius: CGFloat {
        switch style.edgeStyle {
        case .dropShadow: return 1.5
        case .outline: return 2.6
        case .none: return 0
        }
    }

    private var shadowYOffset: CGFloat {
        switch style.edgeStyle {
        case .dropShadow: return 1.0
        case .outline: return 0.5
        case .none: return 0
        }
    }

    var body: some View {
        let bottomClearance = Self.resolvedBottomPadding(
            baseOffset: style.bottomOffset,
            isHUDVisible: isHUDVisible
        )
        let hasBackground = style.backgroundOpacity > 0.01

        PlayerCaptionLayout(preservedBottomPadding: bottomClearance, obstructions: obstructions) {
            if !suppressPlainText, let cue = currentCue {
                let displayedText = cue.processedText ?? SubtitleProcessor.process(
                    text: cue.text,
                    isArabic: cue.isArabic,
                    fixRTL: fixRTL,
                    fixReversedPunctuation: fixReversedPunctuation
                )

                Text(displayedText)
                    .font(style.font)
                    .foregroundStyle(style.colorValue)
                    .multilineTextAlignment(Self.textHorizontalAlignment)
                    .lineSpacing(6)
                    .padding(.horizontal, hasBackground ? 24 : 8)
                    .padding(.vertical, hasBackground ? 10 : 4)
                    .background {
                        if hasBackground {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.black.opacity(style.backgroundOpacity))
                        }
                    }
                    .shadow(color: shadowColor(hasBackground: hasBackground), radius: shadowRadius, x: 0, y: shadowYOffset)
                    .accessibilityIdentifier("subtitle-overlay-text")
                    .accessibilityLabel(displayedText)
            } else if !suppressPlainText, let cgImage = bitmapCue {
                Image(decorative: cgImage, scale: 1.0)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 1400, maxHeight: 260)
                    .accessibilityIdentifier("subtitle-overlay-bitmap")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea()
    }
}
