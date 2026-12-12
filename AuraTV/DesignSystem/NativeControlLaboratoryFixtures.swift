#if DEBUG || AURATV_CONTROL_LAB
import SwiftUI
import UIKit
import AVFoundation
import CoreVideo
import ImageIO

// MARK: - Phase 12.1-A Diagnostic Laboratory Enums & Launch Arguments

enum LabExperimentID: String, CaseIterable, Identifiable, Hashable, Sendable {
    case a1CircularHUD = "A1"
    case a2MenuRows = "A2"
    case a3GlassMaterials = "A3"
    case a4PlayCapsules = "A4"
    case a5SeasonSelector = "A5"
    case a6CardsAndCast = "A6"
    case a7ArtworkComposition = "A7"
    case a8PlayerPlacement = "A8"
    case a9TypographyA11y = "A9"

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .a1CircularHUD: return "A1 HUD Icons"
        case .a2MenuRows: return "A2 Menus"
        case .a3GlassMaterials: return "A3 Materials"
        case .a4PlayCapsules: return "A4 Play"
        case .a5SeasonSelector: return "A5 Seasons"
        case .a6CardsAndCast: return "A6 Cards"
        case .a7ArtworkComposition: return "A7 Artwork"
        case .a8PlayerPlacement: return "A8 Placement"
        case .a9TypographyA11y: return "A9 Type/A11y"
        }
    }

    var fullTitle: String {
        switch self {
        case .a1CircularHUD: return "Experiment A1 — Native Circular Player Controls"
        case .a2MenuRows: return "Experiment A2 — Native Menu & List Rows"
        case .a3GlassMaterials: return "Experiment A3 — Glass Container Materials"
        case .a4PlayCapsules: return "Experiment A4 — Play, Resume & Rewatch Capsules"
        case .a5SeasonSelector: return "Experiment A5 — Season Selector Candidates"
        case .a6CardsAndCast: return "Experiment A6 — Media Cards & Cast Portraits"
        case .a7ArtworkComposition: return "Experiment A7 — Artwork Composition & Density"
        case .a8PlayerPlacement: return "Experiment A8 — Player Menu Placement & Geometry"
        case .a9TypographyA11y: return "Experiment A9 — Typography & Accessibility"
        }
    }

    static func initialFromProcessArguments(
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> LabExperimentID {
        guard let idx = arguments.firstIndex(of: "-labExperiment"),
              arguments.indices.contains(idx + 1) else {
            return .a1CircularHUD
        }
        let raw = arguments[idx + 1].trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return LabExperimentID(rawValue: raw) ?? .a1CircularHUD
    }
}

enum LabBackdropEnvironment: String, CaseIterable, Identifiable, Hashable, Sendable {
    case pureBlack = "black"
    case darkCinematic = "dark"
    case brightArtwork = "bright"
    case saturatedArtwork = "saturated"
    case videoStillFrame = "videostill"
    case liveVideoPlayback = "livevideo"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pureBlack: return "Black"
        case .darkCinematic: return "Dark Art"
        case .brightArtwork: return "Bright Art"
        case .saturatedArtwork: return "Saturated"
        case .videoStillFrame: return "Video Still"
        case .liveVideoPlayback: return "Live Video"
        }
    }

    var badgeText: String {
        switch self {
        case .pureBlack: return "ENV: PURE BLACK (#000000)"
        case .darkCinematic: return "ENV: DARK CINEMATIC ARTWORK (STILL)"
        case .brightArtwork: return "ENV: BRIGHT ARTWORK (STILL)"
        case .saturatedArtwork: return "ENV: SATURATED ARTWORK (STILL)"
        case .videoStillFrame: return "ENV: REPRESENTATIVE VIDEO FRAME (STILL)"
        case .liveVideoPlayback: return "ENV: LIVE AVPLAYER LOOPING VIDEO"
        }
    }

    static func initialFromProcessArguments(
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> LabBackdropEnvironment {
        guard let idx = arguments.firstIndex(of: "-labBackdrop"),
              arguments.indices.contains(idx + 1) else {
            return .darkCinematic
        }
        let raw = arguments[idx + 1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return LabBackdropEnvironment(rawValue: raw) ?? .darkCinematic
    }
}

enum LabArtworkFixtureKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case multiPersonEnsemble = "Ensemble 16:9"
    case portraitCast = "Cast Portrait 2:3"
    case animatedSeries = "Animated 16:9"
    case brightEdgeSubject = "Bright Edge 16:9"
    case darkNoirEdge = "Dark Noir 16:9"
    case localBundledEmblem = "Bundled Asset"

    var id: String { rawValue }
}

// MARK: - Identical Controlled Menu, Audio & Season Fixtures

struct LabSubtitleTrackFixture: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let detail: String?
    let badge: String?
    let isOff: Bool
}

struct LabAudioTrackFixture: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let codecDetail: String
    let channelBadge: String
    let isDefault: Bool
}

