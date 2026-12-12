import Foundation
import SwiftUI
import UIKit
import ImageIO
import CoreImage
import Nuke

// MARK: - Canonical Artwork Presentation Roles & Adaptive Pixel Policy

enum AuraArtworkContentMode: String, Hashable, Sendable {
    case aspectFill = "fill"
    case aspectFit = "fit"
}

enum AuraArtworkCropMode: String, Hashable, Sendable {
    /// Preserves the full aspect-preserving bitmap so SwiftUI alignment (`.top`, `.center`, etc.)
    /// frames subjects cleanly without destructive center pre-cropping.
    case none = "nocrop"
    /// Explicit center crop to destination aspect ratio (only when explicitly requested).
    case center = "crop"
}

enum AuraArtworkPriority: Int, Comparable, Hashable, Sendable {
    case veryLow = 0
    case low = 1
    case normal = 2
    case high = 3
    case critical = 4

    static func < (lhs: AuraArtworkPriority, rhs: AuraArtworkPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var taskPriority: TaskPriority {
        switch self {
        case .critical, .high: return .userInitiated
        case .normal: return .medium
        case .low, .veryLow: return .utility
        }
    }
}

/// Presentation roles driving source variant selection, adaptive pixel-density budgeting,
/// focus headroom, content mode, framing, and default request priority.
enum AuraArtworkRole: String, CaseIterable, Hashable, Sendable {
    case homeBackdrop
    case catalogBackdrop
    case detailBackdrop
    case streamPickerBackdrop
    case changeArtworkPreview
    case playerBackdrop
    case catalogCard
    case shelfCard
    case episodeStill
    case castAvatar
    case personHeroBackdrop
    case personHeroPortrait
    case posterCard
    case listRowPoster
    case titleLogo
    case compactTitleLogo
    case changeArtworkThumb
    case upNextThumbnail
    case settingsBackdrop
    case ambientThemeBackdrop
    case glowColorSample
    case nowPlayingArtwork

    /// Smallest documented TMDB `/t/p/<size>` variant capable of supplying real detail
    /// for this role on Apple TV 4K without blindly forcing `original` everywhere.
    var preferredTMDBSize: String {
        switch self {
        case .homeBackdrop, .detailBackdrop, .streamPickerBackdrop, .changeArtworkPreview, .playerBackdrop:
            return "original"
        case .catalogBackdrop, .catalogCard, .personHeroBackdrop, .settingsBackdrop:
            return "w1280"
        case .shelfCard, .episodeStill, .posterCard, .changeArtworkThumb, .upNextThumbnail, .ambientThemeBackdrop, .glowColorSample:
            return "w780"
        case .castAvatar:
            return "h632"
        case .personHeroPortrait:
            return "original"
        case .listRowPoster:
            return "w342"
        case .titleLogo:
            return "original"
        case .compactTitleLogo:
            return "w500"
        case .nowPlayingArtwork:
            return "w500"
        }
    }

    /// Graceful TMDB fallback size if `preferredTMDBSize` is unavailable or fails.
    var fallbackTMDBSize: String? {
        switch self {
        case .homeBackdrop, .detailBackdrop, .streamPickerBackdrop, .changeArtworkPreview, .playerBackdrop:
            return "w1280"
        case .catalogBackdrop, .catalogCard, .personHeroBackdrop, .settingsBackdrop:
            return "w780"
        case .castAvatar:
            return "w342"
        case .personHeroPortrait:
            return "h632"
        case .titleLogo:
            return "w500"
        case .posterCard:
            return "w500"
        default:
            return nil
        }
    }

    /// Whether this role scales its pixel target with the active display scale (`2×` on Apple TV 4K).
    /// Blurred ambient surfaces, color sampling, and Now Playing stay intentionally at `1×`.
    var usesDisplayScale: Bool {
        switch self {
        case .ambientThemeBackdrop, .glowColorSample, .nowPlayingArtwork:
            return false
        default:
            return true
        }
    }

    /// Bounded native focus enlargement headroom where cards scale visually on Siri Remote focus.
    var focusScaleAllowance: CGFloat {
        switch self {
        case .catalogCard, .shelfCard, .episodeStill, .posterCard, .changeArtworkThumb:
            return 1.08
        case .castAvatar:
            return 1.10
        case .listRowPoster, .upNextThumbnail:
            return 1.05
        default:
            return 1.0
        }
    }

    var contentMode: AuraArtworkContentMode {
        switch self {
        case .titleLogo, .compactTitleLogo, .personHeroPortrait, .glowColorSample:
            return .aspectFit
        default:
            return .aspectFill
        }
    }

    /// Default framing alignment in SwiftUI containers.
    var preferredAlignment: Alignment {
        switch self {
        case .homeBackdrop, .catalogBackdrop, .detailBackdrop, .streamPickerBackdrop,
             .castAvatar, .personHeroBackdrop, .personHeroPortrait, .settingsBackdrop:
            return .top
        default:
            return .center
        }
    }

    var defaultPriority: AuraArtworkPriority {
        switch self {
        case .homeBackdrop, .catalogBackdrop, .detailBackdrop, .streamPickerBackdrop, .changeArtworkPreview, .playerBackdrop:
            return .critical
        case .personHeroBackdrop, .personHeroPortrait, .titleLogo:
            return .high
        case .catalogCard, .shelfCard, .episodeStill, .castAvatar, .posterCard, .listRowPoster, .compactTitleLogo, .changeArtworkThumb, .upNextThumbnail:
            return .normal
        case .settingsBackdrop, .ambientThemeBackdrop, .nowPlayingArtwork:
            return .low
        case .glowColorSample:
            return .veryLow
        }
    }

    /// Canonical logical destination size (in points) for consistent prefetch and presentation
    /// across screens without scattering magic dimensions.
    var defaultLogicalSize: CGSize {
        switch self {
        case .homeBackdrop:
            return CGSize(width: 1920, height: 690)
        case .catalogBackdrop:
            return CGSize(width: 1920, height: AuraDesignMetrics.catalogHeroHeaderHeight)
        case .detailBackdrop, .streamPickerBackdrop, .changeArtworkPreview, .playerBackdrop:
            return CGSize(width: 1920, height: 1080)
        case .catalogCard:
            return CGSize(width: 416, height: 234)
        case .shelfCard, .episodeStill:
            return AuraDesignMetrics.homeShelfCardSize // 336×189
        case .castAvatar:
            return CGSize(width: AuraDesignMetrics.detailCastAvatarSize, height: AuraDesignMetrics.detailCastAvatarSize)
        case .personHeroBackdrop:
            return CGSize(width: 1382, height: 560)
        case .personHeroPortrait:
            return CGSize(width: 374, height: 560)
        case .posterCard:
            return AuraDesignMetrics.posterCardSize // 268×402
        case .listRowPoster:
            return CGSize(width: 96, height: 144)
        case .titleLogo:
            return CGSize(width: 540, height: 135)
        case .compactTitleLogo:
            return CGSize(width: 300, height: 170)
        case .changeArtworkThumb:
            return CGSize(width: 360, height: 202)
        case .upNextThumbnail:
            return CGSize(width: 176, height: 99)
        case .settingsBackdrop:
            return CGSize(width: 1120, height: 380)
        case .ambientThemeBackdrop:
            return CGSize(width: 480, height: 270)
        case .glowColorSample:
            return CGSize(width: 96, height: 96)
        case .nowPlayingArtwork:
            return CGSize(width: 500, height: 750)
        }
    }

