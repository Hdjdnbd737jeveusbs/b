import SwiftUI
import CoreGraphics

// MARK: - Subtitle Overlay View (Positioned Cleanly Above Scrubber Bar)

struct SubtitleOverlayView: View, Equatable {
    let currentCue: AuraSubtitleCue?
    var bitmapCue: CGImage? = nil
    let style: SubtitleStyle
    let fixRTL: Bool
    let fixReversedPunctuation: Bool
    var isHUDVisible: Bool = false
    var suppressPlainText: Bool = false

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

        VStack(alignment: .center, spacing: 0) {
            Spacer()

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
                    .padding(.horizontal, 80)
                    // Keep subtitles clearly above the scrubber bar whenever HUD is visible
                    .padding(.bottom, bottomClearance)
                    .frame(maxWidth: .infinity, alignment: Self.overlayHorizontalAlignment)
            } else if !suppressPlainText, let cgImage = bitmapCue {
                Image(decorative: cgImage, scale: 1.0)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 1400, maxHeight: 260)
                    .accessibilityIdentifier("subtitle-overlay-bitmap")
                    .padding(.horizontal, 80)
                    .padding(.bottom, bottomClearance)
                    .frame(maxWidth: .infinity, alignment: Self.overlayHorizontalAlignment)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea()
    }
}
