import Foundation
import AppKit

/// Headless macOS AppKit compositor generating all 6 lossless 3840x2160 Control Laboratory
/// side-by-side comparison sheets in bounded parallel via GCD.

struct SheetSpec {
    let title: String
    let tiles: [(String, String)]
    let outPath: String
}

let rootDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "lab_screenshots"
let targetIndex: Int? = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2]) : nil
let indDir = "\(rootDir)/individual"
let cmpDir = "\(rootDir)/comparisons"
try FileManager.default.createDirectory(atPath: cmpDir, withIntermediateDirectories: true)

let specs: [SheetSpec] = [
    SheetSpec(
        title: "AuraTV Phase 12.1-A1 Control Lab — Experiment A1 (Circular HUD: .glass, .glass(.clear), .plain, Popover & Restore)",
        tiles: [
            ("A1-3 · .glass 52x52 Focused (Dark Art)", "\(indDir)/A1_01_CircularHUD_Dark.png"),
            ("A1-4 · .glass(.clear) Focused (Dark Art)", "\(indDir)/A1_02_GlassClearFocused_Dark.png"),
            ("A1-6 · .plain + .circle Focused (Dark Art)", "\(indDir)/A1_03_PlainCircleFocused_Dark.png"),
            ("A1-3 · Inline Popover Opened", "\(indDir)/A1_04_PopoverOpened.png"),
            ("A1-3 · Popover Dismissed & Focus Restored", "\(indDir)/A1_05_CircularHUD_PopoverAndFocusRestored.png"),
            ("A1-3 · .glass 52x52 Focused (Bright Art)", "\(indDir)/A1_06_CircularHUD_Bright.png")
        ],
        outPath: "\(cmpDir)/Lab_Comparison_01_A1_CircularHUD.png"
    ),
    SheetSpec(
        title: "AuraTV Phase 12.1-A1 Control Lab — Experiment A2 (Subtitles 12-Track Parity, Native Menu/Picker, Scroll & Audio)",
        tiles: [
            ("A2 · Subtitles Side-by-Side (12 Realistic Tracks)", "\(indDir)/A2_01_MenuRows_Comparison.png"),
            ("A2-1 · Genuine Native SwiftUI Menu (Subtitles)", "\(indDir)/A2_02_NativeMenu_Opened.png"),
            ("A2-6 · Genuine Native Picker(.menu) Opened", "\(indDir)/A2_03_NativePicker_Opened.png"),
            ("A2-3 · Flat Full-Row Focus (Selected != Focused)", "\(indDir)/A2_04_FlatRows_SelectedVsFocused.png"),
            ("A2-3 · Scrolled Past 12 Tracks to Subtitle Sync", "\(indDir)/A2_05_FlatRows_ScrolledToSync.png"),
            ("A2-1 · Separate Audio Domain Native Menu Opened", "\(indDir)/A2_07_Audio_NativeMenu_Opened.png")
        ],
        outPath: "\(cmpDir)/Lab_Comparison_02_A2_SubtitlesAndAudio.png"
    ),
    SheetSpec(
        title: "AuraTV Phase 12.1-A1 Control Lab — Experiment A3 (6 Glass/Material Surfaces Across All 6 Controlled Environments)",
        tiles: [
            ("A3 · Pure Black (#000000)", "\(indDir)/A3_00_Materials_Black.png"),
            ("A3 · Dark Cinematic Artwork (Still)", "\(indDir)/A3_01_Materials_Dark.png"),
            ("A3 · Bright Artwork (Still)", "\(indDir)/A3_02_Materials_Bright.png"),
            ("A3 · Saturated Artwork (Still)", "\(indDir)/A3_03_Materials_Saturated.png"),
            ("A3 · Representative Video Frame (Still)", "\(indDir)/A3_04_Materials_VideoStill.png"),
            ("A3 · Live AVPlayer Looping Video", "\(indDir)/A3_05_Materials_LiveVideo.png")
        ],
        outPath: "\(cmpDir)/Lab_Comparison_03_A3_Materials_6Envs.png"
    ),
    SheetSpec(
        title: "AuraTV Phase 12.1-A1 Control Lab — Experiments A4 (Play Capsules) & A5 (Seasons 8/38 + Unrestricted Picker)",
        tiles: [
            ("A4-2 · Compact minW=52 Focused", "\(indDir)/A4_01_PlayCapsules_Dark.png"),
            ("A4-0 · Truly Unmodified Intrinsic .glass Focused", "\(indDir)/A4_02_IntrinsicUnmodifiedFocused.png"),
            ("A4-4 · Baseline Icon-Only Play Focused (Verified)", "\(indDir)/A4_03_PlayCapsules_BaselineFocused.png"),
            ("A5-6 · 8 Seasons (.bordered Selected != Focused)", "\(indDir)/A5_01_Seasons_8.png"),
            ("A5 · 38 Seasons Stress (Focus Inside Row)", "\(indDir)/A5_02_Seasons_38.png"),
            ("A6-1/A6-2 · Matched 336pt Episode .borderless/.card", "\(indDir)/A6_01_CardsAndCast_Dark.png")
        ],
        outPath: "\(cmpDir)/Lab_Comparison_04_A4_A5_PlayAndSeasons.png"
    ),
    SheetSpec(
        title: "AuraTV Phase 12.1-A1 Control Lab — Experiments A6 (Stream/Settings/Circular Cast) & A7 (Artwork Modes 1-4)",
        tiles: [
            ("A6-3/A6-4 · Stream .card & Settings Tile Focused", "\(indDir)/A6_02_StreamAndSettingsCardFocused.png"),
            ("A6-5b · Circular Cast .borderless + .circle Focused", "\(indDir)/A6_03_CircularCastFocused.png"),
            ("A7 Mode 1 · Shallow 492pt w780 1x Center Baseline", "\(indDir)/A7_01_Artwork_Mode1_ShallowBaseline.png"),
            ("A7 Mode 2 · Full-Image 16:9 Backdrop (Zero Crop)", "\(indDir)/A7_02_Artwork_Mode2_FullBackdrop.png"),
            ("A7 Mode 3 · Tall 760pt Top-Aligned 2x Backdrop", "\(indDir)/A7_03_Artwork_Mode3_TallBackdrop.png"),
            ("A7 Mode 4 · Top-Aligned vs Center Pre-Crop (492pt)", "\(indDir)/A7_04_Artwork_Mode4_TopAlignedVsCenter.png")
        ],
        outPath: "\(cmpDir)/Lab_Comparison_05_A6_A7_CardsAndArtwork.png"
    ),
    SheetSpec(
        title: "AuraTV Phase 12.1-A1 Control Lab — Experiments A7 (Isolation/Bundled), A8 (Typed Clearance) & A9 (AX1 A11y)",
        tiles: [
            ("A7 Mode 6 · Single-Variable Isolation (Crop Only)", "\(indDir)/A7_06_Artwork_Mode6_SingleVariableIsolation.png"),
            ("A7 · Bundled Repo Textured Asset (Top Shelf Wide)", "\(indDir)/A7_07_Artwork_BundledAsset.png"),
            ("A8 · Current Fixed Offsets (Typed Collision)", "\(indDir)/A8_01_Placement_CurrentCollision.png"),
            ("A8 · Proposed Dynamic Clearance (Compact 4-Track)", "\(indDir)/A8_02_Placement_ProposedClearance.png"),
            ("A8 · Proposed Clearance (18 Tracks + 2-Line Arabic)", "\(indDir)/A8_03_Placement_ProposedLargeInventory.png"),
            ("A9 · AX1 + [Sim] Reduce Transp & High Contrast", "\(indDir)/A9_03_TypeA11y_ReduceTransHighContrast.png")
        ],
        outPath: "\(cmpDir)/Lab_Comparison_06_A7_A8_A9_IsolationPlacementA11y.png"
    )
]