    /// Upper pixel bound preventing 4K/8K originals from allocating excessive multi-tens-of-MiB bitmaps
    /// while retaining high detail on Apple TV 4K (`2560×1440px` hero cap = ~14.1 MiB vs 31.6 MiB raw 4K).
    func maxPixelDimensions(forDisplayScale displayScale: CGFloat) -> CGSize {
        let isHighDensity = displayScale >= 1.5 && usesDisplayScale
        switch self {
        case .homeBackdrop, .detailBackdrop, .streamPickerBackdrop, .changeArtworkPreview, .playerBackdrop:
            return isHighDensity ? CGSize(width: 2560, height: 1440) : CGSize(width: 1920, height: 1080)
        case .catalogBackdrop, .personHeroBackdrop:
            return isHighDensity ? CGSize(width: 1920, height: 1080) : CGSize(width: 1280, height: 720)
        case .catalogCard:
            return isHighDensity ? CGSize(width: 960, height: 540) : CGSize(width: 480, height: 270)
        case .shelfCard, .episodeStill, .changeArtworkThumb:
            return isHighDensity ? CGSize(width: 768, height: 432) : CGSize(width: 384, height: 216)
        case .castAvatar:
            return isHighDensity ? CGSize(width: 352, height: 352) : CGSize(width: 192, height: 192)
        case .personHeroPortrait:
            return isHighDensity ? CGSize(width: 768, height: 1152) : CGSize(width: 384, height: 576)
        case .posterCard:
            return isHighDensity ? CGSize(width: 640, height: 960) : CGSize(width: 320, height: 480)
        case .listRowPoster:
            return isHighDensity ? CGSize(width: 288, height: 432) : CGSize(width: 144, height: 216)
        case .titleLogo:
            return isHighDensity ? CGSize(width: 1088, height: 288) : CGSize(width: 544, height: 160)
        case .compactTitleLogo:
            return isHighDensity ? CGSize(width: 608, height: 352) : CGSize(width: 320, height: 192)
        case .upNextThumbnail:
            return isHighDensity ? CGSize(width: 384, height: 216) : CGSize(width: 192, height: 108)
        case .settingsBackdrop:
            return isHighDensity ? CGSize(width: 1280, height: 720) : CGSize(width: 640, height: 360)
        case .ambientThemeBackdrop:
            return CGSize(width: 480, height: 270)
        case .glowColorSample:
            return CGSize(width: 96, height: 96)
        case .nowPlayingArtwork:
            return CGSize(width: 512, height: 768)
        }
    }

    /// Canonical normalized target pixel size so equivalent roles share identical memory cache entries
    /// (e.g. Home/Detail/StreamPicker/ChangeArtwork heroes share one decoded bitmap, and minor fractional
    /// layout shifts never fragment the memory cache).
    func canonicalTargetPixelSize(
        logicalSize: CGSize? = nil,
        displayScale: CGFloat
    ) -> CGSize {
        let clampedScale = max(displayScale, 1.0)
        let effectiveScale: CGFloat = usesDisplayScale ? clampedScale : 1.0
        let cap = maxPixelDimensions(forDisplayScale: clampedScale)

        // Hero centerpieces, catalog cards, shelves, episodes, and change-artwork backdrop thumbs
        // snap to explicit shared buckets so prefetch and cross-screen presentation hit 100%.
        switch self {
        case .homeBackdrop, .detailBackdrop, .streamPickerBackdrop, .changeArtworkPreview, .playerBackdrop:
            return cap
        case .catalogBackdrop, .personHeroBackdrop:
            return cap
        case .catalogCard:
            return cap
        case .shelfCard, .episodeStill, .changeArtworkThumb:
            return cap
        case .glowColorSample:
            return CGSize(width: 96, height: 96)
        default:
            let base = logicalSize ?? defaultLogicalSize
            guard base.width > 0, base.height > 0 else { return cap }
            let rawW = base.width * effectiveScale * focusScaleAllowance
            let rawH = base.height * effectiveScale * focusScaleAllowance
            let bucketedW = Self.snapToBucket(min(rawW, cap.width), step: 32)
            let bucketedH = Self.snapToBucket(min(rawH, cap.height), step: 32)
            return CGSize(width: bucketedW, height: bucketedH)
        }
    }

    nonisolated static func snapToBucket(_ value: CGFloat, step: CGFloat = 32) -> CGFloat {
        guard value.isFinite, value > 0 else { return step }
        let safeStep = max(step, 1)
        return max(safeStep, (value / safeStep).rounded(.up) * safeStep)
    }
}

// MARK: - Canonical Artwork Request & Identity

struct AuraArtworkRequest: Hashable, Sendable {
    let url: URL
    let role: AuraArtworkRole
    let targetPixelWidth: Int
    let targetPixelHeight: Int
    let effectiveScale: CGFloat
    let contentMode: AuraArtworkContentMode
    let cropMode: AuraArtworkCropMode
    let revisionToken: String?
    /// Priority affects scheduling ONLY — explicitly excluded from cache identity
    /// so `.low` prefetch and `.critical` presentation share one memory entry.
    let priority: AuraArtworkPriority

    var targetPixelSize: CGSize {
        CGSize(width: targetPixelWidth, height: targetPixelHeight)
    }

    /// Canonical encoded disk cache identity (shared across all decoded sizes/roles for this URL).
    var sourceCacheKey: String {
        if let revisionToken, !revisionToken.isEmpty {
            return "\(url.absoluteString)#rev=\(revisionToken)"
        }
        return url.absoluteString
    }

    /// Canonical decoded memory cache identity (excludes `priority` and screen-only role name when
    /// pixel target, content mode, crop mode, and revision match).
    var memoryCacheKey: String {
        if let revisionToken, !revisionToken.isEmpty {
            return "\(url.absoluteString)|\(targetPixelWidth)x\(targetPixelHeight)|\(contentMode.rawValue)|\(cropMode.rawValue)|\(revisionToken)"
        }
        return "\(url.absoluteString)|\(targetPixelWidth)x\(targetPixelHeight)|\(contentMode.rawValue)|\(cropMode.rawValue)"
    }

    static func make(
        url: URL,
        role: AuraArtworkRole,
        logicalSize: CGSize? = nil,
        displayScale: CGFloat = 2.0,
        cropMode: AuraArtworkCropMode = .none,
        revisionToken: String? = nil,
        priority: AuraArtworkPriority? = nil
    ) -> AuraArtworkRequest {
        let clampedScale = max(displayScale, 1.0)
        let effectiveScale: CGFloat = role.usesDisplayScale ? clampedScale : 1.0
        let pixelSize = role.canonicalTargetPixelSize(logicalSize: logicalSize, displayScale: clampedScale)
        return AuraArtworkRequest(
            url: url,
            role: role,
            targetPixelWidth: max(1, Int(pixelSize.width.rounded())),
            targetPixelHeight: max(1, Int(pixelSize.height.rounded())),
            effectiveScale: effectiveScale,
            contentMode: role.contentMode,
            cropMode: cropMode,
            revisionToken: revisionToken,
            priority: priority ?? role.defaultPriority
        )
    }

    /// Compatibility factory for legacy `(url, targetSize, cropToFill)` call sites.
    /// Infers an appropriate role and preserves display-scale adaptive decoding without
    /// destructive center pre-cropping unless explicitly needed.
    static func legacy(
        url: URL,
        targetSize: CGSize?,
        cropToFill: Bool = true,
        displayScale: CGFloat = 2.0,
        priority: AuraArtworkPriority = .normal
    ) -> AuraArtworkRequest {
        guard let targetSize, targetSize.width > 0, targetSize.height > 0 else {
            return make(url: url, role: .detailBackdrop, displayScale: displayScale, cropMode: .none, priority: priority)
        }
        let w = targetSize.width
        let h = targetSize.height
        let inferredRole: AuraArtworkRole
        if !cropToFill {
            inferredRole = w >= 400 ? .titleLogo : .compactTitleLogo
        } else if w <= 100 && h <= 150 {
            inferredRole = h > w ? .listRowPoster : .glowColorSample
        } else if w <= 260 && h <= 150 {
            inferredRole = .ambientThemeBackdrop
        } else if abs(w - h) <= 4 && w <= 200 {
            inferredRole = .castAvatar
        } else if w >= 1200 {
            inferredRole = .detailBackdrop
        } else if w >= 390 && h <= 260 {
            inferredRole = .catalogCard
        } else if w >= 300 && h <= 240 {
            inferredRole = .shelfCard
        } else if h > w {
            inferredRole = .posterCard
        } else {
            inferredRole = .upNextThumbnail
        }

        let clampedScale = max(displayScale, 1.0)
        let effectiveScale: CGFloat = inferredRole.usesDisplayScale ? clampedScale : 1.0
        let cap = inferredRole.maxPixelDimensions(forDisplayScale: clampedScale)
        let pxW = AuraArtworkRole.snapToBucket(min(w * effectiveScale * inferredRole.focusScaleAllowance, cap.width), step: 32)
        let pxH = AuraArtworkRole.snapToBucket(min(h * effectiveScale * inferredRole.focusScaleAllowance, cap.height), step: 32)
        return AuraArtworkRequest(
            url: url,
            role: inferredRole,
            targetPixelWidth: max(1, Int(pxW.rounded())),
            targetPixelHeight: max(1, Int(pxH.rounded())),
            effectiveScale: effectiveScale,
            contentMode: cropToFill ? .aspectFill : .aspectFit,
            cropMode: .none,
            revisionToken: nil,
            priority: priority
        )
    }
}

// MARK: - Canonical Artwork URL Builder (Preserves Signed & Third-Party URLs Untouched)

enum AuraArtworkURLBuilder {
    /// Builds an ordered, deduplicated list of URLs for the given paths and presentation role.
    /// - Full `http://` / `https://` URLs (including signed URLs with query parameters) are preserved verbatim.
    /// - TMDB relative paths resolve to `role.preferredTMDBSize`, followed by `role.fallbackTMDBSize` when applicable.
    nonisolated static func candidateURLs(
        paths: [String?],
        role: AuraArtworkRole,
        tmdbURLBuilder: (String, String) -> URL? = { path, size in
            TMDBService.shared.imageURL(path: path, size: size)
        }
    ) -> [URL] {
        var result: [URL] = []
        var seen: Set<String> = []

        func appendUnique(_ url: URL?) {
            guard let url else { return }
            if seen.insert(url.absoluteString).inserted {
                result.append(url)
            }
        }

        let cleanedPaths: [String] = paths.compactMap { raw in
            guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
                return nil
            }
            return trimmed
        }

