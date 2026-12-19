import Foundation
import SwiftUI
import UIKit
import ImageIO
import CoreImage
import Observation
import Nuke
import os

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
/// focus headroom, decoded bitmap byte ceilings, content mode, framing, and default priority.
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

    /// Preferred TMDB `/t/p/<size>` variant for this role.
    /// - Full-screen / settled visible hero backdrops (`homeBackdrop`, `detailBackdrop`,
    ///   `catalogBackdrop`, `personHeroBackdrop`, etc.) request `original` bounded directly in
    ///   Image I/O while showing already-cached `w1280` provisionally during upgrade.
    /// - Grid cards (`catalogCard`) remain at `w1280` so browsing never downloads `original` per card.
    var preferredTMDBSize: String {
        switch self {
        case .homeBackdrop, .detailBackdrop, .streamPickerBackdrop, .changeArtworkPreview, .playerBackdrop,
             .catalogBackdrop, .personHeroBackdrop:
            return "original"
        case .catalogCard, .settingsBackdrop:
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
        case .compactTitleLogo, .nowPlayingArtwork:
            return "w500"
        }
    }

    /// Ordered graceful TMDB fallback sizes if `preferredTMDBSize` is unavailable or fails.
    /// For `.catalogBackdrop` and `.personHeroBackdrop`, `w1280` serves as both an immediate
    /// warm provisional representation (shared with `.catalogCard`) and a fallback if `original` fails.
    var fallbackTMDBSizes: [String] {
        switch self {
        case .homeBackdrop, .detailBackdrop, .streamPickerBackdrop, .changeArtworkPreview, .playerBackdrop:
            return ["w1280"]
        case .catalogBackdrop, .personHeroBackdrop:
            return ["w1280", "w780"]
        case .catalogCard, .settingsBackdrop:
            return ["w780"]
        case .castAvatar:
            return ["w342"]
        case .personHeroPortrait:
            return ["h632"]
        case .titleLogo, .posterCard:
            return ["w500"]
        default:
            return []
        }
    }

    /// Primary fallback size accessor preserved for source compatibility.
    var fallbackTMDBSize: String? {
        fallbackTMDBSizes.first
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
    /// Cast circles measured at ~382px physical width vs 298px unfocused (`1.28×` on tvOS 27.2 `.borderless`).
    var focusScaleAllowance: CGFloat {
        switch self {
        case .catalogCard, .shelfCard, .episodeStill, .posterCard, .changeArtworkThumb:
            return 1.08
        case .castAvatar:
            return 1.28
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

    var defaultLogicalSize: CGSize {
        switch self {
        case .homeBackdrop:
            return CGSize(width: 1920, height: 1080)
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

    /// Hard upper pixel dimension cap per role and display density.
    /// Bucket rounding is ALWAYS clamped to these bounds afterwards so non-32-aligned caps
    /// (such as Up Next `108` @1× / `216` @2×) are never overshot.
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
            return isHighDensity ? CGSize(width: 384, height: 384) : CGSize(width: 192, height: 192)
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

    /// Strict per-role decoded bitmap memory ceiling (in bytes) preventing extreme aspect-ratio inputs
    /// (e.g. `2560×16000` aspect-fill -> `156.25 MiB`) from allocating oversized buffers while preserving
    /// normal portrait headroom (e.g. `384×576` = `0.84 MiB` for `.castAvatar`).
    func maxDecodedBitmapBytes(forDisplayScale displayScale: CGFloat) -> Int {
        let isHighDensity = displayScale >= 1.5 && usesDisplayScale
        let mib = 1024 * 1024
        switch self {
        case .homeBackdrop, .detailBackdrop, .streamPickerBackdrop, .changeArtworkPreview, .playerBackdrop:
            return (isHighDensity ? 20 : 12) * mib
        case .catalogBackdrop, .personHeroBackdrop:
            return (isHighDensity ? 12 : 6) * mib
        case .catalogCard, .personHeroPortrait, .posterCard:
            return (isHighDensity ? 6 : 3) * mib
        case .shelfCard, .episodeStill, .changeArtworkThumb, .settingsBackdrop:
            return (isHighDensity ? 4 : 2) * mib
        case .castAvatar:
            return (isHighDensity ? 2 : 1) * mib
        case .titleLogo:
            return (isHighDensity ? 3 : 2) * mib
        case .compactTitleLogo, .listRowPoster, .upNextThumbnail, .nowPlayingArtwork:
            return (isHighDensity ? 2 : 1) * mib
        case .ambientThemeBackdrop:
            return 1 * mib
        case .glowColorSample:
            return 256 * 1024
        }
    }

    /// Canonical normalized target pixel size. Always clamps AFTER bucket rounding so non-32-aligned
    /// caps (such as Up Next `108`/`216`) are strictly respected.
    func canonicalTargetPixelSize(
        logicalSize: CGSize? = nil,
        displayScale: CGFloat
    ) -> CGSize {
        let clampedScale = max(displayScale, 1.0)
        let effectiveScale: CGFloat = usesDisplayScale ? clampedScale : 1.0
        let cap = maxPixelDimensions(forDisplayScale: clampedScale)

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
            let bucketedW = min(Self.snapToBucket(rawW, step: 32), cap.width)
            let bucketedH = min(Self.snapToBucket(rawH, step: 32), cap.height)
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
    let maxDecodedBitmapBytes: Int
    let contentMode: AuraArtworkContentMode
    let cropMode: AuraArtworkCropMode
    let revisionToken: String?
    /// Priority affects scheduling ONLY — explicitly excluded from cache identity
    /// so `.low` prefetch and `.critical` presentation share one memory entry.
    let priority: AuraArtworkPriority

    var targetPixelSize: CGSize {
        CGSize(width: targetPixelWidth, height: targetPixelHeight)
    }

    /// Bare URL identity independent of revision token (used for cross-revision surgical invalidation).
    var bareSourceKey: String {
        url.absoluteString
    }

    /// Canonical encoded disk cache identity (shared across decoded sizes/roles for this URL & revision).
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
        let byteCap = role.maxDecodedBitmapBytes(forDisplayScale: clampedScale)
        return AuraArtworkRequest(
            url: url,
            role: role,
            targetPixelWidth: max(1, Int(pixelSize.width.rounded())),
            targetPixelHeight: max(1, Int(pixelSize.height.rounded())),
            effectiveScale: effectiveScale,
            maxDecodedBitmapBytes: byteCap,
            contentMode: role.contentMode,
            cropMode: cropMode,
            revisionToken: revisionToken,
            priority: priority ?? role.defaultPriority
        )
    }

    /// Compatibility factory for legacy `(url, targetSize, cropToFill)` call sites.
    /// Clamps AFTER bucket rounding just like the canonical path.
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
            inferredRole = w <= 200 ? .upNextThumbnail : .ambientThemeBackdrop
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
        let rawW = w * effectiveScale * inferredRole.focusScaleAllowance
        let rawH = h * effectiveScale * inferredRole.focusScaleAllowance
        let pxW = min(AuraArtworkRole.snapToBucket(rawW, step: 32), cap.width)
        let pxH = min(AuraArtworkRole.snapToBucket(rawH, step: 32), cap.height)
        return AuraArtworkRequest(
            url: url,
            role: inferredRole,
            targetPixelWidth: max(1, Int(pxW.rounded())),
            targetPixelHeight: max(1, Int(pxH.rounded())),
            effectiveScale: effectiveScale,
            maxDecodedBitmapBytes: inferredRole.maxDecodedBitmapBytes(forDisplayScale: clampedScale),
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
    /// - TMDB relative paths resolve to `role.preferredTMDBSize`, followed by `role.fallbackTMDBSizes` in order.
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
                for fallbackSize in role.fallbackTMDBSizes where fallbackSize != role.preferredTMDBSize {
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

// MARK: - Presentation Resolution State (Separates Transitional / Provisional / Final States)

struct AuraArtworkResolvedState: Equatable, Sendable {
    let presentationIdentity: String?
    let resolvedURL: URL?
    let candidateIndex: Int?
    let isProvisional: Bool
    let isFinal: Bool
    let isExhausted: Bool

    var diagnosticSummary: String {
        let id = presentationIdentity ?? "none"
        let asset = resolvedURL?.lastPathComponent ?? (isExhausted ? "exhausted" : "loading")
        let tier = resolvedURL?.pathComponents.dropLast().last ?? "none"
        return "id=\(id)|asset=\(asset)|tier=\(tier)|final=\(isFinal ? 1 : 0)|provisional=\(isProvisional ? 1 : 0)"
    }
}

/// Zero-visual-impact UI-test probe reporting actual resolved `AuraCachedImage` state ONLY when
/// launched with `-screenshotTab` in DEBUG builds. Compiles to EmptyView in Release and normal runs.
struct AuraUITestArtworkProbeView: View {
    let identifier: String
    let state: AuraArtworkResolvedState?

    var body: some View {
        #if DEBUG
        if AuraTVApp.rawScreenshotTabArgument() != nil {
            let summary = state?.diagnosticSummary ?? "id=none|asset=loading|tier=none|final=0|provisional=0"
            Text(summary)
                .font(.system(size: 1))
                .lineLimit(1)
                .frame(width: 2, height: 2)
                .opacity(0.01)
                .clipped()
                .allowsHitTesting(false)
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier(identifier)
                .accessibilityLabel(summary)
                .accessibilityValue(summary)
        }
        #endif
    }
}

// MARK: - Bounded Content Revision Store (Refreshes Stable External URLs on Invalidation)

@Observable
@MainActor
final class AuraArtworkRevisionStore {
    static let shared = AuraArtworkRevisionStore()

    private static let maxTrackedSourceRevisions: Int = 256
    private var sourceRevisions: [String: UInt64] = [:]
    private var insertionOrder: [String] = []
    private(set) var globalClearEpoch: UInt64 = 0

    init() {}

    func bumpRevision(for bareURLKey: String) {
        let next = (sourceRevisions[bareURLKey] ?? 0) &+ 1
        sourceRevisions[bareURLKey] = next
        if let idx = insertionOrder.firstIndex(of: bareURLKey) {
            insertionOrder.remove(at: idx)
        }
        insertionOrder.append(bareURLKey)
        while insertionOrder.count > Self.maxTrackedSourceRevisions {
            let evicted = insertionOrder.removeFirst()
            sourceRevisions.removeValue(forKey: evicted)
        }
    }

    func bumpGlobalEpoch() {
        globalClearEpoch &+= 1
        sourceRevisions.removeAll(keepingCapacity: false)
        insertionOrder.removeAll(keepingCapacity: false)
    }

    func effectiveRevisionToken(for bareURLKey: String, explicit: String?) -> String? {
        let rev = sourceRevisions[bareURLKey] ?? 0
        let epoch = globalClearEpoch
        if rev == 0 && epoch == 0 {
            return explicit
        }
        if let explicit, !explicit.isEmpty {
            return "\(explicit)#g\(epoch).r\(rev)"
        }
        return "g\(epoch).r\(rev)"
    }
}

// MARK: - Apple Image I/O Bounded Off-MainActor Decoder

enum AuraArtworkDecodeFailure: Error, Equatable, Sendable {
    case emptyData
    case exceededEncodedByteLimit(actualBytes: Int, limitBytes: Int)
    case invalidMetadata
    case exceededDimensionLimit(width: Int, height: Int, maxDimension: Int)
    case exceededSourcePixelAreaLimit(pixels: Int64, maxPixels: Int64)
    case exceededDecodedByteBudget(estimatedBytes: Int, budgetBytes: Int)
    case unsupportedFormat
    case thumbnailDecodeFailed
    case cancelled

    /// True when the payload itself violated hard safety/metadata limits and must NEVER be
    /// retried through any secondary decoder or persisted to disk.
    var isHardPayloadRejection: Bool {
        switch self {
        case .emptyData, .exceededEncodedByteLimit, .invalidMetadata,
             .exceededDimensionLimit, .exceededSourcePixelAreaLimit, .unsupportedFormat:
            return true
        case .exceededDecodedByteBudget, .thumbnailDecodeFailed, .cancelled:
            return false
        }
    }
}

struct AuraArtworkDecodeResult: Sendable {
    let image: UIImage
    let sourcePixelSize: CGSize
    let decodedPixelSize: CGSize
    let estimatedBitmapBytes: Int
    let decodeDurationMs: Double
    let usedCompatibilityFallback: Bool
}

enum AuraArtworkDecodeOutcome: Sendable {
    case success(AuraArtworkDecodeResult)
    case failure(AuraArtworkDecodeFailure)

    var result: AuraArtworkDecodeResult? {
        if case .success(let res) = self { return res }
        return nil
    }
}

enum AuraArtworkDecoder {
    /// Safety cap for compressed image transfer & local file payloads (24 MiB).
    nonisolated static let maxEncodedImageBytes: Int = 24 * 1024 * 1024
    /// Safety cap for individual image width/height headers.
    nonisolated static let maxSupportedSourceDimension: Int = 16_384
    /// Safety cap for total source pixels (`64 MP`, e.g., `8192×8192`) checked with overflow safety.
    nonisolated static let maxSupportedSourcePixels: Int64 = 67_108_864

    /// Computes `kCGImageSourceThumbnailMaxPixelSize` bounded by BOTH aspect-preserving geometry
    /// AND the decoded bitmap memory budget (accounting for extreme aspect ratios such as `2560×16000`
    /// while preserving normal `2:3` portrait headroom). Never upscales beyond `1.0`.
    nonisolated static func requiredThumbnailMaxPixelSize(
        sourcePixelSize: CGSize,
        targetPixelSize: CGSize,
        contentMode: AuraArtworkContentMode,
        maxDecodedBitmapBytes: Int? = nil
    ) -> CGFloat {
        let srcW = max(sourcePixelSize.width, 1)
        let srcH = max(sourcePixelSize.height, 1)
        let srcLongEdge = max(srcW, srcH)

        let targetW = max(targetPixelSize.width, 1)
        let targetH = max(targetPixelSize.height, 1)

        let geometryScale: CGFloat
        switch contentMode {
        case .aspectFill:
            geometryScale = max(targetW / srcW, targetH / srcH)
        case .aspectFit:
            geometryScale = min(targetW / srcW, targetH / srcH)
        }

        var boundedScale = min(1.0, geometryScale)

        if let maxDecodedBitmapBytes, maxDecodedBitmapBytes > 0 {
            // Reserve ~6% headroom for CoreGraphics 64-byte row-stride padding.
            let safeBudgetPixels = (Double(maxDecodedBitmapBytes) * 0.94) / 4.0
            let srcPixels = Double(srcW) * Double(srcH)
            if srcPixels > 0, safeBudgetPixels > 0 {
                let budgetScale = CGFloat(sqrt(safeBudgetPixels / srcPixels))
                boundedScale = min(boundedScale, budgetScale)
            }
        }

        return max(1, floor(srcLongEdge * boundedScale))
    }

    /// Validates encoded payload headers (zero pixel decoding) to reject oversized, corrupt,
    /// unsupported, or extreme-pixel-area payloads BEFORE writing to disk or allocating buffers.
    nonisolated static func validateEncodedHeader(
        data: Data,
        maxEncodedBytes: Int = maxEncodedImageBytes
    ) -> Result<(source: CGImageSource, orientedSize: CGSize, exifOrientation: UInt32), AuraArtworkDecodeFailure> {
        guard !data.isEmpty else { return .failure(.emptyData) }
        if data.count > maxEncodedBytes {
            return .failure(.exceededEncodedByteLimit(actualBytes: data.count, limitBytes: maxEncodedBytes))
        }
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return .failure(.invalidMetadata)
        }
        guard CGImageSourceGetCount(source) > 0, CGImageSourceGetType(source) != nil else {
            return .failure(.unsupportedFormat)
        }
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let rawWNum = props[kCGImagePropertyPixelWidth] as? NSNumber,
              let rawHNum = props[kCGImagePropertyPixelHeight] as? NSNumber else {
            return .failure(.invalidMetadata)
        }
        let rawW = rawWNum.intValue
        let rawH = rawHNum.intValue
        guard rawW > 0, rawH > 0 else {
            return .failure(.invalidMetadata)
        }
        if rawW > maxSupportedSourceDimension || rawH > maxSupportedSourceDimension {
            return .failure(.exceededDimensionLimit(width: rawW, height: rawH, maxDimension: maxSupportedSourceDimension))
        }
        let (pixelArea, areaOverflow) = Int64(rawW).multipliedReportingOverflow(by: Int64(rawH))
        if areaOverflow || pixelArea > maxSupportedSourcePixels {
            return .failure(.exceededSourcePixelAreaLimit(pixels: areaOverflow ? Int64.max : pixelArea, maxPixels: maxSupportedSourcePixels))
        }
        let orientationRaw = (props[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        let orientedSize: CGSize
        if orientationRaw >= 5 && orientationRaw <= 8 {
            orientedSize = CGSize(width: rawH, height: rawW)
        } else {
            orientedSize = CGSize(width: rawW, height: rawH)
        }
        return .success((source, orientedSize, orientationRaw))
    }

    /// Reads EXIF-oriented source pixel dimensions from encoded headers without decoding pixel buffers.
    nonisolated static func inspectOrientedPixelSize(data: Data) -> CGSize? {
        switch validateEncodedHeader(data: data) {
        case .success(let info): return info.orientedSize
        case .failure: return nil
        }
    }

    nonisolated static func safeBitmapByteCount(for cgImage: CGImage) -> Int? {
        let (bytes, overflow) = cgImage.bytesPerRow.multipliedReportingOverflow(by: cgImage.height)
        guard !overflow, bytes >= 0 else { return nil }
        return bytes
    }

    nonisolated static func uiImageOrientation(fromEXIF exif: UInt32) -> UIImage.Orientation {
        switch exif {
        case 2: return .upMirrored
        case 3: return .down
        case 4: return .downMirrored
        case 5: return .leftMirrored
        case 6: return .right
        case 7: return .rightMirrored
        case 8: return .left
        default: return .up
        }
    }

    /// Bounded off-MainActor decode returning a classified outcome.
    /// - Never retries hard-rejected metadata/dimension/byte-limit payloads.
    /// - Optional bounded same-bytes compatibility fallback (`CGImageSourceCreateImageAtIndex`)
    ///   executes ONLY when Image I/O thumbnailing failed on already-validated bytes whose full
    ///   decoded footprint fits strictly within `request.maxDecodedBitmapBytes` (no second download).
    nonisolated static func decodeDetailed(
        data: Data,
        request: AuraArtworkRequest,
        maxEncodedBytes: Int = maxEncodedImageBytes,
        forcePrimaryThumbnailFailureForTesting: Bool = false
    ) -> AuraArtworkDecodeOutcome {
        if Task.isCancelled { return .failure(.cancelled) }
        let start = ContinuousClock.now

        let headerResult = validateEncodedHeader(data: data, maxEncodedBytes: maxEncodedBytes)
        let source: CGImageSource
        let orientedSourceSize: CGSize
        let exifOrientation: UInt32
        switch headerResult {
        case .success(let info):
            source = info.source
            orientedSourceSize = info.orientedSize
            exifOrientation = info.exifOrientation
        case .failure(let reason):
            return .failure(reason)
        }

        let budgetBytes = max(request.maxDecodedBitmapBytes, 64 * 1024)
        let maxPixelSize = requiredThumbnailMaxPixelSize(
            sourcePixelSize: orientedSourceSize,
            targetPixelSize: request.targetPixelSize,
            contentMode: request.contentMode,
            maxDecodedBitmapBytes: budgetBytes
        )

        let downsampleOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]

        var usedCompatibilityFallback = false
        var decodedCG: CGImage?
        var resolvedOrientation: UIImage.Orientation = .up

        if !forcePrimaryThumbnailFailureForTesting {
            decodedCG = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary)
        }

        // Bounded same-bytes compatibility fallback ONLY if thumbnailing failed on already-validated bytes
        // AND full-frame estimated RGBA footprint fits strictly inside the request's decoded byte budget.
        if decodedCG == nil {
            if Task.isCancelled { return .failure(.cancelled) }
            let rawW = Int64(orientedSourceSize.width)
            let rawH = Int64(orientedSourceSize.height)
            let (rawPixels, ov1) = rawW.multipliedReportingOverflow(by: rawH)
            let (rawRGBA, ov2) = rawPixels.multipliedReportingOverflow(by: 4)
            if !ov1, !ov2, rawRGBA > 0, rawRGBA <= Int64(budgetBytes) {
                let fullOpts: [CFString: Any] = [kCGImageSourceShouldCacheImmediately: true]
                if let fallbackCG = CGImageSourceCreateImageAtIndex(source, 0, fullOpts as CFDictionary) {
                    decodedCG = fallbackCG
                    resolvedOrientation = uiImageOrientation(fromEXIF: exifOrientation)
                    usedCompatibilityFallback = true
                }
            }
        }

        guard var cgImage = decodedCG else {
            return .failure(.thumbnailDecodeFailed)
        }

        // Only crop when explicitly requested (`cropMode == .center`).
        // Default `.none` keeps the full aspect-preserving bitmap so SwiftUI alignment controls framing.
        if request.cropMode == .center,
           request.contentMode == .aspectFill,
           resolvedOrientation == .up,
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

        // Post-decode actual `bytesPerRow * height` verification (catches 16-bit HDR / wide-gamut spikes).
        guard let actualBytes = safeBitmapByteCount(for: cgImage) else {
            return .failure(.exceededDecodedByteBudget(estimatedBytes: Int.max, budgetBytes: budgetBytes))
        }
        if actualBytes > budgetBytes {
            return .failure(.exceededDecodedByteBudget(estimatedBytes: actualBytes, budgetBytes: budgetBytes))
        }

        let elapsed = ContinuousClock.now - start
        let durationMs = Double(elapsed.components.seconds) * 1000.0
            + Double(elapsed.components.attoseconds) / 1e15
        let decodedSize: CGSize
        switch resolvedOrientation {
        case .left, .right, .leftMirrored, .rightMirrored:
            decodedSize = CGSize(width: cgImage.height, height: cgImage.width)
        default:
            decodedSize = CGSize(width: cgImage.width, height: cgImage.height)
        }
        let image = UIImage(cgImage: cgImage, scale: request.effectiveScale, orientation: resolvedOrientation)

        return .success(AuraArtworkDecodeResult(
            image: image,
            sourcePixelSize: orientedSourceSize,
            decodedPixelSize: decodedSize,
            estimatedBitmapBytes: actualBytes,
            decodeDurationMs: durationMs,
            usedCompatibilityFallback: usedCompatibilityFallback
        ))
    }

    nonisolated static func decode(
        data: Data,
        request: AuraArtworkRequest
    ) -> AuraArtworkDecodeResult? {
        decodeDetailed(data: data, request: request).result
    }

    nonisolated static func estimatedBitmapBytes(for image: UIImage) -> Int {
        if let cgImage = image.cgImage, let exact = safeBitmapByteCount(for: cgImage) {
            return exact
        }
        let w = Int(ceil(image.size.width * image.scale))
        let h = Int(ceil(image.size.height * image.scale))
        let (pixels, ov1) = w.multipliedReportingOverflow(by: h)
        let (bytes, ov2) = pixels.multipliedReportingOverflow(by: 4)
        if ov1 || ov2 || bytes < 0 { return Int.max }
        return bytes
    }
}

// MARK: - Streaming Bounded HTTP Downloader (Enforces Byte Ceiling During Receipt)

final class AuraBoundedHTTPDownloader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private struct ResponseDispositionBox: @unchecked Sendable {
        let handler: (URLSession.ResponseDisposition) -> Void
    }

    private struct ActiveTransfer {
        let task: URLSessionDataTask
        let maxBytes: Int
        let budget: AuraEncodedByteBudget
        let budgetWaiterID: UUID
        let priorityProvider: @Sendable () -> AuraArtworkPriority
        var data: Data
        var lease: AuraEncodedBudgetLease?
        var continuation: CheckedContinuation<AuraRetainedEncodedPayload?, Never>?
        var responseCompletion: ResponseDispositionBox?
        var responseWaitTask: Task<Void, Never>?
        var finished: Bool
    }

    private struct LockState {
        var active: [Int: ActiveTransfer] = [:]
        var cancelledEarly: Set<Int> = []
    }

    private let lock = OSAllocatedUnfairLock<LockState>(initialState: LockState())
    private let sessionLock = OSAllocatedUnfairLock<URLSession?>(initialState: nil)

    let urlSessionConfiguration: URLSessionConfiguration

    init(configuration: URLSessionConfiguration? = nil) {
        if let configuration {
            self.urlSessionConfiguration = configuration
        } else {
            let config = URLSessionConfiguration.default
            config.urlCache = nil
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.httpMaximumConnectionsPerHost = 6
            config.timeoutIntervalForRequest = 20
            config.timeoutIntervalForResource = 45
            self.urlSessionConfiguration = config
        }
        super.init()
    }

    private func getSession() -> URLSession {
        if let existing = sessionLock.withLock({ $0 }) {
            return existing
        }
        let created = URLSession(configuration: urlSessionConfiguration, delegate: self, delegateQueue: nil)
        let resolved: URLSession = sessionLock.withLock { current in
            if let current { return current }
            current = created
            return created
        }
        if resolved !== created {
            created.invalidateAndCancel()
        }
        return resolved
    }

    deinit {
        let existing = sessionLock.withLock { s -> URLSession? in
            let current = s
            s = nil
            return current
        }
        existing?.invalidateAndCancel()
    }

    /// Streams an HTTP artwork response while enforcing `AuraEncodedByteBudget` admission BEFORE
    /// `completionHandler(.allow)`, capacity reservation, or body accumulation.
    func fetch(
        url: URL,
        maxBytes: Int,
        budget: AuraEncodedByteBudget,
        waiterID: UUID,
        priorityProvider: @escaping @Sendable () -> AuraArtworkPriority
    ) async -> AuraRetainedEncodedPayload? {
        if Task.isCancelled { return nil }
        let effectiveMaxBytes = min(max(1, maxBytes), budget.maxBytes)
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        let task = getSession().dataTask(with: request)
        let taskID = task.taskIdentifier

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<AuraRetainedEncodedPayload?, Never>) in
                let shouldStart: Bool = lock.withLock { state in
                    if Task.isCancelled || state.cancelledEarly.remove(taskID) != nil {
                        return false
                    }
                    state.active[taskID] = ActiveTransfer(
                        task: task,
                        maxBytes: effectiveMaxBytes,
                        budget: budget,
                        budgetWaiterID: waiterID,
                        priorityProvider: priorityProvider,
                        data: Data(),
                        lease: nil,
                        continuation: continuation,
                        responseCompletion: nil,
                        responseWaitTask: nil,
                        finished: false
                    )
                    return true
                }
                if shouldStart {
                    task.resume()
                } else {
                    task.cancel()
                    continuation.resume(returning: nil)
                }
            }
        } onCancel: {
            let cleanup: (
                URLSessionDataTask?,
                CheckedContinuation<AuraRetainedEncodedPayload?, Never>?,
                ResponseDispositionBox?,
                Task<Void, Never>?,
                AuraEncodedBudgetLease?
            ) = self.lock.withLock { state in
                guard var t = state.active[taskID], !t.finished else {
                    state.cancelledEarly.insert(taskID)
                    return (nil, nil, nil, nil, nil)
                }
                t.finished = true
                let cont = t.continuation
                t.continuation = nil
                let comp = t.responseCompletion
                t.responseCompletion = nil
                let waitTask = t.responseWaitTask
                t.responseWaitTask = nil
                let lease = t.lease
                t.lease = nil
                t.data.removeAll(keepingCapacity: false)
                state.active.removeValue(forKey: taskID)
                return (t.task, cont, comp, waitTask, lease)
            }
            cleanup.3?.cancel()
            cleanup.2?.handler(.cancel)
            cleanup.0?.cancel()
            cleanup.4?.releaseNow()
            cleanup.1?.resume(returning: nil)
        }
    }

    private func finishTransfer(taskID: Int, payload: AuraRetainedEncodedPayload?) {
        let cleanup: (
            CheckedContinuation<AuraRetainedEncodedPayload?, Never>?,
            ResponseDispositionBox?,
            Task<Void, Never>?,
            AuraEncodedBudgetLease?
        ) = lock.withLock { state in
            state.cancelledEarly.remove(taskID)
            guard var t = state.active[taskID], !t.finished else { return (nil, nil, nil, nil) }
            t.finished = true
            let c = t.continuation
            t.continuation = nil
            let comp = t.responseCompletion
            t.responseCompletion = nil
            let waitTask = t.responseWaitTask
            t.responseWaitTask = nil
            let lease = t.lease
            t.lease = nil
            t.data.removeAll(keepingCapacity: false)
            state.active.removeValue(forKey: taskID)
            return (c, comp, waitTask, lease)
        }
        cleanup.2?.cancel()
        cleanup.1?.handler(.cancel)
        if payload == nil {
            cleanup.3?.releaseNow()
        }
        cleanup.0?.resume(returning: payload)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        let taskID = dataTask.taskIdentifier
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            completionHandler(.cancel)
            finishTransfer(taskID: taskID, payload: nil)
            return
        }
        let expected = response.expectedContentLength

        // Store completionHandler and snapshot admission metadata under lock before awaiting budget.
        let admissionPlan: (budget: AuraEncodedByteBudget, waiterID: UUID, priority: AuraArtworkPriority, admissionBytes: Int, maxBytes: Int)? = lock.withLock { state in
            guard var transfer = state.active[taskID], !transfer.finished else { return nil }
            if expected > Int64(transfer.maxBytes) {
                return nil
            }
            // Known Content-Length reserves exact bytes; unknown length (`<= 0`) reserves the worst-case
            // legal ceiling (`maxBytes <= budget.maxBytes`) so transfers are deadlock-free and never
            // accumulate outside the budget, then immediately shrinks to exact `data.count` on completion.
            let admissionBytes = expected > 0 ? Int(expected) : transfer.maxBytes
            transfer.responseCompletion = ResponseDispositionBox(handler: completionHandler)
            state.active[taskID] = transfer
            return (transfer.budget, transfer.budgetWaiterID, transfer.priorityProvider(), admissionBytes, transfer.maxBytes)
        }

        guard let plan = admissionPlan else {
            completionHandler(.cancel)
            finishTransfer(taskID: taskID, payload: nil)
            return
        }

        let waitTask = Task<Void, Never> { [weak self] in
            let lease = await plan.budget.reserve(
                bytes: plan.admissionBytes,
                waiterID: plan.waiterID,
                priority: plan.priority
            )
            guard let self else {
                lease?.releaseNow()
                return
            }

            enum DispositionAction: Sendable {
                case allow(ResponseDispositionBox?)
                case cancel(ResponseDispositionBox?)
            }

            let action: DispositionAction = self.lock.withLock { state in
                guard var transfer = state.active[taskID], !transfer.finished else {
                    return .cancel(nil)
                }
                transfer.responseWaitTask = nil
                let comp = transfer.responseCompletion
                transfer.responseCompletion = nil
                guard let lease else {
                    state.active[taskID] = transfer
                    return .cancel(comp)
                }
                transfer.lease = lease
                if expected > 0, expected <= Int64(plan.maxBytes) {
                    transfer.data.reserveCapacity(Int(expected))
                }
                state.active[taskID] = transfer
                return .allow(comp)
            }

            switch action {
            case .allow(let comp):
                comp?.handler(.allow)
            case .cancel(let comp):
                lease?.releaseNow()
                comp?.handler(.cancel)
                self.finishTransfer(taskID: taskID, payload: nil)
            }
        }

        let cancelImmediately: Bool = lock.withLock { state in
            guard var transfer = state.active[taskID], !transfer.finished else { return true }
            if transfer.responseCompletion == nil && transfer.lease != nil {
                return false
            }
            transfer.responseWaitTask = waitTask
            state.active[taskID] = transfer
            return false
        }
        if cancelImmediately {
            waitTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let taskID = dataTask.taskIdentifier

        // Check bounds and existing lease capacity under lock (no nested locking with budget).
        enum ChunkCheck {
            case ignore
            case exceeded
            case fits
            case needsGrowth(lease: AuraEncodedBudgetLease, nextSize: Int)
        }

        let check: ChunkCheck = lock.withLock { state in
            guard var transfer = state.active[taskID], !transfer.finished, let lease = transfer.lease else {
                return .ignore
            }
            let (nextSize, overflow) = transfer.data.count.addingReportingOverflow(data.count)
            if overflow || nextSize > transfer.maxBytes {
                transfer.data.removeAll(keepingCapacity: false)
                state.active[taskID] = transfer
                return .exceeded
            }
            if nextSize <= lease.reservedBytes {
                transfer.data.append(data)
                state.active[taskID] = transfer
                return .fits
            }
            return .needsGrowth(lease: lease, nextSize: nextSize)
        }

        switch check {
        case .ignore, .fits:
            return
        case .exceeded:
            dataTask.cancel()
            finishTransfer(taskID: taskID, payload: nil)
        case .needsGrowth(let lease, let nextSize):
            // Server delivered more bytes than declared Content-Length: attempt non-blocking growth
            // outside `self.lock` so neither deadlocks nor budget bypasses can occur.
            guard lease.tryGrowTo(actualBytes: nextSize) else {
                dataTask.cancel()
                finishTransfer(taskID: taskID, payload: nil)
                return
            }
            let appended: Bool = lock.withLock { state in
                guard var transfer = state.active[taskID], !transfer.finished,
                      let activeLease = transfer.lease,
                      transfer.data.count + data.count <= min(transfer.maxBytes, activeLease.reservedBytes) else {
                    return false
                }
                transfer.data.append(data)
                state.active[taskID] = transfer
                return true
            }
            if !appended {
                dataTask.cancel()
                finishTransfer(taskID: taskID, payload: nil)
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let taskID = task.taskIdentifier
        if error != nil {
            finishTransfer(taskID: taskID, payload: nil)
            return
        }

        let completed: (
            data: Data,
            lease: AuraEncodedBudgetLease?,
            continuation: CheckedContinuation<AuraRetainedEncodedPayload?, Never>?,
            responseCompletion: ResponseDispositionBox?,
            responseWaitTask: Task<Void, Never>?
        )? = lock.withLock { state in
            state.cancelledEarly.remove(taskID)
            guard var t = state.active[taskID], !t.finished else { return nil }
            t.finished = true
            let data = t.data
            let lease = t.lease
            let cont = t.continuation
            let comp = t.responseCompletion
            let waitTask = t.responseWaitTask
            t.data = Data()
            t.lease = nil
            t.continuation = nil
            t.responseCompletion = nil
            t.responseWaitTask = nil
            state.active.removeValue(forKey: taskID)
            return (data, lease, cont, comp, waitTask)
        }

        guard let completed else { return }
        completed.responseWaitTask?.cancel()
        completed.responseCompletion?.handler(.cancel)
        guard !completed.data.isEmpty, let lease = completed.lease else {
            completed.lease?.releaseNow()
            completed.continuation?.resume(returning: nil)
            return
        }
        // Immediately return any surplus from unknown-length or over-estimated Content-Length.
        lease.shrinkTo(actualBytes: completed.data.count)
        let retained = AuraRetainedEncodedPayload(data: completed.data, lease: lease)
        completed.continuation?.resume(returning: retained)
    }

    #if DEBUG
    var debugActiveRetainedTransferBytes: Int {
        lock.withLock { state in
            state.active.values.reduce(0) { $0 + $1.data.count }
        }
    }
    #endif
}

// MARK: - Priority-Aware Bounded Concurrency Gate (Dynamic Promotion + Single-Resume)

actor AuraArtworkConcurrencyGate {
    private struct Waiter {
        let id: UUID
        let sequence: UInt64
        var priority: AuraArtworkPriority
        let continuation: CheckedContinuation<Bool, Never>
    }

    private let maxConcurrent: Int
    private var activeCount: Int = 0
    private var nextSequence: UInt64 = 0
    private var waiters: [Waiter] = []

    init(maxConcurrent: Int) {
        self.maxConcurrent = max(1, maxConcurrent)
    }

    func acquire(waiterID: UUID = UUID(), priority: AuraArtworkPriority) async -> Bool {
        if Task.isCancelled { return false }
        if activeCount < maxConcurrent {
            activeCount += 1
            return true
        }
        nextSequence &+= 1
        let seq = nextSequence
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
                waiters.append(Waiter(id: waiterID, sequence: seq, priority: priority, continuation: continuation))
                sortWaiters()
            }
        } onCancel: {
            Task { await self.cancelWaiter(id: waiterID) }
        }
    }

    /// Promotes an already-queued waiter when higher-priority visible demand joins shared work.
    func promote(waiterID: UUID, to newPriority: AuraArtworkPriority) {
        guard let idx = waiters.firstIndex(where: { $0.id == waiterID }) else { return }
        if newPriority > waiters[idx].priority {
            waiters[idx].priority = newPriority
            sortWaiters()
        }
    }

    private func sortWaiters() {
        waiters.sort { lhs, rhs in
            if lhs.priority != rhs.priority {
                return lhs.priority > rhs.priority
            }
            return lhs.sequence < rhs.sequence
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

    func snapshotCounts() -> (active: Int, waiting: Int) {
        (activeCount, waiters.count)
    }

    func snapshotTopWaiterPriority() -> AuraArtworkPriority? {
        waiters.first?.priority
    }
}

// MARK: - Priority-Ordered Aggregate In-Flight Encoded Byte Budget (Pre-Allocation + Single-Release Lease)

final class AuraEncodedBudgetLease: @unchecked Sendable {
    private struct State {
        var bytes: Int
        var released: Bool
    }

    private let budget: AuraEncodedByteBudget
    private let state: OSAllocatedUnfairLock<State>

    init(budget: AuraEncodedByteBudget, bytes: Int) {
        self.budget = budget
        self.state = OSAllocatedUnfairLock(initialState: State(bytes: max(0, bytes), released: false))
    }

    var reservedBytes: Int {
        state.withLock { $0.released ? 0 : $0.bytes }
    }

    /// Shrinks the active reservation down to `actualBytes` once true payload size is known,
    /// immediately waking waiting requests without holding surplus budget.
    func shrinkTo(actualBytes: Int) {
        let clamped = max(0, actualBytes)
        let delta: Int = state.withLock { s in
            guard !s.released, clamped < s.bytes else { return 0 }
            let d = s.bytes - clamped
            s.bytes = clamped
            return d
        }
        if delta > 0 {
            budget.shrink(by: delta)
        }
    }

    /// Non-blocking growth when a source exceeds its declared size (e.g. inaccurate Content-Length
    /// or concurrent file growth). Never blocks, preventing incremental-reservation deadlocks.
    func tryGrowTo(actualBytes: Int) -> Bool {
        let clamped = max(0, actualBytes)
        let needed: Int = state.withLock { s in
            guard !s.released else { return -1 }
            return max(0, clamped - s.bytes)
        }
        if needed < 0 { return false }
        if needed == 0 { return true }
        guard budget.tryReserveAdditional(bytes: needed) else { return false }
        let accepted: Bool = state.withLock { s in
            guard !s.released else { return false }
            s.bytes += needed
            return true
        }
        if !accepted {
            budget.shrink(by: needed)
            return false
        }
        return true
    }

    /// Releases the reservation synchronously and idempotently (guaranteed exactly once).
    func releaseNow() {
        let toRelease: Int? = state.withLock { s in
            guard !s.released else { return nil }
            s.released = true
            let b = s.bytes
            s.bytes = 0
            return b
        }
        if let toRelease {
            budget.releaseLease(bytes: toRelease)
        }
    }

    deinit {
        releaseNow()
    }
}

/// Shared encoded payload paired with its single `AuraEncodedBudgetLease`. Multiple decode roles
/// consuming the same `sourceKey` share one instance without duplicating bytes or double-charging.
final class AuraRetainedEncodedPayload: @unchecked Sendable {
    let data: Data
    private let lease: AuraEncodedBudgetLease

    init(data: Data, lease: AuraEncodedBudgetLease) {
        self.data = data
        self.lease = lease
    }

    var reservedBytes: Int {
        lease.reservedBytes
    }

    func releaseLeaseNow() {
        lease.releaseNow()
    }

    deinit {
        lease.releaseNow()
    }
}

final class AuraEncodedByteBudget: @unchecked Sendable {
    private struct Waiter {
        let id: UUID
        let sequence: UInt64
        let bytes: Int
        var priority: AuraArtworkPriority
        let continuation: CheckedContinuation<Bool, Never>
    }

    private struct State {
        var reservedBytes: Int = 0
        var peakReservedBytes: Int = 0
        var activeLeaseCount: Int = 0
        var nextSequence: UInt64 = 0
        var waiters: [Waiter] = []
        var cancelledEarly: Set<UUID> = []
    }

    let maxBytes: Int
    private let lock = OSAllocatedUnfairLock<State>(initialState: State())

    init(maxBytes: Int = 48 * 1024 * 1024) {
        self.maxBytes = max(1, maxBytes)
    }

    /// Reserves encoded payload bytes BEFORE allocation or accumulation.
    /// Enforces priority ordering so lower-priority speculative prefetches cannot starve visible demand.
    func reserve(
        bytes: Int,
        waiterID: UUID = UUID(),
        priority: AuraArtworkPriority
    ) async -> AuraEncodedBudgetLease? {
        let safeBytes = max(0, bytes)
        guard safeBytes <= maxBytes else { return nil }
        if Task.isCancelled { return nil }

        let grantedImmediately: Bool = lock.withLock { state in
            if Task.isCancelled || state.cancelledEarly.remove(waiterID) != nil {
                return false
            }
            let headBlocksPriority = state.waiters.first.map { priority < $0.priority } ?? false
            if !headBlocksPriority, state.reservedBytes + safeBytes <= maxBytes {
                state.reservedBytes += safeBytes
                state.activeLeaseCount += 1
                if state.reservedBytes > state.peakReservedBytes {
                    state.peakReservedBytes = state.reservedBytes
                }
                return true
            }
            return false
        }
        if grantedImmediately {
            return AuraEncodedBudgetLease(budget: self, bytes: safeBytes)
        }
        if Task.isCancelled { return nil }

        let granted = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                let immediateResult: Bool? = self.lock.withLock { state in
                    if Task.isCancelled || state.cancelledEarly.remove(waiterID) != nil {
                        return false
                    }
                    let headBlocksPriority = state.waiters.first.map { priority < $0.priority } ?? false
                    if !headBlocksPriority, state.reservedBytes + safeBytes <= self.maxBytes {
                        state.reservedBytes += safeBytes
                        state.activeLeaseCount += 1
                        if state.reservedBytes > state.peakReservedBytes {
                            state.peakReservedBytes = state.reservedBytes
                        }
                        return true
                    }
                    state.nextSequence &+= 1
                    state.waiters.append(
                        Waiter(
                            id: waiterID,
                            sequence: state.nextSequence,
                            bytes: safeBytes,
                            priority: priority,
                            continuation: continuation
                        )
                    )
                    Self.sortWaiters(&state.waiters)
                    return nil
                }
                if let immediateResult {
                    continuation.resume(returning: immediateResult)
                }
            }
        } onCancel: {
            let cancelledContinuation: CheckedContinuation<Bool, Never>? = self.lock.withLock { state in
                if let idx = state.waiters.firstIndex(where: { $0.id == waiterID }) {
                    return state.waiters.remove(at: idx).continuation
                }
                state.cancelledEarly.insert(waiterID)
                return nil
            }
            cancelledContinuation?.resume(returning: false)
        }

        guard granted else { return nil }
        return AuraEncodedBudgetLease(budget: self, bytes: safeBytes)
    }

    func promote(waiterID: UUID, to newPriority: AuraArtworkPriority) {
        let toWake: [CheckedContinuation<Bool, Never>] = lock.withLock { state in
            guard let idx = state.waiters.firstIndex(where: { $0.id == waiterID }) else { return [] }
            if newPriority > state.waiters[idx].priority {
                state.waiters[idx].priority = newPriority
                Self.sortWaiters(&state.waiters)
                return Self.drainEligibleWaitersLocked(&state, maxBytes: maxBytes)
            }
            return []
        }
        for cont in toWake {
            cont.resume(returning: true)
        }
    }

    fileprivate func tryReserveAdditional(bytes: Int) -> Bool {
        let safe = max(0, bytes)
        if safe == 0 { return true }
        return lock.withLock { state in
            guard state.reservedBytes + safe <= maxBytes else { return false }
            state.reservedBytes += safe
            if state.reservedBytes > state.peakReservedBytes {
                state.peakReservedBytes = state.reservedBytes
            }
            return true
        }
    }

    fileprivate func shrink(by delta: Int) {
        let safeDelta = max(0, delta)
        guard safeDelta > 0 else { return }
        let toWake: [CheckedContinuation<Bool, Never>] = lock.withLock { state in
            state.reservedBytes = max(0, state.reservedBytes - safeDelta)
            return Self.drainEligibleWaitersLocked(&state, maxBytes: maxBytes)
        }
        for cont in toWake {
            cont.resume(returning: true)
        }
    }

    fileprivate func releaseLease(bytes: Int) {
        let safeBytes = max(0, bytes)
        let toWake: [CheckedContinuation<Bool, Never>] = lock.withLock { state in
            state.reservedBytes = max(0, state.reservedBytes - safeBytes)
            state.activeLeaseCount = max(0, state.activeLeaseCount - 1)
            return Self.drainEligibleWaitersLocked(&state, maxBytes: maxBytes)
        }
        for cont in toWake {
            cont.resume(returning: true)
        }
    }

    func snapshot() -> (
        reservedBytes: Int,
        peakReservedBytes: Int,
        activeLeases: Int,
        waitingCount: Int,
        topWaiterPriority: AuraArtworkPriority?
    ) {
        lock.withLock { state in
            (
                state.reservedBytes,
                state.peakReservedBytes,
                state.activeLeaseCount,
                state.waiters.count,
                state.waiters.first?.priority
            )
        }
    }

    private static func sortWaiters(_ waiters: inout [Waiter]) {
        waiters.sort { lhs, rhs in
            if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
            return lhs.sequence < rhs.sequence
        }
    }

    private static func drainEligibleWaitersLocked(
        _ state: inout State,
        maxBytes: Int
    ) -> [CheckedContinuation<Bool, Never>] {
        var woken: [CheckedContinuation<Bool, Never>] = []
        var idx = 0
        var highestBlockedPriority: AuraArtworkPriority?
        while idx < state.waiters.count {
            let candidate = state.waiters[idx]
            if let blockedPriority = highestBlockedPriority, candidate.priority < blockedPriority {
                break
            }
            if state.reservedBytes + candidate.bytes <= maxBytes {
                state.waiters.remove(at: idx)
                state.reservedBytes += candidate.bytes
                state.activeLeaseCount += 1
                if state.reservedBytes > state.peakReservedBytes {
                    state.peakReservedBytes = state.reservedBytes
                }
                woken.append(candidate.continuation)
            } else {
                if highestBlockedPriority == nil {
                    highestBlockedPriority = candidate.priority
                }
                idx += 1
            }
        }
        return woken
    }
}

// MARK: - Bounded LRU Decoded Image Memory Cache (Single Authoritative Layer)

@MainActor
final class AuraBoundedImageMemoryCache {
    private struct Entry {
        let image: UIImage
        let sourceKey: String
        let bareURLKey: String
        let costBytes: Int
        var lastAccessTick: UInt64
        var placedByPrefetch: Bool
        var reusedByPresentation: Bool
    }

    let costLimit: Int
    let countLimit: Int

    private var entries: [String: Entry] = [:]
    private var keysBySourceKey: [String: Set<String>] = [:]
    private var keysByBareURLKey: [String: Set<String>] = [:]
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
        bareURLKey: String,
        costBytes: Int,
        placedByPrefetch: Bool
    ) {
        let safeCost = max(costBytes, 0)
        if let previous = entries.removeValue(forKey: key) {
            removeIndices(forKey: key, entry: previous)
        }

        // Reject single bitmaps larger than the entire cache limit so one giant image cannot thrash everything.
        guard safeCost <= costLimit else { return }

        accessTick &+= 1
        let entry = Entry(
            image: image,
            sourceKey: sourceKey,
            bareURLKey: bareURLKey,
            costBytes: safeCost,
            lastAccessTick: accessTick,
            placedByPrefetch: placedByPrefetch,
            reusedByPresentation: false
        )
        entries[key] = entry
        keysBySourceKey[sourceKey, default: []].insert(key)
        keysByBareURLKey[bareURLKey, default: []].insert(key)
        totalCostBytes += safeCost

        evictIfNeeded(excludingKey: key)

        // Record settled post-eviction peak (not transient pre-eviction overshoots).
        if totalCostBytes > peakCostBytes {
            peakCostBytes = totalCostBytes
        }
    }

    @discardableResult
    func removeAllVariants(forSourceKey sourceKey: String) -> Int {
        guard let keys = keysBySourceKey.removeValue(forKey: sourceKey) else { return 0 }
        var removedCount = 0
        for key in keys {
            if let entry = entries.removeValue(forKey: key) {
                totalCostBytes = max(0, totalCostBytes - entry.costBytes)
                keysByBareURLKey[entry.bareURLKey]?.remove(key)
                if keysByBareURLKey[entry.bareURLKey]?.isEmpty == true {
                    keysByBareURLKey.removeValue(forKey: entry.bareURLKey)
                }
                removedCount += 1
            }
        }
        return removedCount
    }

    /// Removes ALL decoded variants matching a bare URL across EVERY revision token.
    @discardableResult
    func removeAllVariants(forBareURLKey bareURLKey: String) -> Int {
        guard let keys = keysByBareURLKey.removeValue(forKey: bareURLKey) else { return 0 }
        var removedCount = 0
        for key in keys {
            if let entry = entries.removeValue(forKey: key) {
                totalCostBytes = max(0, totalCostBytes - entry.costBytes)
                keysBySourceKey[entry.sourceKey]?.remove(key)
                if keysBySourceKey[entry.sourceKey]?.isEmpty == true {
                    keysBySourceKey.removeValue(forKey: entry.sourceKey)
                }
                removedCount += 1
            }
        }
        return removedCount
    }

    func removeAll() {
        entries.removeAll(keepingCapacity: false)
        keysBySourceKey.removeAll(keepingCapacity: false)
        keysByBareURLKey.removeAll(keepingCapacity: false)
        totalCostBytes = 0
    }

    func resetStats() {
        peakCostBytes = totalCostBytes
        evictionCount = 0
    }

    func trimToHalfBudget() {
        let targetCost = costLimit / 2
        let targetCount = countLimit / 2
        evict(untilCostAtMost: targetCost, countAtMost: targetCount, excludingKey: nil)
    }

    private func removeIndices(forKey key: String, entry: Entry) {
        totalCostBytes = max(0, totalCostBytes - entry.costBytes)
        keysBySourceKey[entry.sourceKey]?.remove(key)
        if keysBySourceKey[entry.sourceKey]?.isEmpty == true {
            keysBySourceKey.removeValue(forKey: entry.sourceKey)
        }
        keysByBareURLKey[entry.bareURLKey]?.remove(key)
        if keysByBareURLKey[entry.bareURLKey]?.isEmpty == true {
            keysByBareURLKey.removeValue(forKey: entry.bareURLKey)
        }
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
                removeIndices(forKey: victimKey, entry: victim)
                evictionCount += 1
            }
        }
    }
}