enum LabSharedFixtures {
    /// Realistic subtitle list reflecting latest owner-provided `Subtitle_Selection.png` reference + Section 11 edge cases
    /// (long release names, PGS, SDH, similarly named duplicate tracks, mixed Arabic/English, scrollable depth).
    static let realisticSubtitleTracks: [LabSubtitleTrackFixture] = [
        LabSubtitleTrackFixture(id: "off", title: "Off", detail: nil, badge: nil, isOff: true),
        LabSubtitleTrackFixture(id: "ar-rayy", title: "Arabic · RaYY00aN · BluRay 1080p SDR REMUX", detail: "SubDL", badge: "SRT", isOff: false),
        LabSubtitleTrackFixture(id: "ar-bander", title: "Arabic · Bander Alhlbaney · BluRay 720p Extended", detail: "SubDL", badge: "SRT", isOff: false),
        LabSubtitleTrackFixture(id: "en-pgs-1", title: "English · PGS · ENG (pgssub)", detail: "Embedded", badge: "PGS", isOff: false),
        LabSubtitleTrackFixture(id: "en-pgs-sdh", title: "English · PGS · SDH", detail: "Embedded", badge: "SDH", isOff: false),
        LabSubtitleTrackFixture(id: "ar-pgs-1", title: "Arabic · PGS · ARA (pgssub)", detail: "Embedded", badge: "PGS", isOff: false),
        LabSubtitleTrackFixture(id: "en-pgs-dup1", title: "English · PGS", detail: "Embedded #1", badge: "PGS", isOff: false),
        LabSubtitleTrackFixture(id: "en-pgs-dup2", title: "English · PGS", detail: "Embedded #2", badge: "PGS", isOff: false),
        LabSubtitleTrackFixture(id: "ar-mixed", title: "العربية · ترجمة مدمجة · BluRay 2160p HDR10", detail: "ASS", badge: "ASS", isOff: false),
        LabSubtitleTrackFixture(id: "en-ext-1", title: "English · OpenSubtitles · 2160p WEB-DL H265", detail: "OpenSub", badge: "SRT", isOff: false),
        LabSubtitleTrackFixture(id: "ar-ext-2", title: "Arabic · Wyzie · 4K UHD BluRay Director's Cut", detail: "Wyzie", badge: "SRT", isOff: false),
        LabSubtitleTrackFixture(id: "fr-pgs", title: "French · PGS · Forced Narrative", detail: "Embedded", badge: "Forced", isOff: false)
    ]

    static let standardTracks: [LabSubtitleTrackFixture] = [
        LabSubtitleTrackFixture(id: "ar", title: "Arabic", detail: "Bander Alhlbaney · BluRay 2160p", badge: "SubDL", isOff: false),
        LabSubtitleTrackFixture(id: "en", title: "English", detail: nil, badge: "Embedded", isOff: false),
        LabSubtitleTrackFixture(id: "en-sdh", title: "English (SDH)", detail: nil, badge: "Embedded", isOff: false),
        LabSubtitleTrackFixture(id: "off", title: "Off", detail: nil, badge: nil, isOff: true)
    ]

    static let realisticAudioTracks: [LabAudioTrackFixture] = [
        LabAudioTrackFixture(id: "en-atmos", title: "English · Dolby TrueHD Atmos", codecDetail: "Lossless · 48 kHz · 4.6 Mbps", channelBadge: "7.1", isDefault: true),
        LabAudioTrackFixture(id: "en-ddp", title: "English · Dolby Digital Plus", codecDetail: "E-AC-3 · 640 kbps", channelBadge: "5.1", isDefault: false),
        LabAudioTrackFixture(id: "ar-aac", title: "Arabic · AAC Stereo", codecDetail: "LC-AAC · 256 kbps", channelBadge: "2.0", isDefault: false),
        LabAudioTrackFixture(id: "ja-dts", title: "Japanese · DTS-HD Master Audio", codecDetail: "Lossless · 48 kHz", channelBadge: "5.1", isDefault: false),
        LabAudioTrackFixture(id: "en-commentary", title: "English · Director's Commentary", codecDetail: "AC-3 · 192 kbps", channelBadge: "2.0", isDefault: false)
    ]

    static let largeInventoryTracks: [LabSubtitleTrackFixture] = realisticSubtitleTracks + (1...6).map { idx in
        LabSubtitleTrackFixture(
            id: "ext-extra-\(idx)",
            title: idx % 2 == 0
                ? "Arabic · Release \(idx) · BluRay 1080p SDR"
                : "English · External Provider \(idx) · WEB-DL",
            detail: "Provider \(idx)",
            badge: idx % 3 == 0 ? "OpenSub" : "Wyzie",
            isOff: false
        )
    }

    static let sampleStreamCards: [(id: String, headline: String, detail: String, source: String)] = [
        ("s1", "4K · Dolby Vision", "Atmos · 6.37 GB", "Newznab · C76 · Cached"),
        ("s2", "4K · Dolby Vision", "Atmos · 6.57 GB", "Newznab · FLUX"),
        ("s3", "4K · HDR10", "WEB-DL · 6.56 GB", "Newznab · ETHEL"),
        ("s4", "1080p · Atmos", "WEB-DL · 3.78 GB", "Newznab · playWEB")
    ]
}

// MARK: - Typed Pairwise Player Clearance Geometry (Experiment A8 — Zero String-Hack Assertions)

struct LabClearancePairMetrics: Equatable, Sendable {
    let horizontalOverlap: Bool
    let verticalOverlap: Bool
    let intersectionArea: CGFloat
    /// Positive when upper rect's `maxY` sits above lower rect's `minY`; negative when overlapping vertically.
    let verticalGap: CGFloat
    var collides: Bool { horizontalOverlap && verticalOverlap }
}

struct LabClearanceReport: Equatable, Sendable {
    let popoverVsHUD: LabClearancePairMetrics
    let popoverVsSubtitle: LabClearancePairMetrics
    let subtitleVsHUD: LabClearancePairMetrics
    let subtitleVsTimeline: LabClearancePairMetrics
    let popoverTopSafeClearance: CGFloat
    let popoverTrailingSafeClearance: CGFloat

    var isCollisionFree: Bool {
        !popoverVsHUD.collides
            && !popoverVsSubtitle.collides
            && !subtitleVsHUD.collides
            && !subtitleVsTimeline.collides
            && popoverVsHUD.verticalGap >= 12
            && subtitleVsHUD.verticalGap >= 12
            && popoverTopSafeClearance >= 16
    }

