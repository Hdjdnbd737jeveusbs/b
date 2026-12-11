#if DEBUG || AURATV_CONTROL_LAB
import SwiftUI

// MARK: - Live Geometry Reader Helper

private struct LabMeasuredBoundsModifier: ViewModifier {
    let id: String
    @Binding var sizes: [String: CGSize]

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { newSize in
                if sizes[id] != newSize {
                    sizes[id] = newSize
                }
            }
    }
}

private extension View {
    func labMeasure(_ id: String, into sizes: Binding<[String: CGSize]>) -> some View {
        modifier(LabMeasuredBoundsModifier(id: id, sizes: sizes))
    }
}

private func labFormatSize(_ size: CGSize?) -> String {
    guard let size else { return "—" }
    return String(format: "%.0f×%.0fpt", size.width, size.height)
}

// MARK: - Root Native Control Laboratory (Phase 12.1-A — Isolated Diagnostic Build)

struct NativeControlLaboratoryRootView: View {
    @State private var selectedExperiment: LabExperimentID = LabExperimentID.initialFromProcessArguments()
    @State private var backdropEnv: LabBackdropEnvironment = LabBackdropEnvironment.initialFromProcessArguments()
    @State private var liveVideoURL: URL? = nil
    @State private var liveVideoAttempted: Bool = false
    @State private var measuredSizes: [String: CGSize] = [:]
    #if DEBUG
    @State private var showLegacyPhase04Gallery: Bool = false
    #endif
    @FocusState private var headerFocus: String?
    @Namespace private var labNamespace

    var body: some View {
        ZStack {
            backdropCanvas
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 14) {
                topNavigationBar
                    .focusSection()

                experimentBody
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .focusSection()
                    .prefersDefaultFocus(true, in: labNamespace)
            }
            .focusScope(labNamespace)
            .padding(.horizontal, 60)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
        .task(id: backdropEnv) {
            if backdropEnv == .liveVideoPlayback && liveVideoURL == nil && !liveVideoAttempted {
                liveVideoURL = await LabLoopingVideoAssetGenerator.ensureLocalLoopingVideoURL()
                liveVideoAttempted = true
            }
        }
        #if DEBUG
        .fullScreenCover(isPresented: $showLegacyPhase04Gallery) {
            NativeControlGalleryView()
        }
        #endif
    }

    // MARK: - Controlled Rendering Environment Canvas (6 Modes)

