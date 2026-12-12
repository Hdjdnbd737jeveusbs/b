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
    @State private var popoverOpenForCandidate: String? = nil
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

    private func openPopover(from candidateControlID: String) {
        popoverOpenForCandidate = candidateControlID
        lastRestoredMessage = "Popover opened from \(candidateControlID)"
        focusedID = "A1-popover-dismiss"
    }

    private func dismissPopoverAndRestoreFocus() {
        let target = popoverOpenForCandidate ?? "A1-3-subtitles"
        popoverOpenForCandidate = nil
        lastRestoredMessage = "Restored -> \(target)"
        focusedID = target
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) {
                        Text("Order: 1. Subtitles · 2. Aa · 3. Audio · 4. Chapters · 5. Info | Select Subtitles in A1-3/A1-4/A1-6 to test real Popover Open & Focus Restore")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                        Spacer()
                        Text("Status: \(lastRestoredMessage)")
                            .font(.system(size: 14, weight: .bold).monospacedDigit())
                            .foregroundStyle(lastRestoredMessage.hasPrefix("Restored") ? Color.green : Color.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.72), in: Capsule())
                            .accessibilityIdentifier("lab-a1-status")
                    }

                    candidateRow(
                        id: "A1-1",
                        title: "A1-1 · Unmodified .buttonStyle(.borderless) — Intrinsic System Sizing",
                        detail: "Zero custom frame/circle; tvOS applies media-image zoom on focus"
                    ) {
                        HStack(spacing: 26) {
                            ForEach(fiveControls) { ctrl in
                                Button {
                                    selectedControl = ctrl.id
                                    if ctrl.id == "subtitles" { openPopover(from: "A1-1-subtitles") }
                                } label: {
                                    controlGlyph(ctrl, size: 22)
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
                        title: "A1-2 · .buttonStyle(.borderless) + .buttonBorderShape(.circle) (32×32)",
                        detail: "Pixel-audited defect: tvOS .borderless zooms SF Symbol into frosted gray bubble on focus"
                    ) {
                        HStack(spacing: 30) {
                            HStack(spacing: 22) {
                                ForEach(fiveControls) { ctrl in
                                    Button {
                                        selectedControl = ctrl.id
                                        if ctrl.id == "subtitles" { openPopover(from: "A1-2-subtitles") }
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

                            HStack(spacing: 8) {
                                Button {} label: {
                                    Image(systemName: "captions.bubble")
                                        .font(.system(size: 20, weight: .medium))
                                        .frame(width: 32, height: 32)
                                }
                                .buttonStyle(.borderless)
                                .buttonBorderShape(.circle)
                                .controlSize(.small)
                                .disabled(true)
                                Text("Disabled")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                            }
                        }
                    }

                    candidateRow(
                        id: "A1-3",
                        title: "A1-3 · Native .buttonStyle(.glass) + .circle + .controlSize(.small) (32pt inner)",
                        detail: "Native Liquid Glass circle (52×52pt); press Select on Subtitles to test Popover & Focus Restore"
                    ) {
                        GlassEffectContainer(spacing: 18) {
                            HStack(spacing: 18) {
                                ForEach(fiveControls) { ctrl in
                                    Button {
                                        selectedControl = ctrl.id
                                        if ctrl.id == "subtitles" { openPopover(from: "A1-3-subtitles") }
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
                        detail: "Clear Liquid Glass circular button (52×52pt) — inspect focus contrast over dark & bright frames"
                    ) {
                        GlassEffectContainer(spacing: 18) {
                            HStack(spacing: 18) {
                                ForEach(fiveControls) { ctrl in
                                    Button {
                                        selectedControl = ctrl.id
                                        if ctrl.id == "subtitles" { openPopover(from: "A1-4-subtitles") }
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
                        id: "A1-6",
                        title: "A1-6 · Native .buttonStyle(.plain) + .buttonBorderShape(.circle) (32×32)",
                        detail: "Clean unfocused glyphs without glass discs — evaluates native .plain focus presentation"
                    ) {
                        HStack(spacing: 22) {
                            ForEach(fiveControls) { ctrl in
                                Button {
                                    selectedControl = ctrl.id
                                    if ctrl.id == "subtitles" { openPopover(from: "A1-6-subtitles") }
                                } label: {
                                    controlGlyph(ctrl, size: 22)
                                        .frame(width: 32, height: 32)
                                }
                                .buttonStyle(.plain)
                                .buttonBorderShape(.circle)
                                .controlSize(.small)
                                .focused($focusedID, equals: "A1-6-\(ctrl.id)")
                                .labMeasure("A1-6-\(ctrl.id)", into: $measuredSizes)
                                .accessibilityIdentifier("lab-a1-6-\(ctrl.id)")
                                .accessibilityValue(labFormatSize(measuredSizes["A1-6-\(ctrl.id)"]))
                                .accessibilityAddTraits(selectedControl == ctrl.id ? .isSelected : [])
                            }
                        }
                    }

                    candidateRow(
                        id: "A1-5",
                        title: "A1-5 · HISTORICAL BASELINE (PlayerHUDIconButton Mirror: 40×40 + .glass + Manual Stroke)",
                        detail: "Reproduces PlayerHUDView.swift:361-404 (~60×60pt oversized unfocused discs)"
                    ) {
                        GlassEffectContainer(spacing: 20) {
                            HStack(spacing: 20) {
                                ForEach(fiveControls) { ctrl in
                                    let isOpen = popoverOpenForCandidate == "A1-5-subtitles" && ctrl.id == "subtitles"
                                    let isItemFocused = focusedID == "A1-5-\(ctrl.id)"
                                    Button {
                                        selectedControl = ctrl.id
                                        if ctrl.id == "subtitles" { openPopover(from: "A1-5-subtitles") }
                                    } label: {
                                        controlGlyph(ctrl, size: 22)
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
                .padding(.vertical, 8)
            }

            if let sourceID = popoverOpenForCandidate {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Diagnostic Popover (Opened from \(sourceID))")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .accessibilityIdentifier("lab-a1-popover-panel")
                    Text("Press Select or Menu to dismiss and verify exact focus restoration back to \(sourceID).")
                        .font(.system(size: 15))
                        .foregroundStyle(.white.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Dismiss & Restore Focus") {
                        dismissPopoverAndRestoreFocus()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .focused($focusedID, equals: "A1-popover-dismiss")
                    .accessibilityIdentifier("lab-a1-popover-dismiss")
                }
                .padding(18)
                .frame(width: 440, alignment: .leading)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(24)
                .onExitCommand {
                    dismissPopoverAndRestoreFocus()
                }
            }
        }
        .defaultFocus($focusedID, "A1-3-subtitles")
        .onAppear {
            if focusedID == nil { focusedID = "A1-3-subtitles" }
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
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                    Text(detail).font(.system(size: 13)).foregroundStyle(.white.opacity(0.70)).lineLimit(1)
                }
                Spacer()
                Text("Sub: \(labFormatSize(measuredSizes["\(id)-subtitles"])) | Aa: \(labFormatSize(measuredSizes["\(id)-style"]))")
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.90))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.58), in: Capsule())
            }
            content()
                .padding(.vertical, 4)
                .padding(.horizontal, 16)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.40), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Experiment A2: Native Menu & List Rows (Subtitles & Separate Audio — Ref Subtitle_Selection.png)

private struct LabExperimentA2MenuRowsView: View {
    enum ContentDomain: String, CaseIterable, Identifiable {
        case subtitles = "Subtitles (12 Tracks + Actions)"
        case audio = "Audio Tracks (Separate Evaluation)"
        var id: String { rawValue }
    }

    @Binding var measuredSizes: [String: CGSize]
    @State private var domain: ContentDomain = ProcessInfo.processInfo.arguments.contains("-labA2Audio") ? .audio : .subtitles
    @State private var selectedSubtitleId: String = "ar-bander"
    @State private var selectedAudioId: String = "en-atmos"
    @State private var autoSync: Bool = true
    @State private var fixRTL: Bool = true
    @State private var fixPunctuation: Bool = true
    @State private var textEncoding: String = "UTF-8 (Auto)"
    @State private var lastMenuAction: String = "None"
    @State private var showDiagnosticSearch: Bool = false
    @State private var diagnosticSearchQuery: String = ""
    @FocusState private var focusedRow: String?

    private var filteredSubtitleTracks: [LabSubtitleTrackFixture] {
        let q = diagnosticSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return LabSharedFixtures.realisticSubtitleTracks }
        return LabSharedFixtures.realisticSubtitleTracks.filter {
            $0.title.localizedCaseInsensitiveContains(q) || ($0.detail?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ForEach(ContentDomain.allCases) { item in
                    Button(item.rawValue) {
                        domain = item
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .focused($focusedRow, equals: "domain-\(item.id)")
                    .accessibilityIdentifier(item == .subtitles ? "lab-a2-mode-subtitles" : "lab-a2-mode-audio")
                    .accessibilityAddTraits(domain == item ? .isSelected : [])
                }
                Spacer()
                Text("Domain: \(domain == .subtitles ? "Subtitles" : "Audio") | Selected: \(domain == .subtitles ? selectedSubtitleId : selectedAudioId) | Last: \(lastMenuAction)")
                    .font(.system(size: 14, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)
                    .accessibilityIdentifier("lab-a2-status")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 18) {
                    // A2-1 & A2-6: Genuine Native SwiftUI Menu + Genuine Native Picker(.menu)
                    VStack(alignment: .leading, spacing: 14) {
                        candidateHeader("A2-1 · Native SwiftUI Menu", sub: "Authentic Apple tvOS 27.2 system Menu — press Select to open live")

                        if domain == .subtitles {
                            Menu {
                                Button {
                                    lastMenuAction = "Search Subtitles"
                                    showDiagnosticSearch = true
                                } label: {
                                    Label("Search Subtitles...", systemImage: "magnifyingglass")
                                }

                                Section("Tracks") {
                                    ForEach(LabSharedFixtures.realisticSubtitleTracks) { track in
                                        Button {
                                            selectedSubtitleId = track.id
                                            lastMenuAction = "Track: \(track.title)"
                                        } label: {
                                            if selectedSubtitleId == track.id {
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
                                    Menu {
                                        Button("UTF-8 (Auto)") { textEncoding = "UTF-8 (Auto)"; lastMenuAction = "Encoding: UTF-8" }
                                        Button("Windows-1256 (Arabic)") { textEncoding = "Windows-1256"; lastMenuAction = "Encoding: Win-1256" }
                                        Button("ISO-8859-6 (Arabic)") { textEncoding = "ISO-8859-6"; lastMenuAction = "Encoding: ISO-8859-6" }
                                    } label: {
                                        Label("Text Encoding (\(textEncoding))", systemImage: "text.book.closed")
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
                                        Button("Size: 58 pt") { lastMenuAction = "Style: Size" }
                                        Button("Color: White") { lastMenuAction = "Style: Color" }
                                        Button("Font: The Year of The Camel") { lastMenuAction = "Style: Font" }
                                    } label: {
                                        Label("Subtitle Style...", systemImage: "textformat.size")
                                    }
                                }
                            } label: {
                                Label("Open Native Subtitles Menu", systemImage: "captions.bubble")
                            }
                            .menuStyle(.button)
                            .buttonStyle(.glass)
                            .controlSize(.small)
                            .focused($focusedRow, equals: "A2-1-menu")
                            .accessibilityIdentifier("lab-a2-native-menu")
                        } else {
                            Menu {
                                Section("Audio Tracks") {
                                    ForEach(LabSharedFixtures.realisticAudioTracks) { track in
                                        Button {
                                            selectedAudioId = track.id
                                            lastMenuAction = "Audio: \(track.title)"
                                        } label: {
                                            if selectedAudioId == track.id {
                                                Label("\(track.title) (\(track.channelBadge))", systemImage: "checkmark")
                                            } else {
                                                Text("\(track.title) (\(track.channelBadge))")
                                            }
                                        }
                                    }
                                }
                            } label: {
                                Label("Open Native Audio Menu", systemImage: "waveform")
                            }
                            .menuStyle(.button)
                            .buttonStyle(.glass)
                            .controlSize(.small)
                            .focused($focusedRow, equals: "A2-1-menu")
                            .accessibilityIdentifier("lab-a2-native-menu")
                        }

                        Divider().overlay(Color.white.opacity(0.18))

                        Text("A2-6 · Genuine Native Picker (.pickerStyle(.menu))")
                            .font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.88))
                        if domain == .subtitles {
                            Picker("Subtitle Track", selection: $selectedSubtitleId) {
                                ForEach(LabSharedFixtures.realisticSubtitleTracks) { track in
                                    Text(track.title).tag(track.id)
                                }
                            }
                            .pickerStyle(.menu)
                            .focused($focusedRow, equals: "A2-6-picker")
                            .accessibilityIdentifier("lab-a2-native-picker")
                        } else {
                            Picker("Audio Track", selection: $selectedAudioId) {
                                ForEach(LabSharedFixtures.realisticAudioTracks) { track in
                                    Text("\(track.title) · \(track.channelBadge)").tag(track.id)
                                }
                            }
                            .pickerStyle(.menu)
                            .focused($focusedRow, equals: "A2-6-picker")
                            .accessibilityIdentifier("lab-a2-native-picker")
                        }

                        Text("Trade-off: Native Menu renders authentic Apple glass, flat rows & checkmarks, and opens anchored near its trigger; Sync HUD / inline TextField must open via secondary sheet or popover.")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.68))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16)
                    .frame(width: 410)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                    // A2-2: Genuine Native SwiftUI List (.plain) at realistic 460pt menu width (no squished truncation)
                    VStack(alignment: .leading, spacing: 6) {
                        candidateHeader("A2-2 · Native SwiftUI List (.plain)", sub: "460pt width — native List scrolling & focus inside one surface", identifier: "lab-a2-2-column")
                        List {
                            if domain == .subtitles {
                                Button {
                                    lastMenuAction = "List Search"
                                    showDiagnosticSearch = true
                                } label: {
                                    Label("Search Subtitles...", systemImage: "magnifyingglass")
                                        .font(.system(size: 19, weight: .medium))
                                        .lineLimit(1)
                                }
                                ForEach(LabSharedFixtures.realisticSubtitleTracks) { track in
                                    Button {
                                        selectedSubtitleId = track.id
                                        lastMenuAction = "List: \(track.title)"
                                    } label: {
                                        HStack(spacing: 10) {
                                            Text(selectedSubtitleId == track.id ? "✓" : "")
                                                .font(.system(size: 17, weight: .bold))
                                                .frame(width: 20)
                                            Text(track.title)
                                                .font(.system(size: 19, weight: selectedSubtitleId == track.id ? .semibold : .regular))
                                                .lineLimit(1)
                                            Spacer(minLength: 6)
                                        }
                                    }
                                    .accessibilityIdentifier("lab-a2-2-\(track.id)")
                                }
                                Button { lastMenuAction = "List Sync" } label: {
                                    HStack {
                                        Label("Subtitle Sync...", systemImage: "clock.arrow.circlepath")
                                            .font(.system(size: 19, weight: .medium))
                                        Spacer()
                                        Text("+0.00 s").font(.system(size: 16).monospacedDigit()).foregroundStyle(.secondary)
                                    }
                                }
                                Button { lastMenuAction = "List Encoding" } label: {
                                    HStack {
                                        Label("Text Encoding", systemImage: "text.book.closed")
                                            .font(.system(size: 19, weight: .medium))
                                        Spacer()
                                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                                    }
                                }
                            } else {
                                ForEach(LabSharedFixtures.realisticAudioTracks) { track in
                                    Button {
                                        selectedAudioId = track.id
                                        lastMenuAction = "List Audio: \(track.title)"
                                    } label: {
                                        HStack(spacing: 10) {
                                            Text(selectedAudioId == track.id ? "✓" : "")
                                                .font(.system(size: 17, weight: .bold))
                                                .frame(width: 20)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(track.title).font(.system(size: 19, weight: .medium)).lineLimit(1)
                                                Text(track.codecDetail).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
                                            }
                                            Spacer()
                                            Text(track.channelBadge).font(.system(size: 15, weight: .semibold)).foregroundStyle(.secondary)
                                        }
                                    }
                                    .accessibilityIdentifier("lab-a2-2-\(track.id)")
                                }
                            }
                        }
                        .listStyle(.plain)
                        .frame(height: 560)
                        .accessibilityIdentifier("lab-a2-native-list")
                    }
                    .padding(16)
                    .frame(width: 470)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                    // A2-3: Flat .borderless Row Composition matching Subtitle_Selection.png (zero inner boxes/dividers, full-row hoverEffect)
                    flatMenuColumn(
                        id: "A2-3",
                        title: "A2-3 · Flat .borderless Rows (Full-Row Focus)",
                        sub: "Zero per-row glass/boxes; full-row .hoverEffect(.highlight) inside .regularMaterial",
                        usePlainStyle: false
                    )

                    // A2-4: Flat .plain Row Composition inside one neutral surface
                    flatMenuColumn(
                        id: "A2-4",
                        title: "A2-4 · Flat .plain Rows",
                        sub: "Minimal .plain rows inside .regularMaterial",
                        usePlainStyle: true
                    )

                    // A2-5: Historical AuraTV Baseline (Glass-Inside-Glass — IMG_5503 defect mirror)
                    currentGlassInsideGlassBaselineColumn
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 4)
            }
        }
        .sheet(isPresented: $showDiagnosticSearch) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Diagnostic Offline Subtitle Filter (Isolated Lab Fixture)")
                        .font(.headline)
                    Spacer()
                    Button("Done") { showDiagnosticSearch = false }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("lab-a2-search-done")
                }
                TextField("Filter local tracks (e.g. Arabic, PGS, SDH)...", text: $diagnosticSearchQuery)
                    .accessibilityIdentifier("lab-a2-search-field")
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(filteredSubtitleTracks) { track in
                            Button {
                                selectedSubtitleId = track.id
                                lastMenuAction = "Search Pick: \(track.title)"
                                showDiagnosticSearch = false
                            } label: {
                                HStack {
                                    Text(selectedSubtitleId == track.id ? "✓" : " ").frame(width: 22)
                                    Text(track.title).lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
            .padding(40)
            .preferredColorScheme(.dark)
        }
        .defaultFocus($focusedRow, "A2-1-menu")
        .onAppear {
            if focusedRow == nil { focusedRow = "A2-1-menu" }
        }
    }

    @ViewBuilder
    private func flatMenuColumn(id: String, title: String, sub: String, usePlainStyle: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            candidateHeader(title, sub: sub, identifier: "lab-\(id.lowercased())-column")
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 2) {
                    if domain == .subtitles {
                        flatRowButton(id: "\(id)-search", usePlainStyle: usePlainStyle) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 18, weight: .medium))
                                .frame(width: 24)
                            Text("Search Subtitles...")
                                .font(.system(size: 19, weight: .medium))
                                .lineLimit(1)
                            Spacer()
                        } action: {
                            lastMenuAction = "\(id) Search"
                            showDiagnosticSearch = true
                        }

                        ForEach(LabSharedFixtures.realisticSubtitleTracks) { track in
                            flatRowButton(id: "\(id)-\(track.id)", usePlainStyle: usePlainStyle) {
                                Text(selectedSubtitleId == track.id ? "✓" : "")
                                    .font(.system(size: 17, weight: .bold))
                                    .frame(width: 24)
                                Text(track.title)
                                    .font(.system(size: 19, weight: selectedSubtitleId == track.id ? .semibold : .regular))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                            } action: {
                                selectedSubtitleId = track.id
                                lastMenuAction = "\(id): \(track.title)"
                            }
                        }

                        Divider().overlay(Color.white.opacity(0.14)).padding(.vertical, 4)

                        flatRowButton(id: "\(id)-sync", usePlainStyle: usePlainStyle) {
                            Image(systemName: "clock.arrow.circlepath").font(.system(size: 17)).frame(width: 24)
                            Text("Subtitle Sync...").font(.system(size: 19, weight: .medium)).lineLimit(1)
                            Spacer()
                            Text("+0.00 s").font(.system(size: 16).monospacedDigit()).foregroundStyle(.secondary)
                        } action: { lastMenuAction = "\(id) Sync" }

                        flatRowButton(id: "\(id)-encoding", usePlainStyle: usePlainStyle) {
                            Image(systemName: "text.book.closed").font(.system(size: 17)).frame(width: 24)
                            Text("Text Encoding").font(.system(size: 19, weight: .medium)).lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 14)).foregroundStyle(.secondary)
                        } action: { lastMenuAction = "\(id) Encoding" }

                        flatRowButton(id: "\(id)-auto", usePlainStyle: usePlainStyle) {
                            Image(systemName: "wand.and.stars").font(.system(size: 17)).frame(width: 24)
                            Text("Auto Sync").font(.system(size: 19, weight: .medium))
                            Spacer()
                            Text(autoSync ? "On" : "Off").font(.system(size: 16)).foregroundStyle(.secondary)
                        } action: { autoSync.toggle() }

                        flatRowButton(id: "\(id)-rtl", usePlainStyle: usePlainStyle) {
                            Image(systemName: "text.alignright").font(.system(size: 17)).frame(width: 24)
                            Text("Fix RTL").font(.system(size: 19, weight: .medium))
                            Spacer()
                            Text(fixRTL ? "On" : "Off").font(.system(size: 16)).foregroundStyle(.secondary)
                        } action: { fixRTL.toggle() }

                        flatRowButton(id: "\(id)-punct", usePlainStyle: usePlainStyle) {
                            Image(systemName: "arrow.left.arrow.right").font(.system(size: 17)).frame(width: 24)
                            Text("Fix Reversed Punctuation").font(.system(size: 19, weight: .medium)).lineLimit(1)
                            Spacer()
                            Text(fixPunctuation ? "On" : "Off").font(.system(size: 16)).foregroundStyle(.secondary)
                        } action: { fixPunctuation.toggle() }

                        flatRowButton(id: "\(id)-style", usePlainStyle: usePlainStyle) {
                            Image(systemName: "textformat.size").font(.system(size: 17)).frame(width: 24)
                            Text("Subtitle Style...").font(.system(size: 19, weight: .medium))
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 14)).foregroundStyle(.secondary)
                        } action: { lastMenuAction = "\(id) Style" }
                    } else {
                        ForEach(LabSharedFixtures.realisticAudioTracks) { track in
                            flatRowButton(id: "\(id)-\(track.id)", usePlainStyle: usePlainStyle) {
                                Text(selectedAudioId == track.id ? "✓" : "")
                                    .font(.system(size: 17, weight: .bold))
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.system(size: 19, weight: selectedAudioId == track.id ? .semibold : .regular))
                                        .lineLimit(1)
                                    Text(track.codecDetail)
                                        .font(.system(size: 14))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 6)
                                Text(track.channelBadge)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            } action: {
                                selectedAudioId = track.id
                                lastMenuAction = "\(id) Audio: \(track.title)"
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(height: 560)
        }
        .padding(16)
        .frame(width: 470)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder
    private func flatRowButton<LabelContent: View>(
        id: String,
        usePlainStyle: Bool,
        @ViewBuilder label: () -> LabelContent,
        action: @escaping () -> Void
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let base = Button(action: action) {
            HStack(spacing: 10) {
                label()
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .contentShape(.hoverEffect, shape)
            .hoverEffect(.highlight)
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
            candidateHeader("A2-5 · HISTORICAL BASELINE (Glass-In-Glass)", sub: "Exact mirror of IMG_5503: .glass rows inside tinted .glassEffect", identifier: "lab-a2-5-baseline-column")
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 5) {
                    if domain == .subtitles {
                        baselineGlassRow(id: "A2-5-search", title: "Search Subtitles...", icon: "magnifyingglass", trailing: nil) {
                            lastMenuAction = "Baseline Search"
                            showDiagnosticSearch = true
                        }
                        ForEach(LabSharedFixtures.realisticSubtitleTracks) { track in
                            baselineGlassRow(
                                id: "A2-5-\(track.id)",
                                title: track.title,
                                icon: selectedSubtitleId == track.id ? "checkmark" : nil,
                                trailing: track.badge
                            ) { selectedSubtitleId = track.id }
                        }
                        Divider().overlay(Color.white.opacity(0.12)).padding(.vertical, 2)
                        baselineGlassRow(id: "A2-5-sync", title: "Subtitle Sync...", icon: "clock.arrow.circlepath", trailing: "+0.00 s") {}
                        baselineGlassRow(id: "A2-5-auto", title: "Auto Sync", icon: "wand.and.stars", trailing: autoSync ? "On" : "Off") { autoSync.toggle() }
                        baselineGlassRow(id: "A2-5-rtl", title: "Fix RTL", icon: "text.alignright", trailing: fixRTL ? "On" : "Off") { fixRTL.toggle() }
                        baselineGlassRow(id: "A2-5-punct", title: "Fix Reversed Punctuation", icon: "arrow.left.arrow.right", trailing: fixPunctuation ? "On" : "Off") { fixPunctuation.toggle() }
                        baselineGlassRow(id: "A2-5-style", title: "Subtitle Style...", icon: "textformat.size", trailing: ">") {}
                    } else {
                        ForEach(LabSharedFixtures.realisticAudioTracks) { track in
                            baselineGlassRow(
                                id: "A2-5-\(track.id)",
                                title: track.title,
                                icon: selectedAudioId == track.id ? "checkmark" : nil,
                                trailing: track.channelBadge
                            ) { selectedAudioId = track.id }
                        }
                    }
                }
            }
            .frame(height: 560)
        }
        .padding(16)
        .frame(width: 470)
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

    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("All 6 containers rendered side-by-side (276pt each, zero edge clip) | System Reduce Transparency: \(systemReduceTransparency ? "ON" : "OFF") | Focus highlights entire row.")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.55), in: Capsule())

            HStack(alignment: .top, spacing: 12) {
                materialColumn(id: "A3-1", title: "A3-1 · .glassEffect(.regular)", subtitle: "Untinted Liquid Glass") {
                    flatMenuSample(prefix: "A3-1")
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }

                materialColumn(id: "A3-2", title: "A3-2 · .glassEffect(.clear)", subtitle: "Clear Liquid Glass") {
                    flatMenuSample(prefix: "A3-2")
                        .glassEffect(.clear, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }

                materialColumn(id: "A3-3a", title: "A3-3a · .ultraThinMaterial", subtitle: "System ultra-thin material") {
                    flatMenuSample(prefix: "A3-3a")
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }

                materialColumn(id: "A3-3b", title: "A3-3b · .regularMaterial", subtitle: "System balanced material") {
                    flatMenuSample(prefix: "A3-3b")
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }

                materialColumn(id: "A3-4", title: "A3-4 · Baseline Tinted", subtitle: "elevatedSurface tint 0.76") {
                    flatMenuSample(prefix: "A3-4")
                        .auraNativeGlassContainerSurface(cornerRadius: 22)
                }

                materialColumn(id: "A3-5", title: "A3-5 · [Sim] Reduce Transp.", subtitle: "Opaque high-contrast fallback") {
                    flatMenuSample(prefix: "A3-5")
                        .background(AuraColorSystem.reducedTransparencySurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .stroke(Color.white.opacity(0.28), lineWidth: 1)
                        )
                }
            }
            .padding(.vertical, 8)
        }
        .defaultFocus($focusedKey, "A3-1-ar")
        .onAppear {
            if focusedKey == nil { focusedKey = "A3-1-ar" }
        }
    }

    @ViewBuilder
    private func materialColumn<Content: View>(id: String, title: String, subtitle: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .accessibilityIdentifier("lab-\(id.lowercased())")
            Text(subtitle).font(.system(size: 12)).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
            content()
                .frame(width: 276)
                .labMeasure(id, into: $measuredSizes)
        }
    }

    @ViewBuilder
    private func flatMenuSample(prefix: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Subtitles")
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.bottom, 4)

            ForEach(LabSharedFixtures.standardTracks) { track in
                Button {
                    selectedTrack = track.id
                } label: {
                    HStack(spacing: 8) {
                        Text(selectedTrack == track.id ? "✓" : "")
                            .font(.system(size: 15, weight: .bold))
                            .frame(width: 18)
                        Text(track.title).font(.system(size: 16, weight: .medium)).lineLimit(1)
                        Spacer(minLength: 4)
                        if let badge = track.badge {
                            Text(badge).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
                    .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .hoverEffect(.highlight)
                }
                .buttonStyle(.borderless)
                .buttonBorderShape(.roundedRectangle(radius: 10))
                .focused($focusedKey, equals: "\(prefix)-\(track.id)")
                .accessibilityIdentifier("lab-\(prefix.lowercased())-\(track.id)")
            }

            Divider().overlay(Color.white.opacity(0.18)).padding(.vertical, 4)

            Button {} label: {
                HStack(spacing: 6) {
                    Text("Subtitle Sync").font(.system(size: 16, weight: .medium)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text("+0.00 s").font(.system(size: 14).monospacedDigit()).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 10, style: .continuous))
                .hoverEffect(.highlight)
            }
            .buttonStyle(.borderless)
            .buttonBorderShape(.roundedRectangle(radius: 10))
            .focused($focusedKey, equals: "\(prefix)-sync")
        }
        .padding(12)
    }
}