    /// Machine-readable numeric string for deterministic UI test parsing (never relies on `.contains("-")`).
    var encodedKeyValues: String {
        String(
            format: "menuHudGap=%.1f;subHudGap=%.1f;menuSubArea=%.1f;subTimelineGap=%.1f;menuTopSafe=%.1f;menuTrailSafe=%.1f;collides=%d",
            popoverVsHUD.verticalGap,
            subtitleVsHUD.verticalGap,
            popoverVsSubtitle.intersectionArea,
            subtitleVsTimeline.verticalGap,
            popoverTopSafeClearance,
            popoverTrailingSafeClearance,
            isCollisionFree ? 0 : 1
        )
    }
}

enum LabClearanceGeometry {
    nonisolated static func pairMetrics(upper: CGRect, lower: CGRect) -> LabClearancePairMetrics {
        let hOverlap = upper.minX < lower.maxX && lower.minX < upper.maxX
        let vOverlap = upper.minY < lower.maxY && lower.minY < upper.maxY
        let inter = upper.intersection(lower)
        let area: CGFloat = inter.isNull ? 0 : max(0, inter.width) * max(0, inter.height)
        let vGap = lower.minY - upper.maxY
        return LabClearancePairMetrics(
            horizontalOverlap: hOverlap,
            verticalOverlap: vOverlap,
            intersectionArea: area,
            verticalGap: vGap
        )
    }

    nonisolated static func evaluate(
        stageSize: CGSize,
        popoverRect: CGRect,
        hudButtonsRect: CGRect,
        subtitleRect: CGRect,
        timelineRect: CGRect,
        focusVerticalExpansionPadding: CGFloat = 4
    ) -> LabClearanceReport {
        // Account for native tvOS focus vertical expansion around the HUD control strip
        let expandedHUD = hudButtonsRect.insetBy(dx: -4, dy: -focusVerticalExpansionPadding)
        let popVsHUD = pairMetrics(upper: popoverRect, lower: expandedHUD)
        let popVsSub = pairMetrics(upper: popoverRect, lower: subtitleRect)
        let subVsHUD = pairMetrics(upper: subtitleRect, lower: expandedHUD)
        let subVsTimeline = pairMetrics(upper: subtitleRect, lower: timelineRect)
        let topSafe = popoverRect.minY
        let trailSafe = stageSize.width - popoverRect.maxX
        return LabClearanceReport(
            popoverVsHUD: popVsHUD,
            popoverVsSubtitle: popVsSub,
            subtitleVsHUD: subVsHUD,
            subtitleVsTimeline: subVsTimeline,
            popoverTopSafeClearance: topSafe,
            popoverTrailingSafeClearance: trailSafe
        )
    }
}

// MARK: - Diagnostic Artwork Crop & Density Math (Isolated From Production ImageCacheService)

struct LabArtworkDecodeTelemetry: Equatable, Sendable {
    let sourceWidth: Int
    let sourceHeight: Int
    let decodedWidth: Int
    let decodedHeight: Int
    let destinationWidth: CGFloat
    let destinationHeight: CGFloat
    let scaleFactor: CGFloat
    let visibleSourceWidth: CGFloat
    let visibleSourceHeight: CGFloat
    let visibleAreaPercent: Double
    let verticalCropPercent: Double
    let effective4KUpscale: Double

    var summaryLine: String {
        "Src \(sourceWidth)×\(sourceHeight) -> Dec \(decodedWidth)×\(decodedHeight) -> Dest \(Int(destinationWidth))×\(Int(destinationHeight))pt | V-Crop \(String(format: "%.1f", verticalCropPercent))% | Vis \(String(format: "%.1f", visibleAreaPercent))% | 4K Scale \(String(format: "%.2f", effective4KUpscale))×"
    }
}

enum LabDiagnosticImageDecoder {
    /// Computes exact aspect-fill visible source geometry & crop ratios matching Section 16 equations.
    nonisolated static func computeTelemetry(
        sourceSize: CGSize,
        decodedSize: CGSize,
        destinationSize: CGSize,
        preCroppedToDestinationAspect: Bool
    ) -> LabArtworkDecodeTelemetry {
        let srcW = max(sourceSize.width, 1)
        let srcH = max(sourceSize.height, 1)
        let dstW = max(destinationSize.width, 1)
        let dstH = max(destinationSize.height, 1)

        let scale = max(dstW / srcW, dstH / srcH)
        let visW = min(srcW, dstW / scale)
        let visH = min(srcH, dstH / scale)
        let visAreaPct = ((visW * visH) / (srcW * srcH)) * 100.0
        let vCropPct = max(0, (1.0 - (visH / srcH)) * 100.0)

        let decW = max(decodedSize.width, 1)
        let decH = max(decodedSize.height, 1)
        let physical4KW = dstW * 2.0
        let physical4KH = dstH * 2.0
        let upscale4K = max(physical4KW / decW, physical4KH / decH)

        return LabArtworkDecodeTelemetry(
            sourceWidth: Int(srcW),
            sourceHeight: Int(srcH),
            decodedWidth: Int(decW),
            decodedHeight: Int(decH),
            destinationWidth: dstW,
            destinationHeight: dstH,
            scaleFactor: scale,
            visibleSourceWidth: visW,
            visibleSourceHeight: visH,
            visibleAreaPercent: visAreaPct,
            verticalCropPercent: vCropPct,
            effective4KUpscale: upscale4K
        )
    }