func renderSheet(_ spec: SheetSpec) -> String? {
    let sheetW = 3840
    let sheetH = 2160
    let cols = 3
    let rows = 2
    let margin = 24
    let topBarH = 74
    let labelH = 40
    let cellW = (sheetW - margin * (cols + 1)) / cols
    let cellH = (sheetH - topBarH - margin * (rows + 1)) / rows
    let imgAreaH = cellH - labelH

    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: sheetW,
        pixelsHigh: sheetH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ), let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
        return "Failed to allocate bitmap context for \(spec.outPath)"
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    NSColor(calibratedWhite: 0.05, alpha: 1.0).setFill()
    NSRect(x: 0, y: 0, width: sheetW, height: sheetH).fill()

    let titleAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.boldSystemFont(ofSize: 30),
        .foregroundColor: NSColor.white
    ]
    (spec.title as NSString).draw(at: NSPoint(x: margin, y: sheetH - 54), withAttributes: titleAttrs)

    let labelAttrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 20, weight: .semibold),
        .foregroundColor: NSColor(calibratedWhite: 0.94, alpha: 1.0)
    ]

    for (idx, tile) in spec.tiles.prefix(cols * rows).enumerated() {
        let col = idx % cols
        let row = idx / cols
        let x = margin + col * (cellW + margin)
        let yTop = sheetH - topBarH - margin - row * (cellH + margin)
        let cellRect = NSRect(x: x, y: yTop - cellH, width: cellW, height: cellH)

        NSColor(calibratedWhite: 0.12, alpha: 1.0).setFill()
        NSBezierPath(roundedRect: cellRect, xRadius: 12, yRadius: 12).fill()

        (tile.0 as NSString).draw(at: NSPoint(x: x + 12, y: yTop - labelH + 10), withAttributes: labelAttrs)

        guard let srcImg = NSImage(contentsOfFile: tile.1) else {
            NSGraphicsContext.restoreGraphicsState()
            return "Missing tile image: \(tile.1)"
        }
        let maxW = CGFloat(cellW - 12)
        let maxH = CGFloat(imgAreaH - 12)
        let drawW = min(maxW, maxH * (16.0 / 9.0))
        let drawH = drawW * (9.0 / 16.0)
        let drawX = CGFloat(x) + (CGFloat(cellW) - drawW) * 0.5
        let drawY = CGFloat(yTop - cellH) + (CGFloat(imgAreaH) - drawH) * 0.5
        srcImg.draw(in: NSRect(x: drawX, y: drawY, width: drawW, height: drawH), from: .zero, operation: .sourceOver, fraction: 1.0)
    }

    ctx.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        return "Failed to encode PNG for \(spec.outPath)"
    }
    do {
        try pngData.write(to: URL(fileURLWithPath: spec.outPath))
        return nil
    } catch {
        return "Failed to write \(spec.outPath): \(error)"
    }
}

let indices: [Int]
if let idx = targetIndex {
    guard specs.indices.contains(idx) else {
        fputs("ERROR: Invalid sheet index \(idx)\n", stderr)
        exit(1)
    }
    indices = [idx]
} else {
    indices = Array(specs.indices)
}

for idx in indices {
    autoreleasepool {
        if let err = renderSheet(specs[idx]) {
            fputs("ERROR: \(err)\n", stderr)
            exit(1)
        }
    }
}
print("Rendered \(indices.count) lossless 3840x2160 comparison sheet(s).")