    @ViewBuilder
    private var backdropCanvas: some View {
        switch backdropEnv {
        case .pureBlack:
            Color.black
        case .liveVideoPlayback:
            if let liveVideoURL {
                LabLiveVideoBackdropView(url: liveVideoURL)
            } else if let fallback = LabArtworkStore.shared.backdropImage(for: .videoStillFrame) {
                Image(uiImage: fallback).resizable().scaledToFill()
            } else {
                Color.black
            }
        default:
            if let img = LabArtworkStore.shared.backdropImage(for: backdropEnv) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.black
            }
        }
    }

    // MARK: - Siri Remote Experiment & Environment Switcher

    private var topNavigationBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text("LAB 12.1-A")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.72), in: Capsule())
                    .accessibilityIdentifier("native-control-laboratory-root")

                Text(selectedExperiment.fullTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    ForEach(LabBackdropEnvironment.allCases) { env in
                        Button {
                            backdropEnv = env
                        } label: {
                            Text(env.label)
                                .font(.system(size: 15, weight: backdropEnv == env ? .bold : .medium))
                                .lineLimit(1)
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                        .focused($headerFocus, equals: "bg-\(env.rawValue)")
                        .accessibilityIdentifier("lab-bg-\(env.rawValue)")
                        .accessibilityAddTraits(backdropEnv == env ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.60), in: Capsule())

                Text(backdropEnv == .liveVideoPlayback && liveVideoURL == nil
                     ? (liveVideoAttempted ? "ENV: LIVE VIDEO FALLBACK (STILL)" : "PREPARING LIVE VIDEO...")
                     : backdropEnv.badgeText)
                    .font(.system(size: 13, weight: .bold).monospacedDigit())
                    .foregroundStyle(backdropEnv == .liveVideoPlayback ? Color.green : Color.white.opacity(0.90))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.76), in: Capsule())
                    .lineLimit(1)
                    .accessibilityIdentifier("lab-env-badge")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LabExperimentID.allCases) { exp in
                        Button {
                            selectedExperiment = exp
                        } label: {
                            Text(exp.shortTitle)
                                .font(.system(size: 16, weight: selectedExperiment == exp ? .bold : .medium))
                                .lineLimit(1)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .focused($headerFocus, equals: "exp-\(exp.rawValue)")
                        .accessibilityIdentifier("lab-exp-\(exp.rawValue)")
                        .accessibilityAddTraits(selectedExperiment == exp ? .isSelected : [])
                    }

                    #if DEBUG
                    Button("Phase 04") {
                        showLegacyPhase04Gallery = true
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .accessibilityIdentifier("lab-open-phase04-gallery")
                    #endif
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .scrollClipDisabled()
            .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    @ViewBuilder
    private var experimentBody: some View {
        switch selectedExperiment {
        case .a1CircularHUD:
            LabExperimentA1CircularHUDView(measuredSizes: $measuredSizes)
        case .a2MenuRows:
            LabExperimentA2MenuRowsView(measuredSizes: $measuredSizes)
        case .a3GlassMaterials:
            LabExperimentA3GlassMaterialsView(measuredSizes: $measuredSizes)
        case .a4PlayCapsules:
            LabExperimentA4PlayCapsulesView(measuredSizes: $measuredSizes)
        case .a5SeasonSelector:
            LabExperimentA5SeasonSelectorView(measuredSizes: $measuredSizes)
        case .a6CardsAndCast:
            LabExperimentA6CardsAndCastView(measuredSizes: $measuredSizes)
        case .a7ArtworkComposition:
            LabExperimentA7ArtworkCompositionView()
        case .a8PlayerPlacement:
            LabExperimentA8PlayerPlacementView()
        case .a9TypographyA11y:
            LabExperimentA9TypographyA11yView()
        }
    }
}

// MARK: - Experiment A1: Native Circular Player Controls (Exact 5-Control Order)

private struct LabExperimentA1CircularHUDView: View {
    @Binding var measuredSizes: [String: CGSize]
    @State private var selectedControl: String = "subtitles"
    @State private var popoverSimulatedOpen: Bool = false
    @State private var lastRestoredMessage: String = "Ready"
    @FocusState private var focusedID: String?

    private struct ControlSpec: Identifiable {
        let id: String
        let symbol: String?
        let text: String?
        let label: String
    }

    private let fiveControls: [ControlSpec] = [
        ControlSpec(id: "subtitles", symbol: "captions.bubble", text: nil, label: "Subtitles"),
        ControlSpec(id: "style", symbol: nil, text: "Aa", label: "Subtitle Style"),
        ControlSpec(id: "audio", symbol: "waveform", text: nil, label: "Audio"),
        ControlSpec(id: "chapters", symbol: "list.bullet.rectangle", text: nil, label: "Chapters / Options"),
        ControlSpec(id: "info", symbol: "info.circle", text: nil, label: "Source Info")
    ]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 16) {
                    Text("Target Order: 1. Subtitles · 2. Aa · 3. Audio (waveform) · 4. Chapters · 5. Source Info (i) | Status: \(lastRestoredMessage)")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    Button(popoverSimulatedOpen ? "Close Mock Popover & Restore Focus" : "Simulate Popover Open State") {
                        popoverSimulatedOpen.toggle()
                        if !popoverSimulatedOpen {
                            focusedID = "A1-2-subtitles"
                            lastRestoredMessage = "Focus restored to A1-2 Subtitles"
                        } else {
                            lastRestoredMessage = "Popover opened on Subtitles"
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("lab-a1-toggle-popover")
                }

                candidateRow(
                    id: "A1-1",
                    title: "A1-1 · Unmodified Native .buttonStyle(.borderless) — Intrinsic System Sizing",
                    detail: "Zero custom frame/circle; pure tvOS borderless focus presentation"
                ) {
                    HStack(spacing: 26) {
                        ForEach(fiveControls) { ctrl in
                            Button {
                                selectedControl = ctrl.id
                            } label: {
                                controlGlyph(ctrl, size: 24)
                            }
                            .buttonStyle(.borderless)
                            .focused($focusedID, equals: "A1-1-\(ctrl.id)")
                            .labMeasure("A1-1-\(ctrl.id)", into: $measuredSizes)
                            .accessibilityIdentifier("lab-a1-1-\(ctrl.id)")
                            .accessibilityValue(labFormatSize(measuredSizes["A1-1-\(ctrl.id)"]))
                            .accessibilityAddTraits(selectedControl == ctrl.id ? .isSelected : [])
                        }
                    }
                }

                candidateRow(
                    id: "A1-2",
                    title: "A1-2 · Native .buttonStyle(.borderless) + .buttonBorderShape(.circle) (32pt & 40pt)",
                    detail: "Clean unfocused glyphs with circular native focus target (closest native candidate to 12_Player_Five_Controls.jpg)"
                ) {
                    HStack(spacing: 36) {
                        HStack(spacing: 22) {
                            ForEach(fiveControls) { ctrl in
                                Button {
                                    selectedControl = ctrl.id
                                } label: {
                                    controlGlyph(ctrl, size: 22)
                                        .frame(width: 32, height: 32)
                                }
                                .buttonStyle(.borderless)
                                .buttonBorderShape(.circle)
                                .controlSize(.small)
                                .focused($focusedID, equals: "A1-2-\(ctrl.id)")
                                .labMeasure("A1-2-\(ctrl.id)", into: $measuredSizes)
                                .accessibilityIdentifier("lab-a1-2-\(ctrl.id)")
                                .accessibilityValue(labFormatSize(measuredSizes["A1-2-\(ctrl.id)"]))
                                .accessibilityAddTraits(selectedControl == ctrl.id ? .isSelected : [])
                            }
                        }

                        // Disabled state sample
                        Button {} label: {
                            Image(systemName: "captions.bubble")
                                .font(.system(size: 22, weight: .medium))
                                .frame(width: 32, height: 32)
                        }
                        .buttonStyle(.borderless)
                        .buttonBorderShape(.circle)
                        .controlSize(.small)
                        .disabled(true)
                        .overlay(alignment: .bottom) {
                            Text("Disabled").font(.system(size: 11)).foregroundStyle(.secondary).offset(y: 20)
                        }
                    }
                }

                candidateRow(
                    id: "A1-3",
                    title: "A1-3 · Unmodified Native .buttonStyle(.glass) + .circle + .controlSize(.small) (Intrinsic & 32pt)",
                    detail: "Native Liquid Glass circular buttons inside GlassEffectContainer (32×32 inner frame)"
                ) {
                    GlassEffectContainer(spacing: 20) {
                        HStack(spacing: 20) {
                            ForEach(fiveControls) { ctrl in
                                Button {
                                    selectedControl = ctrl.id
                                } label: {
                                    controlGlyph(ctrl, size: 22)
                                        .frame(width: 32, height: 32)
                                }
                                .buttonStyle(.glass)
                                .buttonBorderShape(.circle)
                                .focused($focusedID, equals: "A1-3-\(ctrl.id)")
                                .labMeasure("A1-3-\(ctrl.id)", into: $measuredSizes)
                                .accessibilityIdentifier("lab-a1-3-\(ctrl.id)")
                                .accessibilityValue(labFormatSize(measuredSizes["A1-3-\(ctrl.id)"]))
                                .accessibilityAddTraits(selectedControl == ctrl.id ? .isSelected : [])
                            }
                        }
                    }
                    .controlSize(.small)
                }

                candidateRow(
                    id: "A1-4",
                    title: "A1-4 · Native .buttonStyle(.glass(.clear)) + .circle + .controlSize(.small)",
                    detail: "Clear Liquid Glass button variant for high-transparency media overlay testing on real TV"
                ) {
                    GlassEffectContainer(spacing: 20) {
                        HStack(spacing: 20) {
                            ForEach(fiveControls) { ctrl in
                                Button {
                                    selectedControl = ctrl.id
                                } label: {
                                    controlGlyph(ctrl, size: 22)
                                        .frame(width: 32, height: 32)
                                }
                                .buttonStyle(.glass(.clear))
                                .buttonBorderShape(.circle)
                                .focused($focusedID, equals: "A1-4-\(ctrl.id)")
                                .labMeasure("A1-4-\(ctrl.id)", into: $measuredSizes)
                                .accessibilityIdentifier("lab-a1-4-\(ctrl.id)")
                                .accessibilityValue(labFormatSize(measuredSizes["A1-4-\(ctrl.id)"]))
                            }
                        }
                    }
                    .controlSize(.small)
                }

                candidateRow(
                    id: "A1-5",
                    title: "A1-5 · CURRENT AURATV BASELINE (PlayerHUDIconButton Mirror: 40×40 + .glass + Manual Stroke)",
                    detail: "Exact mirror of PlayerHUDView.swift:361-404 — note unfocused frosted discs & oversized ~60pt diameter"
                ) {
                    GlassEffectContainer(spacing: 22) {
                        HStack(spacing: 22) {
                            ForEach(fiveControls) { ctrl in
                                let isOpen = popoverSimulatedOpen && ctrl.id == "subtitles"
                                let isItemFocused = focusedID == "A1-5-\(ctrl.id)"
                                Button {
                                    selectedControl = ctrl.id
                                } label: {
                                    controlGlyph(ctrl, size: 24)
                                        .frame(width: 40, height: 40)
                                }
                                .buttonStyle(.glass)
                                .buttonBorderShape(.circle)
                                .overlay {
                                    if isOpen && !isItemFocused {
                                        Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 1.5)
                                    }
                                }
                                .focused($focusedID, equals: "A1-5-\(ctrl.id)")
                                .labMeasure("A1-5-\(ctrl.id)", into: $measuredSizes)
                                .accessibilityIdentifier("lab-a1-5-\(ctrl.id)")
                                .accessibilityValue(labFormatSize(measuredSizes["A1-5-\(ctrl.id)"]))
                            }
                        }
                    }
                    .controlSize(.small)
                }
            }
            .padding(.vertical, 12)
        }
        .scrollClipDisabled()
        .defaultFocus($focusedID, "A1-2-subtitles")
        .onAppear {
            if focusedID == nil { focusedID = "A1-2-subtitles" }
        }
    }

    @ViewBuilder
    private func controlGlyph(_ spec: ControlSpec, size: CGFloat) -> some View {
        if let symbol = spec.symbol {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
        } else if let text = spec.text {
            Text(text)
                .font(.system(size: max(18, size - 2), weight: .semibold))
        }
    }

    @ViewBuilder
    private func candidateRow<Content: View>(
        id: String,
        title: String,
        detail: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption.weight(.bold)).foregroundStyle(.white)
                    Text(detail).font(.caption2).foregroundStyle(.white.opacity(0.70))
                }
                Spacer()
                Text("Subtitles: \(labFormatSize(measuredSizes["\(id)-subtitles"])) | Aa: \(labFormatSize(measuredSizes["\(id)-style"]))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.88))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.55), in: Capsule())
            }
            content()
                .padding(.vertical, 10)
                .padding(.horizontal, 20)
                .scrollClipDisabled()
        }
        .padding(16)
        .background(Color.black.opacity(0.36), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Experiment A2: Native Menu & List Rows (Critical Priority — Solves IMG_5503)

private struct LabExperimentA2MenuRowsView: View {
    @Binding var measuredSizes: [String: CGSize]
    @State private var selectedTrackId: String = "ar"
    @State private var autoSync: Bool = true
    @State private var fixRTL: Bool = true
    @State private var fixPunctuation: Bool = true
    @State private var lastMenuAction: String = "None"
    @FocusState private var focusedRow: String?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                // A2-1: Genuine Native SwiftUI Menu + Native Picker(.menu)
                VStack(alignment: .leading, spacing: 14) {
                    candidateHeader("A2-1 · Native SwiftUI Menu", sub: "Press Select to open real Apple tvOS Menu")

                    Menu {
                        Button {
                            lastMenuAction = "Search Subtitles"
                        } label: {
                            Label("Search Subtitles...", systemImage: "magnifyingglass")
                        }

                        Section("Tracks") {
                            ForEach(LabSharedFixtures.standardTracks) { track in
                                Button {
                                    selectedTrackId = track.id
                                    lastMenuAction = "Track: \(track.title)"
                                } label: {
                                    if selectedTrackId == track.id {
                                        Label(track.title, systemImage: "checkmark")
                                    } else {
                                        Text(track.title)
                                    }
                                }
                            }
                        }

                        Section("Settings") {
                            Button {
                                lastMenuAction = "Subtitle Sync (+0.00 s)"
                            } label: {
                                Label("Subtitle Sync (+0.00 s)", systemImage: "clock.arrow.circlepath")
                            }
                            Toggle(isOn: $autoSync) {
                                Label("Auto Sync", systemImage: "wand.and.stars")
                            }
                            Toggle(isOn: $fixRTL) {
                                Label("Fix RTL", systemImage: "text.alignright")
                            }
                            Toggle(isOn: $fixPunctuation) {
                                Label("Fix Reversed Punctuation", systemImage: "arrow.left.arrow.right")
                            }
                            Menu {
                                Button("Size: Medium") { lastMenuAction = "Style: Size" }
                                Button("Color: White") { lastMenuAction = "Style: Color" }
                                Button("Font: The Year of The Camel") { lastMenuAction = "Style: Font" }
                            } label: {
                                Label("Subtitle Style...", systemImage: "textformat.size")
                            }
                        }
                    } label: {
                        Label("Open Native Menu", systemImage: "captions.bubble")
                    }
                    .menuStyle(.button)
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .focused($focusedRow, equals: "A2-1-menu")
                    .accessibilityIdentifier("lab-a2-native-menu")

                    Divider().background(Color.white.opacity(0.18))

                    Text("A2-6 · Native Picker (.menu)")
                        .font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.85))
                    Picker("Track", selection: $selectedTrackId) {
                        ForEach(LabSharedFixtures.standardTracks) { track in
                            Text(track.title).tag(track.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("lab-a2-native-picker")

                    Text("Selected: \(selectedTrackId) | \(lastMenuAction)")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.75))

                    Text("System controls menu placement; no inline TextField or multi-step Sync HUD.")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.66))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .frame(width: 328)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                // A2-2: Genuine Native SwiftUI List (.plain) inside ONE neutral surface
                VStack(alignment: .leading, spacing: 6) {
                    candidateHeader("A2-2 · Native List (.plain)", sub: "System List focus inside one surface")
                    List {
                        Button { lastMenuAction = "List Search" } label: {
                            Label("Search Subtitles...", systemImage: "magnifyingglass")
                        }
                        ForEach(LabSharedFixtures.standardTracks) { track in
                            Button {
                                selectedTrackId = track.id
                            } label: {
                                HStack {
                                    Image(systemName: "checkmark")
                                        .opacity(selectedTrackId == track.id ? 1 : 0)
                                    Text(track.title).lineLimit(1)
                                    Spacer()
                                    if let badge = track.badge {
                                        Text(badge).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        Button { lastMenuAction = "List Sync" } label: {
                            HStack {
                                Label("Subtitle Sync", systemImage: "clock.arrow.circlepath")
                                Spacer()
                                Text("+0.00 s").foregroundStyle(.secondary)
                            }
                        }
                        Toggle("Auto Sync", isOn: $autoSync)
                        Toggle("Fix RTL", isOn: $fixRTL)
                        Toggle("Fix Reversed Punct.", isOn: $fixPunctuation)
                        Button { lastMenuAction = "List Style" } label: {
                            Label("Subtitle Style...", systemImage: "textformat.size")
                        }
                    }
                    .listStyle(.plain)
                    .frame(height: 580)
                    .accessibilityIdentifier("lab-a2-native-list")
                }
                .padding(14)
                .frame(width: 344)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                // A2-3: Native .borderless flat rows inside ONE neutral dark container
                flatMenuColumn(
                    id: "A2-3",
                    title: "A2-3 · .borderless Flat Rows",
                    sub: "No per-row glass; hairline dividers",
                    usePlainStyle: false
                )

                // A2-4: Native .plain flat rows inside ONE neutral dark container
                flatMenuColumn(
                    id: "A2-4",
                    title: "A2-4 · .plain Flat Rows",
                    sub: "Minimal .plain rows in one surface",
                    usePlainStyle: true
                )

                // A2-5: Current AuraTV Baseline (Glass-Inside-Glass — IMG_5503 defect mirror)
                currentGlassInsideGlassBaselineColumn
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 4)
        }
        .scrollClipDisabled()
        .defaultFocus($focusedRow, "A2-1-menu")
        .onAppear {
            if focusedRow == nil { focusedRow = "A2-1-menu" }
        }
    }

    @ViewBuilder
    private func flatMenuColumn(id: String, title: String, sub: String, usePlainStyle: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            candidateHeader(title, sub: sub, identifier: "lab-\(id.lowercased())-column")
            VStack(spacing: 0) {
                flatRowButton(id: "\(id)-search", usePlainStyle: usePlainStyle) {
                    Label("Search Subtitles...", systemImage: "magnifyingglass")
                        .font(.system(size: 20, weight: .medium))
                    Spacer()
                } action: { lastMenuAction = "\(id) Search" }

                Divider().overlay(Color.white.opacity(0.12))

                ForEach(LabSharedFixtures.standardTracks) { track in
                    flatRowButton(id: "\(id)-\(track.id)", usePlainStyle: usePlainStyle) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 16, weight: .bold))
                            .frame(width: 22)
                            .opacity(selectedTrackId == track.id ? 1 : 0)
                        Text(track.title)
                            .font(.system(size: 20, weight: selectedTrackId == track.id ? .semibold : .regular))
                        Spacer()
                        if let badge = track.badge {
                            Text(badge)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    } action: { selectedTrackId = track.id }
                    if track.id != LabSharedFixtures.standardTracks.last?.id {
                        Divider().overlay(Color.white.opacity(0.10))
                    }
                }
            }
            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(spacing: 0) {
                flatRowButton(id: "\(id)-sync", usePlainStyle: usePlainStyle) {
                    Label("Subtitle Sync", systemImage: "clock.arrow.circlepath")
                        .font(.system(size: 20, weight: .medium))
                    Spacer()
                    Text("+0.00 s").font(.system(size: 17).monospacedDigit()).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.system(size: 14)).foregroundStyle(.secondary)
                } action: { lastMenuAction = "\(id) Sync" }
                Divider().overlay(Color.white.opacity(0.10))
                flatRowButton(id: "\(id)-auto", usePlainStyle: usePlainStyle) {
                    Label("Auto Sync", systemImage: "wand.and.stars").font(.system(size: 20, weight: .medium))
                    Spacer()
                    Text(autoSync ? "On" : "Off").font(.system(size: 17)).foregroundStyle(.secondary)
                } action: { autoSync.toggle() }
                Divider().overlay(Color.white.opacity(0.10))
                flatRowButton(id: "\(id)-rtl", usePlainStyle: usePlainStyle) {
                    Label("Fix RTL", systemImage: "text.alignright").font(.system(size: 20, weight: .medium))
                    Spacer()
                    Text(fixRTL ? "On" : "Off").font(.system(size: 17)).foregroundStyle(.secondary)
                } action: { fixRTL.toggle() }
                Divider().overlay(Color.white.opacity(0.10))
                flatRowButton(id: "\(id)-punct", usePlainStyle: usePlainStyle) {
                    Label("Fix Reversed Punctuation", systemImage: "arrow.left.arrow.right").font(.system(size: 20, weight: .medium))
                    Spacer()
                    Text(fixPunctuation ? "On" : "Off").font(.system(size: 17)).foregroundStyle(.secondary)
                } action: { fixPunctuation.toggle() }
                Divider().overlay(Color.white.opacity(0.10))
                flatRowButton(id: "\(id)-style", usePlainStyle: usePlainStyle) {
                    Label("Subtitle Style...", systemImage: "textformat.size").font(.system(size: 20, weight: .medium))
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 14)).foregroundStyle(.secondary)
                } action: { lastMenuAction = "\(id) Style" }
            }
            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(14)
        .frame(width: 356)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder
    private func flatRowButton<LabelContent: View>(
        id: String,
        usePlainStyle: Bool,
        @ViewBuilder label: () -> LabelContent,
        action: @escaping () -> Void
    ) -> some View {
        let base = Button(action: action) {
            HStack(spacing: 10) {
                label()
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
        }
        .focused($focusedRow, equals: id)
        .labMeasure(id, into: $measuredSizes)
        .accessibilityIdentifier("lab-\(id.lowercased())")

        if usePlainStyle {
            base.buttonStyle(.plain).buttonBorderShape(.roundedRectangle(radius: 12))
        } else {
            base.buttonStyle(.borderless).buttonBorderShape(.roundedRectangle(radius: 12))
        }
    }

    private var currentGlassInsideGlassBaselineColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            candidateHeader("A2-5 · CURRENT BASELINE (Glass-In-Glass)", sub: "Exact mirror of IMG_5503: .glass rows inside tinted .glassEffect", identifier: "lab-a2-5-baseline-column")
            VStack(spacing: 5) {
                baselineGlassRow(id: "A2-5-search", title: "Search Subtitles...", icon: "magnifyingglass", trailing: nil) {
                    lastMenuAction = "Baseline Search"
                }
                ForEach(LabSharedFixtures.standardTracks) { track in
                    baselineGlassRow(
                        id: "A2-5-\(track.id)",
                        title: track.title,
                        icon: selectedTrackId == track.id ? "checkmark" : nil,
                        trailing: track.badge
                    ) { selectedTrackId = track.id }
                }
                Divider().overlay(Color.white.opacity(0.12)).padding(.vertical, 2)
                baselineGlassRow(id: "A2-5-sync", title: "Subtitle Sync...", icon: "clock.arrow.circlepath", trailing: "+0.00 s") {}
                baselineGlassRow(id: "A2-5-auto", title: "Auto Sync", icon: "wand.and.stars", trailing: autoSync ? "On" : "Off") { autoSync.toggle() }
                baselineGlassRow(id: "A2-5-rtl", title: "Fix RTL", icon: "text.alignright", trailing: fixRTL ? "On" : "Off") { fixRTL.toggle() }
                baselineGlassRow(id: "A2-5-punct", title: "Fix Reversed Punctuation", icon: "arrow.left.arrow.right", trailing: fixPunctuation ? "On" : "Off") { fixPunctuation.toggle() }
                baselineGlassRow(id: "A2-5-style", title: "Subtitle Style...", icon: "textformat.size", trailing: ">") {}
            }
        }
        .padding(14)
        .frame(width: 356)
        .auraNativeGlassContainerSurface(cornerRadius: 22)
    }

    @ViewBuilder
    private func baselineGlassRow(id: String, title: String, icon: String?, trailing: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 18, weight: .semibold)).frame(width: 24)
                } else {
                    Spacer().frame(width: 24)
                }
                Text(title).font(.system(size: 20, weight: .medium)).lineLimit(1)
                Spacer()
                if let trailing {
                    Text(trailing).font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.roundedRectangle)
        .controlSize(.small)
        .focused($focusedRow, equals: id)
        .labMeasure(id, into: $measuredSizes)
        .accessibilityIdentifier("lab-\(id.lowercased())")
    }

    private func candidateHeader(_ title: String, sub: String, identifier: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let identifier {
                Text(title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .accessibilityIdentifier(identifier)
            } else {
                Text(title).font(.caption.weight(.bold)).foregroundStyle(.white)
            }
            Text(sub).font(.system(size: 13)).foregroundStyle(.white.opacity(0.68)).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 4)
    }
}