    /// Diagnostic-only decoder reproducing BOTH current AuraTV `scale: 1.0` center-crop AND
    /// display-density (`scale: 2.0`) non-destructive decoding WITHOUT touching production `ImageCacheService`.
    nonisolated static func decodeDiagnosticVariant(
        jpegData: Data,
        sourceLogicalSize: CGSize,
        targetSize: CGSize,
        decodeScale: CGFloat,
        centerPreCrop: Bool
    ) -> (image: UIImage?, telemetry: LabArtworkDecodeTelemetry) {
        guard let source = CGImageSourceCreateWithData(jpegData as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            let empty = computeTelemetry(sourceSize: sourceLogicalSize, decodedSize: .zero, destinationSize: targetSize, preCroppedToDestinationAspect: centerPreCrop)
            return (nil, empty)
        }

        let targetW = max(targetSize.width * decodeScale, 1)
        let targetH = max(targetSize.height * decodeScale, 1)
        let maxPx: CGFloat
        if centerPreCrop {
            maxPx = max(targetW, targetH)
        } else {
            // Preserve aspect-fill short side so 2:3 portraits into 1:1 / 16:9 never collapse in resolution
            let srcAspect = max(sourceLogicalSize.width, 1) / max(sourceLogicalSize.height, 1)
            let dstAspect = targetW / targetH
            if srcAspect < dstAspect {
                maxPx = max(targetW / max(srcAspect, 0.1), targetH)
            } else {
                maxPx = max(targetH * srcAspect, targetW)
            }
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPx
        ]
        guard var cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            let empty = computeTelemetry(sourceSize: sourceLogicalSize, decodedSize: .zero, destinationSize: targetSize, preCroppedToDestinationAspect: centerPreCrop)
            return (nil, empty)
        }

        if centerPreCrop && targetW > 0 && targetH > 0 {
            let srcW = CGFloat(cgImage.width)
            let srcH = CGFloat(cgImage.height)
            let targetRatio = targetW / targetH
            let srcRatio = srcW / max(srcH, 1)
            if abs(srcRatio - targetRatio) > 0.08 {
                let cropRect: CGRect
                if srcRatio > targetRatio {
                    let croppedW = srcH * targetRatio
                    cropRect = CGRect(x: (srcW - croppedW) * 0.5, y: 0, width: croppedW, height: srcH).integral
                } else {
                    let croppedH = srcW / targetRatio
                    cropRect = CGRect(x: 0, y: (srcH - croppedH) * 0.5, width: srcW, height: croppedH).integral
                }
                if cropRect.width > 4, cropRect.height > 4, let cropped = cgImage.cropping(to: cropRect) {
                    cgImage = cropped
                }
            }
        }

        let decodedSize = CGSize(width: cgImage.width, height: cgImage.height)
        let uiImage = UIImage(cgImage: cgImage, scale: decodeScale, orientation: .up)
        let telemetry = computeTelemetry(
            sourceSize: sourceLogicalSize,
            decodedSize: decodedSize,
            destinationSize: targetSize,
            preCroppedToDestinationAspect: centerPreCrop
        )
        return (uiImage, telemetry)
    }
}

// MARK: - Deterministic Procedural Artwork & Calibrated Test Pattern Generator

@MainActor
final class LabArtworkStore {
    static let shared = LabArtworkStore()

    private var cachedImages: [String: UIImage] = [:]
    private var cachedJPEGData: [String: Data] = [:]

    private init() {}