        for path in cleanedPaths {
            if path.hasPrefix("http://") || path.hasPrefix("https://") {
                appendUnique(URL(string: path))
            } else {
                appendUnique(tmdbURLBuilder(path, role.preferredTMDBSize))
                if let fallbackSize = role.fallbackTMDBSize, fallbackSize != role.preferredTMDBSize {
                    appendUnique(tmdbURLBuilder(path, fallbackSize))
                }
            }
        }
        return result
    }

    nonisolated static func primaryURL(
        path: String?,
        role: AuraArtworkRole,
        tmdbURLBuilder: (String, String) -> URL? = { path, size in
            TMDBService.shared.imageURL(path: path, size: size)
        }
    ) -> URL? {
        candidateURLs(paths: [path], role: role, tmdbURLBuilder: tmdbURLBuilder).first
    }
}

// MARK: - Apple Image I/O Adaptive Off-MainActor Decoder

struct AuraArtworkDecodeResult: Sendable {
    let image: UIImage
    let sourcePixelSize: CGSize
    let decodedPixelSize: CGSize
    let estimatedBitmapBytes: Int
    let decodeDurationMs: Double
}

enum AuraArtworkDecoder {
    /// Safety cap against malformed/corrupted image headers declaring absurd pixel bounds.
    nonisolated static let maxSupportedSourceDimension: CGFloat = 16_384

    /// Computes the exact Image I/O `kCGImageSourceThumbnailMaxPixelSize` given EXIF-oriented source
    /// dimensions and destination pixel bounds.
    /// - `.aspectFill`: `fillScale = max(Pw / Sw, Ph / Sh)`
    /// - `.aspectFit`: `fitScale = min(Pw / Sw, Ph / Sh)`
    /// Never upscales beyond `1.0` (`max(Sw, Sh)`).
    nonisolated static func requiredThumbnailMaxPixelSize(
        sourcePixelSize: CGSize,
        targetPixelSize: CGSize,
        contentMode: AuraArtworkContentMode
    ) -> CGFloat {
        let srcW = max(sourcePixelSize.width, 1)
        let srcH = max(sourcePixelSize.height, 1)
        let srcLongEdge = max(srcW, srcH)

        let targetW = max(targetPixelSize.width, 1)
        let targetH = max(targetPixelSize.height, 1)

        let scaleFactor: CGFloat
        switch contentMode {
        case .aspectFill:
            scaleFactor = max(targetW / srcW, targetH / srcH)
        case .aspectFit:
            scaleFactor = min(targetW / srcW, targetH / srcH)
        }

        let clampedScale = min(1.0, scaleFactor)
        return max(1, ceil(srcLongEdge * clampedScale))
    }

    /// Reads EXIF-oriented source pixel dimensions from encoded headers without decoding pixel buffers.
    nonisolated static func inspectOrientedPixelSize(data: Data) -> CGSize? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        return inspectOrientedPixelSize(source: source)
    }

    private nonisolated static func inspectOrientedPixelSize(source: CGImageSource) -> CGSize? {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let rawW = props[kCGImagePropertyPixelWidth] as? CGFloat,
              let rawH = props[kCGImagePropertyPixelHeight] as? CGFloat,
              rawW > 0, rawH > 0,
              rawW <= maxSupportedSourceDimension, rawH <= maxSupportedSourceDimension else {
            return nil
        }
        let orientationRaw = (props[kCGImagePropertyOrientation] as? UInt32) ?? 1
        // EXIF orientations 5, 6, 7, 8 transpose width and height (90° / 270° rotation).
        if orientationRaw >= 5 && orientationRaw <= 8 {
            return CGSize(width: rawH, height: rawW)
        }
        return CGSize(width: rawW, height: rawH)
    }

    /// Downsamples encoded image bytes directly via Apple Image I/O off the main thread,
    /// avoiding full-resolution intermediate bitmap allocation while preserving aspect ratio,
    /// EXIF orientation, color profiles, and alpha transparency.
    nonisolated static func decode(
        data: Data,
        request: AuraArtworkRequest
    ) -> AuraArtworkDecodeResult? {
        guard !data.isEmpty else { return nil }
        let start = ContinuousClock.now

        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary),
              let orientedSourceSize = inspectOrientedPixelSize(source: source) else {
            return nil
        }

        let maxPixelSize = requiredThumbnailMaxPixelSize(
            sourcePixelSize: orientedSourceSize,
            targetPixelSize: request.targetPixelSize,
            contentMode: request.contentMode
        )

        let downsampleOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]

        guard var cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary) else {
            return nil
        }

        // Only crop when explicitly requested (`cropMode == .center`).
        // Default `.none` keeps the full aspect-preserving bitmap so SwiftUI alignment controls framing.
        if request.cropMode == .center,
           request.contentMode == .aspectFill,
           request.targetPixelSize.width > 0,
           request.targetPixelSize.height > 0 {
            let srcW = CGFloat(cgImage.width)
            let srcH = CGFloat(cgImage.height)
            let targetRatio = request.targetPixelSize.width / request.targetPixelSize.height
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

        let elapsed = ContinuousClock.now - start
        let durationMs = Double(elapsed.components.seconds) * 1000.0
            + Double(elapsed.components.attoseconds) / 1e15
        let decodedSize = CGSize(width: cgImage.width, height: cgImage.height)
        let bytes = cgImage.bytesPerRow * cgImage.height
        let image = UIImage(cgImage: cgImage, scale: request.effectiveScale, orientation: .up)

        return AuraArtworkDecodeResult(
            image: image,
            sourcePixelSize: orientedSourceSize,
            decodedPixelSize: decodedSize,
            estimatedBitmapBytes: bytes,
            decodeDurationMs: durationMs
        )
    }

    nonisolated static func estimatedBitmapBytes(for image: UIImage) -> Int {
        if let cgImage = image.cgImage {
            return cgImage.bytesPerRow * cgImage.height
        }
        let w = Int(ceil(image.size.width * image.scale))
        let h = Int(ceil(image.size.height * image.scale))
        return max(0, w * h * 4)
    }
}

// MARK: - Priority-Aware Bounded Concurrency Gate (Leak-Free Continuation Lifecycle)

actor AuraArtworkConcurrencyGate {
    private struct Waiter {
        let id: UUID
        let priority: AuraArtworkPriority
        let continuation: CheckedContinuation<Bool, Never>
    }

    private let maxConcurrent: Int
    private var activeCount: Int = 0
    private var waiters: [Waiter] = []

    init(maxConcurrent: Int) {
        self.maxConcurrent = max(1, maxConcurrent)
    }

    func acquire(priority: AuraArtworkPriority) async -> Bool {
        if Task.isCancelled { return false }
        if activeCount < maxConcurrent {
            activeCount += 1
            return true
        }
        let waiterID = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                    return
                }
                if activeCount < maxConcurrent {
                    activeCount += 1
                    continuation.resume(returning: true)
                    return
                }
                waiters.append(Waiter(id: waiterID, priority: priority, continuation: continuation))
                waiters.sort { $0.priority > $1.priority }
            }
        } onCancel: {
            Task { await self.cancelWaiter(id: waiterID) }
        }
    }

    private func cancelWaiter(id: UUID) {
        if let index = waiters.firstIndex(where: { $0.id == id }) {
            let waiter = waiters.remove(at: index)
            waiter.continuation.resume(returning: false)
        }
    }

    func release() {
        if !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.continuation.resume(returning: true)
            return
        }
        activeCount = max(0, activeCount - 1)
    }
}