// MARK: - Accurate Runtime Telemetry Snapshot

struct AuraArtworkMetricsSnapshot: Equatable, Sendable {
    var memoryHits: Int = 0
    var diskHits: Int = 0
    /// True HTTP/HTTPS network requests started.
    var networkFetches: Int = 0
    /// Local `file://` reads started.
    var localFileReads: Int = 0
    /// Injected test/fixture fetcher invocations started.
    var customFetcherReads: Int = 0
    var coalescedRequests: Int = 0
    var priorityPromotions: Int = 0
    var prefetchRequestsStarted: Int = 0
    var prefetchReusedByPresentation: Int = 0
    var cancelledTasks: Int = 0
    var staleResponsesDropped: Int = 0
    var decodeCount: Int = 0
    var totalDecodeDurationMs: Double = 0
    var maxDecodeDurationMs: Double = 0
    var compatibilityFallbackDecodes: Int = 0
    var decodeRejections: Int = 0
    var preparationCount: Int = 0
    var totalPreparationDurationMs: Double = 0
    var maxPreparationDurationMs: Double = 0
    var currentMemoryCostBytes: Int = 0
    var peakMemoryCostBytes: Int = 0
    var cachedImageCount: Int = 0
    var evictionCount: Int = 0
    var diskSweepCount: Int = 0
    var failureCount: Int = 0