    func backdropImage(for environment: LabBackdropEnvironment) -> UIImage? {
        switch environment {
        case .pureBlack, .liveVideoPlayback:
            return nil
        case .darkCinematic:
            return cachedOrGenerate(key: "env_dark", size: CGSize(width: 1920, height: 1080)) { ctx, rect in
                Self.drawGradient(ctx, rect: rect, colors: [
                    UIColor(red: 0.05, green: 0.07, blue: 0.10, alpha: 1),
                    UIColor(red: 0.10, green: 0.11, blue: 0.14, alpha: 1),
                    UIColor(red: 0.03, green: 0.03, blue: 0.04, alpha: 1)
                ])
                Self.drawRadialGlow(ctx, center: CGPoint(x: rect.width * 0.72, y: rect.height * 0.28), radius: 520, color: UIColor(red: 0.72, green: 0.44, blue: 0.18, alpha: 0.34))
                Self.drawRadialGlow(ctx, center: CGPoint(x: rect.width * 0.25, y: rect.height * 0.75), radius: 480, color: UIColor(red: 0.14, green: 0.28, blue: 0.42, alpha: 0.28))
                Self.drawSilhouetteFigures(ctx, rect: rect, count: 2, yCrownRatio: 0.18, alpha: 0.22)
            }
        case .brightArtwork:
            return cachedOrGenerate(key: "env_bright", size: CGSize(width: 1920, height: 1080)) { ctx, rect in
                Self.drawGradient(ctx, rect: rect, colors: [
                    UIColor(red: 0.72, green: 0.85, blue: 0.96, alpha: 1),
                    UIColor(red: 0.92, green: 0.94, blue: 0.97, alpha: 1),
                    UIColor(red: 0.76, green: 0.80, blue: 0.85, alpha: 1)
                ])
                Self.drawRadialGlow(ctx, center: CGPoint(x: rect.width * 0.78, y: rect.height * 0.22), radius: 460, color: UIColor(red: 1.0, green: 0.98, blue: 0.88, alpha: 0.85))
                ctx.setFillColor(UIColor(white: 0.62, alpha: 0.42).cgColor)
                let path = CGMutablePath()
                path.move(to: CGPoint(x: 0, y: rect.height * 0.68))
                path.addLine(to: CGPoint(x: rect.width * 0.28, y: rect.height * 0.44))
                path.addLine(to: CGPoint(x: rect.width * 0.58, y: rect.height * 0.62))
                path.addLine(to: CGPoint(x: rect.width * 0.84, y: rect.height * 0.36))
                path.addLine(to: CGPoint(x: rect.width, y: rect.height * 0.56))
                path.addLine(to: CGPoint(x: rect.width, y: rect.height))
                path.addLine(to: CGPoint(x: 0, y: rect.height))
                path.closeSubpath()
                ctx.addPath(path)
                ctx.fillPath()
            }
        case .saturatedArtwork:
            return cachedOrGenerate(key: "env_saturated", size: CGSize(width: 1920, height: 1080)) { ctx, rect in
                Self.drawGradient(ctx, rect: rect, colors: [
                    UIColor(red: 0.86, green: 0.14, blue: 0.52, alpha: 1),
                    UIColor(red: 0.18, green: 0.16, blue: 0.78, alpha: 1),
                    UIColor(red: 0.05, green: 0.64, blue: 0.76, alpha: 1)
                ])
                Self.drawRadialGlow(ctx, center: CGPoint(x: rect.width * 0.30, y: rect.height * 0.35), radius: 520, color: UIColor(red: 1.0, green: 0.78, blue: 0.10, alpha: 0.62))
                Self.drawRadialGlow(ctx, center: CGPoint(x: rect.width * 0.76, y: rect.height * 0.68), radius: 560, color: UIColor(red: 0.10, green: 0.94, blue: 0.62, alpha: 0.45))
            }
        case .videoStillFrame:
            return cachedOrGenerate(key: "env_videostill", size: CGSize(width: 1920, height: 1080)) { ctx, rect in
                Self.drawGradient(ctx, rect: rect, colors: [
                    UIColor(red: 0.09, green: 0.12, blue: 0.15, alpha: 1),
                    UIColor(red: 0.22, green: 0.19, blue: 0.15, alpha: 1),
                    UIColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1)
                ])
                Self.drawRadialGlow(ctx, center: CGPoint(x: rect.width * 0.46, y: rect.height * 0.38), radius: 420, color: UIColor(red: 0.84, green: 0.64, blue: 0.42, alpha: 0.42))
                Self.drawSilhouetteFigures(ctx, rect: rect, count: 1, yCrownRatio: 0.14, alpha: 0.52)
                // Letterbox-style film frame markers
                ctx.setFillColor(UIColor.black.withAlphaComponent(0.32).cgColor)
                ctx.fill(CGRect(x: 0, y: 0, width: rect.width, height: 48))
                ctx.fill(CGRect(x: 0, y: rect.height - 48, width: rect.width, height: 48))
            }
        }
    }

    func calibratedFixture(for kind: LabArtworkFixtureKind) -> (image: UIImage, jpegData: Data, sourceSize: CGSize) {
        let size: CGSize = (kind == .portraitCast)
            ? CGSize(width: 600, height: 900)
            : CGSize(width: 1920, height: 1080)
        let key = "fixture_\(kind.rawValue)_\(Int(size.width))x\(Int(size.height))"
        if let img = cachedImages[key], let data = cachedJPEGData[key] {
            return (img, data, size)
        }
        let img = cachedOrGenerate(key: key, size: size) { ctx, rect in
            switch kind {
            case .multiPersonEnsemble:
                Self.drawGradient(ctx, rect: rect, colors: [
                    UIColor(red: 0.46, green: 0.09, blue: 0.14, alpha: 1),
                    UIColor(red: 0.24, green: 0.08, blue: 0.12, alpha: 1),
                    UIColor(red: 0.08, green: 0.06, blue: 0.08, alpha: 1)
                ])
                Self.drawEnsembleSubjects(ctx, rect: rect)
                Self.drawCalibrationOverlay(ctx, rect: rect, title: "MULTI-PERSON ENSEMBLE 1920×1080 (CROWN y=6%, EYES y=18%)")
            case .portraitCast:
                Self.drawGradient(ctx, rect: rect, colors: [
                    UIColor(red: 0.14, green: 0.19, blue: 0.26, alpha: 1),
                    UIColor(red: 0.09, green: 0.11, blue: 0.15, alpha: 1)
                ])
                Self.drawPortraitSubject(ctx, rect: rect)
                Self.drawCalibrationOverlay(ctx, rect: rect, title: "PORTRAIT 600×900 (CROWN 8%, EYES 24%)")
            case .animatedSeries:
                Self.drawGradient(ctx, rect: rect, colors: [
                    UIColor(red: 0.07, green: 0.45, blue: 0.90, alpha: 1),
                    UIColor(red: 0.16, green: 0.62, blue: 0.98, alpha: 1),
                    UIColor(red: 0.04, green: 0.24, blue: 0.56, alpha: 1)
                ])
                Self.drawAnimatedCharacters(ctx, rect: rect)
                Self.drawCalibrationOverlay(ctx, rect: rect, title: "ANIMATED 1920×1080 (HIGH SATURATION)")
            case .brightEdgeSubject:
                Self.drawGradient(ctx, rect: rect, colors: [
                    UIColor(red: 0.80, green: 0.90, blue: 0.98, alpha: 1),
                    UIColor(red: 0.95, green: 0.95, blue: 0.92, alpha: 1),
                    UIColor(red: 0.68, green: 0.74, blue: 0.80, alpha: 1)
                ])
                Self.drawEnsembleSubjects(ctx, rect: rect)
                Self.drawCalibrationOverlay(ctx, rect: rect, title: "BRIGHT EDGE SUBJECTS 1920×1080")
            case .darkNoirEdge:
                Self.drawGradient(ctx, rect: rect, colors: [
                    UIColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1),
                    UIColor(red: 0.14, green: 0.15, blue: 0.17, alpha: 1),
                    UIColor(red: 0.02, green: 0.02, blue: 0.03, alpha: 1)
                ])
                Self.drawEnsembleSubjects(ctx, rect: rect)
                Self.drawCalibrationOverlay(ctx, rect: rect, title: "DARK NOIR EDGE SUBJECTS 1920×1080")
            case .localBundledEmblem:
                ctx.setFillColor(UIColor.black.cgColor)
                ctx.fill(rect)
                if let assetImg = UIImage(named: "Top Shelf Image Wide")?.cgImage {
                    let imgW = CGFloat(assetImg.width)
                    let imgH = CGFloat(assetImg.height)
                    let scale = min(rect.width / max(imgW, 1), rect.height / max(imgH, 1))
                    let drawW = imgW * scale
                    let drawH = imgH * scale
                    let drawRect = CGRect(
                        x: (rect.width - drawW) * 0.5,
                        y: (rect.height - drawH) * 0.5,
                        width: drawW,
                        height: drawH
                    )
                    ctx.saveGState()
                    ctx.translateBy(x: 0, y: rect.height)
                    ctx.scaleBy(x: 1, y: -1)
                    ctx.draw(assetImg, in: drawRect)
                    ctx.restoreGState()
                    Self.drawCalibrationOverlay(ctx, rect: rect, title: "BUNDLED REPO ASSET (Top Shelf Wide, Textured Detail)")
                } else {
                    Self.drawGradient(ctx, rect: rect, colors: [
                        UIColor(red: 0.08, green: 0.06, blue: 0.02, alpha: 1),
                        UIColor(red: 0.02, green: 0.02, blue: 0.02, alpha: 1)
                    ])
                    Self.drawEnsembleSubjects(ctx, rect: rect)
                    Self.drawCalibrationOverlay(ctx, rect: rect, title: "BUNDLED ASSET FALLBACK 1920×1080")
                }
            }
        }
        let data = img.jpegData(compressionQuality: 0.92) ?? Data()
        cachedJPEGData[key] = data
        return (img, data, size)
    }

    private func cachedOrGenerate(
        key: String,
        size: CGSize,
        draw: (CGContext, CGRect) -> Void
    ) -> UIImage {
        if let existing = cachedImages[key] {
            return existing
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let image = renderer.image { rendererCtx in
            draw(rendererCtx.cgContext, CGRect(origin: .zero, size: size))
        }
        cachedImages[key] = image
        return image
    }

    private static func drawGradient(_ ctx: CGContext, rect: CGRect, colors: [UIColor]) {
        let cgColors = colors.map(\.cgColor) as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cgColors, locations: nil) else { return }
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: rect.width, y: rect.height), options: [])
    }

    private static func drawRadialGlow(_ ctx: CGContext, center: CGPoint, radius: CGFloat, color: UIColor) {
        let cgColors = [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cgColors, locations: [0, 1]) else { return }
        ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }

    private static func drawSilhouetteFigures(_ ctx: CGContext, rect: CGRect, count: Int, yCrownRatio: CGFloat, alpha: CGFloat) {
        let step = rect.width / CGFloat(count + 1)
        for i in 1...count {
            let cx = step * CGFloat(i)
            let headR = rect.height * 0.13
            let headCenter = CGPoint(x: cx, y: rect.height * yCrownRatio + headR)
            ctx.setFillColor(UIColor(white: 0.08, alpha: alpha).cgColor)
            ctx.fillEllipse(in: CGRect(x: headCenter.x - headR, y: headCenter.y - headR, width: headR * 2, height: headR * 2.2))
            ctx.fillEllipse(in: CGRect(x: cx - headR * 2.4, y: headCenter.y + headR * 1.1, width: headR * 4.8, height: rect.height * 0.6))
        }
    }

    private static func drawEnsembleSubjects(_ ctx: CGContext, rect: CGRect) {
        let xs: [CGFloat] = [0.12, 0.36, 0.62, 0.88]
        let skinTones: [UIColor] = [
            UIColor(red: 0.88, green: 0.72, blue: 0.60, alpha: 1),
            UIColor(red: 0.78, green: 0.60, blue: 0.48, alpha: 1),
            UIColor(red: 0.92, green: 0.78, blue: 0.68, alpha: 1),
            UIColor(red: 0.84, green: 0.66, blue: 0.54, alpha: 1)
        ]
        let coatTones: [UIColor] = [
            UIColor(red: 0.16, green: 0.24, blue: 0.36, alpha: 1),
            UIColor(red: 0.78, green: 0.18, blue: 0.44, alpha: 1),
            UIColor(red: 0.20, green: 0.20, blue: 0.24, alpha: 1),
            UIColor(red: 0.58, green: 0.20, blue: 0.20, alpha: 1)
        ]
        for (idx, xRatio) in xs.enumerated() {
            let cx = rect.width * xRatio
            let crownY = rect.height * 0.06
            let headW = rect.width * 0.105
            let headH = rect.height * 0.24
            let headRect = CGRect(x: cx - headW * 0.5, y: crownY, width: headW, height: headH)

            // Shoulders / torso
            ctx.setFillColor(coatTones[idx].cgColor)
            ctx.fillEllipse(in: CGRect(x: cx - headW * 1.3, y: crownY + headH * 0.92, width: headW * 2.6, height: rect.height * 0.75))

            // Hair crown band
            ctx.setFillColor(UIColor(white: 0.14, alpha: 1).cgColor)
            ctx.fillEllipse(in: CGRect(x: headRect.minX - 6, y: headRect.minY - 6, width: headRect.width + 12, height: headRect.height * 0.65))

            // Face oval
            ctx.setFillColor(skinTones[idx].cgColor)
            ctx.fillEllipse(in: headRect)

            // Eyes at y=18%
            let eyeY = rect.height * 0.18
            ctx.setFillColor(UIColor(white: 0.10, alpha: 1).cgColor)
            ctx.fillEllipse(in: CGRect(x: cx - headW * 0.22, y: eyeY - 7, width: 16, height: 14))
            ctx.fillEllipse(in: CGRect(x: cx + headW * 0.22 - 16, y: eyeY - 7, width: 16, height: 14))

            // Mouth / Chin cue at y=25%
            ctx.setStrokeColor(UIColor(red: 0.45, green: 0.20, blue: 0.20, alpha: 1).cgColor)
            ctx.setLineWidth(4)
            ctx.move(to: CGPoint(x: cx - 18, y: rect.height * 0.245))
            ctx.addLine(to: CGPoint(x: cx + 18, y: rect.height * 0.245))
            ctx.strokePath()
        }
    }

    private static func drawPortraitSubject(_ ctx: CGContext, rect: CGRect) {
        let cx = rect.width * 0.5
        let crownY = rect.height * 0.08
        let headW = rect.width * 0.48
        let headH = rect.height * 0.34
        let headRect = CGRect(x: cx - headW * 0.5, y: crownY, width: headW, height: headH)

        ctx.setFillColor(UIColor(red: 0.16, green: 0.20, blue: 0.28, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - headW * 1.1, y: crownY + headH * 0.98, width: headW * 2.2, height: rect.height * 0.62))

        ctx.setFillColor(UIColor(white: 0.15, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: headRect.minX - 8, y: headRect.minY - 8, width: headRect.width + 16, height: headRect.height * 0.62))

        ctx.setFillColor(UIColor(red: 0.89, green: 0.74, blue: 0.63, alpha: 1).cgColor)
        ctx.fillEllipse(in: headRect)

        let eyeY = rect.height * 0.24
        ctx.setFillColor(UIColor(white: 0.10, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - headW * 0.22, y: eyeY - 9, width: 22, height: 18))
        ctx.fillEllipse(in: CGRect(x: cx + headW * 0.22 - 22, y: eyeY - 9, width: 22, height: 18))
    }

    private static func drawAnimatedCharacters(_ ctx: CGContext, rect: CGRect) {
        let shapes: [(CGRect, UIColor)] = [
            (CGRect(x: rect.width * 0.14, y: rect.height * 0.08, width: 260, height: 340), UIColor(red: 1.0, green: 0.84, blue: 0.12, alpha: 1)),
            (CGRect(x: rect.width * 0.44, y: rect.height * 0.10, width: 280, height: 380), UIColor(red: 0.96, green: 0.36, blue: 0.56, alpha: 1)),
            (CGRect(x: rect.width * 0.72, y: rect.height * 0.07, width: 260, height: 350), UIColor(red: 0.98, green: 0.80, blue: 0.10, alpha: 1))
        ]
        for (box, fill) in shapes {
            ctx.setFillColor(fill.cgColor)
            ctx.setStrokeColor(UIColor.black.cgColor)
            ctx.setLineWidth(8)
            ctx.fillEllipse(in: box)
            ctx.strokeEllipse(in: box)
            // White cartoon eyes in upper third
            let eyeY = box.minY + box.height * 0.30
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fillEllipse(in: CGRect(x: box.midX - 58, y: eyeY, width: 48, height: 48))
            ctx.fillEllipse(in: CGRect(x: box.midX + 10, y: eyeY, width: 48, height: 48))
            ctx.setFillColor(UIColor.black.cgColor)
            ctx.fillEllipse(in: CGRect(x: box.midX - 40, y: eyeY + 18, width: 14, height: 14))
            ctx.fillEllipse(in: CGRect(x: box.midX + 26, y: eyeY + 18, width: 14, height: 14))
        }
    }

    private static func drawCalibrationOverlay(_ ctx: CGContext, rect: CGRect, title: String) {
        // Horizontal percentage rulers (10%, 20%, 50%, 80%, 90%)
        let marks: [CGFloat] = [0.10, 0.20, 0.50, 0.80, 0.90]
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.35).cgColor)
        ctx.setLineWidth(2)
        for m in marks {
            let y = rect.height * m
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: rect.width, y: y))
            ctx.strokePath()
        }

        // High-frequency 2px vertical line-pair sharpness patch (center-bottom) to expose 1x vs 2x blur
        let patchW: CGFloat = min(240, rect.width * 0.32)
        let patchH: CGFloat = 44
        let patchX = (rect.width - patchW) * 0.5
        let patchY = rect.height * 0.52
        ctx.setFillColor(UIColor.black.withAlphaComponent(0.7).cgColor)
        ctx.fill(CGRect(x: patchX - 8, y: patchY - 8, width: patchW + 16, height: patchH + 16))
        var x = patchX
        var whiteBar = true
        while x < patchX + patchW {
            ctx.setFillColor((whiteBar ? UIColor.white : UIColor.black).cgColor)
            ctx.fill(CGRect(x: x, y: patchY, width: 2, height: patchH))
            x += 2
            whiteBar.toggle()
        }

        // Edge safe border & label
        ctx.setStrokeColor(UIColor.yellow.withAlphaComponent(0.65).cgColor)
        ctx.setLineWidth(4)
        ctx.stroke(rect.insetBy(dx: 4, dy: 4))

        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedSystemFont(ofSize: rect.width < 800 ? 18 : 26, weight: .bold),
            .foregroundColor: UIColor.white
        ]
        let nsTitle = title as NSString
        let textSize = nsTitle.size(withAttributes: attrs)
        let labelRect = CGRect(x: 24, y: rect.height - textSize.height - 28, width: textSize.width + 24, height: textSize.height + 12)
        ctx.setFillColor(UIColor.black.withAlphaComponent(0.75).cgColor)
        ctx.fill(labelRect)
        nsTitle.draw(at: CGPoint(x: labelRect.minX + 12, y: labelRect.minY + 6), withAttributes: attrs)
    }
}

