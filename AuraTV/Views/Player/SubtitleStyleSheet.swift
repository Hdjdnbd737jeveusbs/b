import SwiftUI

// MARK: - Native Compact Subtitle Style Popover (Anchored Above Bottom-Right Aa Control)

struct SubtitleStyleSheet: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Binding var style: SubtitleStyle
    var currentOffsetText: String = "+0.00 s"
    var isASSTrackActive: Bool = false
    var onOpenSync: (() -> Void)? = nil
    let onDismiss: () -> Void

    private enum StyleFocusTarget: Hashable {
        case size
        case color
        case font
        case background
        case textOpacity
        case edgeStyle
        case weight
        case position
        case adjustTiming
        case done
    }

    @FocusState private var focusedRow: StyleFocusTarget?

    private var groupFill: Color {
        reduceTransparency
            ? AuraColorSystem.reducedTransparencySurface
            : Color.white.opacity(0.06)
    }

    var body: some View {
        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text("Subtitles & Captions")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Spacer()

                    Text("Aa")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.68))
                }
                .padding(.horizontal, 8)

                if isASSTrackActive {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                        Text("Original ASS/SSA formatting is preserved for this track.")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(groupFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("subtitle-style-ass-notice")
                }

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Subtitle Style")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.58))
                            .padding(.horizontal, 8)

                        VStack(spacing: 4) {
                            styleRow(
                                icon: "textformat.size",
                                title: "Size",
                                value: style.sizeDisplayLabel,
                                target: .size,
                                id: "subtitle-style-size"
                            ) {
                                style.fontSize = nextValue(after: style.fontSize, in: SubtitleStyle.sizeOptions)
                            }

                            styleRow(
                                icon: "paintpalette",
                                title: "Color",
                                value: style.textColor,
                                swatchColor: style.baseColor,
                                target: .color,
                                id: "subtitle-style-color"
                            ) {
                                style.textColor = nextValue(after: style.textColor, in: SubtitleStyle.allColorNames)
                            }

                            styleRow(
                                icon: "textformat",
                                title: "Font",
                                value: style.fontDisplayName,
                                target: .font,
                                id: "subtitle-style-font"
                            ) {
                                style.fontName = nextValue(after: style.fontName, in: SubtitleProcessor.availableFonts)
                            }

                            styleRow(
                                icon: "captions.bubble",
                                title: "Background",
                                value: style.backgroundDisplayLabel,
                                target: .background,
                                id: "subtitle-style-background"
                            ) {
                                style.backgroundOpacity = nextValue(after: style.backgroundOpacity, in: SubtitleStyle.backgroundOpacityOptions)
                            }

                            styleRow(
                                icon: "circle.lefthalf.filled",
                                title: "Text Opacity",
                                value: "\(Int((style.textOpacity * 100).rounded()))%",
                                target: .textOpacity,
                                id: "subtitle-style-opacity"
                            ) {
                                let currentIdx = SubtitleStyle.textOpacityOptions.enumerated().min(by: {
                                    abs($0.element - style.textOpacity) < abs($1.element - style.textOpacity)
                                })?.offset ?? 3
                                style.textOpacity = SubtitleStyle.textOpacityOptions[(currentIdx + 1) % SubtitleStyle.textOpacityOptions.count]
                            }

                            styleRow(
                                icon: "square.on.square",
                                title: "Edge Style",
                                value: style.edgeStyle.rawValue,
                                target: .edgeStyle,
                                id: "subtitle-style-edge"
                            ) {
                                style.edgeStyle = nextValue(after: style.edgeStyle, in: SubtitleEdgeStyle.allCases)
                            }

                            styleRow(
                                icon: "bold",
                                title: "Weight",
                                value: style.fontWeight,
                                target: .weight,
                                id: "subtitle-style-weight"
                            ) {
                                style.fontWeight = nextValue(after: style.fontWeight, in: SubtitleStyle.weightOptions)
                            }

                            styleRow(
                                icon: "arrow.up.and.down",
                                title: "Position",
                                value: "\(Int(style.bottomOffset)) pt",
                                target: .position,
                                id: "subtitle-style-position"
                            ) {
                                style.bottomOffset = nextValue(after: style.bottomOffset, in: SubtitleStyle.bottomOffsetOptions)
                            }
                        }
                        .padding(6)
                        .background(groupFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                        if let onOpenSync {
                            Text("Subtitle Sync")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.58))
                                .padding(.horizontal, 8)

                            VStack(spacing: 4) {
                                styleRow(
                                    icon: "clock",
                                    title: "Adjust Timing",
                                    value: currentOffsetText,
                                    target: .adjustTiming,
                                    id: "subtitle-style-adjust-timing",
                                    action: onOpenSync
                                )
                            }
                            .padding(6)
                            .background(groupFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxHeight: 460)

                HStack {
                    AuraNativeCapsuleButton(title: "Done", action: onDismiss)
                        .controlSize(.small)
                        .focused($focusedRow, equals: .done)
                        .accessibilityIdentifier("subtitle-style-done")
                    Spacer()
                }
                .padding(.top, 2)
            }
            .padding(20)
            .frame(width: 530)
            .auraNativeGlassContainerSurface(cornerRadius: 24)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("subtitle-style-popover")
            .padding(.trailing, 80)
            .padding(.bottom, 196)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .defaultFocus($focusedRow, .size)
        .onAppear {
            focusedRow = .size
            DispatchQueue.main.async {
                if focusedRow == nil {
                    focusedRow = .size
                }
            }
        }
        .onExitCommand {
            onDismiss()
        }
    }

    private func styleRow(
        icon: String,
        title: String,
        value: String,
        swatchColor: Color? = nil,
        target: StyleFocusTarget,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 26)

                Text(title)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 10)

                HStack(spacing: 8) {
                    if let swatchColor {
                        Circle()
                            .fill(swatchColor)
                            .frame(width: 18, height: 18)
                            .overlay(
                                Circle().stroke(.secondary.opacity(0.45), lineWidth: 1)
                            )
                    }

                    Text(value)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 46)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.roundedRectangle)
        .controlSize(.small)
        .focused($focusedRow, equals: target)
        .accessibilityIdentifier(id)
        .accessibilityValue(value)
    }

    private func nextValue<T: Equatable>(after current: T, in list: [T]) -> T {
        guard let idx = list.firstIndex(of: current) else { return list.first ?? current }
        return list[(idx + 1) % list.count]
    }
}