// MARK: - Bounded LRU Decoded Image Memory Cache (Single Authoritative Layer)

@MainActor
final class AuraBoundedImageMemoryCache {
    private struct Entry {
        let image: UIImage
        let sourceKey: String
        let costBytes: Int
        var lastAccessTick: UInt64
        var placedByPrefetch: Bool
        var reusedByPresentation: Bool
    }

    let costLimit: Int
    let countLimit: Int

    private var entries: [String: Entry] = [:]
    private var keysBySourceKey: [String: Set<String>] = [:]
    private var accessTick: UInt64 = 0

    private(set) var totalCostBytes: Int = 0
    private(set) var peakCostBytes: Int = 0
    private(set) var evictionCount: Int = 0

    var count: Int { entries.count }

    init(costLimit: Int = 112 * 1024 * 1024, countLimit: Int = 220) {
        self.costLimit = max(1, costLimit)
        self.countLimit = max(1, countLimit)
    }

    func image(forKey key: String, markPresentationAccess: Bool) -> (image: UIImage, wasPrefetchReuse: Bool)? {
        guard var entry = entries[key] else { return nil }
        accessTick &+= 1
        entry.lastAccessTick = accessTick
        var wasPrefetchReuse = false
        if markPresentationAccess && entry.placedByPrefetch && !entry.reusedByPresentation {
            entry.reusedByPresentation = true
            wasPrefetchReuse = true
        }
        entries[key] = entry
        return (entry.image, wasPrefetchReuse)
    }

    func contains(key: String) -> Bool {
        entries[key] != nil
    }

    func insert(
        _ image: UIImage,
        forKey key: String,
        sourceKey: String,
        costBytes: Int,
        placedByPrefetch: Bool
    ) {
        let safeCost = max(costBytes, 0)
        if let previous = entries.removeValue(forKey: key) {
            totalCostBytes = max(0, totalCostBytes - previous.costBytes)
            keysBySourceKey[previous.sourceKey]?.remove(key)
            if keysBySourceKey[previous.sourceKey]?.isEmpty == true {
                keysBySourceKey.removeValue(forKey: previous.sourceKey)
            }
        }

        // Reject single bitmaps larger than the entire cache limit so one giant image can't thrash everything.
        guard safeCost <= costLimit else { return }

        accessTick &+= 1
        let entry = Entry(
            image: image,
            sourceKey: sourceKey,
            costBytes: safeCost,
            lastAccessTick: accessTick,
            placedByPrefetch: placedByPrefetch,
            reusedByPresentation: false
        )
        entries[key] = entry
        keysBySourceKey[sourceKey, default: []].insert(key)
        totalCostBytes += safeCost
        if totalCostBytes > peakCostBytes {
            peakCostBytes = totalCostBytes
        }

        evictIfNeeded(excludingKey: key)
    }

    @discardableResult
    func removeAllVariants(forSourceKey sourceKey: String) -> Int {
        guard let keys = keysBySourceKey.removeValue(forKey: sourceKey) else { return 0 }
        var removedCount = 0
        for key in keys {
            if let entry = entries.removeValue(forKey: key) {
                totalCostBytes = max(0, totalCostBytes - entry.costBytes)
                removedCount += 1
            }
        }
        return removedCount
    }

    func removeAll() {
        entries.removeAll(keepingCapacity: false)
        keysBySourceKey.removeAll(keepingCapacity: false)
        totalCostBytes = 0
    }

    func trimToHalfBudget() {
        let targetCost = costLimit / 2
        let targetCount = countLimit / 2
        evict(untilCostAtMost: targetCost, countAtMost: targetCount, excludingKey: nil)
    }

    private func evictIfNeeded(excludingKey: String?) {
        guard totalCostBytes > costLimit || entries.count > countLimit else { return }
        evict(untilCostAtMost: costLimit, countAtMost: countLimit, excludingKey: excludingKey)
    }

    private func evict(untilCostAtMost maxCost: Int, countAtMost maxCount: Int, excludingKey: String?) {
        guard totalCostBytes > maxCost || entries.count > maxCount else { return }
        let orderedKeys = entries
            .filter { $0.key != excludingKey }
            .sorted { $0.value.lastAccessTick < $1.value.lastAccessTick }
            .map(\.key)

        for victimKey in orderedKeys {
            guard totalCostBytes > maxCost || entries.count > maxCount else { break }
            if let victim = entries.removeValue(forKey: victimKey) {
                totalCostBytes = max(0, totalCostBytes - victim.costBytes)
                keysBySourceKey[victim.sourceKey]?.remove(victimKey)
                if keysBySourceKey[victim.sourceKey]?.isEmpty == true {
                    keysBySourceKey.removeValue(forKey: victim.sourceKey)
                }
                evictionCount += 1
            }
        }
    }
}

// MARK: - Lightweight Runtime Telemetry Snapshot

struct AuraArtworkMetricsSnapshot: Equatable, Sendable {
    var memoryHits: Int = 0
    var diskHits: Int = 0
    var networkFetches: Int = 0
    var coalescedRequests: Int = 0
    var prefetchRequestsStarted: Int = 0
    var prefetchReusedByPresentation: Int = 0
    var cancelledTasks: Int = 0
    var staleResponsesDropped: Int = 0
    var decodeCount: Int = 0
    var totalDecodeDurationMs: Double = 0
    var maxDecodeDurationMs: Double = 0
    var currentMemoryCostBytes: Int = 0
    var peakMemoryCostBytes: Int = 0
    var cachedImageCount: Int = 0
    var evictionCount: Int = 0
    var failureCount: Int = 0

    var averageDecodeDurationMs: Double {
        decodeCount > 0 ? (totalDecodeDurationMs / Double(decodeCount)) : 0
    }
}

// MARK: - Unified Nuke DataCache + Apple Image I/O Production Image Pipeline

@MainActor
final class AuraImageCache {
    static let shared = AuraImageCache()

    /// Signature for injectable data fetching used by deterministic tests.
    typealias DataFetcher = @Sendable (URL) async throws -> Data

    private final class SharedDownload {
        let task: Task<Data?, Never>
        var consumerIDs: Set<UUID>
        init(task: Task<Data?, Never>, initialConsumer: UUID) {
            self.task = task
            self.consumerIDs = [initialConsumer]
        }
    }

    private final class SharedDecode {
        let task: Task<UIImage?, Never>
        var consumerIDs: Set<UUID>
        var initiatedByPrefetch: Bool
        init(task: Task<UIImage?, Never>, initialConsumer: UUID, initiatedByPrefetch: Bool) {
            self.task = task
            self.consumerIDs = [initialConsumer]
            self.initiatedByPrefetch = initiatedByPrefetch
        }
    }

    let pipeline: ImagePipeline
    private let nukeDiskCacheDir: URL?
    private let nukeDataCache: DataCache?
    private let legacyDownsampledCacheDir: URL?
    private let session: URLSession
    private let customDataFetcher: DataFetcher?
    private let memoryCache: AuraBoundedImageMemoryCache
    private let decodeGate: AuraArtworkConcurrencyGate
    private let prefetchNetworkGate: AuraArtworkConcurrencyGate

    private var inFlightDownloads: [String: SharedDownload] = [:]
    private var inFlightDecodes: [String: SharedDecode] = [:]
    private var prefetchTasks: [String: Task<Void, Never>] = [:]
    private var batchTasks: [String: Task<Void, Never>] = [:]
    private var glowColorCache: [String: Color] = [:]
    private var failedCooldownUntil: [String: Date] = [:]
    private var memoryWarningObserver: NSObjectProtocol?

    private var metrics = AuraArtworkMetricsSnapshot()
    private(set) var activeDisplayScale: CGFloat

    private static let maxGlowColorEntries: Int = 128
    private static let maxConcurrentPrefetchTasks: Int = 12
    private static let maxPrefetchBatchSize: Int = 8
    private static let failureCooldownSeconds: TimeInterval = 15.0
    private nonisolated static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    private convenience init() {
        let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        let nukeDir = cachesDir?.appendingPathComponent("AuraNukeDiskCache", isDirectory: true)
        let legacyDir = cachesDir?.appendingPathComponent("AuraDownsampledDiskCache", isDirectory: true)
        self.init(
            memoryCostLimit: 112 * 1024 * 1024,
            memoryCountLimit: 220,
            diskCacheDirectory: nukeDir,
            diskSizeLimit: 192 * 1024 * 1024,
            legacyCleanupDirectory: legacyDir,
            maxConcurrentDecodes: 4,
            dataFetcher: nil,
            observeMemoryWarnings: true
        )
    }