// MARK: - Local Procedural Looping Video Generator (Offline Live AVPlayer Background)

enum LabLoopingVideoAssetGenerator {
    /// Generates a deterministic 2-second 1280×720 H.264 looping MP4 in temporary storage off-main-actor
    /// so Environment 5 (Live Video Playback) runs genuine `AVPlayer` video behind the laboratory controls.
    nonisolated static func ensureLocalLoopingVideoURL() async -> URL? {
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("auratv_lab_loop_v1.mp4")
        if FileManager.default.fileExists(atPath: outputURL.path),
           let attrs = try? FileManager.default.attributesOfItem(atPath: outputURL.path),
           let size = attrs[.size] as? Int64,
           size > 8_192 {
            return outputURL
        }

        return await AuraBackgroundWork.runNonThrowing(priority: .utility) { () async -> URL? in
            try? FileManager.default.removeItem(at: outputURL)
            let width = 1280
            let height = 720
            let fps: Int32 = 24
            let totalFrames = 48

            guard let writer = try? AVAssetWriter(outputURL: outputURL, fileType: .mp4) else {
                return nil
            }
            let settings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height
            ]
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            let receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: nil)
            do {
                try writer.start()
            } catch {
                return nil
            }
            writer.startSession(atSourceTime: .zero)