    var totalSourceReads: Int {
        networkFetches + localFileReads + customFetcherReads
    }

    var averageDecodeDurationMs: Double {
        decodeCount > 0 ? (totalDecodeDurationMs / Double(decodeCount)) : 0
    }

    var averagePreparationDurationMs: Double {
        preparationCount > 0 ? (totalPreparationDurationMs / Double(preparationCount)) : 0
    }
}

// MARK: - Unified Nuke DataCache + Apple Image I/O Production Image Pipeline

@MainActor
final class AuraImageCache {
    static let shared = AuraImageCache()

    /// Signature for injectable data fetching used by deterministic tests.
    typealias DataFetcher = @Sendable (URL) async throws -> Data
    /// Signature for injectable display-preparation hook (defaults to `UIImage.byPreparingForDisplay()`).
    typealias DisplayPreparer = @Sendable (UIImage) async -> UIImage?
    /// Signature for injectable monotonic clock (defaults to `ContinuousClock.now`).
    typealias MonotonicClock = @Sendable () -> ContinuousClock.Instant

    private final class SharedSourceLoad {
        let ownerID: UUID
        let bareURLKey: String
        let sourceKey: String
        let sourceGeneration: UInt64
        let clearEpoch: UInt64
        let prefetchWaiterID: UUID
        let budgetWaiterID: UUID
        let atomicPriority: OSAllocatedUnfairLock<AuraArtworkPriority>
        let task: Task<AuraRetainedEncodedPayload?, Never>
        var consumerPriorities: [UUID: AuraArtworkPriority]
        var hasVisibleConsumer: Bool