    /// Designated initializer supporting isolated deterministic unit tests (with injectable network
    /// fetcher and temporary disk cache directory) without touching the shared production singleton.
    init(
        memoryCostLimit: Int = 112 * 1024 * 1024,
        memoryCountLimit: Int = 220,
        diskCacheDirectory: URL? = nil,
        diskSizeLimit: Int = 192 * 1024 * 1024,
        legacyCleanupDirectory: URL? = nil,
        maxConcurrentDecodes: Int = 4,
        dataFetcher: DataFetcher? = nil,
        observeMemoryWarnings: Bool = false
    ) {
        self.memoryCache = AuraBoundedImageMemoryCache(
            costLimit: memoryCostLimit,
            countLimit: memoryCountLimit
        )
        self.decodeGate = AuraArtworkConcurrencyGate(maxConcurrent: maxConcurrentDecodes)
        self.prefetchNetworkGate = AuraArtworkConcurrencyGate(maxConcurrent: 3)
        self.customDataFetcher = dataFetcher
        self.activeDisplayScale = Self.resolveSceneDisplayScale()
        self.legacyDownsampledCacheDir = legacyCleanupDirectory

        // Dedicated image URLSession with `urlCache = nil` so Nuke `DataCache` is the sole
        // bounded encoded-image disk cache (eliminates triple RAM/disk duplication).
        let urlConfig = URLSessionConfiguration.default
        urlConfig.urlCache = nil
        urlConfig.requestCachePolicy = .reloadIgnoringLocalCacheData
        urlConfig.httpMaximumConnectionsPerHost = 6
        urlConfig.timeoutIntervalForRequest = 20
        urlConfig.timeoutIntervalForResource = 45
        self.session = URLSession(configuration: urlConfig)

        var config = ImagePipeline.Configuration()
        // Disable Nuke's secondary ImageCache so AuraBoundedImageMemoryCache is the single
        // authoritative decoded memory cache (`0 B` duplicate storage in `ImageCache.shared`).
        config.imageCache = nil
        config.dataLoader = DataLoader(configuration: urlConfig)
        config.dataCachePolicy = .storeOriginalData
        config.isDecompressionEnabled = true
        config.isUsingPrepareForDisplay = true

        if let diskCacheDirectory {
            try? FileManager.default.createDirectory(at: diskCacheDirectory, withIntermediateDirectories: true)
            let dc = try? DataCache(path: diskCacheDirectory)
            if let dc {
                dc.sizeLimit = diskSizeLimit
                config.dataCache = dc
            }
            self.nukeDiskCacheDir = diskCacheDirectory
            self.nukeDataCache = dc
        } else {
            self.nukeDiskCacheDir = nil
            self.nukeDataCache = nil
        }

        self.pipeline = ImagePipeline(configuration: config)

        if observeMemoryWarnings {
            self.memoryWarningObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleMemoryPressure()
                }
            }
        }
    }

    @MainActor
    static func resolveSceneDisplayScale() -> CGFloat {
        for scene in UIApplication.shared.connectedScenes {
            if let windowScene = scene as? UIWindowScene {
                let scale = windowScene.traitCollection.displayScale
                if scale > 0 {
                    return scale
                }
            }
        }
        return 2.0
    }

    func updateDisplayScale(_ scale: CGFloat) {
        guard scale.isFinite, scale >= 1.0 else { return }
        if abs(activeDisplayScale - scale) > 0.01 {
            activeDisplayScale = scale
        }
    }

    func metricsSnapshot() -> AuraArtworkMetricsSnapshot {
        var snap = metrics
        snap.currentMemoryCostBytes = memoryCache.totalCostBytes
        snap.peakMemoryCostBytes = memoryCache.peakCostBytes
        snap.cachedImageCount = memoryCache.count
        snap.evictionCount = memoryCache.evictionCount
        return snap
    }

    func resetMetrics() {
        metrics = AuraArtworkMetricsSnapshot()
    }

    func recordStaleResponseDropped() {
        metrics.staleResponsesDropped += 1
    }

    func handleMemoryPressure() {
        for task in prefetchTasks.values { task.cancel() }
        prefetchTasks.removeAll()
        for task in batchTasks.values { task.cancel() }
        batchTasks.removeAll()
        memoryCache.removeAll()
        glowColorCache.removeAll()
        ImageCache.shared.removeAll()
    }

    // MARK: - Canonical Request API

    func makeRequest(
        url: URL,
        role: AuraArtworkRole,
        logicalSize: CGSize? = nil,
        displayScale: CGFloat? = nil,
        cropMode: AuraArtworkCropMode = .none,
        revisionToken: String? = nil,
        priority: AuraArtworkPriority? = nil
    ) -> AuraArtworkRequest {
        AuraArtworkRequest.make(
            url: url,
            role: role,
            logicalSize: logicalSize,
            displayScale: displayScale ?? activeDisplayScale,
            cropMode: cropMode,
            revisionToken: revisionToken,
            priority: priority
        )
    }

    func cachedUIImage(for request: AuraArtworkRequest, markPresentationAccess: Bool = false) -> UIImage? {
        if let hit = memoryCache.image(forKey: request.memoryCacheKey, markPresentationAccess: markPresentationAccess) {
            if markPresentationAccess {
                metrics.memoryHits += 1
                if hit.wasPrefetchReuse {
                    metrics.prefetchReusedByPresentation += 1
                }
            }
            return hit.image
        }
        return nil
    }

    func loadUIImage(for request: AuraArtworkRequest, isPrefetch: Bool = false) async -> UIImage? {
        let memKey = request.memoryCacheKey
        if let hit = memoryCache.image(forKey: memKey, markPresentationAccess: !isPrefetch) {
            if !isPrefetch {
                metrics.memoryHits += 1
                if hit.wasPrefetchReuse {
                    metrics.prefetchReusedByPresentation += 1
                }
            }
            return hit.image
        }

        let sourceKey = request.sourceCacheKey
        if let cooldownUntil = failedCooldownUntil[sourceKey] {
            if Date() < cooldownUntil {
                return nil
            }
            failedCooldownUntil.removeValue(forKey: sourceKey)
        }

        let consumerID = UUID()
        let sharedDecode: SharedDecode
        if let existing = inFlightDecodes[memKey] {
            existing.consumerIDs.insert(consumerID)
            if !isPrefetch {
                existing.initiatedByPrefetch = false
            }
            metrics.coalescedRequests += 1
            sharedDecode = existing
        } else {
            let task = Task<UIImage?, Never>(priority: request.priority.taskPriority) { [weak self] in
                guard let self else { return nil }
                defer {
                    self.inFlightDecodes.removeValue(forKey: memKey)
                }
                return await self.executeDecodePipeline(for: request, isPrefetch: isPrefetch)
            }
            let created = SharedDecode(task: task, initialConsumer: consumerID, initiatedByPrefetch: isPrefetch)
            inFlightDecodes[memKey] = created
            sharedDecode = created
        }

        return await withTaskCancellationHandler {
            await sharedDecode.task.value
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.detachDecodeConsumer(consumerID, forKey: memKey)
            }
        }
    }

    private func detachDecodeConsumer(_ consumerID: UUID, forKey key: String) {
        guard let shared = inFlightDecodes[key],
              shared.consumerIDs.remove(consumerID) != nil else { return }
        if shared.consumerIDs.isEmpty {
            shared.task.cancel()
            inFlightDecodes.removeValue(forKey: key)
            metrics.cancelledTasks += 1
        }
    }

    private func executeDecodePipeline(for request: AuraArtworkRequest, isPrefetch: Bool) async -> UIImage? {
        guard !Task.isCancelled else { return nil }

        guard let encodedData = await fetchEncodedData(for: request, isPrefetch: isPrefetch),
              !encodedData.isEmpty,
              !Task.isCancelled else {
            return nil
        }

        // Acquire bounded decode slot (visible `.critical`/`.high` loads jump ahead of `.low` prefetch).
        let gate = self.decodeGate
        let acquired = await gate.acquire(priority: request.priority)
        guard acquired else { return nil }
        defer {
            Task { await gate.release() }
        }

        guard !Task.isCancelled else { return nil }

        let decodedResult: AuraArtworkDecodeResult? = await AuraBackgroundWork.runNonThrowing(
            priority: request.priority.taskPriority
        ) {
            guard !Task.isCancelled else { return nil }
            return AuraArtworkDecoder.decode(data: encodedData, request: request)
        }

        if let decodedResult {
            guard !Task.isCancelled else { return nil }
            let prepared: UIImage
            if request.role == .glowColorSample {
                prepared = decodedResult.image
            } else {
                prepared = await decodedResult.image.byPreparingForDisplay() ?? decodedResult.image
            }
            let finalCost = AuraArtworkDecoder.estimatedBitmapBytes(for: prepared)
            metrics.decodeCount += 1
            metrics.totalDecodeDurationMs += decodedResult.decodeDurationMs
            if decodedResult.decodeDurationMs > metrics.maxDecodeDurationMs {
                metrics.maxDecodeDurationMs = decodedResult.decodeDurationMs
            }
            let placedByPrefetch = inFlightDecodes[request.memoryCacheKey]?.initiatedByPrefetch ?? isPrefetch
            memoryCache.insert(
                prepared,
                forKey: request.memoryCacheKey,
                sourceKey: request.sourceCacheKey,
                costBytes: finalCost,
                placedByPrefetch: placedByPrefetch
            )
            return prepared
        }

        // Fallback to Nuke's full decoder ONLY if ImageIO failed on a valid payload (e.g. exotic format).
        guard !Task.isCancelled else { return nil }
        if customDataFetcher == nil, let fallbackImage = try? await pipeline.image(for: ImageRequest(url: request.url)) {
            guard !Task.isCancelled else { return nil }
            let prepared = await fallbackImage.byPreparingForDisplay() ?? fallbackImage
            let cost = AuraArtworkDecoder.estimatedBitmapBytes(for: prepared)
            metrics.decodeCount += 1
            let placedByPrefetch = inFlightDecodes[request.memoryCacheKey]?.initiatedByPrefetch ?? isPrefetch
            memoryCache.insert(
                prepared,
                forKey: request.memoryCacheKey,
                sourceKey: request.sourceCacheKey,
                costBytes: cost,
                placedByPrefetch: placedByPrefetch
            )
            return prepared
        }

        metrics.failureCount += 1
        nukeDataCache?.removeData(for: request.sourceCacheKey)
        failedCooldownUntil[request.sourceCacheKey] = Date().addingTimeInterval(Self.failureCooldownSeconds)
        return nil
    }

    private func fetchEncodedData(for request: AuraArtworkRequest, isPrefetch: Bool) async -> Data? {
        let sourceKey = request.sourceCacheKey

        // 1. Check single authoritative encoded disk cache (Nuke DataCache) off the main actor.
        if let diskCache = nukeDataCache {
            let diskData: Data? = await AuraBackgroundWork.runNonThrowing(priority: request.priority.taskPriority) {
                guard !Task.isCancelled else { return nil }
                let data = diskCache.cachedData(for: sourceKey)
                return (data?.isEmpty == false) ? data : nil
            }
            if let diskData {
                metrics.diskHits += 1
                return diskData
            }
        }

        // 2. Coalesce simultaneous network downloads for the exact same canonical source URL.
        let consumerID = UUID()
        let sharedDownload: SharedDownload
        if let existing = inFlightDownloads[sourceKey] {
            existing.consumerIDs.insert(consumerID)
            metrics.coalescedRequests += 1
            sharedDownload = existing
        } else {
            let url = request.url
            let urlSession = self.session
            let fetcher = self.customDataFetcher
            let diskCache = self.nukeDataCache
            let gate = self.prefetchNetworkGate
            let priority = request.priority

            let task = Task<Data?, Never>(priority: priority.taskPriority) { [weak self] in
                defer {
                    self?.inFlightDownloads.removeValue(forKey: sourceKey)
                }

                if isPrefetch {
                    let ok = await gate.acquire(priority: priority)
                    guard ok else { return nil }
                }
                defer {
                    if isPrefetch {
                        Task { await gate.release() }
                    }
                }

                guard !Task.isCancelled else { return nil }
                self?.metrics.networkFetches += 1

                let fetchedData: Data? = await AuraBackgroundWork.runNonThrowing(priority: priority.taskPriority) {
                    guard !Task.isCancelled else { return nil }
                    if let fetcher {
                        guard let data = try? await fetcher(url), !data.isEmpty else {
                            return nil
                        }
                        return data
                    }
                    if url.isFileURL {
                        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
                            return nil
                        }
                        return data
                    }
                    guard let (data, resp) = try? await urlSession.data(from: url), !data.isEmpty else {
                        return nil
                    }
                    if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                        return nil
                    }
                    return data
                }

                guard let fetchedData, !Task.isCancelled else {
                    if !Task.isCancelled {
                        self?.metrics.failureCount += 1
                        self?.failedCooldownUntil[sourceKey] = Date().addingTimeInterval(Self.failureCooldownSeconds)
                    }
                    return nil
                }

                diskCache?.storeData(fetchedData, for: sourceKey)
                return fetchedData
            }

            let created = SharedDownload(task: task, initialConsumer: consumerID)
            inFlightDownloads[sourceKey] = created
            sharedDownload = created
        }

        return await withTaskCancellationHandler {
            await sharedDownload.task.value
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.detachDownloadConsumer(consumerID, forKey: sourceKey)
            }
        }
    }

    private func detachDownloadConsumer(_ consumerID: UUID, forKey key: String) {
        guard let shared = inFlightDownloads[key],
              shared.consumerIDs.remove(consumerID) != nil else { return }
        if shared.consumerIDs.isEmpty {
            shared.task.cancel()
            inFlightDownloads.removeValue(forKey: key)
            metrics.cancelledTasks += 1
        }
    }

    // MARK: - Canonical Prefetching (Bounded, Key-Aligned & Cancellable)

    func prefetch(
        urls: [URL],
        role: AuraArtworkRole,
        logicalSize: CGSize? = nil,
        limit: Int = 10
    ) {
        guard !urls.isEmpty else { return }
        let boundedLimit = min(max(limit, 1), Self.maxConcurrentPrefetchTasks)
        for url in urls.prefix(boundedLimit) {
            if prefetchTasks.count >= Self.maxConcurrentPrefetchTasks {
                break
            }
            let req = makeRequest(url: url, role: role, logicalSize: logicalSize, priority: .low)
            let key = req.memoryCacheKey
            if memoryCache.contains(key: key) || prefetchTasks[key] != nil || inFlightDecodes[key] != nil {
                continue
            }
            metrics.prefetchRequestsStarted += 1
            prefetchTasks[key] = Task(priority: .utility) { [weak self] in
                guard let self, !Task.isCancelled else { return }
                defer { self.prefetchTasks.removeValue(forKey: key) }
                _ = await self.loadUIImage(for: req, isPrefetch: true)
            }
        }
    }

    func prefetchWindow(
        urls: [URL],
        currentIndex: Int,
        lookahead: Int = 6,
        role: AuraArtworkRole,
        logicalSize: CGSize? = nil
    ) {
        let start = max(0, currentIndex + 1)
        let end = min(urls.count, start + max(lookahead, 1))
        guard start < end else { return }
        prefetch(urls: Array(urls[start..<end]), role: role, logicalSize: logicalSize, limit: lookahead)
    }

    func stopPrefetching(
        urls: [URL],
        role: AuraArtworkRole,
        logicalSize: CGSize? = nil
    ) {
        guard !urls.isEmpty else { return }
        for url in urls {
            let key = makeRequest(url: url, role: role, logicalSize: logicalSize, priority: .low).memoryCacheKey
            if let task = prefetchTasks.removeValue(forKey: key) {
                task.cancel()
            }
        }
    }

    func prefetchBatch(
        key: String,
        urls: [URL],
        role: AuraArtworkRole,
        logicalSize: CGSize? = nil
    ) {
        batchTasks[key]?.cancel()
        batchTasks.removeValue(forKey: key)
        guard !urls.isEmpty else { return }

        let limitedURLs = Array(urls.prefix(Self.maxPrefetchBatchSize))
        batchTasks[key] = Task(priority: .utility) { [weak self] in
            guard let self else { return }
            defer { self.batchTasks.removeValue(forKey: key) }
            for url in limitedURLs {
                if Task.isCancelled { return }
                let req = self.makeRequest(url: url, role: role, logicalSize: logicalSize, priority: .low)
                if self.memoryCache.contains(key: req.memoryCacheKey) {
                    continue
                }
                self.metrics.prefetchRequestsStarted += 1
                _ = await self.loadUIImage(for: req, isPrefetch: true)
            }
        }
    }

    func cancelPrefetchBatch(key: String) {
        batchTasks[key]?.cancel()
        batchTasks.removeValue(forKey: key)
    }

    func cancelPrefetchBatches(except activeKeys: Set<String>) {
        let staleKeys = batchTasks.keys.filter { !activeKeys.contains($0) }
        for key in staleKeys {
            batchTasks[key]?.cancel()
            batchTasks.removeValue(forKey: key)
        }
    }

    // MARK: - Surgical Single-Artwork Invalidation (Change Artwork & Override Updates)

    /// Invalidates all decoded memory variants (and optionally encoded disk bytes) for specific URLs
    /// without purging unrelated cached titles.
    func invalidateArtwork(urls: [URL], includeDisk: Bool = false) {
        for url in urls {
            let sourceKey = url.absoluteString
            memoryCache.removeAllVariants(forSourceKey: sourceKey)
            glowColorCache.removeValue(forKey: sourceKey)
            failedCooldownUntil.removeValue(forKey: sourceKey)
            if includeDisk {
                nukeDataCache?.removeData(for: sourceKey)
            }
        }
    }

    /// Invalidates all TMDB size variants and custom URL entries associated with changed artwork paths
    /// so user-selected artwork changes never surface stale cached bitmaps or glow colors.
    func invalidateArtworkPaths(_ paths: [String?], includeDiskForExternalURLs: Bool = true) {
        let tmdbSizes = ["original", "w1280", "w780", "w500", "w342", "h632", "w300", "w185"]
        for rawPath in paths {
            guard let path = rawPath?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty else {
                continue
            }
            if path.hasPrefix("http://") || path.hasPrefix("https://"), let url = URL(string: path) {
                invalidateArtwork(urls: [url], includeDisk: includeDiskForExternalURLs)
            } else {
                let variantURLs = tmdbSizes.compactMap { TMDBService.shared.imageURL(path: path, size: $0) }
                invalidateArtwork(urls: variantURLs, includeDisk: false)
            }
        }
    }

    // MARK: - Backward-Compatible Legacy API (Forwards Cleanly Through Canonical Engine)

    func cachedUIImage(for url: URL, targetSize: CGSize? = nil, cropToFill: Bool = true) -> UIImage? {
        let req = AuraArtworkRequest.legacy(
            url: url,
            targetSize: targetSize,
            cropToFill: cropToFill,
            displayScale: activeDisplayScale
        )
        return cachedUIImage(for: req, markPresentationAccess: false)
    }

    func loadUIImage(for url: URL, targetSize: CGSize? = nil, cropToFill: Bool = true) async -> UIImage? {
        let req = AuraArtworkRequest.legacy(
            url: url,
            targetSize: targetSize,
            cropToFill: cropToFill,
            displayScale: activeDisplayScale
        )
        return await loadUIImage(for: req, isPrefetch: false)
    }

    func prefetch(urls: [URL], targetSize: CGSize? = nil, cropToFill: Bool = true) {
        guard !urls.isEmpty else { return }
        for url in urls.prefix(Self.maxConcurrentPrefetchTasks) {
            if prefetchTasks.count >= Self.maxConcurrentPrefetchTasks {
                break
            }
            let req = AuraArtworkRequest.legacy(
                url: url,
                targetSize: targetSize,
                cropToFill: cropToFill,
                displayScale: activeDisplayScale,
                priority: .low
            )
            let key = req.memoryCacheKey
            if memoryCache.contains(key: key) || prefetchTasks[key] != nil || inFlightDecodes[key] != nil {
                continue
            }
            metrics.prefetchRequestsStarted += 1
            prefetchTasks[key] = Task(priority: .utility) { [weak self] in
                guard let self, !Task.isCancelled else { return }
                defer { self.prefetchTasks.removeValue(forKey: key) }
                _ = await self.loadUIImage(for: req, isPrefetch: true)
            }
        }
    }

    func prefetchWindow(
        urls: [URL],
        currentIndex: Int,
        lookahead: Int = 6,
        targetSize: CGSize? = nil,
        cropToFill: Bool = true
    ) {
        let start = max(0, currentIndex + 1)
        let end = min(urls.count, start + max(lookahead, 1))
        guard start < end else { return }
        prefetch(urls: Array(urls[start..<end]), targetSize: targetSize, cropToFill: cropToFill)
    }

    func stopPrefetching(urls: [URL], targetSize: CGSize? = nil, cropToFill: Bool = true) {
        guard !urls.isEmpty else { return }
        for url in urls {
            let key = AuraArtworkRequest.legacy(
                url: url,
                targetSize: targetSize,
                cropToFill: cropToFill,
                displayScale: activeDisplayScale,
                priority: .low
            ).memoryCacheKey
            prefetchTasks.removeValue(forKey: key)?.cancel()
        }
    }

    func prefetchBatch(
        key: String,
        urls: [URL],
        targetSize: CGSize? = nil,
        cropToFill: Bool = true
    ) {
        batchTasks[key]?.cancel()
        batchTasks.removeValue(forKey: key)
        guard !urls.isEmpty else { return }

        let limitedURLs = Array(urls.prefix(Self.maxPrefetchBatchSize))
        batchTasks[key] = Task(priority: .utility) { [weak self] in
            guard let self else { return }
            defer { self.batchTasks.removeValue(forKey: key) }
            for url in limitedURLs {
                if Task.isCancelled { return }
                let req = AuraArtworkRequest.legacy(
                    url: url,
                    targetSize: targetSize,
                    cropToFill: cropToFill,
                    displayScale: self.activeDisplayScale,
                    priority: .low
                )
                if self.memoryCache.contains(key: req.memoryCacheKey) {
                    continue
                }
                self.metrics.prefetchRequestsStarted += 1
                _ = await self.loadUIImage(for: req, isPrefetch: true)
            }
        }
    }

    // MARK: - Ambient Glow Color Extraction (Strict 1× Low-Res Reuse)

    /// Extracts an ambient highlight color off the main thread from a strictly 1× 96×96px sample,
    /// reusing existing encoded disk cache bytes whenever the URL was already downloaded for a card or hero.
    func extractGlowColor(for url: URL) async -> Color? {
        let key = url.absoluteString
        if let cached = glowColorCache[key] {
            return cached
        }

        let sampleReq = makeRequest(url: url, role: .glowColorSample, displayScale: 1.0, priority: .veryLow)
        guard let uiImage = await loadUIImage(for: sampleReq, isPrefetch: false),
              let cgImage = uiImage.cgImage else {
            return nil
        }

        let rgb = await AuraBackgroundWork.runNonThrowing(priority: .utility) { () -> (Double, Double, Double)? in
            guard !Task.isCancelled else { return nil }
            let ciInput = CIImage(cgImage: cgImage)
            let extent = ciInput.extent
            guard extent.width > 0, extent.height > 0,
                  let filter = CIFilter(name: "CIAreaAverage", parameters: [
                      kCIInputImageKey: ciInput,
                      kCIInputExtentKey: CIVector(cgRect: extent)
                  ]),
                  let outputImage = filter.outputImage else {
                return nil
            }

            var bitmap = [UInt8](repeating: 0, count: 4)
            AuraImageCache.sharedCIContext.render(
                outputImage,
                toBitmap: &bitmap,
                rowBytes: 4,
                bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                format: .RGBA8,
                colorSpace: CGColorSpaceCreateDeviceRGB()
            )

            var r = CGFloat(bitmap[0]) / 255.0
            var g = CGFloat(bitmap[1]) / 255.0
            var b = CGFloat(bitmap[2]) / 255.0

            // Gently boost dark/muted average colors so Soft Glow stays richly tinted on black cinema UI.
            var hue: CGFloat = 0
            var sat: CGFloat = 0
            var bri: CGFloat = 0
            var alpha: CGFloat = 1
            let uiColor = UIColor(red: r, green: g, blue: b, alpha: 1)
            if uiColor.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &alpha) {
                let boosted = UIColor(
                    hue: hue,
                    saturation: max(sat, 0.36),
                    brightness: min(max(bri, 0.42), 0.78),
                    alpha: 1.0
                )
                boosted.getRed(&r, green: &g, blue: &b, alpha: &alpha)
            }

            return (Double(r), Double(g), Double(b))
        }

        guard let (r, g, b) = rgb else { return nil }
        let color = Color(red: r, green: g, blue: b)
        if glowColorCache.count >= Self.maxGlowColorEntries {
            glowColorCache.removeAll(keepingCapacity: true)
        }
        glowColorCache[key] = color
        return color
    }

    var diskCacheDirectories: [URL] {
        [nukeDiskCacheDir, legacyDownsampledCacheDir].compactMap { $0 }
    }

    func clearAllCaches() {
        for task in prefetchTasks.values { task.cancel() }
        prefetchTasks.removeAll()
        for task in batchTasks.values { task.cancel() }
        batchTasks.removeAll()
        for shared in inFlightDecodes.values { shared.task.cancel() }
        inFlightDecodes.removeAll()
        for shared in inFlightDownloads.values { shared.task.cancel() }
        inFlightDownloads.removeAll()
        memoryCache.removeAll()
        glowColorCache.removeAll()
        failedCooldownUntil.removeAll()
        ImageCache.shared.removeAll()
        nukeDataCache?.removeAll()
    }
}