            let colorSpace = CGColorSpaceCreateDeviceRGB()
            for frameIndex in 0..<totalFrames {
                if Task.isCancelled {
                    writer.cancelWriting()
                    try? FileManager.default.removeItem(at: outputURL)
                    return nil
                }
                guard let readOnlyBuffer = Self.renderFrameBuffer(
                    frameIndex: frameIndex,
                    totalFrames: totalFrames,
                    width: width,
                    height: height,
                    colorSpace: colorSpace
                ) else {
                    break
                }
                let pts = CMTime(value: CMTimeValue(frameIndex), timescale: fps)
                do {
                    try await receiver.append(readOnlyBuffer, with: pts)
                } catch {
                    writer.cancelWriting()
                    try? FileManager.default.removeItem(at: outputURL)
                    return nil
                }
            }

            receiver.finish()
            await writer.finishWriting()
            return writer.status == .completed ? outputURL : nil
        }
    }

    private nonisolated static func renderFrameBuffer(
        frameIndex: Int,
        totalFrames: Int,
        width: Int,
        height: Int,
        colorSpace: CGColorSpace
    ) -> CVReadOnlyPixelBuffer? {
        let pixelAttrs: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        var pixelBufferOut: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            pixelAttrs as CFDictionary,
            &pixelBufferOut
        )
        guard status == kCVReturnSuccess, let pixelBuffer = pixelBufferOut else {
            return nil
        }

        _ = CVPixelBufferLockBaseAddress(pixelBuffer, [])
        if let baseAddr = CVPixelBufferGetBaseAddress(pixelBuffer) {
            let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
            if let ctx = CGContext(
                data: baseAddr,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) {
                let phase = CGFloat(frameIndex) / CGFloat(totalFrames)
                let sweepX = CGFloat(width) * (0.2 + 0.6 * sin(phase * .pi))
                let colors = [
                    UIColor(red: 0.07, green: 0.09, blue: 0.14, alpha: 1).cgColor,
                    UIColor(red: 0.18, green: 0.15, blue: 0.22, alpha: 1).cgColor,
                    UIColor(red: 0.05, green: 0.06, blue: 0.08, alpha: 1).cgColor
                ] as CFArray
                if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: nil) {
                    ctx.drawLinearGradient(bgGrad, start: .zero, end: CGPoint(x: width, y: height), options: [])
                }
                let glowColors = [
                    UIColor(red: 0.90, green: 0.56, blue: 0.24, alpha: 0.55).cgColor,
                    UIColor(red: 0.90, green: 0.56, blue: 0.24, alpha: 0.0).cgColor
                ] as CFArray
                if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0, 1]) {
                    let c = CGPoint(x: sweepX, y: CGFloat(height) * 0.45)
                    ctx.drawRadialGradient(glow, startCenter: c, startRadius: 0, endCenter: c, endRadius: 340, options: [])
                }
                // Subtle moving light bar to make live Liquid Glass refraction unmistakable
                ctx.setFillColor(UIColor(red: 0.30, green: 0.72, blue: 0.96, alpha: 0.35).cgColor)
                ctx.fill(CGRect(x: sweepX - 18, y: 0, width: 36, height: CGFloat(height)))
            }
        }
        _ = CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
        return CVReadOnlyPixelBuffer(unsafeBuffer: pixelBuffer)
    }
}

