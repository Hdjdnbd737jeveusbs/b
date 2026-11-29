import SwiftUI

// MARK: - Enlarged 10-Foot Subtitle Appearance Panel (600pt Width, 72pt Rows, 28pt Font)

struct SubtitleStyleSheet: View {
    @Binding var style: SubtitleStyle
    let onDismiss: () -> Void

    private let sizeOptions: [Double] = [34, 44, 54, 58, 64]
    private let weightOptions = ["Regular", "Medium", "Semibold", "Bold"]
    private let colorOptions = SubtitleStyle.allColorNames
    private let textOpacityOptions: [Double] = [0.60, 0.70, 0.75, 0.80, 0.85, 0.90, 1.0]
    private let opacityOptions: [Double] = [0.0, 0.25, 0.5, 0.75]
    private let bottomOffsetOptions: [Double] = [40, 60, 100, 140]

    var body: some View {
        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Subtitle Appearance")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    Image(systemName: "textformat.size")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                }

                SubtitleStylePreviewBox(style: style)

                Divider().background(Color.white.opacity(0.16))

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 6) {
                        SubtitleStyleCycleRow(title: "Font", value: style.fontName) {
                            style.fontName = nextValue(after: style.fontName, in: SubtitleProcessor.availableFonts)
                        }

                        SubtitleStyleCycleRow(title: "Size", value: "\(Int(style.fontSize)) pt") {
                            style.fontSize = nextValue(after: style.fontSize, in: sizeOptions)
                        }

                        SubtitleStyleCycleRow(title: "Weight", value: style.fontWeight) {
                            style.fontWeight = nextValue(after: style.fontWeight, in: weightOptions)
                        }

                        SubtitleStyleCycleRow(
                            title: "Color",
                            value: style.textColor,
                            swatchColor: style.baseColor,
                            autoFocusOnAppear: true
                        ) {
                            style.textColor = nextValue(after: style.textColor, in: colorOptions)
                        }

                        SubtitleStyleCycleRow(
                            title: "Opacity",
                            value: "\(Int((style.textOpacity * 100).rounded()))%"
                        ) {
                            let currentIdx = textOpacityOptions.enumerated().min(by: {
                                abs($0.element - style.textOpacity) < abs($1.element - style.textOpacity)
                            })?.offset ?? 3
                            style.textOpacity = textOpacityOptions[(currentIdx + 1) % textOpacityOptions.count]
                        }

                        SubtitleStyleCycleRow(
                            title: "Box Opacity",
                            value: "\(Int(style.backgroundOpacity * 100))%"
                        ) {
                            style.backgroundOpacity = nextValue(after: style.backgroundOpacity, in: opacityOptions)
                        }

                        SubtitleStyleCycleRow(title: "Position", value: "\(Int(style.bottomOffset)) pt") {
                            style.bottomOffset = nextValue(after: style.bottomOffset, in: bottomOffsetOptions)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(maxHeight: 500)

                SubtitleStyleDoneButton(onDismiss: onDismiss)
            }
            .padding(26)
            .frame(width: 600)
            .background(Color.auraPlayerSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
            )
            .padding(.trailing, 70)
            .padding(.bottom, 64)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .onExitCommand {
            onDismiss()
        }
    }

    private func nextValue<T: Equatable>(after current: T, in list: [T]) -> T {
        guard let idx = list.firstIndex(of: current) else { return list.first ?? current }
        return list[(idx + 1) % list.count]
    }
}

private struct SubtitleStylePreviewBox: View {
    let style: SubtitleStyle
    private static let arabicSample = SubtitleProcessor.process(
        text: "هذه ترجمة عربية متناسقة!",
        isArabic: true
    )

    var body: some View {
        VStack(spacing: 6) {
            Text(Self.arabicSample)
                .font(style.font)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .foregroundStyle(style.colorValue)

            Text("The dark knight rises in 4K HDR.")
                .font(.system(size: 26, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(style.colorValue)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(max(style.backgroundOpacity, 0.35)), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct SubtitleStyleCycleRow: View {
    let title: String
    let value: String
    var swatchColor: Color? = nil
    var autoFocusOnAppear: Bool = false
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(title)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(isFocused ? Color.black : Color.white)
                    .lineLimit(1)

                Spacer(minLength: 10)

                HStack(spacing: 10) {
                    if let swatchColor {
                        Circle()
                            .fill(swatchColor)
                            .frame(width: 22, height: 22)
                            .overlay(
                                Circle().stroke(
                                    isFocused ? Color.black.opacity(0.28) : Color.white.opacity(0.45),
                                    lineWidth: 1.5
                                )
                            )
                    }
                    Text(value)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(isFocused ? Color.black.opacity(0.78) : Color.white.opacity(0.74))
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(isFocused ? Color.black.opacity(0.6) : Color.white.opacity(0.45))
                }
            }
            .padding(.horizontal, 20)
            .frame(minHeight: 72)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isFocused ? Color.white : Color.clear)
            )
        }
        .buttonStyle(PlayerPlainButtonStyle())
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear {
            if autoFocusOnAppear {
                DispatchQueue.main.async {
                    isFocused = true
                }
            }
        }
    }
}

private struct SubtitleStyleDoneButton: View {
    let onDismiss: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: onDismiss) {
            Text("Done")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(isFocused ? .black : .white)
                .frame(maxWidth: .infinity, minHeight: 70)
                .background(isFocused ? Color.white : Color.white.opacity(0.14), in: Capsule())
        }
        .buttonStyle(PlayerPlainButtonStyle())
        .focusEffectDisabled()
        .focused($isFocused)
    }
}