// MARK: - Ordered Image Fallback Resolver

enum AuraImageLoadResolver {
    static func uniqueCandidates(primary: URL?, fallbacks: [URL]) -> [URL] {
        var result: [URL] = []
        var seen: Set<String> = []
        if let primary, seen.insert(primary.absoluteString).inserted {
            result.append(primary)
        }
        for candidate in fallbacks where seen.insert(candidate.absoluteString).inserted {
            result.append(candidate)
        }
        return result
    }

    static func resolveFirstAvailable<ImageResult>(
        candidates: [URL],
        loader: (URL) async -> ImageResult?
    ) async -> (url: URL, image: ImageResult)? {
        for candidate in candidates {
            guard !Task.isCancelled else { return nil }
            if let image = await loader(candidate) {
                guard !Task.isCancelled else { return nil }
                return (candidate, image)
            }
        }
        return nil
    }

    static func shouldApplyAsyncResult(
        activeKey: String?,
        expectedKey: String,
        isCancelled: Bool
    ) -> Bool {
        !isCancelled && activeKey == expectedKey
    }
}

// MARK: - Canonical Adaptive Cached SwiftUI Image View

struct AuraCachedImage<Content: View, Placeholder: View>: View {
    let url: URL?
    var role: AuraArtworkRole? = nil
    var targetSize: CGSize? = nil
    var cropToFill: Bool = true
    var keepPreviousWhileLoading: Bool = false
    var crossfadeDuration: Double = 0.22
    var fallbackURLs: [URL] = []
    var revisionToken: String? = nil
    var priority: AuraArtworkPriority? = nil
    var onImageLoaded: ((UIImage) -> Void)? = nil
    var onImageURLResolved: ((URL) -> Void)? = nil
    @ViewBuilder let content: (Image) -> Content
    @ViewBuilder let placeholder: () -> Placeholder

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var loadedImage: UIImage?
    @State private var loadedKey: String?
    @State private var previousImage: UIImage?
    @State private var imageOpacity: Double = 1.0