struct LabLiveVideoBackdropView: UIViewRepresentable {
    let url: URL

    final class PlayerHostUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    final class Coordinator {
        var queuePlayer: AVQueuePlayer?
        var looper: AVPlayerLooper?
        var loadedURL: URL?

        func load(url: URL, into layer: AVPlayerLayer) {
            guard loadedURL != url else { return }
            loadedURL = url
            let item = AVPlayerItem(url: url)
            let player = AVQueuePlayer()
            player.isMuted = true
            let looper = AVPlayerLooper(player: player, templateItem: item)
            layer.player = player
            layer.videoGravity = .resizeAspectFill
            self.queuePlayer = player
            self.looper = looper
            player.play()
        }

        func stop() {
            queuePlayer?.pause()
            queuePlayer?.removeAllItems()
            looper = nil
            queuePlayer = nil
            loadedURL = nil
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PlayerHostUIView {
        let view = PlayerHostUIView()
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        context.coordinator.load(url: url, into: view.playerLayer)
        return view
    }

    func updateUIView(_ uiView: PlayerHostUIView, context: Context) {
        context.coordinator.load(url: url, into: uiView.playerLayer)
    }

    static func dismantleUIView(_ uiView: PlayerHostUIView, coordinator: Coordinator) {
        uiView.playerLayer.player = nil
        coordinator.stop()
    }
}
#endif