// MARK: - Experiment A4: Play, Resume & Rewatch Capsules

private struct LabExperimentA4PlayCapsulesView: View {
    @Binding var measuredSizes: [String: CGSize]
    @FocusState private var focusedAction: String?

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                actionComparisonCard(
                    title: "A4-0 & A4-1 · Unmodified Intrinsic (.small, 0 padding) vs Compact Padded Action Bar",
                    summary: "A4-0 Unmodified: \(labFormatSize(measuredSizes["A4-0-play"])) | A4-1 Padded(+8h): \(labFormatSize(measuredSizes["A4-1-play"])) | Resume: \(labFormatSize(measuredSizes["A4-1-resume"])) | Rewatch: \(labFormatSize(measuredSizes["A4-1-rewatch"]))"
                ) {
                    GlassEffectContainer(spacing: 16) {
                        HStack(spacing: 16) {
                            // A4-0: 100% unmodified native .glass .capsule .controlSize(.small) — ZERO padding, ZERO frame, ZERO font override
                            Button {} label: {
                                Image(systemName: "play.fill")
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                            .focused($focusedAction, equals: "A4-0-play")
                            .labMeasure("A4-0-play", into: $measuredSizes)
                            .accessibilityIdentifier("lab-a4-0-play")
                            .accessibilityValue(labFormatSize(measuredSizes["A4-0-play"]))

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
                            .accessibilityValue(labFormatSize(measuredSizes["A4-1-rewatch"]))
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
            .padding(.vertical, 14)
            .padding(.horizontal, 10)
        }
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
    @State private var selectedSeason: Int = 1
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

                // A5-6: Pure Native .buttonStyle(.bordered / .borderedProminent) + .capsule + .controlSize(.small) (Top row for immediate Selected!=Focused inspection)
                seasonCandidateBlock(
                    id: "A5-6",
                    title: "A5-6 · Pure Native .buttonStyle(.bordered / .borderedProminent) + .capsule + .controlSize(.small)",
                    note: "S1: \(labFormatSize(measuredSizes["A5-6-first"])) | S2: \(labFormatSize(measuredSizes["A5-6-second"]))"
                ) {
                    ScrollView(.horizontal, showsIndicators: false) {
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
                                                .lineLimit(1)
                                        }
                                        .buttonStyle(.borderedProminent)
                                    } else {
                                        Button {
                                            selectedSeason = season.seasonNumber
                                        } label: {
                                            Text(labelFor(season))
                                                .font(AuraTypography.actionLabel)
                                                .lineLimit(1)
                                        }
                                        .buttonStyle(.bordered)
                                    }
                                }
                                .buttonBorderShape(.capsule)
                                .controlSize(.small)
                                .focused($focusedKey, equals: "A5-6-\(season.seasonNumber)")
                                .labMeasure(season.id == activeSeasons.first?.id ? "A5-6-first" : (season.seasonNumber == 2 ? "A5-6-second" : "A5-6-\(season.id)"), into: $measuredSizes)
                                .accessibilityIdentifier("lab-a5-6-s\(season.seasonNumber)")
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 8)
                    }
                    .scrollClipDisabled()
                }

                // A5-1: Intrinsic-Width Native .borderless + Custom 22×3 Selected Indicator (Classified Explicitly)
                seasonCandidateBlock(
                    id: "A5-1",
                    title: "A5-1 · .buttonStyle(.borderless) + Custom 22×3 Selected Underline (No White Focus Platter)",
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

                // A5-4: Unrestricted Native Segmented Picker (NO artificial .prefix(4) truncation!)
                seasonCandidateBlock(
                    id: "A5-4",
                    title: "A5-4 · Unrestricted Native Picker (.pickerStyle(.segmented)) — ALL \(activeSeasons.count) Seasons Passed Directly",
                    note: "Measured: \(labFormatSize(measuredSizes["A5-4-segmented"])) (zero artificial .prefix(4) cap)"
                ) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        Picker("Seasons", selection: $selectedSeason) {
                            ForEach(activeSeasons) { season in
                                Text(labelFor(season)).tag(season.seasonNumber)
                            }
                        }
                        .pickerStyle(.segmented)
                        .fixedSize()
                        .labMeasure("A5-4-segmented", into: $measuredSizes)
                        .accessibilityIdentifier("lab-a5-4-segmented")
                        .accessibilityValue("\(activeSeasons.count) segments | \(labFormatSize(measuredSizes["A5-4-segmented"]))")
                    }
                    .scrollClipDisabled()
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
            .padding(.vertical, 14)
            .padding(.horizontal, 10)
        }
        .defaultFocus($focusedKey, "A5-6-2")
        .onAppear {
            if focusedKey == nil { focusedKey = "A5-6-2" }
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
                Text(note)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.80))
                    .accessibilityIdentifier("lab-\(id.lowercased())-note")
            }
            content()
        }
        .padding(16)
        .background(Color.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Experiment A6: Media Cards, Stream Cards, Settings Tiles & Cast Portraits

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
                // Row 1: Matched 16:9 Episode & Catalog Cards (.borderless vs .card)
                VStack(alignment: .leading, spacing: 10) {
                    Text("A6-1 & A6-2 · Matched 16:9 Episode (.borderless vs .card, exact 336pt width) & Catalog Card")
                        .font(.caption.weight(.bold)).foregroundStyle(.white)

                    HStack(alignment: .top, spacing: 34) {
                        // A6-1a: Native .borderless 16:9 Catalog Media Card
                        Button {} label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(uiImage: ensemble.image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 336, height: 189)
                                    .auraNativeArtworkFocusShape(cornerRadius: 14)
                                Text("Native .borderless Catalog 16:9")
                                    .font(.callout.weight(.semibold)).foregroundStyle(.white)
                                Text("2026 · ★ 8.4 · Sci-Fi")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(width: 336, alignment: .leading)
                        }
                        .buttonStyle(.borderless)
                        .focused($focusedCard, equals: "A6-borderless-media")
                        .labMeasure("A6-borderless-media", into: $measuredSizes)
                        .accessibilityIdentifier("lab-a6-borderless-media")

                        // A6-1b: Matched Native .borderless Episode Card (labels below, progress inside art)
                        Button {} label: {
                            VStack(alignment: .leading, spacing: 8) {
                                episodeThumbnailWithProgress(image: ensemble.image)
                                    .auraNativeArtworkFocusShape(cornerRadius: 14)
                                Text("S1, E1 · Contact (.borderless)")
                                    .font(.callout.weight(.semibold)).foregroundStyle(.white)
                                Text("52 min")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(width: 336, alignment: .leading)
                        }
                        .buttonStyle(.borderless)
                        .focused($focusedCard, equals: "A6-borderless-episode")
                        .labMeasure("A6-borderless-episode", into: $measuredSizes)
                        .accessibilityIdentifier("lab-a6-borderless-episode")

                        // A6-2: Matched Native .card Episode Card (strictly 336pt width — zero gray side gap)
                        Button {} label: {
                            VStack(alignment: .leading, spacing: 8) {
                                episodeThumbnailWithProgress(image: ensemble.image)
                                    .clipped()
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("S1, E1 · Contact (.card)")
                                        .font(.callout.weight(.semibold))
                                        .lineLimit(1)
                                    Text("52 min · Unified native card")
                                        .font(.caption).foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 12)
                                .padding(.bottom, 12)
                            }
                            .frame(width: 336, alignment: .leading)
                        }
                        .buttonStyle(.card)
                        .focused($focusedCard, equals: "A6-card-episode")
                        .labMeasure("A6-card-episode", into: $measuredSizes)
                        .accessibilityIdentifier("lab-a6-card-episode")
                    }
                    .padding(.vertical, 10)
                }

                // Row 2: Stream Cards (Ref 08_Stream_Picker.jpg) & Settings Tiles (Ref settings1.png)
                VStack(alignment: .leading, spacing: 10) {
                    Text("A6-3 & A6-4 · Stream Cards (.card vs Manual White-Flip) & Settings Tiles / Category (Ref settings1.png)")
                        .font(.caption.weight(.bold)).foregroundStyle(.white)

                    HStack(alignment: .top, spacing: 24) {
                        // A6-3: Genuine native .card Stream Card
                        Button {} label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("4K · Dolby Vision")
                                    .font(.headline.weight(.bold))
                                    .lineLimit(1)
                                Text("Atmos · 6.37 GB")
                                    .font(.callout.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Text("Newznab · C76 · Cached")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(width: 340, alignment: .leading)
                            .padding(18)
                        }
                        .buttonStyle(.card)
                        .buttonBorderShape(.roundedRectangle(radius: 18))
                        .focused($focusedCard, equals: "A6-native-stream-card")
                        .labMeasure("A6-native-stream-card", into: $measuredSizes)
                        .accessibilityIdentifier("lab-a6-native-stream-card")

                        // A6-3 Baseline: Current AuraTV Manual White-Flip Stream Card Mirror
                        let isBaselineStreamFocused = focusedCard == "A6-baseline-stream-card"
                        Button {} label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("4K · Dolby Vision (Manual Flip)")
                                    .font(.system(size: 19, weight: .bold))
                                    .foregroundStyle(isBaselineStreamFocused ? Color.black : Color.white)
                                    .lineLimit(1)
                                Text("Atmos · 6.37 GB")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(isBaselineStreamFocused ? Color.black.opacity(0.76) : Color.white.opacity(0.78))
                                    .lineLimit(1)
                                Text("Newznab · C76 · Baseline")
                                    .font(.system(size: 14))
                                    .foregroundStyle(isBaselineStreamFocused ? Color.black.opacity(0.58) : AuraColorSystem.metadataGray)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 16)
                            .frame(width: 360, height: 124, alignment: .leading)
                            .background(
                                isBaselineStreamFocused ? Color.white : Color.white.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                            .auraNativeArtworkFocusShape(cornerRadius: 16)
                        }
                        .buttonStyle(.borderless)
                        .focused($focusedCard, equals: "A6-baseline-stream-card")
                        .accessibilityIdentifier("lab-a6-baseline-stream-card")

                        // A6-4a: Genuine native .card Settings Summary Tile (Ref settings1.png right-column card)
                        Button {} label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Turn on")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("Preferred Languages")
                                    .font(.callout.weight(.semibold))
                                    .lineLimit(1)
                                Text("Native .card Settings Tile")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(width: 280, alignment: .leading)
                            .padding(18)
                        }
                        .buttonStyle(.card)
                        .buttonBorderShape(.roundedRectangle(radius: 18))
                        .focused($focusedCard, equals: "A6-native-settings-tile")
                        .accessibilityIdentifier("lab-a6-native-settings-tile")

                        // A6-4b: Native Settings Left-Column Category Row (.bordered capsule — single focus highlight)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Settings Sidebar Row (.bordered)")
                                .font(.caption2).foregroundStyle(.secondary)
                            Button {} label: {
                                Label("Subtitles", systemImage: "captions.bubble")
                                    .font(.callout.weight(.medium))
                                    .frame(width: 220, alignment: .leading)
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .controlSize(.small)
                            .focused($focusedCard, equals: "A6-settings-category")
                            .accessibilityIdentifier("lab-a6-settings-category")
                        }
                    }
                    .padding(.vertical, 10)
                }

                // Row 3: Circular Cast Portraits (150×150) — Empirically Testing Circular Focus Shape vs Square Slab!
                VStack(alignment: .leading, spacing: 10) {
                    Text("A6-5 · Circular Cast Portraits (150×150): Testing Circular Focus Geometry vs Rounded-Square Slab")
                        .font(.caption.weight(.bold)).foregroundStyle(.white)

                    HStack(alignment: .top, spacing: 44) {
                        // A6-5a: Label INSIDE .borderless (Phase 12.1-A variant — known to emit rounded-square focus slab!)
                        Button {} label: {
                            VStack(spacing: 8) {
                                if let img = nativeCast.image {
                                    Image(uiImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 150, height: 150, alignment: .top)
                                        .auraNativeCircularArtworkFocusShape()
                                }
                                Text("A6-5a · Text Inside .borderless")
                                    .font(.caption.weight(.semibold)).foregroundStyle(.white)
                                Text("2× Top · Known Square Slab")
                                    .font(.system(size: 13).monospacedDigit()).foregroundStyle(.orange)
                            }
                        }
                        .buttonStyle(.borderless)
                        .focused($focusedCard, equals: "A6-cast-native")
                        .accessibilityIdentifier("lab-a6-cast-native")

                        // A6-5b: Portrait-Only .borderless + .buttonBorderShape(.circle) (Label below button)
                        VStack(spacing: 8) {
                            Button {} label: {
                                if let img = nativeCast.image {
                                    Image(uiImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 150, height: 150, alignment: .top)
                                        .clipShape(Circle())
                                        .contentShape(.hoverEffect, Circle())
                                }
                            }
                            .buttonStyle(.borderless)
                            .buttonBorderShape(.circle)
                            .focused($focusedCard, equals: "A6-cast-circle-border")
                            .accessibilityIdentifier("lab-a6-cast-circle-border")
                            .accessibilityLabel("A6-5b Portrait-Only .borderless + .circle")

                            Text("A6-5b · .borderless + .circle")
                                .font(.caption.weight(.semibold)).foregroundStyle(.white)
                            Text("Dec: \(nativeCast.telemetry.decodedWidth)×\(nativeCast.telemetry.decodedHeight)px · Crown Intact")
                                .font(.system(size: 13).monospacedDigit()).foregroundStyle(.green)
                        }

                        // A6-5c: Portrait-Only .card + .buttonBorderShape(.circle) (Pure Native Circular Card)
                        VStack(spacing: 8) {
                            Button {} label: {
                                if let img = nativeCast.image {
                                    Image(uiImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 150, height: 150, alignment: .top)
                                        .clipShape(Circle())
                                }
                            }
                            .buttonStyle(.card)
                            .buttonBorderShape(.circle)
                            .focused($focusedCard, equals: "A6-cast-card-circle")
                            .accessibilityIdentifier("lab-a6-cast-card-circle")
                            .accessibilityLabel("A6-5c Portrait-Only .card + .circle")

                            Text("A6-5c · .card + .circle")
                                .font(.caption.weight(.semibold)).foregroundStyle(.white)
                            Text("Pure Native Circular Card")
                                .font(.system(size: 13).monospacedDigit()).foregroundStyle(.green)
                        }

                        // A6-5d: Current Baseline (1× Center Pre-Crop)
                        VStack(spacing: 8) {
                            Button {} label: {
                                if let img = baselineCast.image {
                                    Image(uiImage: img)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 150, height: 150, alignment: .top)
                                        .auraNativeCircularArtworkFocusShape()
                                }
                            }
                            .buttonStyle(.borderless)
                            .buttonBorderShape(.circle)
                            .focused($focusedCard, equals: "A6-cast-baseline")
                            .accessibilityIdentifier("lab-a6-cast-baseline")
                            .accessibilityLabel("A6-5d Baseline 1x Center-Cropped Cast")

                            Text("A6-5d · Baseline 1× Center")
                                .font(.caption.weight(.semibold)).foregroundStyle(.white)
                            Text("Dec: \(baselineCast.telemetry.decodedWidth)×\(baselineCast.telemetry.decodedHeight)px · 33% V-Crop")
                                .font(.system(size: 13).monospacedDigit()).foregroundStyle(.orange)
                        }
                    }
                    .padding(.vertical, 12)
                }
            }
            .padding(.vertical, 18)
            .padding(.horizontal, 14)
        }
        .defaultFocus($focusedCard, "A6-borderless-media")
        .onAppear {
            if focusedCard == nil { focusedCard = "A6-borderless-media" }
        }
    }

    private func episodeThumbnailWithProgress(image: UIImage) -> some View {
        ZStack(alignment: .bottomLeading) {
            Image(uiImage: image)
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
    }
}