    private var candidateURLs: [URL] {
        AuraImageLoadResolver.uniqueCandidates(primary: url, fallbacks: fallbackURLs)
    }

    private func buildRequest(for candidate: URL) -> AuraArtworkRequest {
        if let role {
            return AuraArtworkRequest.make(
                url: candidate,
                role: role,
                logicalSize: targetSize,
                displayScale: displayScale,
                cropMode: .none,
                revisionToken: revisionToken,
                priority: priority
            )
        }
        return AuraArtworkRequest.legacy(
            url: candidate,
            targetSize: targetSize,
            cropToFill: cropToFill,
            displayScale: displayScale,
            priority: priority ?? .normal
        )
    }

    private var requestKey: String? {
        let candidates = candidateURLs
        guard !candidates.isEmpty else { return nil }
        return candidates.map { buildRequest(for: $0).memoryCacheKey }.joined(separator: ",")
    }

    private var effectiveCrossfadeDuration: Double {
        reduceMotion ? 0.0 : crossfadeDuration
    }

    private var activeImage: UIImage? {
        if let loadedImage, loadedKey == requestKey {
            return loadedImage
        }
        for candidate in candidateURLs {
            let req = buildRequest(for: candidate)
            if let cached = AuraImageCache.shared.cachedUIImage(for: req, markPresentationAccess: false) {
                return cached
            }
        }
        if keepPreviousWhileLoading, loadedKey != nil, let loadedImage {
            return loadedImage
        }
        return nil
    }

