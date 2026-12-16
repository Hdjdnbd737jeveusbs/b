import SwiftUI

// MARK: - Native Compact Subtitle Style Popover (Anchored Above Bottom-Right Aa Control)

struct SubtitleStyleSheet: View {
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

    var body: some View {
        VStack(alignment: .trailing) {
            Spacer()

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text("Subtitles & Captions")
                        .modifier(AuraTypography.ScaledFont(26, .bold, relativeTo: .title3))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer()

                    Text("Aa")
                        .modifier(AuraTypography.ScaledFont(18, .semibold, relativeTo: .callout))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)

                if isASSTrackActive {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .modifier(AuraTypography.ScaledFont(16, .semibold, relativeTo: .caption))
                            .foregroundStyle(.secondary)
                        Text("Original ASS/SSA formatting is preserved for this track.")
                            .modifier(AuraTypography.ScaledFont(16, .medium, relativeTo: .caption))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("subtitle-style-ass-notice")
                }

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Subtitle Style")
                            .modifier(AuraTypography.ScaledFont(16, .semibold, relativeTo: .caption))
                            .foregroundStyle(.secondary)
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

                        if let onOpenSync {
                            Text("Subtitle Sync")
                                .modifier(AuraTypography.ScaledFont(16, .semibold, relativeTo: .caption))
                                .foregroundStyle(.secondary)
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
                        }
                    }
                    .padding(.horizontal, PlayerPanelLayout.focusRowHorizontalGutter - 6)
                    .padding(.vertical, PlayerPanelLayout.focusRowVerticalGutter)
                }
                .frame(maxHeight: 552)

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
            .auraNativeMaterialContainerSurface(cornerRadius: 22)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("subtitle-style-popover")
            .reportPlayerCaptionObstruction()
            .padding(.trailing, 80)
            .padding(.bottom, PlayerPanelLayout.subtitlePreviewBottomInset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .focusSection()
        .defaultFocus($focusedRow, .size)
        .onAppear {
            focusedRow = .size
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
                    .modifier(AuraTypography.ScaledFont(20, .medium, relativeTo: .callout))
                    .foregroundStyle(.primary)
                    .frame(width: 26)

                Text(title)
                    .modifier(AuraTypography.ScaledFont(22, .medium, relativeTo: .body))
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
                        .modifier(AuraTypography.ScaledFont(19, .medium, relativeTo: .callout))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Image(systemName: "chevron.right")
                        .modifier(AuraTypography.ScaledFont(16, .semibold, relativeTo: .caption))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)
            .playerFlatPanelLabel(minHeight: 46)
        }
        .playerFlatPanelRow()
        .focused($focusedRow, equals: target)
        .accessibilityIdentifier(id)
        .accessibilityValue(value)
    }

    private func nextValue<T: Equatable>(after current: T, in list: [T]) -> T {
        guard let idx = list.firstIndex(of: current) else { return list.first ?? current }
        return list[(idx + 1) % list.count]
    }
}