// MARK: - Experiment A7: Artwork Composition & Density (Solves IMG_5505 / IMG_5506 + Single-Variable Isolation)

private struct LabExperimentA7ArtworkCompositionView: View {
    @State private var fixtureKind: LabArtworkFixtureKind = .multiPersonEnsemble
    @State private var selectedModeIndex: Int = 0
    // Mode 6 Single-Variable Isolation controls (change ONE variable at a time!)
    @State private var isoHighResSource: Bool = false       // false = w780, true = w1920
    @State private var isoTwoXDecode: Bool = false          // false = 1x, true = 2x
    @State private var isoTopAlignedNoPreCrop: Bool = false // false = center pre-crop, true = top-aligned no pre-crop
    @State private var isoHeroHeight: CGFloat = 492         // 492pt -> 760pt -> 1080pt
    @FocusState private var focusedControl: String?

    private let modes = [
        "1. Existing Shallow Strip (492pt, w780, 1× Center)",
        "2. Full-Image 16:9 Backdrop (Zero Crop, 2×)",
        "3. Tall Backdrop Extending Behind Cards (Top-Aligned, 2×)",
        "4. Top-Aligned Aspect-Fill (No Pre-Crop, 2×)",
        "5. Aspect-Fit vs Aspect-Fill + 1× vs 2× Sharpness",
        "6. Single-Variable Isolation (Source / Scale / Crop / Height)"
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

        // Single-variable isolation computation (Mode 6)
        let isoSourceSize: CGSize = {
            if fixtureKind == .portraitCast {
                return isoHighResSource ? CGSize(width: 600, height: 900) : CGSize(width: 300, height: 450)
            }
            return isoHighResSource ? CGSize(width: 1920, height: 1080) : CGSize(width: 780, height: 439)
        }()
        let isoDecodeScale: CGFloat = isoTwoXDecode ? 2.0 : 1.0
        let isoTargetWidth = min(isoSourceSize.width, 1920)
        let isoTargetHeight = isoTargetWidth * (isoHeroHeight / 1920.0)
        let isoDecoded = LabDiagnosticImageDecoder.decodeDiagnosticVariant(
            jpegData: fixture.jpegData,
            sourceLogicalSize: isoSourceSize,
            targetSize: CGSize(width: isoTargetWidth, height: isoTargetHeight),
            decodeScale: isoDecodeScale,
            centerPreCrop: !isoTopAlignedNoPreCrop
        )
        let isoTelemetry = LabDiagnosticImageDecoder.computeTelemetry(
            sourceSize: isoSourceSize,
            decodedSize: CGSize(width: isoDecoded.telemetry.decodedWidth, height: isoDecoded.telemetry.decodedHeight),
            destinationSize: CGSize(width: 1920, height: isoHeroHeight),
            preCroppedToDestinationAspect: !isoTopAlignedNoPreCrop
        )

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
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

            HStack(spacing: 8) {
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

            Text("Fixture Disclosure: Offline calibrated vector charts + bundled repo Top Shelf emblem (no live TMDB/photographic stills offline).")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.68))