        init(
            ownerID: UUID,
            bareURLKey: String,
            sourceKey: String,
            sourceGeneration: UInt64,
            clearEpoch: UInt64,
            prefetchWaiterID: UUID,
            budgetWaiterID: UUID,
            task: Task<AuraRetainedEncodedPayload?, Never>,
            initialConsumer: UUID,
            initialPriority: AuraArtworkPriority,
            hasVisibleConsumer: Bool
        ) {
            self.ownerID = ownerID
            self.bareURLKey = bareURLKey
            self.sourceKey = sourceKey
            self.sourceGeneration = sourceGeneration
            self.clearEpoch = clearEpoch
            self.prefetchWaiterID = prefetchWaiterID
            self.budgetWaiterID = budgetWaiterID
            self.atomicPriority = OSAllocatedUnfairLock(initialState: initialPriority)
            self.task = task
            self.consumerPriorities = [initialConsumer: initialPriority]
            self.hasVisibleConsumer = hasVisibleConsumer
        }

        var maxPriority: AuraArtworkPriority {
            consumerPriorities.values.max() ?? .low
        }

        func syncAtomicPriority(_ priority: AuraArtworkPriority) {
            atomicPriority.withLock { current in
                if priority > current {
                    current = priority
                }
            }
        }
    }

    private final class SharedDecode {
        let ownerID: UUID
        let bareURLKey: String
        let sourceKey: String
        let memoryKey: String
        let sourceGeneration: UInt64
        let clearEpoch: UInt64
        let decodeWaiterID: UUID
        let task: Task<UIImage?, Never>
        var consumerPriorities: [UUID: AuraArtworkPriority]
        var initiatedByPrefetch: Bool

        init(
            ownerID: UUID,
            bareURLKey: String,
            sourceKey: String,
            memoryKey: String,
            sourceGeneration: UInt64,
            clearEpoch: UInt64,
            decodeWaiterID: UUID,
            task: Task<UIImage?, Never>,
            initialConsumer: UUID,
            initialPriority: AuraArtworkPriority,
            initiatedByPrefetch: Bool
        ) {
            self.ownerID = ownerID
            self.bareURLKey = bareURLKey
            self.sourceKey = sourceKey
            self.memoryKey = memoryKey
            self.sourceGeneration = sourceGeneration
            self.clearEpoch = clearEpoch
            self.decodeWaiterID = decodeWaiterID
            self.task = task
            self.consumerPriorities = [initialConsumer: initialPriority]
            self.initiatedByPrefetch = initiatedByPrefetch
        }

        var maxPriority: AuraArtworkPriority {
            consumerPriorities.values.max() ?? .low
        }
    }

    private struct PrefetchRegistration {
        let ownerID: UUID
        let bareURLKey: String
        let task: Task<Void, Never>
    }

    private struct BatchRegistration {
        let ownerID: UUID
        let scope: String
        let signature: String
        let task: Task<Void, Never>
    }

    private enum AuraDiskCacheProbe: Sendable {
        case miss
        case onDisk(size: Int)
        case stagedUnknownSize
        case oversizedOnDisk
    }

    private struct FailureCooldownEntry {
        let expiresAt: ContinuousClock.Instant
        let bareURLKey: String
    }

    let pipeline: ImagePipeline
    private let nukeDiskCacheDir: URL?
    private let nukeDataCache: DataCache?
    private let legacyDownsampledCacheDir: URL?
    private let httpDownloader: AuraBoundedHTTPDownloader
    private let customDataFetcher: DataFetcher?
    private let displayPreparer: DisplayPreparer
    private let nowClock: MonotonicClock
    private let maxEncodedImageBytes: Int
    private let failureCooldownDuration: Duration
    private let diskSweepWriteThreshold: Int
    private let diskSweepByteThreshold: Int
    private let diskSweepMinInterval: Duration
    private let forcePrimaryThumbnailFailureForTesting: Bool

    private let memoryCache: AuraBoundedImageMemoryCache
    private let decodeGate: AuraArtworkConcurrencyGate
    private let prefetchNetworkGate: AuraArtworkConcurrencyGate
    private let encodedByteBudget: AuraEncodedByteBudget
    private let revisionStore: AuraArtworkRevisionStore?

    private var inFlightSourceLoads: [String: SharedSourceLoad] = [:]
    private var inFlightDecodes: [String: SharedDecode] = [:]
    private var prefetchTasks: [String: PrefetchRegistration] = [:]
    private var batchTasks: [String: BatchRegistration] = [:]
    private var glowColorCache: [String: Color] = [:]
    private var failureCooldowns: [String: FailureCooldownEntry] = [:]
    private var failureCooldownOrder: [String] = []
    private var sourceGenerations: [String: UInt64] = [:]
    private var sourceGenerationOrder: [String] = []
    private var knownDiskKeysByBareURL: [String: Set<String>] = [:]
    private var clearEpoch: UInt64 = 0
    private var diskWritesSinceSweep: Int = 0
    private var diskBytesWrittenSinceSweep: Int = 0
    private var lastDiskSweepInstant: ContinuousClock.Instant
    private var diskSweepTask: Task<Void, Never>?
    private struct ObserverBox: @unchecked Sendable {
        var token: NSObjectProtocol?
    }

    private let memoryWarningObserverLock = OSAllocatedUnfairLock<ObserverBox>(initialState: ObserverBox(token: nil))

    private var metrics = AuraArtworkMetricsSnapshot()
    private(set) var activeDisplayScale: CGFloat