// MARK: - Experiment A3: Glass Container Materials (Identical Flat Rows Inside 5 Surfaces)

private struct LabExperimentA3GlassMaterialsView: View {
    @Binding var measuredSizes: [String: CGSize]
    @State private var selectedTrack: String = "ar"
    @FocusState private var focusedKey: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Switch environments in the top bar (Black / Dark / Bright / Saturated / Video Still / Live Video) to inspect real material refraction & tint.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.86))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    materialColumn(id: "A3-1", title: "A3-1 · .glassEffect(.regular)", subtitle: "Untinted Liquid Glass") {
                        flatMenuSample(prefix: "A3-1")
                            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }

                    materialColumn(id: "A3-2", title: "A3-2 · Neutral .glassEffect(.clear)", subtitle: "High-transparency clear glass over media") {
                        flatMenuSample(prefix: "A3-2")
                            .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }

                    materialColumn(id: "A3-3a", title: "A3-3a · Standard .ultraThinMaterial", subtitle: "System standard translucent material") {
                        flatMenuSample(prefix: "A3-3a")
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }

                    materialColumn(id: "A3-3b", title: "A3-3b · Standard .regularMaterial", subtitle: "Balanced system translucent material") {
                        flatMenuSample(prefix: "A3-3b")
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }

                    materialColumn(id: "A3-4", title: "A3-4 · CURRENT BASELINE (Tinted Glass)", subtitle: ".glassEffect(.regular.tint(elevatedSurface 0.76))") {
                        flatMenuSample(prefix: "A3-4")
                            .auraNativeGlassContainerSurface(cornerRadius: 24)
                    }

                    materialColumn(id: "A3-5", title: "A3-5 · Reduce Transparency Fallback", subtitle: "Opaque high-contrast surface + hairline") {
                        flatMenuSample(prefix: "A3-5")
                            .background(AuraColorSystem.reducedTransparencySurface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .stroke(Color.white.opacity(0.28), lineWidth: 1)
                            )
                    }
                }
                .padding(.vertical, 12)
            }
            .scrollClipDisabled()
        }
        .defaultFocus($focusedKey, "A3-1-ar")
        .onAppear {
            if focusedKey == nil { focusedKey = "A3-1-ar" }
        }
    }

    @ViewBuilder
    private func materialColumn<Content: View>(id: String, title: String, subtitle: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .accessibilityIdentifier("lab-\(id.lowercased())")
            Text(subtitle).font(.system(size: 12)).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
            content()
                .frame(width: 288)
                .labMeasure(id, into: $measuredSizes)
        }
    }

    @ViewBuilder
    private func flatMenuSample(prefix: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Subtitles")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.bottom, 4)

            ForEach(LabSharedFixtures.standardTracks) { track in
                Button {
                    selectedTrack = track.id
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .frame(width: 18)
                            .opacity(selectedTrack == track.id ? 1 : 0)
                        Text(track.title).font(.system(size: 17, weight: .medium)).lineLimit(1)
                        Spacer(minLength: 4)
                        if let badge = track.badge {
                            Text(badge).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                }
                .buttonStyle(.borderless)
                .buttonBorderShape(.roundedRectangle(radius: 10))
                .focused($focusedKey, equals: "\(prefix)-\(track.id)")
                .accessibilityIdentifier("lab-\(prefix.lowercased())-\(track.id)")

                if track.id != LabSharedFixtures.standardTracks.last?.id {
                    Divider().overlay(Color.white.opacity(0.12))
                }
            }

            Divider().overlay(Color.white.opacity(0.18)).padding(.vertical, 4)

            Button {} label: {
                HStack(spacing: 6) {
                    Label("Subtitle Sync", systemImage: "clock.arrow.circlepath").font(.system(size: 16, weight: .medium)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text("+0.00 s").font(.system(size: 14).monospacedDigit()).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            }
            .buttonStyle(.borderless)
            .buttonBorderShape(.roundedRectangle(radius: 10))
            .focused($focusedKey, equals: "\(prefix)-sync")
        }
        .padding(14)
    }
}

// MARK: - Experiment A4: Play, Resume & Rewatch Capsules

private struct LabExperimentA4PlayCapsulesView: View {
    @Binding var measuredSizes: [String: CGSize]
    @FocusState private var focusedAction: String?

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 24) {
                actionComparisonCard(
                    title: "A4-1 · Intrinsic System Sizing (.buttonStyle(.glass) .capsule .controlSize(.small))",
                    summary: "Play: \(labFormatSize(measuredSizes["A4-1-play"])) | Resume: \(labFormatSize(measuredSizes["A4-1-resume"])) | Rewatch: \(labFormatSize(measuredSizes["A4-1-rewatch"]))"
                ) {
                    GlassEffectContainer(spacing: 16) {
                        HStack(spacing: 16) {
                            Button {} label: {
                                Image(systemName: "play.fill")
                                    .font(AuraTypography.actionLabel)
                                    .padding(.horizontal, 8)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                            .focused($focusedAction, equals: "A4-1-play")
                            .labMeasure("A4-1-play", into: $measuredSizes)
                            .accessibilityIdentifier("lab-a4-1-play")
                            .accessibilityValue(labFormatSize(measuredSizes["A4-1-play"]))

                            Button {} label: {
                                AuraNativePlayProgressLabel(remainingTimeText: "1h 43m", progress: 0.42)
                                    .padding(.horizontal, 10)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                            .focused($focusedAction, equals: "A4-1-resume")
                            .labMeasure("A4-1-resume", into: $measuredSizes)
                            .accessibilityIdentifier("lab-a4-1-resume")
                            .accessibilityValue(labFormatSize(measuredSizes["A4-1-resume"]))

                            Button {} label: {
                                Label("Rewatch", systemImage: "arrow.counterclockwise")
                                    .font(AuraTypography.actionLabel)
                                    .padding(.horizontal, 10)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                            .focused($focusedAction, equals: "A4-1-rewatch")
                            .labMeasure("A4-1-rewatch", into: $measuredSizes)
                            .accessibilityIdentifier("lab-a4-1-rewatch")
                        }
                    }
                    .controlSize(.small)
                }

                actionComparisonCard(
                    title: "A4-2 · Compact Icon-Only Play Width Sweep (minWidth: 40pt / 52pt / 64pt vs Ref 06_Play_Icon.jpg)",
                    summary: "40pt->\(labFormatSize(measuredSizes["A4-2-40"])) | 52pt->\(labFormatSize(measuredSizes["A4-2-52"])) | 64pt->\(labFormatSize(measuredSizes["A4-2-64"]))"
                ) {
                    GlassEffectContainer(spacing: 20) {
                        HStack(spacing: 20) {
                            ForEach([40, 52, 64], id: \.self) { minW in
                                VStack(spacing: 6) {
                                    Button {} label: {
                                        Image(systemName: "play.fill")
                                            .font(AuraTypography.actionLabel)
                                            .frame(minWidth: CGFloat(minW), minHeight: 32)
                                    }
                                    .buttonStyle(.glass)
                                    .buttonBorderShape(.capsule)
                                    .focused($focusedAction, equals: "A4-2-\(minW)")
                                    .labMeasure("A4-2-\(minW)", into: $measuredSizes)
                                    .accessibilityIdentifier("lab-a4-2-\(minW)")
                                    .accessibilityValue(labFormatSize(measuredSizes["A4-2-\(minW)"]))

                                    Text("minW=\(minW) (\(labFormatSize(measuredSizes["A4-2-\(minW)"])))")
                                        .font(.system(size: 13).monospacedDigit())
                                        .foregroundStyle(.white.opacity(0.75))
                                }
                            }
                        }
                    }
                    .controlSize(.small)
                }

                actionComparisonCard(
                    title: "A4-3 · Native .controlSize(.regular) Glass Controls (Unmodified Default tvOS Scale)",
                    summary: "Play: \(labFormatSize(measuredSizes["A4-3-play"])) | Rewatch: \(labFormatSize(measuredSizes["A4-3-rewatch"]))"
                ) {
                    GlassEffectContainer(spacing: 16) {
                        HStack(spacing: 16) {
                            Button {} label: {
                                Image(systemName: "play.fill")
                                    .frame(minWidth: 52)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                            .focused($focusedAction, equals: "A4-3-play")
                            .labMeasure("A4-3-play", into: $measuredSizes)
                            .accessibilityIdentifier("lab-a4-3-play")

                            Button {} label: {
                                Label("Rewatch", systemImage: "arrow.counterclockwise")
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                            .focused($focusedAction, equals: "A4-3-rewatch")
                            .labMeasure("A4-3-rewatch", into: $measuredSizes)
                        }
                    }
                    .controlSize(.regular)
                }

                actionComparisonCard(
                    title: "A4-4 · CURRENT AURATV BASELINE (AuraNativePlayCapsuleButton iconOnly: minWidth=104 -> ~180pt)",
                    summary: "Baseline Play: \(labFormatSize(measuredSizes["A4-4-play"])) | Resume: \(labFormatSize(measuredSizes["A4-4-resume"])) | Rewatch: \(labFormatSize(measuredSizes["A4-4-rewatch"]))"
                ) {
                    AuraNativeGlassActionGroup(spacing: 16) {
                        AuraNativePlayCapsuleButton(title: "Play", iconOnly: true) {}
                            .focused($focusedAction, equals: "A4-4-play")
                            .labMeasure("A4-4-play", into: $measuredSizes)
                            .accessibilityIdentifier("lab-a4-4-play")
                            .accessibilityValue(labFormatSize(measuredSizes["A4-4-play"]))

                        AuraNativePlayCapsuleButton(title: "Resume S1, E3", progress: 0.42) {}
                            .focused($focusedAction, equals: "A4-4-resume")
                            .labMeasure("A4-4-resume", into: $measuredSizes)
                            .accessibilityIdentifier("lab-a4-4-resume")

                        AuraNativeCapsuleButton(title: "Rewatch", systemImage: "arrow.counterclockwise") {}
                            .focused($focusedAction, equals: "A4-4-rewatch")
                            .labMeasure("A4-4-rewatch", into: $measuredSizes)

                        AuraNativeCircleButton(systemImage: "checkmark", accessibilityTitle: "Watched") {}
                            .focused($focusedAction, equals: "A4-4-watched")
                        AuraNativeCircleButton(systemImage: "paintpalette", accessibilityTitle: "Artwork") {}
                            .focused($focusedAction, equals: "A4-4-art")
                    }
                }
            }
            .padding(.vertical, 10)
        }
        .scrollClipDisabled()
        .defaultFocus($focusedAction, "A4-2-52")
        .onAppear {
            if focusedAction == nil { focusedAction = "A4-2-52" }
        }
    }

    @ViewBuilder
    private func actionComparisonCard<Content: View>(title: String, summary: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.caption.weight(.bold)).foregroundStyle(.white)
                Spacer()
                Text(summary).font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.85))
            }
            content()
                .padding(.vertical, 8)
                .scrollClipDisabled()
        }
        .padding(18)
        .background(Color.black.opacity(0.40), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Experiment A5: Season Selector (Solves IMG_5507 Bloated 164pt Pill)

private enum LabSeasonScenario: String, CaseIterable, Identifiable {
    case limitedSeries = "1 Season / Limited"
    case threeSeasons = "3 Seasons"
    case eightSeasons = "8 Seasons"
    case thirtyEightSeasons = "38 Seasons"
    case longNames = "Long Names"

    var id: String { rawValue }

    var seasons: [TMDBSeason] {
        switch self {
        case .limitedSeries:
            return [TMDBSeason(id: 1, name: "Limited Series", seasonNumber: 1, episodeCount: 6, posterPath: nil, overview: nil, airDate: nil)]
        case .threeSeasons:
            return (1...3).map { TMDBSeason(id: $0, name: "Season \($0)", seasonNumber: $0, episodeCount: 10, posterPath: nil, overview: nil, airDate: nil) }
        case .eightSeasons:
            return (1...8).map { TMDBSeason(id: $0, name: "Season \($0)", seasonNumber: $0, episodeCount: 10, posterPath: nil, overview: nil, airDate: nil) }
        case .thirtyEightSeasons:
            return (1...38).map { TMDBSeason(id: $0, name: "Season \($0)", seasonNumber: $0, episodeCount: 22, posterPath: nil, overview: nil, airDate: nil) }
        case .longNames:
            return [
                TMDBSeason(id: 0, name: "Specials & Behind the Scenes", seasonNumber: 0, episodeCount: 4, posterPath: nil, overview: nil, airDate: nil),
                TMDBSeason(id: 1, name: "Book One: Water", seasonNumber: 1, episodeCount: 20, posterPath: nil, overview: nil, airDate: nil),
                TMDBSeason(id: 2, name: "Book Two: Earth", seasonNumber: 2, episodeCount: 20, posterPath: nil, overview: nil, airDate: nil),
                TMDBSeason(id: 3, name: "Book Three: Fire & Finale", seasonNumber: 3, episodeCount: 21, posterPath: nil, overview: nil, airDate: nil)
            ]
        }
    }
}

private struct LabExperimentA5SeasonSelectorView: View {
    @Binding var measuredSizes: [String: CGSize]
    @State private var scenario: LabSeasonScenario = .eightSeasons
    @State private var selectedSeason: Int = 2
    @FocusState private var focusedKey: String?
    @FocusState private var baselineFocusedSeason: Int?
    @FocusState private var baselineSpoilerFocused: Bool

    private var activeSeasons: [TMDBSeason] { scenario.seasons }

    private func labelFor(_ season: TMDBSeason) -> String {
        if scenario == .limitedSeries || scenario == .longNames {
            return season.name
        }
        return season.seasonNumber == 0 ? "Specials" : "Season \(season.seasonNumber)"
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    Text("Scenario:").font(.caption.weight(.bold)).foregroundStyle(.white)
                    ForEach(LabSeasonScenario.allCases) { item in
                        Button(item.rawValue) {
                            scenario = item
                            selectedSeason = item.seasons.first?.seasonNumber ?? 1
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("lab-a5-scenario-\(item.rawValue.replacingOccurrences(of: " ", with: "").lowercased())")
                        .accessibilityAddTraits(scenario == item ? .isSelected : [])
                    }
                    Spacer()
                    Text("Selected Season: \(selectedSeason)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))
                }

                // A5-1: Intrinsic-Width Native .borderless + .capsule (Plain unfocused text + native focus platter)
                seasonCandidateBlock(
                    id: "A5-1",
                    title: "A5-1 · Intrinsic-Width Native .buttonStyle(.borderless) + .capsule (spacing: 20, no minWidth)",
                    note: "S1: \(labFormatSize(measuredSizes["A5-1-first"])) | S2: \(labFormatSize(measuredSizes["A5-1-second"]))"
                ) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 20) {
                            ForEach(activeSeasons) { season in
                                let isSelected = season.seasonNumber == selectedSeason
                                Button {
                                    selectedSeason = season.seasonNumber
                                } label: {
                                    VStack(spacing: 3) {
                                        Text(labelFor(season))
                                            .font(.callout.weight(isSelected ? .bold : .medium))
                                            .foregroundStyle(isSelected ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
                                            .lineLimit(1)
                                        Capsule()
                                            .fill(isSelected ? Color.white : Color.clear)
                                            .frame(width: 22, height: 3)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 6)
                                }
                                .buttonStyle(.borderless)
                                .buttonBorderShape(.capsule)
                                .focused($focusedKey, equals: "A5-1-\(season.seasonNumber)")
                                .labMeasure(season.id == activeSeasons.first?.id ? "A5-1-first" : (season.seasonNumber == 2 ? "A5-1-second" : "A5-1-\(season.id)"), into: $measuredSizes)
                                .accessibilityIdentifier("lab-a5-1-s\(season.seasonNumber)")
                                .accessibilityValue(labFormatSize(measuredSizes[season.id == activeSeasons.first?.id ? "A5-1-first" : "A5-1-\(season.id)"]))
                            }
                        }
                        .padding(.vertical, 10)
                    }
                    .scrollClipDisabled()
                }

                // A5-2: Intrinsic-Width Native .glass + .capsule + .controlSize(.small)
                seasonCandidateBlock(
                    id: "A5-2",
                    title: "A5-2 · Intrinsic-Width Native .buttonStyle(.glass / .glassProminent) + .controlSize(.small)",
                    note: "S1: \(labFormatSize(measuredSizes["A5-2-first"])) | S2: \(labFormatSize(measuredSizes["A5-2-second"]))"
                ) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        GlassEffectContainer(spacing: 14) {
                            HStack(spacing: 14) {
                                ForEach(activeSeasons) { season in
                                    let isSelected = season.seasonNumber == selectedSeason
                                    Group {
                                        if isSelected {
                                            Button {
                                                selectedSeason = season.seasonNumber
                                            } label: {
                                                Text(labelFor(season))
                                                    .font(AuraTypography.actionLabel)
                                                    .padding(.horizontal, 10)
                                                    .lineLimit(1)
                                            }
                                            .buttonStyle(.glassProminent)
                                        } else {
                                            Button {
                                                selectedSeason = season.seasonNumber
                                            } label: {
                                                Text(labelFor(season))
                                                    .font(AuraTypography.actionLabel)
                                                    .padding(.horizontal, 10)
                                                    .lineLimit(1)
                                            }
                                            .buttonStyle(.glass)
                                        }
                                    }
                                    .buttonBorderShape(.capsule)
                                    .focused($focusedKey, equals: "A5-2-\(season.seasonNumber)")
                                    .labMeasure(season.id == activeSeasons.first?.id ? "A5-2-first" : (season.seasonNumber == 2 ? "A5-2-second" : "A5-2-\(season.id)"), into: $measuredSizes)
                                    .accessibilityIdentifier("lab-a5-2-s\(season.seasonNumber)")
                                }
                            }
                        }
                        .controlSize(.small)
                        .padding(.vertical, 10)
                    }
                    .scrollClipDisabled()
                }

                // A5-3: Compact Intrinsic .plain (no 164pt bloat)
                seasonCandidateBlock(
                    id: "A5-3",
                    title: "A5-3 · Compact Intrinsic .buttonStyle(.plain) + .capsule (spacing: 22, zero minWidth)",
                    note: "S1: \(labFormatSize(measuredSizes["A5-3-first"])) | S2: \(labFormatSize(measuredSizes["A5-3-second"]))"
                ) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 22) {
                            ForEach(activeSeasons) { season in
                                let isSelected = season.seasonNumber == selectedSeason
                                Button {
                                    selectedSeason = season.seasonNumber
                                } label: {
                                    Text(labelFor(season))
                                        .font(.system(size: 20, weight: isSelected ? .bold : .medium))
                                        .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.68))
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 8)
                                }
                                .buttonStyle(.plain)
                                .buttonBorderShape(.capsule)
                                .focused($focusedKey, equals: "A5-3-\(season.seasonNumber)")
                                .labMeasure(season.id == activeSeasons.first?.id ? "A5-3-first" : (season.seasonNumber == 2 ? "A5-3-second" : "A5-3-\(season.id)"), into: $measuredSizes)
                                .accessibilityIdentifier("lab-a5-3-s\(season.seasonNumber)")
                            }
                        }
                        .padding(.vertical, 10)
                    }
                    .scrollClipDisabled()
                }

                // A5-4: Native Segmented Picker (shown for <= 4 seasons; notes overflow limitation for 8/38)
                seasonCandidateBlock(
                    id: "A5-4",
                    title: "A5-4 · Native Picker (.pickerStyle(.segmented))",
                    note: activeSeasons.count <= 4 ? "Clean for <=4 seasons" : "Limitation: Segmented Picker does not scroll for \(activeSeasons.count) seasons (previewing first 4)"
                ) {
                    Picker("Seasons", selection: $selectedSeason) {
                        ForEach(Array(activeSeasons.prefix(4))) { season in
                            Text(labelFor(season)).tag(season.seasonNumber)
                        }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .accessibilityIdentifier("lab-a5-4-segmented")
                }

                // A5-5: CURRENT AURATV BASELINE (Unmodified AuraHorizontalSeasonSelector: minWidth=164, spacing=64)
                seasonCandidateBlock(
                    id: "A5-5",
                    title: "A5-5 · CURRENT AURATV BASELINE (Unmodified AuraHorizontalSeasonSelector: minWidth=164, spacing=64)",
                    note: "Direct reuse of production AuraMediaDetailLayout.swift:464 — reproduces IMG_5507 bloated pill & 144pt gaps"
                ) {
                    AuraHorizontalSeasonSelector(
                        seasons: activeSeasons,
                        selectedSeasonNumber: selectedSeason,
                        focusedSeasonNumber: $baselineFocusedSeason,
                        isSpoilerToggleFocused: $baselineSpoilerFocused,
                        onSelectSeason: { selectedSeason = $0 }
                    )
                    .padding(.horizontal, -80) // Cancel built-in 80pt horizontal inset so alignment lines up with laboratory column
                }
            }
            .padding(.vertical, 10)
        }
        .scrollClipDisabled()
        .defaultFocus($focusedKey, "A5-1-2")
        .onAppear {
            if focusedKey == nil { focusedKey = "A5-1-2" }
        }
    }

    @ViewBuilder
    private func seasonCandidateBlock<Content: View>(id: String, title: String, note: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("lab-\(id.lowercased())-block")
                Spacer()
                Text(note).font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.80))
            }
            content()
        }
        .padding(16)
        .background(Color.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Experiment A6: Media Cards & Cast Portraits (.card vs .borderless vs Baseline)

private struct LabExperimentA6CardsAndCastView: View {
    @Binding var measuredSizes: [String: CGSize]
    @FocusState private var focusedCard: String?

    var body: some View {
        let ensemble = LabArtworkStore.shared.calibratedFixture(for: .multiPersonEnsemble)
        let portrait = LabArtworkStore.shared.calibratedFixture(for: .portraitCast)
        let baselineCast = LabDiagnosticImageDecoder.decodeDiagnosticVariant(
            jpegData: portrait.jpegData,
            sourceLogicalSize: portrait.sourceSize,
            targetSize: CGSize(width: 150, height: 150),
            decodeScale: 1.0,
            centerPreCrop: true
        )
        let nativeCast = LabDiagnosticImageDecoder.decodeDiagnosticVariant(
            jpegData: portrait.jpegData,
            sourceLogicalSize: portrait.sourceSize,
            targetSize: CGSize(width: 150, height: 150),
            decodeScale: 2.0,
            centerPreCrop: false
        )

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 26) {
                // Row 1: 16:9 Media & Episode Cards (.borderless vs .card)
                VStack(alignment: .leading, spacing: 10) {
                    Text("A6-1 & A6-2 · 16:9 Media & Episode Cards (.borderless artwork vs .card platter)")
                        .font(.caption.weight(.bold)).foregroundStyle(.white)

                    HStack(alignment: .top, spacing: 34) {
                        // Native .borderless 16:9 card
                        Button {} label: {
                            VStack(alignment: .leading, spacing: 10) {
                                Image(uiImage: ensemble.image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 336, height: 189)
                                    .auraNativeArtworkFocusShape(cornerRadius: 14)
                                Text("Native .borderless 16:9")
                                    .font(.callout.weight(.semibold)).foregroundStyle(.white)
                                Text("2026 · ★ 8.4 · Sci-Fi")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.borderless)
                        .focused($focusedCard, equals: "A6-borderless-media")
                        .labMeasure("A6-borderless-media", into: $measuredSizes)
                        .accessibilityIdentifier("lab-a6-borderless-media")

                        // Native .card 16:9 episode card
                        Button {} label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(uiImage: ensemble.image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 336, height: 189)
                                    .clipped()
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("S1, E1 · Native .card Episode")
                                        .font(.callout.weight(.semibold))
                                    Text("52 min · Progress inside platter")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.bottom, 12)
                            }
                        }
                        .buttonStyle(.card)
                        .focused($focusedCard, equals: "A6-card-episode")
                        .labMeasure("A6-card-episode", into: $measuredSizes)
                        .accessibilityIdentifier("lab-a6-card-episode")

                        // Native .borderless Episode Card (labels below)
                        Button {} label: {
                            VStack(alignment: .leading, spacing: 10) {
                                ZStack(alignment: .bottomLeading) {
                                    Image(uiImage: ensemble.image)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 336, height: 189)
                                    Capsule()
                                        .fill(Color.white.opacity(0.32))
                                        .frame(height: 5)
                                        .overlay(alignment: .leading) {
                                            Capsule().fill(Color.white).frame(width: 140, height: 5)
                                        }
                                        .padding(12)
                                }
                                .frame(width: 336, height: 189)
                                .auraNativeArtworkFocusShape(cornerRadius: 14)

                                Text("S1, E2 · .borderless Episode")
                                    .font(.callout.weight(.semibold)).foregroundStyle(.white)
                                Text("48 min")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.borderless)
                        .focused($focusedCard, equals: "A6-borderless-episode")
                        .accessibilityIdentifier("lab-a6-borderless-episode")
                    }
                    .padding(.vertical, 12)
                }

                // Row 2: Information-Dense Stream Cards & Settings Tiles (.card vs Current Manual White-Flip)
                VStack(alignment: .leading, spacing: 10) {
                    Text("A6-3 & A6-4 · Stream Cards & Settings Tiles (Genuine .buttonStyle(.card) vs Current Manual White-Flip)")
                        .font(.caption.weight(.bold)).foregroundStyle(.white)

                    HStack(alignment: .top, spacing: 28) {
                        // Genuine native .card Stream Card
                        Button {} label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("4K · Dolby Vision")
                                    .font(.headline.weight(.bold))
                                Text("Atmos · 42.8 GB")
                                    .font(.callout.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Text("Torrentio · RD+ · Cached")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(width: 360, alignment: .leading)
                            .padding(20)
                        }
                        .buttonStyle(.card)
                        .buttonBorderShape(.roundedRectangle(radius: 18))
                        .focused($focusedCard, equals: "A6-native-stream-card")
                        .labMeasure("A6-native-stream-card", into: $measuredSizes)
                        .accessibilityIdentifier("lab-a6-native-stream-card")

                        // Current AuraTV Manual White-Flip Stream Card Mirror
                        let isBaselineStreamFocused = focusedCard == "A6-baseline-stream-card"
                        Button {} label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("4K · Dolby Vision (Baseline)")
                                    .font(.system(size: 19, weight: .bold))
                                    .foregroundStyle(isBaselineStreamFocused ? Color.black : Color.white)
                                Text("Atmos · 42.8 GB")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(isBaselineStreamFocused ? Color.black.opacity(0.76) : Color.white.opacity(0.78))
                                Text("Torrentio · RD+ · Cached")
                                    .font(.system(size: 14))
                                    .foregroundStyle(isBaselineStreamFocused ? Color.black.opacity(0.58) : AuraColorSystem.metadataGray)
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 16)
                            .frame(width: 412, height: 132, alignment: .leading)
                            .background(
                                isBaselineStreamFocused ? Color.white : Color.white.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                            .auraNativeArtworkFocusShape(cornerRadius: 16)
                        }
                        .buttonStyle(.borderless)
                        .focused($focusedCard, equals: "A6-baseline-stream-card")
                        .accessibilityIdentifier("lab-a6-baseline-stream-card")

                        // Genuine native .card Settings Tile
                        Button {} label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Player Engine")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("AetherEngine (.card)")
                                    .font(.callout.weight(.semibold))
                            }
                            .frame(minWidth: 320, maxWidth: 320, minHeight: 84, alignment: .leading)
                            .padding(18)
                        }
                        .buttonStyle(.card)
                        .buttonBorderShape(.roundedRectangle(radius: 18))
                        .focused($focusedCard, equals: "A6-native-settings-tile")
                        .accessibilityIdentifier("lab-a6-native-settings-tile")
                    }
                    .padding(.vertical, 12)
                }

                // Row 3: Circular Cast Portraits (Top-Aligned 2x vs Current 100x100 Center-Cropped Baseline)
                VStack(alignment: .leading, spacing: 10) {
                    Text("A6-5 · Circular Cast Portraits (150×150): Native Top-Aligned 2× vs Current 100×100 Center-Cropped Baseline")
                        .font(.caption.weight(.bold)).foregroundStyle(.white)

                    HStack(alignment: .top, spacing: 56) {
                        Button {} label: {
                            VStack(spacing: 10) {
                                if let img = nativeCast.image {
                                    Image(uiImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 150, height: 150, alignment: .top)
                                        .auraNativeCircularArtworkFocusShape()
                                }
                                Text("Native Top-Aligned 2×")
                                    .font(.callout.weight(.semibold)).foregroundStyle(.white)
                                Text("Dec: \(nativeCast.telemetry.decodedWidth)×\(nativeCast.telemetry.decodedHeight)px · Crown Intact")
                                    .font(.system(size: 14).monospacedDigit()).foregroundStyle(.green)
                            }
                        }
                        .buttonStyle(.borderless)
                        .focused($focusedCard, equals: "A6-cast-native")
                        .accessibilityIdentifier("lab-a6-cast-native")

                        Button {} label: {
                            VStack(spacing: 10) {
                                if let img = baselineCast.image {
                                    Image(uiImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 150, height: 150, alignment: .top)
                                        .auraNativeCircularArtworkFocusShape()
                                }
                                Text("Current Baseline (1× Center)")
                                    .font(.callout.weight(.semibold)).foregroundStyle(.white)
                                Text("Dec: \(baselineCast.telemetry.decodedWidth)×\(baselineCast.telemetry.decodedHeight)px · 33% V-Crop")
                                    .font(.system(size: 14).monospacedDigit()).foregroundStyle(.orange)
                            }
                        }
                        .buttonStyle(.borderless)
                        .focused($focusedCard, equals: "A6-cast-baseline")
                        .accessibilityIdentifier("lab-a6-cast-baseline")
                    }
                    .padding(.vertical, 12)
                }
            }
            .padding(.vertical, 8)
        }
        .scrollClipDisabled()
        .defaultFocus($focusedCard, "A6-borderless-media")
        .onAppear {
            if focusedCard == nil { focusedCard = "A6-borderless-media" }
        }
    }
}