            // Preview Canvas (scaled proportionally to fit within 1800×640 laboratory frame)
            Group {
                switch selectedModeIndex {
                case 0:
                    VStack(alignment: .leading, spacing: 10) {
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
                    VStack(alignment: .leading, spacing: 10) {
                        Text("FULL-IMAGE 16:9 BACKDROP (ZERO CROP, 2×): \(fullBackdropDecoded.telemetry.summaryLine)")
                            .font(.caption.monospacedDigit()).foregroundStyle(.green)
                            .accessibilityIdentifier("lab-a7-telemetry")
                        if let img = fullBackdropDecoded.image {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 1280, height: 520)
                                .background(Color.black)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                case 2:
                    VStack(alignment: .leading, spacing: 10) {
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
                        .frame(width: 1280, height: 506, alignment: .top)
                        .background(Color.black)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                case 3:
                    VStack(alignment: .leading, spacing: 10) {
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
                case 4:
                    VStack(alignment: .leading, spacing: 12) {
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
                default:
                    // Mode 6: Independent Single-Variable Isolation
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Button(isoHighResSource ? "Source: 1920w" : "Source: w780") {
                                isoHighResSource.toggle()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .focused($focusedControl, equals: "iso-source")
                            .accessibilityIdentifier("lab-a7-iso-source")

                            Button(isoTwoXDecode ? "Scale: 2×" : "Scale: 1×") {
                                isoTwoXDecode.toggle()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .focused($focusedControl, equals: "iso-scale")
                            .accessibilityIdentifier("lab-a7-iso-scale")

                            Button(isoTopAlignedNoPreCrop ? "Crop: Top-Aligned" : "Crop: Center Pre-Crop") {
                                isoTopAlignedNoPreCrop.toggle()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .focused($focusedControl, equals: "iso-crop")
                            .accessibilityIdentifier("lab-a7-iso-crop")

                            Button("Height: \(Int(isoHeroHeight))pt") {
                                if isoHeroHeight < 600 {
                                    isoHeroHeight = 760
                                } else if isoHeroHeight < 900 {
                                    isoHeroHeight = 1080
                                } else {
                                    isoHeroHeight = 492
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .focused($focusedControl, equals: "iso-height")
                            .accessibilityIdentifier("lab-a7-iso-height")
                        }

                        Text("SINGLE-VARIABLE ISOLATION: \(isoTelemetry.summaryLine)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(isoTelemetry.verticalCropPercent < 30 && isoTelemetry.effective4KUpscale <= 2.2 ? Color.green : Color.orange)
                            .accessibilityIdentifier("lab-a7-telemetry")

                        let previewHeight = min(440, 1280 * (isoHeroHeight / 1920.0))
                        if let img = isoDecoded.image {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 1280, height: previewHeight, alignment: isoTopAlignedNoPreCrop ? .top : .center)
                                .clipped()
                                .background(Color.black)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                }
            }
            .padding(14)
            .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .defaultFocus($focusedControl, "mode-0")
        .onAppear {
            if focusedControl == nil { focusedControl = "mode-0" }
        }
    }
}

// MARK: - Experiment A8: Player Menu Placement & Dynamic Geometry Strategy (Typed Pairwise Collision Engine)

private struct LabExperimentA8PlayerPlacementView: View {
    @State private var useProposedGeometry: Bool = false
    @State private var useLargeTrackInventory: Bool = false
    @State private var multilineArabicStress: Bool = false
    @State private var stageSize: CGSize = .zero
    @State private var hudButtonRect: CGRect = .zero
    @State private var popoverRect: CGRect = .zero
    @State private var subtitleRect: CGRect = .zero
    @State private var timelineRect: CGRect = .zero
    @FocusState private var focusedToggle: String?

    private var tracks: [LabSubtitleTrackFixture] {
        useLargeTrackInventory ? LabSharedFixtures.largeInventoryTracks : LabSharedFixtures.standardTracks
    }

    var body: some View {
        let report = LabClearanceGeometry.evaluate(
            stageSize: stageSize,
            popoverRect: popoverRect,
            hudButtonsRect: hudButtonRect,
            subtitleRect: subtitleRect,
            timelineRect: timelineRect,
            focusVerticalExpansionPadding: 4
        )
        let bottomClearance = report.popoverVsHUD.verticalGap
        let subtitleClearance = report.subtitleVsHUD.verticalGap

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button(useProposedGeometry ? "Strategy: PROPOSED Dynamic" : "Strategy: CURRENT Fixed (Collision)") {
                    useProposedGeometry.toggle()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .focused($focusedToggle, equals: "mode")
                .accessibilityIdentifier("lab-a8-toggle-strategy")
                .accessibilityValue(useProposedGeometry ? "proposed" : "baseline")

                Button(useLargeTrackInventory ? "Inventory: 18 Tracks" : "Inventory: 4 Tracks") {
                    useLargeTrackInventory.toggle()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .focused($focusedToggle, equals: "inventory")
                .accessibilityIdentifier("lab-a8-toggle-inventory")
                .accessibilityValue("\(tracks.count)")

                Button(multilineArabicStress ? "Sub: 2-Line Arabic AX1" : "Sub: 1-Line Arabic") {
                    multilineArabicStress.toggle()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .focused($focusedToggle, equals: "multiline")
                .accessibilityIdentifier("lab-a8-toggle-multiline")
                .accessibilityValue(multilineArabicStress ? "multiline" : "singleline")

                Spacer()

                Text(String(
                    format: "Menu->HUD: %+.0fpt | Sub->HUD: %+.0fpt | Menu∩Sub: %.0f | TopSafe: %.0fpt | %@",
                    bottomClearance,
                    subtitleClearance,
                    report.popoverVsSubtitle.intersectionArea,
                    report.popoverTopSafeClearance,
                    report.isCollisionFree ? "CLEAR" : "COLLISION"
                ))
                .font(.caption2.monospacedDigit().weight(.bold))
                .foregroundStyle(report.isCollisionFree ? Color.green : Color.red)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.78), in: Capsule())
                .accessibilityIdentifier("lab-a8-clearance-telemetry")
                .accessibilityValue(report.encodedKeyValues)
            }

            // Full-scale proportional player simulation frame with REAL focusable HUD buttons & pairwise CGRect probes
            GeometryReader { geo in
                let measuredHUDHeight = hudButtonRect.height > 1 ? hudButtonRect.height : (useProposedGeometry ? 56 : 66)
                let timelineBottom: CGFloat = 32
                let timelineHeight: CGFloat = 52
                let buttonRowGap: CGFloat = 18
                let hudRowTop = timelineBottom + timelineHeight + buttonRowGap + measuredHUDHeight
                let popoverBottom: CGFloat = useProposedGeometry ? (hudRowTop + 22) : (hudRowTop - 16)
                let popoverMaxHeight = max(220, geo.size.height - popoverBottom - 28)
                let listScrollHeight = min(CGFloat(tracks.count) * 42, max(120, popoverMaxHeight - 135))
                let subtitleBottom: CGFloat = useProposedGeometry ? (hudRowTop + 22) : (timelineBottom + timelineHeight + 10)

                ZStack(alignment: .bottomTrailing) {
                    Color.black.opacity(0.28)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { stageSize = $0 }

                    // Simulated Arabic Subtitle Line (1-line or 2-line Arabic AX1 stress; safe lane in Proposed mode)
                    Text(multilineArabicStress
                         ? "يا (007) أنا ضابط الإعاشة في MI6، وهذه ترجمة عربية من سطرين لاختبار المسافات."
                         : "لا أعتقد أن هذا مجرد صدفة.")
                        .font(.system(size: multilineArabicStress ? 34 : 30, weight: .medium))
                        .multilineTextAlignment(.center)
                        .lineLimit(multilineArabicStress ? 2 : 1)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .frame(maxWidth: useProposedGeometry ? min(680, max(360, geo.size.width - 620)) : 920)
                        .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 8))
                        .environment(\.layoutDirection, .rightToLeft)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("a8Stage")) } action: { subtitleRect = $0 }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: useProposedGeometry ? .bottomLeading : .bottom)
                        .padding(.leading, useProposedGeometry ? 64 : 0)
                        .padding(.bottom, subtitleBottom)

                    // Simulated Bottom HUD Timeline + Real Focusable 5 Controls
                    VStack(spacing: buttonRowGap) {
                        HStack {
                            Button {} label: {
                                Image(systemName: "pause.fill")
                                    .font(.system(size: 20, weight: .medium))
                                    .frame(width: 30, height: 30)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)
                            .controlSize(.small)
                            .focused($focusedToggle, equals: "hud-pause")
                            .accessibilityIdentifier("lab-a8-hud-pause")

                            Spacer()

                            HStack(spacing: 16) {
                                ForEach(["captions.bubble", "textformat", "waveform", "list.bullet.rectangle", "info.circle"], id: \.self) { sym in
                                    Button {} label: {
                                        Image(systemName: sym)
                                            .font(.system(size: 19, weight: .medium))
                                            .frame(width: useProposedGeometry ? 30 : 38, height: useProposedGeometry ? 30 : 38)
                                    }
                                    .buttonStyle(.glass)
                                    .buttonBorderShape(.circle)
                                    .controlSize(useProposedGeometry ? .small : .regular)
                                    .focused($focusedToggle, equals: "hud-\(sym)")
                                    .accessibilityIdentifier("lab-a8-hud-\(sym)")
                                }
                            }
                        }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("a8Stage")) } action: { hudButtonRect = $0 }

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
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("a8Stage")) } action: { timelineRect = $0 }
                    }
                    .padding(.horizontal, 52)
                    .padding(.bottom, timelineBottom)

                    // Compact Anchored Subtitle Popover (Tight intrinsic height for 4 tracks; bounded scroll for 18 tracks)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Subtitles (\(tracks.count) tracks)")
                                .font(.system(size: 19, weight: .bold)).foregroundStyle(.white)
                            Spacer()
                            Text(report.isCollisionFree ? "Clear +\(Int(bottomClearance))pt" : "OVERLAP \(Int(bottomClearance))pt")
                                .font(.system(size: 13, weight: .bold).monospacedDigit())
                                .foregroundStyle(report.isCollisionFree ? Color.green : Color.red)
                        }
                        ScrollView(.vertical) {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(tracks) { tr in
                                    HStack {
                                        Text(tr.title).font(.system(size: 16)).foregroundStyle(.white).lineLimit(1)
                                        Spacer()
                                        if let b = tr.badge { Text(b).font(.system(size: 13)).foregroundStyle(.secondary) }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(useProposedGeometry ? Color.clear : Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                        .frame(height: listScrollHeight)

                        Divider().overlay(Color.white.opacity(0.16))
                        Text("Subtitle Sync (+0.00 s) · Text Encoding >")
                            .font(.system(size: 15)).foregroundStyle(.white.opacity(0.82))
                    }
                    .padding(14)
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
                            .stroke(report.isCollisionFree ? Color.green.opacity(0.55) : Color.red.opacity(0.80), lineWidth: 2)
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

// MARK: - Experiment A9: Typography & Accessibility (Unclamped Dynamic Type + Real System A11y Readout + Arabic/English Stress)

private struct LabExperimentA9TypographyA11yView: View {
    @Environment(\.dynamicTypeSize) private var systemDynamicType
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.colorSchemeContrast) private var systemContrast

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
        let effectiveReduceTransparency = systemReduceTransparency || simulateReduceTransparency
        let effectiveHighContrast = (systemContrast == .increased) || simulateHighContrast

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ForEach(dynamicSizes, id: \.0) { label, size in
                    Button(label) { dynamicSize = size }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .focused($focusedBtn, equals: label)
                        .accessibilityIdentifier("lab-a9-size-\(label.replacingOccurrences(of: " ", with: "").lowercased())")
                        .accessibilityAddTraits(dynamicSize == size ? .isSelected : [])
                }
                Button(simulateReduceTransparency ? "[Sim] Reduce Transp: ON" : "[Sim] Reduce Transp: OFF") {
                    simulateReduceTransparency.toggle()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .focused($focusedBtn, equals: "sim-rt")
                .accessibilityIdentifier("lab-a9-reduce-transparency")
                .accessibilityValue(simulateReduceTransparency ? "ON" : "OFF")

                Button(simulateHighContrast ? "[Sim] High Contrast: ON" : "[Sim] High Contrast: OFF") {
                    simulateHighContrast.toggle()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .focused($focusedBtn, equals: "sim-hc")
                .accessibilityIdentifier("lab-a9-high-contrast")
                .accessibilityValue(simulateHighContrast ? "ON" : "OFF")
            }

            // Truthful System Accessibility Readout (distinguished from [Sim] toggles above)
            Text("System Env (Live): DynamicType=\(String(describing: systemDynamicType)) | ReduceMotion=\(systemReduceMotion ? "ON" : "OFF") | ReduceTransp=\(systemReduceTransparency ? "ON" : "OFF") | Contrast=\(systemContrast == .increased ? "High" : "Standard") | Preview=\(String(describing: dynamicSize))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.68), in: Capsule())
                .accessibilityIdentifier("lab-a9-system-a11y-status")

            ScrollView(.vertical, showsIndicators: false) {
                HStack(alignment: .top, spacing: 24) {
                    // Column 1: Genuine Native Semantic Text Styles (Unclamped Dynamic Type, zero truncation at AX1)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("A9-1 · Native Semantic Text Styles (Scales With Dynamic Type)")
                            .font(.caption.weight(.bold)).foregroundStyle(.green)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("lab-a9-comparison-grid")

                        Text("Section Header (.title3 bold)").font(.title3.weight(.bold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Primary Row / Stream (.headline)").font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Card Title / Body (.callout semibold)").font(.callout.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Metadata / Action (.caption semibold)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Badge / Micro (.caption2 bold)").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Divider().overlay(Color.white.opacity(0.18))

                        Text("Arabic RTL & Mixed Stress:").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.75))
                        Text("يا (007) أنا ضابط الإعاشة في MI6! هل هذا حقيقي؟")
                            .font(.callout.weight(.medium))
                            .fixedSize(horizontal: false, vertical: true)
                            .environment(\.layoutDirection, .rightToLeft)
                        Text("العربية · Bander Alhlbaney · BluRay 2160p HDR10+ · [RD+] Torrentio · MediaFusion")
                            .font(.caption)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        effectiveReduceTransparency ? AnyShapeStyle(AuraColorSystem.reducedTransparencySurface) : AnyShapeStyle(.regularMaterial),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Color.white.opacity(effectiveHighContrast ? 0.58 : 0.14), lineWidth: effectiveHighContrast ? 2 : 1)
                    )

                    // Column 2: Current AuraTV Fixed Typography Baseline
                    VStack(alignment: .leading, spacing: 10) {
                        Text("A9-2 · Current AuraTV Typography Baseline (Fixed Sizes & Broken Metadata Scaling)")
                            .font(.caption.weight(.bold)).foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("PlaybackStatsOverlay Header (16pt fixed)").font(.system(size: 16, weight: .bold))
                        Text("PlaybackStatsOverlay Row (13pt fixed — sub-10-foot)").font(.system(size: 13)).foregroundStyle(.secondary)
                        Text("StreamPickerCard Headline (19pt) / Source (14pt)").font(.system(size: 19, weight: .bold))
                        Text("[RD+] Torrentio · Skyfall.2012.2160p.UHD.BluRay.REMUX.TrueHD.7.1.Atmos")
                            .font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)

                        Divider().overlay(Color.white.opacity(0.18))

                        Text("Production AuraMediaMetadataLineView (@ScaledMetric=0 bug — does NOT scale):")
                            .font(.caption2).foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                        AuraMediaMetadataLineView(year: "2026", rating: 8.7, genre: "Drama, Crime")

                        Text("Long Subtitle Track Label (22pt fixed, 1-line clip):")
                            .font(.caption2).foregroundStyle(.white.opacity(0.75))
                        Text("Arabic · RaYY00aN · BluRay 2160p REMUX SDR Extended Director's Cut Forced SDH")
                            .font(.system(size: 22, weight: .medium)).lineLimit(1)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        effectiveReduceTransparency ? AnyShapeStyle(AuraColorSystem.reducedTransparencySurface) : AnyShapeStyle(Color.black.opacity(0.60)),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Color.white.opacity(effectiveHighContrast ? 0.58 : 0.14), lineWidth: effectiveHighContrast ? 2 : 1)
                    )
                }
                .dynamicTypeSize(dynamicSize)
                .padding(.bottom, 16)
            }
        }
        .defaultFocus($focusedBtn, "Large (Default)")
        .onAppear {
            if focusedBtn == nil { focusedBtn = "Large (Default)" }
        }
    }
}
#endif