    private static let maxGlowColorEntries: Int = 128
    private static let maxSpeculativeWork: Int = 12
    private static let maxPrefetchBatchSize: Int = 8
    private static let maxFailureCooldownEntries: Int = 256
    private static let maxTrackedSourceGenerations: Int = 512
    private static let maxTrackedDiskKeysPerURL: Int = 8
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
            maxConcurrentPrefetchDownloads: 3,
            encodedByteBudgetBytes: 48 * 1024 * 1024,
            maxEncodedImageBytes: AuraArtworkDecoder.maxEncodedImageBytes,
            failureCooldownDuration: .seconds(15),
            diskSweepWriteThreshold: 40,
            diskSweepByteThreshold: 24 * 1024 * 1024,
            diskSweepMinInterval: .seconds(60),
            dataFetcher: nil,
            displayPreparer: nil,
            clock: nil,
            revisionStore: AuraArtworkRevisionStore.shared,
            observeMemoryWarnings: true,
            forcePrimaryThumbnailFailureForTesting: false
        )
    }

    /// Designated initializer supporting isolated deterministic unit tests (with injectable fetcher,
    /// clock, display preparer, limits, and temporary disk cache directory) without touching the singleton.
    init(
        memoryCostLimit: Int = 112 * 1024 * 1024,
        memoryCountLimit: Int = 220,
        diskCacheDirectory: URL? = nil,
        diskSizeLimit: Int = 192 * 1024 * 1024,
        legacyCleanupDirectory: URL? = nil,
        maxConcurrentDecodes: Int = 4,
        maxConcurrentPrefetchDownloads: Int = 3,
        encodedByteBudgetBytes: Int = 48 * 1024 * 1024,
        maxEncodedImageBytes: Int = AuraArtworkDecoder.maxEncodedImageBytes,
        failureCooldownDuration: Duration = .seconds(15),
        diskSweepWriteThreshold: Int = 40,
        diskSweepByteThreshold: Int = 24 * 1024 * 1024,
        diskSweepMinInterval: Duration = .seconds(60),
        dataFetcher: DataFetcher? = nil,
        displayPreparer: DisplayPreparer? = nil,
        clock: MonotonicClock? = nil,
        revisionStore: AuraArtworkRevisionStore? = nil,
        urlSessionConfiguration: URLSessionConfiguration? = nil,
        observeMemoryWarnings: Bool = false,
        forcePrimaryThumbnailFailureForTesting: Bool = false
    ) {
        self.memoryCache = AuraBoundedImageMemoryCache(
            costLimit: memoryCostLimit,
            countLimit: memoryCountLimit
        )
        self.decodeGate = AuraArtworkConcurrencyGate(maxConcurrent: maxConcurrentDecodes)
        self.prefetchNetworkGate = AuraArtworkConcurrencyGate(maxConcurrent: maxConcurrentPrefetchDownloads)
        self.encodedByteBudget = AuraEncodedByteBudget(maxBytes: encodedByteBudgetBytes)
        self.maxEncodedImageBytes = max(1024, maxEncodedImageBytes)
        self.failureCooldownDuration = failureCooldownDuration
        self.diskSweepWriteThreshold = max(1, diskSweepWriteThreshold)
        self.diskSweepByteThreshold = max(1024, diskSweepByteThreshold)
        self.diskSweepMinInterval = diskSweepMinInterval
        self.customDataFetcher = dataFetcher
        self.displayPreparer = displayPreparer ?? { image in
            await image.byPreparingForDisplay()
        }
        let resolvedClock: MonotonicClock = clock ?? { ContinuousClock.now }
        self.nowClock = resolvedClock
        self.lastDiskSweepInstant = resolvedClock()
        self.revisionStore = revisionStore ?? AuraArtworkRevisionStore()
        self.forcePrimaryThumbnailFailureForTesting = forcePrimaryThumbnailFailureForTesting
        self.activeDisplayScale = Self.resolveSceneDisplayScale()
        self.legacyDownsampledCacheDir = legacyCleanupDirectory
        self.httpDownloader = AuraBoundedHTTPDownloader(configuration: urlSessionConfiguration)

        var config = ImagePipeline.Configuration()
        // Disable Nuke's secondary ImageCache so AuraBoundedImageMemoryCache is the single
        // authoritative decoded memory cache (`0 B` duplicate storage in `ImageCache.shared`).
        config.imageCache = nil
        config.dataLoader = DataLoader(configuration: httpDownloader.urlSessionConfiguration)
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
            let token = NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleMemoryPressure()
                }
            }
            memoryWarningObserverLock.withLock { $0.token = token }
        }
    }

    deinit {
        let token = memoryWarningObserverLock.withLock { box -> NSObjectProtocol? in
            let existing = box.token
            box.token = nil
            return existing
        }
        if let token {
            NotificationCenter.default.removeObserver(token)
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
        memoryCache.resetStats()
    }

    #if DEBUG
    var debugActivePrefetchKeys: Set<String> { Set(prefetchTasks.keys) }
    var debugActiveBatchKeys: Set<String> { Set(batchTasks.keys) }
    var debugActiveDecodeCount: Int { inFlightDecodes.count }
    var debugActiveSourceLoadCount: Int { inFlightSourceLoads.count }
    var debugFailureCooldownCount: Int { failureCooldowns.count }

    func debugHasDiskData(forKey key: String) -> Bool {
        nukeDataCache?.cachedData(for: key) != nil
    }

    func debugPrefetchGateSnapshot() async -> (active: Int, waiting: Int, topPriority: AuraArtworkPriority?) {
        let counts = await prefetchNetworkGate.snapshotCounts()
        let top = await prefetchNetworkGate.snapshotTopWaiterPriority()
        return (counts.active, counts.waiting, top)
    }

    func debugDecodeGateSnapshot() async -> (active: Int, waiting: Int, topPriority: AuraArtworkPriority?) {
        let counts = await decodeGate.snapshotCounts()
        let top = await decodeGate.snapshotTopWaiterPriority()
        return (counts.active, counts.waiting, top)
    }

    func debugEncodedBudgetSnapshot() -> (
        reservedBytes: Int,
        peakReservedBytes: Int,
        activeLeases: Int,
        waitingCount: Int,
        topWaiterPriority: AuraArtworkPriority?
    ) {
        encodedByteBudget.snapshot()
    }

    var debugActiveHTTPTransferBytes: Int {
        httpDownloader.debugActiveRetainedTransferBytes
    }
    #endif

    func recordStaleResponseDropped() {
        metrics.staleResponsesDropped += 1
    }

    /// System memory pressure handler: cancels speculative prefetch/batch work and clears decoded RAM,
    /// while intentionally preserving active visible foreground loads and encoded disk cache.
    func handleMemoryPressure() {
        for reg in prefetchTasks.values { reg.task.cancel() }
        prefetchTasks.removeAll()
        for reg in batchTasks.values { reg.task.cancel() }
        batchTasks.removeAll()
        memoryCache.removeAll()
        glowColorCache.removeAll()
        ImageCache.shared.removeAll()
    }

    // MARK: - Bounded Generation & Failure Cooldown Bookkeeping

    private func currentSourceGeneration(forBareURLKey bareKey: String) -> UInt64 {
        sourceGenerations[bareKey] ?? 0
    }

    private func bumpSourceGeneration(forBareURLKey bareKey: String) {
        let next = (sourceGenerations[bareKey] ?? 0) &+ 1
        sourceGenerations[bareKey] = next
        if let idx = sourceGenerationOrder.firstIndex(of: bareKey) {
            sourceGenerationOrder.remove(at: idx)
        }
        sourceGenerationOrder.append(bareKey)
        while sourceGenerationOrder.count > Self.maxTrackedSourceGenerations {
            let evicted = sourceGenerationOrder.removeFirst()
            sourceGenerations.removeValue(forKey: evicted)
        }
    }

    private func isWorkStillValid(
        bareURLKey: String,
        expectedSourceGen: UInt64,
        expectedClearEpoch: UInt64
    ) -> Bool {
        !Task.isCancelled
            && clearEpoch == expectedClearEpoch
            && currentSourceGeneration(forBareURLKey: bareURLKey) == expectedSourceGen
    }

    private func pruneExpiredFailureCooldowns(now: ContinuousClock.Instant) {
        guard !failureCooldowns.isEmpty else { return }
        var remainingOrder: [String] = []
        remainingOrder.reserveCapacity(failureCooldownOrder.count)
        for key in failureCooldownOrder {
            if let entry = failureCooldowns[key], now < entry.expiresAt {
                remainingOrder.append(key)
            } else {
                failureCooldowns.removeValue(forKey: key)
            }
        }
        failureCooldownOrder = remainingOrder
    }

    private func isInFailureCooldown(sourceKey: String, memoryKey: String) -> Bool {
        let now = nowClock()
        if let srcEntry = failureCooldowns[sourceKey] {
            if now < srcEntry.expiresAt { return true }
            failureCooldowns.removeValue(forKey: sourceKey)
        }
        if let memEntry = failureCooldowns[memoryKey] {
            if now < memEntry.expiresAt { return true }
            failureCooldowns.removeValue(forKey: memoryKey)
        }
        return false
    }

    private func recordFailureCooldown(key: String, bareURLKey: String) {
        let now = nowClock()
        pruneExpiredFailureCooldowns(now: now)
        let expires = now.advanced(by: failureCooldownDuration)
        failureCooldowns[key] = FailureCooldownEntry(expiresAt: expires, bareURLKey: bareURLKey)
        if let idx = failureCooldownOrder.firstIndex(of: key) {
            failureCooldownOrder.remove(at: idx)
        }
        failureCooldownOrder.append(key)
        while failureCooldownOrder.count > Self.maxFailureCooldownEntries {
            let victim = failureCooldownOrder.removeFirst()
            failureCooldowns.removeValue(forKey: victim)
        }
    }

    private func clearFailureCooldowns(forBareURLKey bareURLKey: String) {
        let matchingKeys = failureCooldowns.compactMap { $0.value.bareURLKey == bareURLKey ? $0.key : nil }
        for k in matchingKeys {
            failureCooldowns.removeValue(forKey: k)
        }
        failureCooldownOrder.removeAll { failureCooldowns[$0] == nil }
    }

    var failureCooldownCountForTesting: Int {
        pruneExpiredFailureCooldowns(now: nowClock())
        return failureCooldowns.count
    }

    private func trackDiskKey(_ sourceKey: String, forBareURLKey bareURLKey: String) {
        var set = knownDiskKeysByBareURL[bareURLKey] ?? []
        if set.count >= Self.maxTrackedDiskKeysPerURL {
            set.removeAll(keepingCapacity: true)
        }
        set.insert(sourceKey)
        knownDiskKeysByBareURL[bareURLKey] = set
    }

    private func scheduleDiskSweepIfNeeded(bytesWritten: Int) {
        guard let diskCache = nukeDataCache else { return }
        diskWritesSinceSweep += 1
        diskBytesWrittenSinceSweep += max(0, bytesWritten)
        let now = nowClock()
        let elapsed = lastDiskSweepInstant.duration(to: now)
        let hitVolumeThreshold = diskWritesSinceSweep >= diskSweepWriteThreshold
            || diskBytesWrittenSinceSweep >= diskSweepByteThreshold
        guard hitVolumeThreshold, elapsed >= diskSweepMinInterval, diskSweepTask == nil else {
            return
        }
        diskWritesSinceSweep = 0
        diskBytesWrittenSinceSweep = 0
        lastDiskSweepInstant = now

        diskSweepTask = Task(priority: .utility) { @MainActor [weak self] in
            await AuraBackgroundWork.runNonThrowing(priority: .utility) {
                diskCache.flush()
                diskCache.sweep()
            }
            guard let self else { return }
            self.metrics.diskSweepCount += 1
            self.diskSweepTask = nil
        }
    }

    /// Synchronously flushes and sweeps Nuke's `DataCache` off the MainActor (used by maintenance & reopen tests).
    func flushAndSweepDiskCache() async {
        guard let diskCache = nukeDataCache else { return }
        await AuraBackgroundWork.runNonThrowing(priority: .utility) {
            diskCache.flush()
            diskCache.sweep()
        }
        diskWritesSinceSweep = 0
        diskBytesWrittenSinceSweep = 0
        lastDiskSweepInstant = nowClock()
        metrics.diskSweepCount += 1
    }

    /// Flushes pending Nuke `DataCache` writes to disk off the MainActor without sweeping.
    func flushDiskCache() async {
        guard let diskCache = nukeDataCache else { return }
        await AuraBackgroundWork.runNonThrowing(priority: .utility) {
            diskCache.flush()
        }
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
        let effectiveRev = revisionStore?.effectiveRevisionToken(
            for: url.absoluteString,
            explicit: revisionToken
        ) ?? revisionToken
        return AuraArtworkRequest.make(
            url: url,
            role: role,
            logicalSize: logicalSize,
            displayScale: displayScale ?? activeDisplayScale,
            cropMode: cropMode,
            revisionToken: effectiveRev,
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
        if Task.isCancelled { return nil }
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
        if isInFailureCooldown(sourceKey: sourceKey, memoryKey: memKey) {
            return nil
        }

        let consumerID = UUID()
        let sharedDecode: SharedDecode
        if let existing = inFlightDecodes[memKey] {
            let previousMax = existing.maxPriority
            existing.consumerPriorities[consumerID] = request.priority
            if !isPrefetch {
                existing.initiatedByPrefetch = false
            }
            metrics.coalescedRequests += 1
            let newMax = existing.maxPriority
            if newMax > previousMax || (!isPrefetch && previousMax <= .low) {
                metrics.priorityPromotions += 1
                promoteQueuedWork(forDecode: existing, to: newMax, nowVisible: !isPrefetch)
            }
            sharedDecode = existing
        } else {
            let bareKey = request.bareSourceKey
            let expectedSourceGen = currentSourceGeneration(forBareURLKey: bareKey)
            let expectedClearEpoch = clearEpoch
            let ownerID = UUID()
            let decodeWaiterID = UUID()
            let task = Task<UIImage?, Never>(priority: request.priority.taskPriority) { @MainActor [weak self] in
                await Task.yield()
                guard let self else { return nil }
                defer {
                    if self.inFlightDecodes[memKey]?.ownerID == ownerID {
                        self.inFlightDecodes.removeValue(forKey: memKey)
                    }
                }
                guard let registration = self.inFlightDecodes[memKey],
                      registration.ownerID == ownerID else {
                    return nil
                }
                return await self.executeDecodePipeline(
                    for: request,
                    registration: registration,
                    isPrefetch: isPrefetch
                )
            }
            let created = SharedDecode(
                ownerID: ownerID,
                bareURLKey: bareKey,
                sourceKey: sourceKey,
                memoryKey: memKey,
                sourceGeneration: expectedSourceGen,
                clearEpoch: expectedClearEpoch,
                decodeWaiterID: decodeWaiterID,
                task: task,
                initialConsumer: consumerID,
                initialPriority: request.priority,
                initiatedByPrefetch: isPrefetch
            )
            inFlightDecodes[memKey] = created
            sharedDecode = created
        }

        let registrationOwnerID = sharedDecode.ownerID
        return await withTaskCancellationHandler {
            await sharedDecode.task.value
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.detachDecodeConsumer(consumerID, ownerID: registrationOwnerID, forKey: memKey)
            }
        }
    }

    private func promoteQueuedWork(
        forDecode shared: SharedDecode,
        to priority: AuraArtworkPriority,
        nowVisible: Bool
    ) {
        let dGate = self.decodeGate
        let decodeWaiterID = shared.decodeWaiterID
        Task {
            await dGate.promote(waiterID: decodeWaiterID, to: priority)
        }
        if let sourceLoad = inFlightSourceLoads[shared.sourceKey] {
            if nowVisible {
                sourceLoad.hasVisibleConsumer = true
            }
            sourceLoad.syncAtomicPriority(priority)
            encodedByteBudget.promote(waiterID: sourceLoad.budgetWaiterID, to: priority)
            let pGate = self.prefetchNetworkGate
            let pWaiterID = sourceLoad.prefetchWaiterID
            Task {
                await pGate.promote(waiterID: pWaiterID, to: priority)
            }
        }
    }

    private func releaseEncodedPayloadIfLastConsumer(_ payload: inout AuraRetainedEncodedPayload?) {
        guard var owned = payload else { return }
        payload = nil
        if isKnownUniquelyReferenced(&owned) {
            owned.releaseLeaseNow()
        }
    }

    private func detachDecodeConsumer(_ consumerID: UUID, ownerID: UUID, forKey key: String) {
        guard let shared = inFlightDecodes[key],
              shared.ownerID == ownerID,
              shared.consumerPriorities.removeValue(forKey: consumerID) != nil else {
            return
        }
        if shared.consumerPriorities.isEmpty {
            shared.task.cancel()
            inFlightDecodes.removeValue(forKey: key)
            metrics.cancelledTasks += 1
        }
    }

    private func executeDecodePipeline(
        for request: AuraArtworkRequest,
        registration: SharedDecode,
        isPrefetch: Bool
    ) async -> UIImage? {
        guard isWorkStillValid(
            bareURLKey: registration.bareURLKey,
            expectedSourceGen: registration.sourceGeneration,
            expectedClearEpoch: registration.clearEpoch
        ) else {
            return nil
        }

        let effectivePriority = registration.maxPriority
        let fetchAsPrefetch = registration.initiatedByPrefetch && isPrefetch
        // Encoded byte admission happens BEFORE allocation/accumulation inside `fetchEncodedData`.
        var retainedPayload = await fetchEncodedData(
            for: request,
            priority: effectivePriority,
            isPrefetch: fetchAsPrefetch,
            expectedSourceGen: registration.sourceGeneration,
            expectedClearEpoch: registration.clearEpoch
        )
        defer { releaseEncodedPayloadIfLastConsumer(&retainedPayload) }

        guard retainedPayload != nil,
              isWorkStillValid(
                  bareURLKey: registration.bareURLKey,
                  expectedSourceGen: registration.sourceGeneration,
                  expectedClearEpoch: registration.clearEpoch
              ) else {
            return nil
        }

        // Acquire bounded decode/preparation slot (promoted visible loads jump ahead of low-priority prefetches).
        // Permit stays held through decode, asynchronous display preparation, and cache insertion so
        // concurrent display preparations and transient bitmaps remain strictly bounded.
        let gate = self.decodeGate
        let acquired = await gate.acquire(waiterID: registration.decodeWaiterID, priority: registration.maxPriority)
        guard acquired else { return nil }
        var releasedDecodeGate = false
        func releaseDecodeGateNow() async {
            if !releasedDecodeGate {
                releasedDecodeGate = true
                await gate.release()
            }
        }
        func releaseDecodeGateFallback() {
            if !releasedDecodeGate {
                releasedDecodeGate = true
                Task { await gate.release() }
            }
        }
        defer { releaseDecodeGateFallback() }

        let result = await executeDecodeAndPrepare(
            for: request,
            registration: registration,
            retainedPayload: &retainedPayload
        )
        await releaseDecodeGateNow()
        return result
    }

    private func executeDecodeAndPrepare(
        for request: AuraArtworkRequest,
        registration: SharedDecode,
        retainedPayload: inout AuraRetainedEncodedPayload?
    ) async -> UIImage? {
        guard isWorkStillValid(
            bareURLKey: registration.bareURLKey,
            expectedSourceGen: registration.sourceGeneration,
            expectedClearEpoch: registration.clearEpoch
        ) else {
            return nil
        }

        let maxBytes = self.maxEncodedImageBytes
        let forceFallback = self.forcePrimaryThumbnailFailureForTesting
        let decodeOutcome: AuraArtworkDecodeOutcome
        do {
            guard let encodedBytes = retainedPayload?.data, !encodedBytes.isEmpty else {
                return nil
            }
            decodeOutcome = await AuraBackgroundWork.runNonThrowing(
                priority: registration.maxPriority.taskPriority
            ) {
                guard !Task.isCancelled else { return .failure(.cancelled) }
                return AuraArtworkDecoder.decodeDetailed(
                    data: encodedBytes,
                    request: request,
                    maxEncodedBytes: maxBytes,
                    forcePrimaryThumbnailFailureForTesting: forceFallback
                )
            }
        }

        // Release encoded payload reference immediately once compressed bytes are no longer needed,
        // freeing the shared encoded budget lease if we were the last consumer — while keeping
        // `decodeGate` held across asynchronous display preparation & transient bitmap lifetime.
        releaseEncodedPayloadIfLastConsumer(&retainedPayload)

        guard isWorkStillValid(
            bareURLKey: registration.bareURLKey,
            expectedSourceGen: registration.sourceGeneration,
            expectedClearEpoch: registration.clearEpoch
        ) else {
            return nil
        }

        switch decodeOutcome {
        case .success(let decodedResult):
            let prepared: UIImage
            if request.role == .glowColorSample {
                prepared = decodedResult.image
            } else {
                let prepStart = ContinuousClock.now
                let preparer = self.displayPreparer
                let maybePrepared = await preparer(decodedResult.image)
                let prepElapsed = ContinuousClock.now - prepStart
                let prepMs = Double(prepElapsed.components.seconds) * 1000.0
                    + Double(prepElapsed.components.attoseconds) / 1e15
                metrics.preparationCount += 1
                metrics.totalPreparationDurationMs += prepMs
                if prepMs > metrics.maxPreparationDurationMs {
                    metrics.maxPreparationDurationMs = prepMs
                }
                prepared = maybePrepared ?? decodedResult.image
            }

            // Re-check ownership, invalidation, clear epoch, and cancellation AFTER display preparation!
            guard isWorkStillValid(
                bareURLKey: registration.bareURLKey,
                expectedSourceGen: registration.sourceGeneration,
                expectedClearEpoch: registration.clearEpoch
            ), inFlightDecodes[registration.memoryKey]?.ownerID == registration.ownerID else {
                return nil
            }

            // Validate actual prepared `bytesPerRow * height` against role budget before caching or returning.
            let finalCost = AuraArtworkDecoder.estimatedBitmapBytes(for: prepared)
            let budget = max(request.maxDecodedBitmapBytes, 64 * 1024)
            guard finalCost <= budget else {
                metrics.decodeRejections += 1
                metrics.failureCount += 1
                recordFailureCooldown(key: registration.memoryKey, bareURLKey: registration.bareURLKey)
                return nil
            }

            metrics.decodeCount += 1
            metrics.totalDecodeDurationMs += decodedResult.decodeDurationMs
            if decodedResult.decodeDurationMs > metrics.maxDecodeDurationMs {
                metrics.maxDecodeDurationMs = decodedResult.decodeDurationMs
            }
            if decodedResult.usedCompatibilityFallback {
                metrics.compatibilityFallbackDecodes += 1
            }

            let placedByPrefetch = registration.initiatedByPrefetch
            memoryCache.insert(
                prepared,
                forKey: registration.memoryKey,
                sourceKey: registration.sourceKey,
                bareURLKey: registration.bareURLKey,
                costBytes: finalCost,
                placedByPrefetch: placedByPrefetch
            )
            return prepared

        case .failure(let failure):
            guard failure != .cancelled,
                  isWorkStillValid(
                      bareURLKey: registration.bareURLKey,
                      expectedSourceGen: registration.sourceGeneration,
                      expectedClearEpoch: registration.clearEpoch
                  ) else {
                return nil
            }

            metrics.failureCount += 1
            if failure.isHardPayloadRejection {
                metrics.decodeRejections += 1
                // Corrupt / oversized source payload: evict from disk (guarded by generation!) and cool down source.
                nukeDataCache?.removeData(for: registration.sourceKey)
                recordFailureCooldown(key: registration.sourceKey, bareURLKey: registration.bareURLKey)
            } else {
                // Variant-specific failure (e.g. budget rejection on one role): cool down ONLY this memoryKey,
                // never poisoning a good shared source for other roles!
                recordFailureCooldown(key: registration.memoryKey, bareURLKey: registration.bareURLKey)
            }
            return nil
        }
    }

    /// Coalesced source acquisition: disk lookup, local file read, and network download share ONE
    /// owner-guarded registration and ONE `AuraEncodedBudgetLease` per `sourceCacheKey`, enforcing
    /// encoded-byte admission BEFORE allocating or accumulating payload bytes.
    private func fetchEncodedData(
        for request: AuraArtworkRequest,
        priority: AuraArtworkPriority,
        isPrefetch: Bool,
        expectedSourceGen: UInt64,
        expectedClearEpoch: UInt64
    ) async -> AuraRetainedEncodedPayload? {
        let sourceKey = request.sourceCacheKey
        let bareKey = request.bareSourceKey
        let consumerID = UUID()

        let sharedLoad: SharedSourceLoad
        if let existing = inFlightSourceLoads[sourceKey],
           existing.sourceGeneration == expectedSourceGen,
           existing.clearEpoch == expectedClearEpoch {
            let previousMax = existing.maxPriority
            existing.consumerPriorities[consumerID] = priority
            if !isPrefetch {
                existing.hasVisibleConsumer = true
            }
            metrics.coalescedRequests += 1
            let newMax = existing.maxPriority
            existing.syncAtomicPriority(newMax)
            if newMax > previousMax || (!isPrefetch && previousMax <= .low) {
                metrics.priorityPromotions += 1
                encodedByteBudget.promote(waiterID: existing.budgetWaiterID, to: newMax)
                let pGate = self.prefetchNetworkGate
                let waiterID = existing.prefetchWaiterID
                Task { await pGate.promote(waiterID: waiterID, to: newMax) }
            }
            sharedLoad = existing
        } else {
            let url = request.url
            let downloader = self.httpDownloader
            let fetcher = self.customDataFetcher
            let diskCache = self.nukeDataCache
            let pGate = self.prefetchNetworkGate
            let budget = self.encodedByteBudget
            let maxBytes = self.maxEncodedImageBytes
            let effectiveMaxBytes = min(maxBytes, budget.maxBytes)
            let ownerID = UUID()
            let prefetchWaiterID = UUID()
            let budgetWaiterID = UUID()

            let task = Task<AuraRetainedEncodedPayload?, Never>(priority: priority.taskPriority) { @MainActor [weak self] in
                await Task.yield()
                guard let self else { return nil }
                defer {
                    if self.inFlightSourceLoads[sourceKey]?.ownerID == ownerID {
                        self.inFlightSourceLoads.removeValue(forKey: sourceKey)
                    }
                }
                guard let registration = self.inFlightSourceLoads[sourceKey],
                      registration.ownerID == ownerID else {
                    return nil
                }

                guard self.isWorkStillValid(
                    bareURLKey: bareKey,
                    expectedSourceGen: registration.sourceGeneration,
                    expectedClearEpoch: registration.clearEpoch
                ) else {
                    return nil
                }

                // 1. Check authoritative encoded disk cache (Nuke DataCache) inside the shared registration.
                //    Stat on-disk byte size and reserve encoded budget BEFORE reading payload into RAM.
                if let diskCache {
                    let probe: AuraDiskCacheProbe = await AuraBackgroundWork.runNonThrowing(priority: registration.maxPriority.taskPriority) {
                        guard !Task.isCancelled else { return .miss }
                        guard diskCache.containsData(for: sourceKey) else { return .miss }
                        if let fileURL = diskCache.url(for: sourceKey),
                           let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
                           let fileSize = attrs[.size] as? NSNumber {
                            let size = fileSize.int64Value
                            if size <= 0 { return .miss }
                            if size > Int64(effectiveMaxBytes) { return .oversizedOnDisk }
                            return .onDisk(size: Int(size))
                        }
                        return .stagedUnknownSize
                    }
                    guard self.isWorkStillValid(
                        bareURLKey: bareKey,
                        expectedSourceGen: registration.sourceGeneration,
                        expectedClearEpoch: registration.clearEpoch
                    ) else {
                        return nil
                    }
                    switch probe {
                    case .miss:
                        break
                    case .oversizedOnDisk:
                        diskCache.removeData(for: sourceKey)
                    case .onDisk(let knownSize):
                        guard let lease = await budget.reserve(
                            bytes: knownSize,
                            waiterID: registration.budgetWaiterID,
                            priority: registration.maxPriority
                        ) else {
                            return nil
                        }
                        guard self.isWorkStillValid(
                            bareURLKey: bareKey,
                            expectedSourceGen: registration.sourceGeneration,
                            expectedClearEpoch: registration.clearEpoch
                        ) else {
                            lease.releaseNow()
                            return nil
                        }
                        let diskData: Data? = await AuraBackgroundWork.runNonThrowing(priority: registration.maxPriority.taskPriority) {
                            guard !Task.isCancelled else { return nil }
                            guard let data = diskCache.cachedData(for: sourceKey),
                                  !data.isEmpty,
                                  data.count <= effectiveMaxBytes else {
                                return nil
                            }
                            return data
                        }
                        guard self.isWorkStillValid(
                            bareURLKey: bareKey,
                            expectedSourceGen: registration.sourceGeneration,
                            expectedClearEpoch: registration.clearEpoch
                        ) else {
                            lease.releaseNow()
                            return nil
                        }
                        if let diskData {
                            if diskData.count < lease.reservedBytes {
                                lease.shrinkTo(actualBytes: diskData.count)
                            } else if diskData.count > lease.reservedBytes {
                                guard lease.tryGrowTo(actualBytes: diskData.count) else {
                                    lease.releaseNow()
                                    return nil
                                }
                            }
                            self.metrics.diskHits += 1
                            return AuraRetainedEncodedPayload(data: diskData, lease: lease)
                        } else {
                            lease.releaseNow()
                        }
                    case .stagedUnknownSize:
                        guard let lease = await budget.reserve(
                            bytes: effectiveMaxBytes,
                            waiterID: registration.budgetWaiterID,
                            priority: registration.maxPriority
                        ) else {
                            return nil
                        }
                        guard self.isWorkStillValid(
                            bareURLKey: bareKey,
                            expectedSourceGen: registration.sourceGeneration,
                            expectedClearEpoch: registration.clearEpoch
                        ) else {
                            lease.releaseNow()
                            return nil
                        }
                        let diskData: Data? = await AuraBackgroundWork.runNonThrowing(priority: registration.maxPriority.taskPriority) {
                            guard !Task.isCancelled else { return nil }
                            guard let data = diskCache.cachedData(for: sourceKey),
                                  !data.isEmpty,
                                  data.count <= effectiveMaxBytes else {
                                return nil
                            }
                            return data
                        }
                        guard self.isWorkStillValid(
                            bareURLKey: bareKey,
                            expectedSourceGen: registration.sourceGeneration,
                            expectedClearEpoch: registration.clearEpoch
                        ) else {
                            lease.releaseNow()
                            return nil
                        }
                        if let diskData {
                            lease.shrinkTo(actualBytes: diskData.count)
                            self.metrics.diskHits += 1
                            return AuraRetainedEncodedPayload(data: diskData, lease: lease)
                        } else {
                            lease.releaseNow()
                        }
                    }
                }

                // 2. Throttle prefetch downloads through priority-promotable gate; visible demand jumps ahead.
                var acquiredPrefetchPermit = false
                if !registration.hasVisibleConsumer {
                    let ok = await pGate.acquire(
                        waiterID: registration.prefetchWaiterID,
                        priority: registration.maxPriority
                    )
                    guard ok else { return nil }
                    acquiredPrefetchPermit = true
                }
                defer {
                    if acquiredPrefetchPermit {
                        Task { await pGate.release() }
                    }
                }

                guard self.isWorkStillValid(
                    bareURLKey: bareKey,
                    expectedSourceGen: registration.sourceGeneration,
                    expectedClearEpoch: registration.clearEpoch
                ) else {
                    return nil
                }

                // 3. Acquire encoded bytes with pre-allocation budget admission across custom fetcher,
                //    local file, and HTTP streaming paths.
                let fetchedPayload: AuraRetainedEncodedPayload
                if let fetcher {
                    guard let lease = await budget.reserve(
                        bytes: effectiveMaxBytes,
                        waiterID: registration.budgetWaiterID,
                        priority: registration.maxPriority
                    ) else {
                        return nil
                    }
                    guard self.isWorkStillValid(
                        bareURLKey: bareKey,
                        expectedSourceGen: registration.sourceGeneration,
                        expectedClearEpoch: registration.clearEpoch
                    ) else {
                        lease.releaseNow()
                        return nil
                    }
                    self.metrics.customFetcherReads += 1
                    let fetchedData: Data? = await AuraBackgroundWork.runNonThrowing(priority: registration.maxPriority.taskPriority) {
                        guard !Task.isCancelled else { return nil }
                        guard let data = try? await fetcher(url),
                              !data.isEmpty,
                              data.count <= effectiveMaxBytes else {
                            return nil
                        }
                        return data
                    }
                    guard self.isWorkStillValid(
                        bareURLKey: bareKey,
                        expectedSourceGen: registration.sourceGeneration,
                        expectedClearEpoch: registration.clearEpoch
                    ) else {
                        lease.releaseNow()
                        return nil
                    }
                    guard let fetchedData else {
                        lease.releaseNow()
                        self.metrics.failureCount += 1
                        self.recordFailureCooldown(key: sourceKey, bareURLKey: bareKey)
                        return nil
                    }
                    lease.shrinkTo(actualBytes: fetchedData.count)
                    fetchedPayload = AuraRetainedEncodedPayload(data: fetchedData, lease: lease)
                } else if url.isFileURL {
                    let fileSize: Int? = await AuraBackgroundWork.runNonThrowing(priority: registration.maxPriority.taskPriority) {
                        guard !Task.isCancelled else { return nil }
                        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                              let size = attrs[.size] as? NSNumber else {
                            return nil
                        }
                        let byteCount = size.int64Value
                        guard byteCount > 0, byteCount <= Int64(effectiveMaxBytes) else { return nil }
                        return Int(byteCount)
                    }
                    guard self.isWorkStillValid(
                        bareURLKey: bareKey,
                        expectedSourceGen: registration.sourceGeneration,
                        expectedClearEpoch: registration.clearEpoch
                    ) else {
                        return nil
                    }
                    guard let fileSize else {
                        self.metrics.failureCount += 1
                        self.recordFailureCooldown(key: sourceKey, bareURLKey: bareKey)
                        return nil
                    }
                    guard let lease = await budget.reserve(
                        bytes: fileSize,
                        waiterID: registration.budgetWaiterID,
                        priority: registration.maxPriority
                    ) else {
                        return nil
                    }
                    guard self.isWorkStillValid(
                        bareURLKey: bareKey,
                        expectedSourceGen: registration.sourceGeneration,
                        expectedClearEpoch: registration.clearEpoch
                    ) else {
                        lease.releaseNow()
                        return nil
                    }
                    self.metrics.localFileReads += 1
                    let localData: Data? = await AuraBackgroundWork.runNonThrowing(priority: registration.maxPriority.taskPriority) {
                        guard !Task.isCancelled else { return nil }
                        guard let data = try? Data(contentsOf: url),
                              !data.isEmpty,
                              data.count <= effectiveMaxBytes else {
                            return nil
                        }
                        return data
                    }
                    guard self.isWorkStillValid(
                        bareURLKey: bareKey,
                        expectedSourceGen: registration.sourceGeneration,
                        expectedClearEpoch: registration.clearEpoch
                    ) else {
                        lease.releaseNow()
                        return nil
                    }
                    guard let localData else {
                        lease.releaseNow()
                        self.metrics.failureCount += 1
                        self.recordFailureCooldown(key: sourceKey, bareURLKey: bareKey)
                        return nil
                    }
                    if localData.count < lease.reservedBytes {
                        lease.shrinkTo(actualBytes: localData.count)
                    } else if localData.count > lease.reservedBytes {
                        guard lease.tryGrowTo(actualBytes: localData.count) else {
                            lease.releaseNow()
                            self.metrics.failureCount += 1
                            self.recordFailureCooldown(key: sourceKey, bareURLKey: bareKey)
                            return nil
                        }
                    }
                    fetchedPayload = AuraRetainedEncodedPayload(data: localData, lease: lease)
                } else {
                    self.metrics.networkFetches += 1
                    let priorityBox = registration.atomicPriority
                    let networkPayload = await downloader.fetch(
                        url: url,
                        maxBytes: effectiveMaxBytes,
                        budget: budget,
                        waiterID: registration.budgetWaiterID,
                        priorityProvider: { priorityBox.withLock { $0 } }
                    )
                    guard self.isWorkStillValid(
                        bareURLKey: bareKey,
                        expectedSourceGen: registration.sourceGeneration,
                        expectedClearEpoch: registration.clearEpoch
                    ) else {
                        networkPayload?.releaseLeaseNow()
                        return nil
                    }
                    guard let networkPayload else {
                        self.metrics.failureCount += 1
                        self.recordFailureCooldown(key: sourceKey, bareURLKey: bareKey)
                        return nil
                    }
                    fetchedPayload = networkPayload
                }

                // Validate encoded image header BEFORE persisting to Nuke DataCache so corrupt or oversized
                // payloads are never stored on disk.
                let fetchedBytes = fetchedPayload.data
                let headerValid: Bool = await AuraBackgroundWork.runNonThrowing(priority: registration.maxPriority.taskPriority) {
                    guard !Task.isCancelled else { return false }
                    if case .success = AuraArtworkDecoder.validateEncodedHeader(data: fetchedBytes, maxEncodedBytes: maxBytes) {
                        return true
                    }
                    return false
                }

                guard self.isWorkStillValid(
                    bareURLKey: bareKey,
                    expectedSourceGen: registration.sourceGeneration,
                    expectedClearEpoch: registration.clearEpoch
                ) else {
                    fetchedPayload.releaseLeaseNow()
                    return nil
                }

                if headerValid {
                    if let diskCache {
                        diskCache.storeData(fetchedPayload.data, for: sourceKey)
                        self.trackDiskKey(sourceKey, forBareURLKey: bareKey)
                        self.scheduleDiskSweepIfNeeded(bytesWritten: fetchedPayload.data.count)
                    }
                    return fetchedPayload
                } else {
                    // Return retained payload to decode pipeline so decodeDetailed records the exact
                    // rejection classification, without writing rejected bytes to disk.
                    return fetchedPayload
                }
            }

            let created = SharedSourceLoad(
                ownerID: ownerID,
                bareURLKey: bareKey,
                sourceKey: sourceKey,
                sourceGeneration: expectedSourceGen,
                clearEpoch: expectedClearEpoch,
                prefetchWaiterID: prefetchWaiterID,
                budgetWaiterID: budgetWaiterID,
                task: task,
                initialConsumer: consumerID,
                initialPriority: priority,
                hasVisibleConsumer: !isPrefetch
            )
            inFlightSourceLoads[sourceKey] = created
            sharedLoad = created
        }

        let ownerID = sharedLoad.ownerID
        return await withTaskCancellationHandler {
            await sharedLoad.task.value
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.detachSourceLoadConsumer(consumerID, ownerID: ownerID, forKey: sourceKey)
            }
        }
    }

    private func detachSourceLoadConsumer(_ consumerID: UUID, ownerID: UUID, forKey key: String) {
        guard let shared = inFlightSourceLoads[key],
              shared.ownerID == ownerID,
              shared.consumerPriorities.removeValue(forKey: consumerID) != nil else {
            return
        }
        if shared.consumerPriorities.isEmpty {
            shared.task.cancel()
            inFlightSourceLoads.removeValue(forKey: key)
            metrics.cancelledTasks += 1
        }
    }

    // MARK: - Canonical Prefetching (Unified, Owner-Guarded, Surface-Scoped & Sparse-Safe)

    private var activeSpeculativeCount: Int {
        prefetchTasks.count + batchTasks.count
    }

    @discardableResult
    func prefetchRequests(_ requests: [AuraArtworkRequest], limit: Int = 10) -> [AuraArtworkRequest] {
        guard !requests.isEmpty else { return [] }
        let boundedLimit = min(max(limit, 1), Self.maxSpeculativeWork)
        var started: [AuraArtworkRequest] = []

        for req in requests.prefix(boundedLimit) {
            if activeSpeculativeCount >= Self.maxSpeculativeWork {
                break
            }
            let key = req.memoryCacheKey
            if memoryCache.contains(key: key) || prefetchTasks[key] != nil || inFlightDecodes[key] != nil {
                continue
            }
            let ownerID = UUID()
            metrics.prefetchRequestsStarted += 1
            let task = Task(priority: .utility) { @MainActor [weak self] in
                guard let self, !Task.isCancelled else { return }
                defer {
                    if self.prefetchTasks[key]?.ownerID == ownerID {
                        self.prefetchTasks.removeValue(forKey: key)
                    }
                }
                _ = await self.loadUIImage(for: req, isPrefetch: true)
            }
            prefetchTasks[key] = PrefetchRegistration(ownerID: ownerID, bareURLKey: req.bareSourceKey, task: task)
            started.append(req)
        }
        return started
    }

    func stopPrefetchRequests(_ requests: [AuraArtworkRequest]) {
        guard !requests.isEmpty else { return }
        for req in requests {
            let key = req.memoryCacheKey
            if let reg = prefetchTasks.removeValue(forKey: key) {
                reg.task.cancel()
            }
        }
    }

    @discardableResult
    func prefetch(
        urls: [URL],
        role: AuraArtworkRole,
        logicalSize: CGSize? = nil,
        limit: Int = 10
    ) -> [AuraArtworkRequest] {
        let reqs = urls.map { makeRequest(url: $0, role: role, logicalSize: logicalSize, priority: .low) }
        return prefetchRequests(reqs, limit: limit)
    }

    /// Slices the original model array BEFORE resolving optional URLs so sparse lists containing
    /// missing artwork never shift indices or rebuild full URL arrays on every cell render.
    @discardableResult
    func prefetchWindow<Item>(
        items: [Item],
        currentIndex: Int,
        lookahead: Int = 6,
        role: AuraArtworkRole,
        logicalSize: CGSize? = nil,
        urlProvider: (Item) -> URL?
    ) -> [AuraArtworkRequest] {
        let start = max(0, currentIndex + 1)
        let end = min(items.count, start + max(lookahead, 1))
        guard start < end else { return [] }
        let urls = items[start..<end].compactMap(urlProvider)
        return prefetch(urls: urls, role: role, logicalSize: logicalSize, limit: lookahead)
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
        _ = prefetch(urls: Array(urls[start..<end]), role: role, logicalSize: logicalSize, limit: lookahead)
    }

    func stopPrefetching(
        urls: [URL],
        role: AuraArtworkRole,
        logicalSize: CGSize? = nil
    ) {
        let reqs = urls.map { makeRequest(url: $0, role: role, logicalSize: logicalSize, priority: .low) }
        stopPrefetchRequests(reqs)
    }

    /// Surface-scoped batch prefetching:
    /// - Unique `ownerID` ensures an old cancelled batch `defer` never removes a replacement.
    /// - Identical `signature` avoids redundant restarts when SwiftUI re-renders a stable shelf.
    /// - `scope` isolates surfaces so Home batch cleanup never cancels Search batches.
    func prefetchBatch(
        scope: String = "default",
        key: String,
        urls: [URL],
        role: AuraArtworkRole,
        logicalSize: CGSize? = nil
    ) {
        let reqs = urls.prefix(Self.maxPrefetchBatchSize).map {
            makeRequest(url: $0, role: role, logicalSize: logicalSize, priority: .low)
        }
        startBatchRequests(scope: scope, key: key, requests: reqs)
    }

    private func startBatchRequests(
        scope: String,
        key: String,
        requests: [AuraArtworkRequest]
    ) {
        let scopedKey = "\(scope)::\(key)"
        guard !requests.isEmpty else {
            if let existing = batchTasks.removeValue(forKey: scopedKey) {
                existing.task.cancel()
            }
            return
        }

        let limited = Array(requests.prefix(Self.maxPrefetchBatchSize))
        let signature = limited.map(\.memoryCacheKey).joined(separator: "|")
        if let existing = batchTasks[scopedKey], existing.signature == signature {
            return
        }

        if let replaced = batchTasks.removeValue(forKey: scopedKey) {
            replaced.task.cancel()
        }

        if activeSpeculativeCount >= Self.maxSpeculativeWork {
            // Reclaim oldest prefetch slot only if speculative work is at cap.
            if let victimKey = prefetchTasks.keys.first, let victim = prefetchTasks.removeValue(forKey: victimKey) {
                victim.task.cancel()
            }
        }

        let ownerID = UUID()
        let task = Task(priority: .utility) { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.batchTasks[scopedKey]?.ownerID == ownerID {
                    self.batchTasks.removeValue(forKey: scopedKey)
                }
            }
            for req in limited {
                if Task.isCancelled { return }
                if self.memoryCache.contains(key: req.memoryCacheKey) {
                    continue
                }
                self.metrics.prefetchRequestsStarted += 1
                _ = await self.loadUIImage(for: req, isPrefetch: true)
            }
        }
        batchTasks[scopedKey] = BatchRegistration(
            ownerID: ownerID,
            scope: scope,
            signature: signature,
            task: task
        )
    }

    func cancelPrefetchBatch(scope: String = "default", key: String) {
        let scopedKey = "\(scope)::\(key)"
        if let existing = batchTasks.removeValue(forKey: scopedKey) {
            existing.task.cancel()
        }
    }

    /// Cancels batches strictly within `scope` (never touching batches owned by other surfaces such as Search).
    func cancelPrefetchBatches(scope: String, except activeKeys: Set<String>) {
        let allowedScoped = Set(activeKeys.map { "\(scope)::\($0)" })
        let staleKeys = batchTasks.compactMap { scopedKey, reg -> String? in
            reg.scope == scope && !allowedScoped.contains(scopedKey) ? scopedKey : nil
        }
        for scopedKey in staleKeys {
            if let removed = batchTasks.removeValue(forKey: scopedKey) {
                removed.task.cancel()
            }
        }
    }

    func cancelPrefetchBatches(except activeKeys: Set<String>) {
        cancelPrefetchBatches(scope: "default", except: activeKeys)
    }

    // MARK: - Surgical Single-Artwork Invalidation (Invalidate BEFORE Eviction)

    /// Invalidates generation first, cancels in-flight work for `urls`, bumps content revision so
    /// views observing a stable external URL reload cleanly, and evicts ALL memory/glow/cooldown/disk variants
    /// without disturbing unrelated titles.
    func invalidateArtwork(urls: [URL], includeDisk: Bool = false) {
        for url in urls {
            let bareKey = url.absoluteString

            // 1. Invalidate generation & content revision FIRST so no suspended task can repopulate.
            bumpSourceGeneration(forBareURLKey: bareKey)
            revisionStore?.bumpRevision(for: bareKey)

            // 2. Cancel matching in-flight decodes, source loads, and prefetches across all revision variants.
            let staleDecodeKeys = inFlightDecodes.compactMap { $0.value.bareURLKey == bareKey ? $0.key : nil }
            for key in staleDecodeKeys {
                if let reg = inFlightDecodes.removeValue(forKey: key) {
                    reg.task.cancel()
                }
            }
            let staleLoadKeys = inFlightSourceLoads.compactMap { $0.value.bareURLKey == bareKey ? $0.key : nil }
            for key in staleLoadKeys {
                if let reg = inFlightSourceLoads.removeValue(forKey: key) {
                    reg.task.cancel()
                }
            }
            let stalePrefetchKeys = prefetchTasks.compactMap { $0.value.bareURLKey == bareKey ? $0.key : nil }
            for key in stalePrefetchKeys {
                if let reg = prefetchTasks.removeValue(forKey: key) {
                    reg.task.cancel()
                }
            }

            // 3. Evict ALL decoded variants (bare + revisioned), glow cache, failure cooldowns, and disk entries.
            memoryCache.removeAllVariants(forBareURLKey: bareKey)
            glowColorCache.removeValue(forKey: bareKey)
            clearFailureCooldowns(forBareURLKey: bareKey)

            if includeDisk {
                nukeDataCache?.removeData(for: bareKey)
                if let tracked = knownDiskKeysByBareURL.removeValue(forKey: bareKey) {
                    for diskKey in tracked {
                        nukeDataCache?.removeData(for: diskKey)
                    }
                }
            }
        }
    }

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

    // MARK: - Backward-Compatible Legacy API (Unified Through Single Guarded Engine)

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
        let reqs = urls.map {
            AuraArtworkRequest.legacy(
                url: $0,
                targetSize: targetSize,
                cropToFill: cropToFill,
                displayScale: activeDisplayScale,
                priority: .low
            )
        }
        _ = prefetchRequests(reqs, limit: Self.maxSpeculativeWork)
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
        let reqs = urls.map {
            AuraArtworkRequest.legacy(
                url: $0,
                targetSize: targetSize,
                cropToFill: cropToFill,
                displayScale: activeDisplayScale,
                priority: .low
            )
        }
        stopPrefetchRequests(reqs)
    }

    func prefetchBatch(
        key: String,
        urls: [URL],
        targetSize: CGSize? = nil,
        cropToFill: Bool = true
    ) {
        let reqs = urls.prefix(Self.maxPrefetchBatchSize).map {
            AuraArtworkRequest.legacy(
                url: $0,
                targetSize: targetSize,
                cropToFill: cropToFill,
                displayScale: activeDisplayScale,
                priority: .low
            )
        }
        startBatchRequests(scope: "default", key: key, requests: reqs)
    }

    // MARK: - Ambient Glow Color Extraction (Generation-Guarded, Strict 1× Low-Res Reuse)

    func extractGlowColor(for url: URL) async -> Color? {
        let bareKey = url.absoluteString
        let expectedSourceGen = currentSourceGeneration(forBareURLKey: bareKey)
        let expectedClearEpoch = clearEpoch

        if let cached = glowColorCache[bareKey] {
            return cached
        }

        let sampleReq = makeRequest(url: url, role: .glowColorSample, displayScale: 1.0, priority: .veryLow)
        guard let uiImage = await loadUIImage(for: sampleReq, isPrefetch: false),
              isWorkStillValid(
                  bareURLKey: bareKey,
                  expectedSourceGen: expectedSourceGen,
                  expectedClearEpoch: expectedClearEpoch
              ),
              let cgImage = uiImage.cgImage else {
            return nil
        }

        let rgb = await AuraBackgroundWork.runNonThrowing(priority: .utility) { () -> (Double, Double, Double)? in
            guard !Task.isCancelled else { return nil }
            let ciInput = CIImage(cgImage: cgImage)
            let extent = ciInput.extent
            guard extent.width > 0, extent.height > 0 else {
                return nil
            }
            // Core Image origin is bottom-left: sample strictly the bottom 28% strip so bright upper skies/faces
            // do not wash out the lower scrim and glass cards with mismatched hues.
            let bottomStripExtent = CGRect(
                x: extent.minX,
                y: extent.minY,
                width: extent.width,
                height: max(1.0, extent.height * 0.28)
            )
            guard let filter = CIFilter(name: "CIAreaAverage", parameters: [
                      kCIInputImageKey: ciInput,
                      kCIInputExtentKey: CIVector(cgRect: bottomStripExtent)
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

            var hue: CGFloat = 0
            var sat: CGFloat = 0
            var bri: CGFloat = 0
            var alpha: CGFloat = 1
            let uiColor = UIColor(red: r, green: g, blue: b, alpha: 1)
            if uiColor.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &alpha) {
                // Tone down saturation & brightness into a deep dark-harmonized lower-edge shade;
                // keep neutral/dark monochrome edges restrained instead of boosting into vivid magenta/blue.
                let clampedSat: CGFloat = sat < 0.12 ? min(sat, 0.12) : min(sat, 0.44)
                let clampedBri: CGFloat = min(max(bri, 0.14), 0.36)
                let harmonized = UIColor(
                    hue: hue,
                    saturation: clampedSat,
                    brightness: clampedBri,
                    alpha: 1.0
                )
                harmonized.getRed(&r, green: &g, blue: &b, alpha: &alpha)
            }

            return (Double(r), Double(g), Double(b))
        }

        // Re-check invalidation & clear epoch AFTER off-MainActor Core Image suspension!
        guard let (r, g, b) = rgb,
              isWorkStillValid(
                  bareURLKey: bareKey,
                  expectedSourceGen: expectedSourceGen,
                  expectedClearEpoch: expectedClearEpoch
              ) else {
            return nil
        }

        let color = Color(red: r, green: g, blue: b)
        if glowColorCache.count >= Self.maxGlowColorEntries {
            glowColorCache.removeAll(keepingCapacity: true)
        }
        glowColorCache[bareKey] = color
        return color
    }

    var diskCacheDirectories: [URL] {
        [nukeDiskCacheDir, legacyDownsampledCacheDir].compactMap { $0 }
    }

    /// Manual full cache reset: invalidates clearEpoch first so no suspended task can repopulate,
    /// cancels all active work, and wipes memory, glow, cooldown, and disk caches.
    func clearAllCaches() {
        clearEpoch &+= 1
        revisionStore?.bumpGlobalEpoch()
        diskSweepTask?.cancel()
        diskSweepTask = nil
        diskWritesSinceSweep = 0
        diskBytesWrittenSinceSweep = 0

        for reg in prefetchTasks.values { reg.task.cancel() }
        prefetchTasks.removeAll()
        for reg in batchTasks.values { reg.task.cancel() }
        batchTasks.removeAll()
        for reg in inFlightDecodes.values { reg.task.cancel() }
        inFlightDecodes.removeAll()
        for reg in inFlightSourceLoads.values { reg.task.cancel() }
        inFlightSourceLoads.removeAll()

        memoryCache.removeAll()
        glowColorCache.removeAll()
        failureCooldowns.removeAll()
        failureCooldownOrder.removeAll()
        knownDiskKeysByBareURL.removeAll()
        ImageCache.shared.removeAll()
        nukeDataCache?.removeAll()
    }
}