    var body: some View {
        ZStack {
            if keepPreviousWhileLoading, let previousImage, (loadedKey != requestKey || imageOpacity < 1.0) {
                content(Image(uiImage: previousImage))
            }

            if let uiImage = activeImage {
                content(Image(uiImage: uiImage))
                    .opacity(effectiveCrossfadeDuration > 0 && loadedKey == requestKey ? imageOpacity : 1.0)
            } else if !keepPreviousWhileLoading || previousImage == nil {
                placeholder()
            }
        }
        .task(id: requestKey) {
            AuraImageCache.shared.updateDisplayScale(displayScale)

            let oldImage = loadedImage ?? previousImage
            let candidates = candidateURLs
            guard !candidates.isEmpty, let currentKey = requestKey else {
                if !keepPreviousWhileLoading {
                    loadedImage = nil
                    loadedKey = nil
                    previousImage = nil
                }
                return
            }

            // Synchronous warm memory-cache hit: present immediately with ZERO crossfade flash or sleep.
            for candidate in candidates {
                let req = buildRequest(for: candidate)
                if let hit = AuraImageCache.shared.cachedUIImage(for: req, markPresentationAccess: true) {
                    guard AuraImageLoadResolver.shouldApplyAsyncResult(
                        activeKey: requestKey,
                        expectedKey: currentKey,
                        isCancelled: Task.isCancelled
                    ) else {
                        AuraImageCache.shared.recordStaleResponseDropped()
                        return
                    }
                    await applyResolvedImage(hit, resolvedURL: candidate, forKey: currentKey, fromMemoryCache: true)
                    return
                }
            }

            if keepPreviousWhileLoading, let oldImage, loadedKey != currentKey {
                previousImage = oldImage
            }

            if let resolved = await AuraImageLoadResolver.resolveFirstAvailable(candidates: candidates, loader: { candidate in
                let req = buildRequest(for: candidate)
                return await AuraImageCache.shared.loadUIImage(for: req, isPrefetch: false)
            }) {
                guard AuraImageLoadResolver.shouldApplyAsyncResult(
                    activeKey: requestKey,
                    expectedKey: currentKey,
                    isCancelled: Task.isCancelled
                ) else {
                    AuraImageCache.shared.recordStaleResponseDropped()
                    return
                }
                await applyResolvedImage(resolved.image, resolvedURL: resolved.url, forKey: currentKey, fromMemoryCache: false)
            }
        }
    }

    @MainActor
    private func applyResolvedImage(
        _ image: UIImage,
        resolvedURL: URL,
        forKey currentKey: String,
        fromMemoryCache: Bool
    ) async {
        let fade = fromMemoryCache ? 0.0 : effectiveCrossfadeDuration
        if fade > 0, (!keepPreviousWhileLoading || (loadedKey != nil && loadedKey != currentKey) || previousImage != nil) {
            imageOpacity = 0.0
            loadedImage = image
            loadedKey = currentKey
            withAnimation(.easeInOut(duration: fade)) {
                imageOpacity = 1.0
            }
            onImageLoaded?(image)
            onImageURLResolved?(resolvedURL)
            try? await Task.sleep(for: .seconds(fade))
            if AuraImageLoadResolver.shouldApplyAsyncResult(
                activeKey: requestKey,
                expectedKey: currentKey,
                isCancelled: Task.isCancelled
            ) && loadedKey == currentKey {
                previousImage = nil
            }
        } else {
            loadedImage = image
            loadedKey = currentKey
            imageOpacity = 1.0
            previousImage = nil
            onImageLoaded?(image)
            onImageURLResolved?(resolvedURL)
        }
    }
}

// MARK: - Lightweight Poster Shimmer Placeholder

struct AuraShimmerPlaceholderView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var cornerRadius: CGFloat = 14
    var iconName: String? = nil

    @State private var pulse: Bool = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.auraSurface)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.02),
                                Color.white.opacity((!reduceMotion && pulse) ? 0.09 : 0.03),
                                Color.white.opacity(0.02)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay {
                if let iconName {
                    Image(systemName: iconName)
                        .font(.system(size: 36))
                        .foregroundStyle(.white.opacity(0.20))
                }
            }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                    pulse = true
                }
            }
    }
}