// MARK: - Experiment A7: Artwork Composition & Density (Solves IMG_5505 / IMG_5506)

private struct LabExperimentA7ArtworkCompositionView: View {
    @State private var fixtureKind: LabArtworkFixtureKind = .multiPersonEnsemble
    @State private var selectedModeIndex: Int = 0
    @FocusState private var focusedControl: String?

    private let modes = [
        "1. Existing Shallow Strip (492pt, w780, 1× Center)",
        "2. Full-Image 16:9 Backdrop (Zero Crop, 2×)",
        "3. Tall Backdrop Extending Behind Cards (Top-Aligned, 2×)",
        "4. Top-Aligned Aspect-Fill (No Pre-Crop, 2×)",
        "5. Aspect-Fit vs Aspect-Fill + 1× vs 2× Sharpness"
    ]

    var body: some View {
        let fixture = LabArtworkStore.shared.calibratedFixture(for: fixtureKind)
        // Simulate w780 TMDB download (780px wide) for Existing Shallow Baseline
        let w780Baseline = LabDiagnosticImageDecoder.decodeDiagnosticVariant(
            jpegData: fixture.jpegData,
            sourceLogicalSize: fixtureKind == .portraitCast ? CGSize(width: 600, height: 900) : CGSize(width: 780, height: 439),
            targetSize: CGSize(width: 780, height: 200),
            decodeScale: 1.0,
            centerPreCrop: true
        )
        let shallowTelemetry = LabDiagnosticImageDecoder.computeTelemetry(
            sourceSize: fixtureKind == .portraitCast ? CGSize(width: 600, height: 900) : CGSize(width: 780, height: 439),
            decodedSize: CGSize(width: w780Baseline.telemetry.decodedWidth, height: w780Baseline.telemetry.decodedHeight),
            destinationSize: CGSize(width: 1920, height: 492),
            preCroppedToDestinationAspect: true
        )
        let tallHeroDecoded = LabDiagnosticImageDecoder.decodeDiagnosticVariant(
            jpegData: fixture.jpegData,
            sourceLogicalSize: fixture.sourceSize,
            targetSize: CGSize(width: 1920, height: 760),
            decodeScale: 2.0,
            centerPreCrop: false
        )
        let fullBackdropDecoded = LabDiagnosticImageDecoder.decodeDiagnosticVariant(
            jpegData: fixture.jpegData,
            sourceLogicalSize: fixture.sourceSize,
            targetSize: CGSize(width: 1920, height: 1080),
            decodeScale: 2.0,
            centerPreCrop: false
        )
        let card1x = LabDiagnosticImageDecoder.decodeDiagnosticVariant(
            jpegData: fixture.jpegData,
            sourceLogicalSize: fixture.sourceSize,
            targetSize: CGSize(width: 416, height: 234),
            decodeScale: 1.0,
            centerPreCrop: true
        )
        let card2x = LabDiagnosticImageDecoder.decodeDiagnosticVariant(
            jpegData: fixture.jpegData,
            sourceLogicalSize: fixture.sourceSize,
            targetSize: CGSize(width: 416, height: 234),
            decodeScale: 2.0,
            centerPreCrop: false
        )

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ForEach(LabArtworkFixtureKind.allCases) { kind in
                    Button(kind.rawValue) {
                        fixtureKind = kind
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .focused($focusedControl, equals: "kind-\(kind.rawValue)")
                    .accessibilityIdentifier("lab-a7-kind-\(kind.rawValue.replacingOccurrences(of: " ", with: "").lowercased())")
                    .accessibilityAddTraits(fixtureKind == kind ? .isSelected : [])
                }
            }

            HStack(spacing: 10) {
                ForEach(Array(modes.enumerated()), id: \.offset) { idx, _ in
                    Button("Mode \(idx + 1)") {
                        selectedModeIndex = idx
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .focused($focusedControl, equals: "mode-\(idx)")
                    .accessibilityIdentifier("lab-a7-mode-\(idx + 1)")
                    .accessibilityAddTraits(selectedModeIndex == idx ? .isSelected : [])
                }
                Text(modes[selectedModeIndex])
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }

            // Preview Canvas (scaled proportionally to fit within 1800×680 laboratory frame)
            Group {
                switch selectedModeIndex {
                case 0:
                    VStack(alignment: .leading, spacing: 12) {
                        Text("CURRENT CATALOG BASELINE: \(shallowTelemetry.summaryLine)")
                            .font(.caption.monospacedDigit()).foregroundStyle(.orange)
                            .accessibilityIdentifier("lab-a7-telemetry")
                        ZStack(alignment: .top) {
                            if let img = w780Baseline.image {
                                Image(uiImage: img)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 1280, height: 328) // exact 1920:492 ratio (2/3 preview scale)
                                    .clipped()
                            }
                            HStack(spacing: 20) {
                                ForEach(0..<4, id: \.self) { _ in
                                    RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.16)).frame(width: 276, height: 155)
                                }
                            }
                            .padding(.top, 294)
                        }
                        .frame(width: 1280, height: 470, alignment: .top)
                        .background(Color.black)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                case 1:
                    VStack(alignment: .leading, spacing: 12) {
                        Text("FULL-IMAGE 16:9 BACKDROP: \(fullBackdropDecoded.telemetry.summaryLine)")
                            .font(.caption.monospacedDigit()).foregroundStyle(.green)
                            .accessibilityIdentifier("lab-a7-telemetry")
                        if let img = fullBackdropDecoded.image {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 1280, height: 600)
                                .background(Color.black)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                case 2:
                    VStack(alignment: .leading, spacing: 12) {
                        Text("TALL BACKDROP BEHIND CARDS (TOP-ALIGNED, 2×): \(tallHeroDecoded.telemetry.summaryLine)")
                            .font(.caption.monospacedDigit()).foregroundStyle(.green)
                            .accessibilityIdentifier("lab-a7-telemetry")
                        ZStack(alignment: .top) {
                            if let img = tallHeroDecoded.image {
                                Image(uiImage: img)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 1280, height: 506, alignment: .top) // exact 1920:760 ratio
                                    .clipped()
                                    .mask(
                                        LinearGradient(
                                            stops: [
                                                .init(color: .white, location: 0.0),
                                                .init(color: .white, location: 0.56),
                                                .init(color: .white.opacity(0.35), location: 0.82),
                                                .init(color: .clear, location: 1.0)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                            }
                            HStack(spacing: 20) {
                                ForEach(0..<4, id: \.self) { _ in
                                    Image(uiImage: fixture.image)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 276, height: 155, alignment: .top)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                            .padding(.top, 294)
                        }
                        .frame(width: 1280, height: 520, alignment: .top)
                        .background(Color.black)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                case 3:
                    VStack(alignment: .leading, spacing: 12) {
                        Text("TOP-ALIGNED NO PRE-CROP vs CENTER PRE-CROP (492pt Strip Height)")
                            .font(.caption.monospacedDigit()).foregroundStyle(.white)
                            .accessibilityIdentifier("lab-a7-telemetry")
                        HStack(spacing: 24) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Top-Aligned (cropToFill: false, 2×) — Crown Preserved").font(.caption2.weight(.bold)).foregroundStyle(.green)
                                if let img = fullBackdropDecoded.image {
                                    Image(uiImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 780, height: 260, alignment: .top)
                                        .clipped()
                                }
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Center Pre-Crop (Current 1×) — Crown Sliced").font(.caption2.weight(.bold)).foregroundStyle(.orange)
                                if let img = w780Baseline.image {
                                    Image(uiImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 780, height: 260, alignment: .center)
                                        .clipped()
                                }
                            }
                        }
                    }
                default:
                    VStack(alignment: .leading, spacing: 14) {
                        Text("1× vs 2× DIAGNOSTIC DENSITY & ASPECT-FIT vs ASPECT-FILL COMPARISON")
                            .font(.caption.monospacedDigit()).foregroundStyle(.white)
                            .accessibilityIdentifier("lab-a7-telemetry")
                        HStack(alignment: .top, spacing: 26) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("1× Center Pre-Crop (\(card1x.telemetry.decodedWidth)×\(card1x.telemetry.decodedHeight)px)").font(.caption2.weight(.bold)).foregroundStyle(.orange)
                                if let img = card1x.image {
                                    Image(uiImage: img).resizable().aspectRatio(contentMode: .fill).frame(width: 416, height: 234).clipped()
                                }
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text("2× Top-Aligned Fill (\(card2x.telemetry.decodedWidth)×\(card2x.telemetry.decodedHeight)px)").font(.caption2.weight(.bold)).foregroundStyle(.green)
                                if let img = card2x.image {
                                    Image(uiImage: img).resizable().aspectRatio(contentMode: .fill).frame(width: 416, height: 234, alignment: .top).clipped()
                                }
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text("2× Aspect-Fit (Zero Crop, Letterbox/Pillarbox)").font(.caption2.weight(.bold)).foregroundStyle(.white)
                                if let img = card2x.image {
                                    Image(uiImage: img).resizable().aspectRatio(contentMode: .fit).frame(width: 416, height: 234).background(Color.black)
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
            .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .defaultFocus($focusedControl, "mode-0")
        .onAppear {
            if focusedControl == nil { focusedControl = "mode-0" }
        }
    }
}

// MARK: - Experiment A8: Player Menu Placement & Dynamic Geometry Strategy

private struct LabExperimentA8PlayerPlacementView: View {
    @State private var useProposedGeometry: Bool = false
    @State private var useLargeTrackInventory: Bool = false
    @State private var hudButtonRect: CGRect = .zero
    @State private var popoverRect: CGRect = .zero
    @State private var subtitleRect: CGRect = .zero
    @FocusState private var focusedToggle: String?

    private var tracks: [LabSubtitleTrackFixture] {
        useLargeTrackInventory ? LabSharedFixtures.largeInventoryTracks : LabSharedFixtures.standardTracks
    }

    var body: some View {
        let bottomClearance = hudButtonRect.minY - popoverRect.maxY
        let subtitleClearance = hudButtonRect.minY - subtitleRect.maxY

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Button(useProposedGeometry ? "Strategy: PROPOSED Dynamic Clearance" : "Strategy: CURRENT Fixed Offsets (Collision)") {
                    useProposedGeometry.toggle()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .focused($focusedToggle, equals: "mode")
                .accessibilityIdentifier("lab-a8-toggle-strategy")

                Button(useLargeTrackInventory ? "Inventory: Large (18 Tracks)" : "Inventory: Small (4 Tracks)") {
                    useLargeTrackInventory.toggle()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .focused($focusedToggle, equals: "inventory")
                .accessibilityIdentifier("lab-a8-toggle-inventory")

                Spacer()

                Text(String(format: "Menu->HUD Gap: %+.0fpt | Sub->HUD Gap: %+.0fpt | Popover: %.0f×%.0fpt", bottomClearance, subtitleClearance, popoverRect.width, popoverRect.height))
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .foregroundStyle(bottomClearance >= 12 && subtitleClearance >= 12 ? Color.green : Color.red)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.75), in: Capsule())
                    .accessibilityIdentifier("lab-a8-clearance-telemetry")
            }

            // Full-scale proportional player simulation frame (replicates 1920x1080 bottom clearance math cleanly)
            GeometryReader { geo in
                let buttonDiameter: CGFloat = useProposedGeometry ? 52 : 60
                let timelineBottom: CGFloat = 34
                let timelineHeight: CGFloat = 52
                let buttonRowGap: CGFloat = 18
                let hudRowTop = timelineBottom + timelineHeight + buttonRowGap + buttonDiameter
                let popoverBottom: CGFloat = useProposedGeometry ? (hudRowTop + 18) : (hudRowTop - 14) // reproduces -14pt collision!
                let popoverMaxHeight = max(240, geo.size.height - popoverBottom - 26)
                let subtitleBottom: CGFloat = useProposedGeometry ? (hudRowTop + 20) : (timelineBottom + timelineHeight + 12)

                ZStack(alignment: .bottomTrailing) {
                    Color.black.opacity(0.28)

                    // Simulated Arabic Subtitle Line
                    Text("لا أعتقد أن هذا مجرد صدفة.")
                        .font(.system(size: 32, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("a8Stage")) } action: { subtitleRect = $0 }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, subtitleBottom)

                    // Simulated Bottom HUD Timeline + 5 Controls
                    VStack(spacing: buttonRowGap) {
                        HStack {
                            Image(systemName: "pause.fill").font(.system(size: 20)).foregroundStyle(.white)
                                .frame(width: buttonDiameter, height: buttonDiameter)
                                .background(Color.white.opacity(useProposedGeometry ? 0.0 : 0.16), in: Circle())
                            Spacer()
                            HStack(spacing: 20) {
                                ForEach(["captions.bubble", "textformat", "waveform", "list.bullet.rectangle", "info.circle"], id: \.self) { sym in
                                    Image(systemName: sym)
                                        .font(.system(size: 20, weight: .medium))
                                        .foregroundStyle(sym == "captions.bubble" ? Color.black : Color.white)
                                        .frame(width: buttonDiameter, height: buttonDiameter)
                                        .background(
                                            sym == "captions.bubble" ? Color.white : Color.white.opacity(useProposedGeometry ? 0.0 : 0.16),
                                            in: Circle()
                                        )
                                }
                            }
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("a8Stage")) } action: { hudButtonRect = $0 }
                        }
                        VStack(spacing: 6) {
                            Capsule().fill(Color.white.opacity(0.28)).frame(height: 8)
                                .overlay(alignment: .leading) { Capsule().fill(Color.white).frame(width: geo.size.width * 0.35, height: 8) }
                            HStack {
                                Text("39:08").font(.caption.monospacedDigit()).foregroundStyle(.white)
                                Spacer()
                                Text("-1:44:01").font(.caption.monospacedDigit()).foregroundStyle(.white)
                            }
                        }
                        .frame(height: timelineHeight)
                    }
                    .padding(.horizontal, 52)
                    .padding(.bottom, timelineBottom)

                    // Simulated Subtitle Popover Anchored Trailing Above HUD
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Subtitles (\(tracks.count) tracks)")
                                .font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                            Spacer()
                            Text(useProposedGeometry ? "Clear +\(Int(bottomClearance))pt" : "OVERLAP \(Int(bottomClearance))pt")
                                .font(.system(size: 13, weight: .bold).monospacedDigit())
                                .foregroundStyle(useProposedGeometry ? Color.green : Color.red)
                        }
                        ScrollView(.vertical) {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(tracks) { tr in
                                    HStack {
                                        Text(tr.title).font(.system(size: 17)).foregroundStyle(.white).lineLimit(1)
                                        Spacer()
                                        if let b = tr.badge { Text(b).font(.system(size: 13)).foregroundStyle(.secondary) }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(useProposedGeometry ? Color.clear : Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                        .frame(maxHeight: min(260, popoverMaxHeight - 160))

                        Divider().overlay(Color.white.opacity(0.16))
                        Text("Subtitle Sync (+0.00 s) · Auto Sync · Fix RTL · Style")
                            .font(.system(size: 15)).foregroundStyle(.white.opacity(0.80))
                    }
                    .padding(16)
                    .frame(width: 480)
                    .frame(maxHeight: popoverMaxHeight)
                    .background(
                        useProposedGeometry
                            ? AnyShapeStyle(.regularMaterial)
                            : AnyShapeStyle(AuraColorSystem.elevatedSurface.opacity(0.88)),
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(useProposedGeometry ? Color.green.opacity(0.5) : Color.red.opacity(0.75), lineWidth: 2)
                    )
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("a8Stage")) } action: { popoverRect = $0 }
                    .padding(.trailing, 52)
                    .padding(.bottom, popoverBottom)
                }
                .coordinateSpace(.named("a8Stage"))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .defaultFocus($focusedToggle, "mode")
        .onAppear {
            if focusedToggle == nil { focusedToggle = "mode" }
        }
    }
}

// MARK: - Experiment A9: Typography & Accessibility (Unclamped Dynamic Type + Arabic/English Stress)

private struct LabExperimentA9TypographyA11yView: View {
    @State private var dynamicSize: DynamicTypeSize = .large
    @State private var simulateReduceTransparency: Bool = false
    @State private var simulateHighContrast: Bool = false
    @FocusState private var focusedBtn: String?

    private let dynamicSizes: [(String, DynamicTypeSize)] = [
        ("Large (Default)", .large),
        ("xLarge", .xLarge),
        ("xxLarge", .xxLarge),
        ("AX1", .accessibility1)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ForEach(dynamicSizes, id: \.0) { label, size in
                    Button(label) { dynamicSize = size }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .focused($focusedBtn, equals: label)
                        .accessibilityIdentifier("lab-a9-size-\(label.replacingOccurrences(of: " ", with: "").lowercased())")
                        .accessibilityAddTraits(dynamicSize == size ? .isSelected : [])
                }
                Button(simulateReduceTransparency ? "Reduce Transparency: ON" : "Reduce Transparency: OFF") {
                    simulateReduceTransparency.toggle()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("lab-a9-reduce-transparency")

                Button(simulateHighContrast ? "High Contrast: ON" : "High Contrast: OFF") {
                    simulateHighContrast.toggle()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("lab-a9-high-contrast")
            }

            HStack(alignment: .top, spacing: 24) {
                // Column 1: Genuine Native Semantic Text Styles (Unclamped Dynamic Type)
                VStack(alignment: .leading, spacing: 10) {
                    Text("A9-1 · Native Semantic Text Styles (Scales With Dynamic Type)")
                        .font(.caption.weight(.bold)).foregroundStyle(.green)
                        .accessibilityIdentifier("lab-a9-comparison-grid")

                    Text("Section Header (.title3 bold)").font(.title3.weight(.bold))
                    Text("Primary Row / Stream (.headline)").font(.headline)
                    Text("Card Title / Body (.callout semibold)").font(.callout.weight(.semibold))
                    Text("Metadata / Action (.caption semibold)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text("Badge / Micro (.caption2 bold)").font(.caption2.weight(.bold)).foregroundStyle(.secondary)

                    Divider().overlay(Color.white.opacity(0.18))

                    Text("Arabic RTL & Mixed Stress:").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.75))
                    Text("يا (007) أنا ضابط الإعاشة في MI6! هل هذا حقيقي؟")
                        .font(.callout.weight(.medium))
                        .environment(\.layoutDirection, .rightToLeft)
                    Text("العربية · Bander Alhlbaney · BluRay 2160p HDR10+ · [RD+] Torrentio · MediaFusion")
                        .font(.caption)
                        .lineLimit(2)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    simulateReduceTransparency ? AnyShapeStyle(AuraColorSystem.reducedTransparencySurface) : AnyShapeStyle(.regularMaterial),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white.opacity(simulateHighContrast ? 0.55 : 0.14), lineWidth: simulateHighContrast ? 2 : 1)
                )

                // Column 2: Current AuraTV Fixed Typography Baseline
                VStack(alignment: .leading, spacing: 10) {
                    Text("A9-2 · Current AuraTV Typography Baseline (Fixed Sizes & Broken Metadata Scaling)")
                        .font(.caption.weight(.bold)).foregroundStyle(.orange)

                    Text("PlaybackStatsOverlay Header (16pt fixed)").font(.system(size: 16, weight: .bold))
                    Text("PlaybackStatsOverlay Row (13pt fixed — sub-10-foot)").font(.system(size: 13)).foregroundStyle(.secondary)
                    Text("StreamPickerCard Headline (19pt) / Source (14pt)").font(.system(size: 19, weight: .bold))
                    Text("[RD+] Torrentio · Skyfall.2012.2160p.UHD.BluRay.REMUX.TrueHD.7.1.Atmos")
                        .font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)

                    Divider().overlay(Color.white.opacity(0.18))

                    Text("Production AuraMediaMetadataLineView (@ScaledMetric=0 bug — does NOT scale):")
                        .font(.caption2).foregroundStyle(.orange)
                    AuraMediaMetadataLineView(year: "2026", rating: 8.7, genre: "Drama, Crime")

                    Text("Long Subtitle Track Label (22pt fixed, 1-line clip):")
                        .font(.caption2).foregroundStyle(.white.opacity(0.75))
                    Text("Arabic · RaYY00aN · BluRay 2160p REMUX SDR Extended Director's Cut Forced SDH")
                        .font(.system(size: 22, weight: .medium)).lineLimit(1)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    simulateReduceTransparency ? AnyShapeStyle(AuraColorSystem.reducedTransparencySurface) : AnyShapeStyle(Color.black.opacity(0.60)),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white.opacity(simulateHighContrast ? 0.55 : 0.14), lineWidth: simulateHighContrast ? 2 : 1)
                )
            }
            .dynamicTypeSize(dynamicSize)
        }
        .defaultFocus($focusedBtn, "Large (Default)")
        .onAppear {
            if focusedBtn == nil { focusedBtn = "Large (Default)" }
        }
    }
}
#endif
