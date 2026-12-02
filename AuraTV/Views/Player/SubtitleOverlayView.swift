import SwiftUI
import CoreGraphics

// MARK: - Subtitle Overlay View (Positioned Cleanly Above Scrubber Bar)

struct SubtitleOverlayView: View {
    let currentCue: AuraSubtitleCue?
    var bitmapCue: CGImage? = nil
    let style: SubtitleStyle
    let fixRTL: Bool
    let fixReversedPunctuation: Bool
    var isHUDVisible: Bool = false
    var suppressPlainText: Bool = false

    static let overlayHorizontalAlignment: Alignment = .center
    static let textHorizontalAlignment: TextAlignment = .center

    static func resolvedBottomPadding(baseOffset: Double, isHUDVisible: Bool) -> CGFloat {
        isHUDVisible ? max(CGFloat(baseOffset), 140) : CGFloat(baseOffset)
    }

    var body: some View {
        let bottomClearance = Self.resolvedBottomPadding(
            baseOffset: style.bottomOffset,
            isHUDVisible: isHUDVisible
        )

        VStack(alignment: .center, spacing: 0) {
            Spacer()

            if !suppressPlainText, let cue = currentCue {
                let displayedText = SubtitleProcessor.process(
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
                    .padding(.horizontal, style.backgroundOpacity > 0.01 ? 24 : 8)
                    .padding(.vertical, style.backgroundOpacity > 0.01 ? 10 : 4)
                    .background {
                        if style.backgroundOpacity > 0.01 {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(Color.black.opacity(style.backgroundOpacity))
                        }
                    }
                    .shadow(color: style.backgroundOpacity > 0.01 ? .clear : .black.opacity(0.92), radius: 1.5, x: 0, y: 1)
                    .padding(.horizontal, 80)
                    // Keep subtitles clearly above the scrubber bar whenever HUD is visible
                    .padding(.bottom, bottomClearance)
                    .frame(maxWidth: .infinity, alignment: Self.overlayHorizontalAlignment)
            } else if !suppressPlainText, let cgImage = bitmapCue {
                Image(decorative: cgImage, scale: 1.0)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 1400, maxHeight: 260)
                    .padding(.horizontal, 80)
                    .padding(.bottom, bottomClearance)
                    .frame(maxWidth: .infinity, alignment: Self.overlayHorizontalAlignment)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea()
    }
}