// MARK: - Ordered Image Fallback Resolver (Distinguishes Provisional Warm Fallbacks from Primary Hits)

enum AuraImageLoadResolver {
    struct MemoryCandidateMatch: Equatable {
        let index: Int
        let url: URL
        let isPrimary: Bool
    }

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

    /// Resolves the highest-priority available candidate in order on the MainActor so
    /// caller-supplied cache/view closures never hop onto a background cooperative thread.
    @MainActor
    static func resolveFirstAvailable<ImageResult>(
        candidates: [URL],
        loader: @MainActor (URL) async -> ImageResult?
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

    /// Resolves candidates with provisional same-identity upgrade semantics strictly on `@MainActor`:
    /// - If index `0` (primary) is warm in memory, returns immediately as final (`isProvisional = false`).
    /// - If a lower-priority candidate `k > 0` is warm in memory while primary is cold, emits `k`
    ///   as provisional and CONTINUES attempting higher-priority candidates `0 ..< k`.
    ///   Never terminates a pending higher-priority primary request due to a warm fallback!
    /// - If a higher-priority candidate succeeds, emits it as final.
    /// - If all `0 ..< k` fail, commits `k` as final.
    /// - If all candidates fail, returns `nil` (exhausted).
    @MainActor
    static func resolveOrderedWithProvisional<ImageResult>(
        candidates: [URL],
        warmLookup: @MainActor (URL) -> ImageResult?,
        asyncLoader: @MainActor (URL) async -> ImageResult?,
        onProvisional: @MainActor (URL, Int, ImageResult) -> Void
    ) async -> (url: URL, index: Int, image: ImageResult, fromMemory: Bool)? {
        guard !candidates.isEmpty else { return nil }

        // 1. Primary (index 0) warm hit -> immediate final result, zero upgrade needed.
        if let primaryHit = warmLookup(candidates[0]) {
            return (candidates[0], 0, primaryHit, true)
        }

        // 2. Check if any same-identity lower-priority fallback (index k > 0) is warm in memory.
        var warmFallback: (index: Int, url: URL, image: ImageResult)?
        if candidates.count > 1 {
            for idx in 1..<candidates.count {
                if let hit = warmLookup(candidates[idx]) {
                    warmFallback = (idx, candidates[idx], hit)
                    onProvisional(candidates[idx], idx, hit)
                    break
                }
            }
        }

        // 3. Always attempt higher-priority candidates up to `limit` (either warmFallback.index or all).
        let searchLimit = warmFallback?.index ?? candidates.count
        for idx in 0..<searchLimit {
            guard !Task.isCancelled else { return nil }
            if let loaded = await asyncLoader(candidates[idx]) {
                guard !Task.isCancelled else { return nil }
                return (candidates[idx], idx, loaded, false)
            }
        }

        // 4. Higher-priority candidates failed -> commit warm same-identity fallback if present.
        if let warmFallback, !Task.isCancelled {
            return (warmFallback.url, warmFallback.index, warmFallback.image, true)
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
    var presentationIdentity: String? = nil
    var revisionToken: String? = nil
    var priority: AuraArtworkPriority? = nil
    var onImageLoaded: ((UIImage) -> Void)? = nil
    var onImageURLResolved: ((URL) -> Void)? = nil
    var onPresentationResolved: ((AuraArtworkResolvedState) -> Void)? = nil
    @ViewBuilder let content: (Image) -> Content
    @ViewBuilder let placeholder: () -> Placeholder

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var revisionStore = AuraArtworkRevisionStore.shared
    @State private var loadedImage: UIImage?
    @State private var loadedKey: String?
    @State private var loadedIsFinal: Bool = false
    @State private var previousImage: UIImage?
    @State private var imageOpacity: Double = 1.0

    private var candidateURLs: [URL] {
        AuraImageLoadResolver.uniqueCandidates(primary: url, fallbacks: fallbackURLs)
    }

    private func buildRequest(for candidate: URL) -> AuraArtworkRequest {
        let effectiveRev = revisionStore.effectiveRevisionToken(
            for: candidate.absoluteString,
            explicit: revisionToken
        )
        if let role {
            return AuraArtworkRequest.make(
                url: candidate,
                role: role,
                logicalSize: targetSize,
                displayScale: displayScale,
                cropMode: .none,
                revisionToken: effectiveRev,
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
        let candidatePart = candidates.map { buildRequest(for: $0).memoryCacheKey }.joined(separator: ",")
        if let presentationIdentity, !presentationIdentity.isEmpty {
            return "\(presentationIdentity)||\(candidatePart)"
        }
        return candidatePart
    }

    private var effectiveCrossfadeDuration: Double {
        reduceMotion ? 0.0 : crossfadeDuration
    }

    private var activeImage: UIImage? {
        if let loadedImage, loadedKey == requestKey {
            return loadedImage
        }
        // Only treat index 0 (primary) or provisional same-identity fallback as synchronous render image;
        // `.task(id:)` will still run to upgrade any provisional fallback to primary!
        for candidate in candidateURLs {
            let req = buildRequest(for: candidate)
            if let cached = AuraImageCache.shared.cachedUIImage(for: req, markPresentationAccess: false) {
                return cached
            }
        }
        if keepPreviousWhileLoading, loadedKey != requestKey, let loadedImage {
            return loadedImage
        }
        return nil
    }

    var body: some View {
        ZStack {
            if keepPreviousWhileLoading, let previousImage, (loadedKey != requestKey || imageOpacity < 1.0) {
                content(Image(uiImage: previousImage))
                    .id(ObjectIdentifier(previousImage))
            }

            if let uiImage = activeImage {
                content(Image(uiImage: uiImage))
                    .id(ObjectIdentifier(uiImage))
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
                loadedImage = nil
                loadedKey = nil
                loadedIsFinal = false
                previousImage = nil
                onPresentationResolved?(AuraArtworkResolvedState(
                    presentationIdentity: presentationIdentity,
                    resolvedURL: nil,
                    candidateIndex: nil,
                    isProvisional: false,
                    isFinal: true,
                    isExhausted: true
                ))
                return
            }

            if keepPreviousWhileLoading, let oldImage, loadedKey != currentKey {
                previousImage = oldImage
            }

            let resolved = await AuraImageLoadResolver.resolveOrderedWithProvisional(
                candidates: candidates,
                warmLookup: { candidate in
                    let req = buildRequest(for: candidate)
                    return AuraImageCache.shared.cachedUIImage(for: req, markPresentationAccess: true)
                },
                asyncLoader: { candidate in
                    let req = buildRequest(for: candidate)
                    return await AuraImageCache.shared.loadUIImage(for: req, isPrefetch: false)
                },
                onProvisional: { provisionalURL, provisionalIdx, provisionalImage in
                    guard AuraImageLoadResolver.shouldApplyAsyncResult(
                        activeKey: requestKey,
                        expectedKey: currentKey,
                        isCancelled: Task.isCancelled
                    ) else { return }
                    loadedImage = provisionalImage
                    loadedKey = currentKey
                    loadedIsFinal = false
                    imageOpacity = 1.0
                    previousImage = nil
                    onPresentationResolved?(AuraArtworkResolvedState(
                        presentationIdentity: presentationIdentity,
                        resolvedURL: provisionalURL,
                        candidateIndex: provisionalIdx,
                        isProvisional: true,
                        isFinal: false,
                        isExhausted: false
                    ))
                }
            )

            guard AuraImageLoadResolver.shouldApplyAsyncResult(
                activeKey: requestKey,
                expectedKey: currentKey,
                isCancelled: Task.isCancelled
            ) else {
                AuraImageCache.shared.recordStaleResponseDropped()
                return
            }

            if let resolved {
                await applyResolvedImage(
                    resolved.image,
                    resolvedURL: resolved.url,
                    candidateIndex: resolved.index,
                    forKey: currentKey,
                    fromMemoryCache: resolved.fromMemory
                )
            } else {
                // Exhaustion: NEVER leave an unrelated previous title's image attributed to this identity!
                loadedImage = nil
                loadedKey = currentKey
                loadedIsFinal = true
                previousImage = nil
                imageOpacity = 1.0
                onPresentationResolved?(AuraArtworkResolvedState(
                    presentationIdentity: presentationIdentity,
                    resolvedURL: nil,
                    candidateIndex: nil,
                    isProvisional: false,
                    isFinal: true,
                    isExhausted: true
                ))
            }
        }
    }

    @MainActor
    private func applyResolvedImage(
        _ image: UIImage,
        resolvedURL: URL,
        candidateIndex: Int,
        forKey currentKey: String,
        fromMemoryCache: Bool
    ) async {
        let fade = fromMemoryCache ? 0.0 : effectiveCrossfadeDuration
        let alreadyShowingProvisional = (loadedKey == currentKey && loadedImage != nil && !loadedIsFinal)
        if fade > 0, !alreadyShowingProvisional, (!keepPreviousWhileLoading || (loadedKey != nil && loadedKey != currentKey) || previousImage != nil) {
            imageOpacity = 0.0
            loadedImage = image
            loadedKey = currentKey
            loadedIsFinal = true
            withAnimation(.easeInOut(duration: fade)) {
                imageOpacity = 1.0
            }
            onImageLoaded?(image)
            onImageURLResolved?(resolvedURL)
            onPresentationResolved?(AuraArtworkResolvedState(
                presentationIdentity: presentationIdentity,
                resolvedURL: resolvedURL,
                candidateIndex: candidateIndex,
                isProvisional: false,
                isFinal: true,
                isExhausted: false
            ))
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
            loadedIsFinal = true
            imageOpacity = 1.0
            previousImage = nil
            onImageLoaded?(image)
            onImageURLResolved?(resolvedURL)
            onPresentationResolved?(AuraArtworkResolvedState(
                presentationIdentity: presentationIdentity,
                resolvedURL: resolvedURL,
                candidateIndex: candidateIndex,
                isProvisional: false,
                isFinal: true,
                isExhausted: false
            ))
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
