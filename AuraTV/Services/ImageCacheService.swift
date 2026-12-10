import Foundation
import SwiftUI
import UIKit
import ImageIO
import CoreImage
import CryptoKit
import Nuke

// MARK: - Nuke + CGImageSource Off-MainActor Downsampled Image Cache

@MainActor
final class AuraImageCache {
    static let shared = AuraImageCache()

    let pipeline: ImagePipeline
    private let nukeDiskCacheDir: URL?
    private let nukeDataCache: DataCache?
    private let rawDataCacheDir: URL?
    private let session: URLSession
    private let memoryCache: NSCache<NSString, UIImage>
    private var inFlightTasks: [String: Task<UIImage?, Never>] = [:]
    private var prefetchTasks: [String: Task<Void, Never>] = [:]
    private var glowColorCache: [String: Color] = [:]
    private var memoryWarningObserver: NSObjectProtocol?
    private static let maxGlowColorEntries: Int = 128
    private static let maxConcurrentPrefetchTasks: Int = 24
    private nonisolated static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    private init() {
        let memCache = NSCache<NSString, UIImage>()
        memCache.countLimit = 450
        memCache.totalCostLimit = 220 * 1024 * 1024
        self.memoryCache = memCache

        let urlConfig = URLSessionConfiguration.default
        urlConfig.requestCachePolicy = .returnCacheDataElseLoad
        urlConfig.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 128 * 1024 * 1024)
        urlConfig.httpMaximumConnectionsPerHost = 6
        self.session = URLSession(configuration: urlConfig)

        ImageCache.shared.countLimit = 120
        ImageCache.shared.costLimit = 64 * 1024 * 1024
        var config = ImagePipeline.Configuration()
        config.imageCache = ImageCache.shared
        config.isUsingPrepareForDisplay = true

        if let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            let nukeDir = cachesDir.appendingPathComponent("AuraNukeDiskCache", isDirectory: true)
            let dc = try? DataCache(path: nukeDir)
            if let dc {
                dc.sizeLimit = 256 * 1024 * 1024
                config.dataCache = dc
            }
            self.nukeDiskCacheDir = nukeDir
            self.nukeDataCache = dc
            let rawDir = cachesDir.appendingPathComponent("AuraDownsampledDiskCache", isDirectory: true)
            try? FileManager.default.createDirectory(at: rawDir, withIntermediateDirectories: true)
            self.rawDataCacheDir = rawDir
        } else {
            self.nukeDiskCacheDir = nil
            self.nukeDataCache = nil
            self.rawDataCacheDir = nil
        }
        self.pipeline = ImagePipeline(configuration: config)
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

    func handleMemoryPressure() {
        for task in prefetchTasks.values { task.cancel() }
        prefetchTasks.removeAll()
        for task in batchTasks.values { task.cancel() }
        batchTasks.removeAll()
        memoryCache.removeAllObjects()
        glowColorCache.removeAll()
        ImageCache.shared.removeAll()
    }

    private func cacheKeyString(url: URL, targetSize: CGSize?, cropToFill: Bool) -> String {
        let modeTag = cropToFill ? "fill" : "fit"
        if let targetSize, targetSize.width > 0, targetSize.height > 0 {
            return "\(url.absoluteString)|\(Int(targetSize.width))x\(Int(targetSize.height))|\(modeTag)"
        }
        return "\(url.absoluteString)|orig|\(modeTag)"
    }

    private func makeRequest(url: URL, targetSize: CGSize?, cropToFill: Bool = true) -> ImageRequest {
        if let targetSize, targetSize.width > 0, targetSize.height > 0 {
            let resize = ImageProcessors.Resize(
                size: targetSize,
                unit: .points,
                contentMode: cropToFill ? .aspectFill : .aspectFit,
                crop: cropToFill,
                upscale: false
            )
            return ImageRequest(url: url, processors: [resize])
        }
        return ImageRequest(url: url)
    }

    func cachedUIImage(for url: URL, targetSize: CGSize? = nil, cropToFill: Bool = true) -> UIImage? {
        let key = cacheKeyString(url: url, targetSize: targetSize, cropToFill: cropToFill) as NSString
        if let hit = memoryCache.object(forKey: key) {
            return hit
        }
        return pipeline.cache[makeRequest(url: url, targetSize: targetSize, cropToFill: cropToFill)]?.image
    }

    func loadUIImage(for url: URL, targetSize: CGSize? = nil, cropToFill: Bool = true) async -> UIImage? {
        let keyStr = cacheKeyString(url: url, targetSize: targetSize, cropToFill: cropToFill)
        let nsKey = keyStr as NSString
        if let hit = memoryCache.object(forKey: nsKey) {
            return hit
        }

        if let existingTask = inFlightTasks[keyStr] {
            return await existingTask.value
        }

        let cacheDir = self.rawDataCacheDir
        let urlSession = self.session
        let pipe = self.pipeline
        let fallbackReq = makeRequest(url: url, targetSize: targetSize, cropToFill: cropToFill)

        let task = Task<UIImage?, Never> { [weak self] in
            defer {
                self?.inFlightTasks.removeValue(forKey: keyStr)
            }

            if let targetSize, targetSize.width > 0, targetSize.height > 0 {
                let diskFileURL: URL? = cacheDir.map { dir in
                    let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
                    let hex = digest.map { String(format: "%02x", $0) }.joined()
                    return dir.appendingPathComponent("\(hex).img")
                }

                let imageData: Data? = await AuraBackgroundWork.runNonThrowing(priority: .userInitiated) {
                    if let diskFileURL, let cached = try? Data(contentsOf: diskFileURL), !cached.isEmpty {
                        return cached
                    }
                    guard !Task.isCancelled else { return nil }
                    guard let (data, resp) = try? await urlSession.data(from: url),
                          !data.isEmpty else {
                        return nil
                    }
                    if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                        return nil
                    }
                    if !Task.isCancelled, let diskFileURL {
                        try? data.write(to: diskFileURL, options: .atomic)
                    }
                    return data
                }

                guard let imageData, !Task.isCancelled else { return nil }

                if let downsampled = await AuraBackgroundWork.runNonThrowing(priority: .userInitiated, operation: { () -> UIImage? in
                    guard !Task.isCancelled else { return nil }
                    return Self.downsampleImage(data: imageData, targetSize: targetSize, scale: 1.0, cropToFill: cropToFill)
                }) {
                    let prepared = await downsampled.byPreparingForDisplay() ?? downsampled
                    let cost = prepared.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
                    self?.memoryCache.setObject(prepared, forKey: nsKey, cost: cost)
                    return prepared
                }
            }

            if let image = try? await pipe.image(for: fallbackReq) {
                let prepared = await image.byPreparingForDisplay() ?? image
                let cost = prepared.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
                self?.memoryCache.setObject(prepared, forKey: nsKey, cost: cost)
                return prepared
            }
            return nil
        }

        inFlightTasks[keyStr] = task
        return await task.value
    }

    func prefetch(urls: [URL], targetSize: CGSize? = nil, cropToFill: Bool = true) {
        guard !urls.isEmpty else { return }
        for url in urls.prefix(16) {
            if prefetchTasks.count >= Self.maxConcurrentPrefetchTasks {
                break
            }
            let key = cacheKeyString(url: url, targetSize: targetSize, cropToFill: cropToFill)
            if memoryCache.object(forKey: key as NSString) != nil || prefetchTasks[key] != nil {
                continue
            }
            prefetchTasks[key] = Task(priority: .utility) { [weak self] in
                guard let self, !Task.isCancelled else { return }
                defer { self.prefetchTasks.removeValue(forKey: key) }
                _ = await self.loadUIImage(for: url, targetSize: targetSize, cropToFill: cropToFill)
            }
        }
    }

    /// Prefetches a sliding lookahead window of upcoming row/grid artwork ahead of user focus.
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
            let key = cacheKeyString(url: url, targetSize: targetSize, cropToFill: cropToFill)
            prefetchTasks[key]?.cancel()
            prefetchTasks.removeValue(forKey: key)
        }
    }

    private var batchTasks: [String: Task<Void, Never>] = [:]

    /// Prefetches a keyed batch (e.g., an upcoming scroll shelf) while cancelling stale tasks on fast scroll.
    func prefetchBatch(
        key: String,
        urls: [URL],
        targetSize: CGSize? = nil,
        cropToFill: Bool = true
    ) {
        batchTasks[key]?.cancel()
        batchTasks.removeValue(forKey: key)
        guard !urls.isEmpty else { return }

        let limitedURLs = Array(urls.prefix(8))
        batchTasks[key] = Task(priority: .utility) { [weak self] in
            guard let self else { return }
            defer { self.batchTasks.removeValue(forKey: key) }
            for url in limitedURLs {
                if Task.isCancelled { return }
                let cacheKey = self.cacheKeyString(url: url, targetSize: targetSize, cropToFill: cropToFill)
                if self.memoryCache.object(forKey: cacheKey as NSString) != nil {
                    continue
                }
                _ = await self.loadUIImage(for: url, targetSize: targetSize, cropToFill: cropToFill)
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

    /// Downsamples encoded artwork bytes directly via ImageIO off the main thread so 4K bitmaps never hit main-thread UIKit.
    private nonisolated static func downsampleImage(
        data: Data,
        targetSize: CGSize,
        scale: CGFloat,
        cropToFill: Bool
    ) -> UIImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }

        let targetW = max(targetSize.width * scale, 1)
        let targetH = max(targetSize.height * scale, 1)
        let maxDimensionInPixels = max(targetW, targetH)

        let downsampleOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimensionInPixels
        ]

        guard var cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary) else {
            return nil
        }

        if cropToFill && targetW > 0 && targetH > 0 {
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

        return UIImage(cgImage: cgImage, scale: scale, orientation: .up)
    }

    /// Extracts an ambient highlight color off the main thread from a downsampled artwork image.
    func extractGlowColor(for url: URL) async -> Color? {
        let key = url.absoluteString
        if let cached = glowColorCache[key] {
            return cached
        }

        guard let uiImage = await loadUIImage(for: url, targetSize: CGSize(width: 96, height: 144)),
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
        [nukeDiskCacheDir, rawDataCacheDir].compactMap { $0 }
    }

    func clearAllCaches() {
        for task in prefetchTasks.values {
            task.cancel()
        }
        prefetchTasks.removeAll()
        for task in batchTasks.values {
            task.cancel()
        }
        batchTasks.removeAll()
        for task in inFlightTasks.values {
            task.cancel()
        }
        inFlightTasks.removeAll()
        memoryCache.removeAllObjects()
        glowColorCache.removeAll()
        ImageCache.shared.removeAll()
        nukeDataCache?.removeAll()
        session.configuration.urlCache?.removeAllCachedResponses()
    }
}

// MARK: - Nuke-Backed Cached SwiftUI Image View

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

struct AuraCachedImage<Content: View, Placeholder: View>: View {
    let url: URL?
    var targetSize: CGSize? = nil
    var cropToFill: Bool = true
    var keepPreviousWhileLoading: Bool = false
    var crossfadeDuration: Double = 0.22
    var fallbackURLs: [URL] = []
    var onImageLoaded: ((UIImage) -> Void)? = nil
    var onImageURLResolved: ((URL) -> Void)? = nil
    @ViewBuilder let content: (Image) -> Content
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var loadedImage: UIImage?
    @State private var loadedKey: String?
    @State private var previousImage: UIImage?
    @State private var imageOpacity: Double = 1.0

    private var candidateURLs: [URL] {
        AuraImageLoadResolver.uniqueCandidates(primary: url, fallbacks: fallbackURLs)
    }

    private var requestKey: String? {
        let candidates = candidateURLs
        guard !candidates.isEmpty else { return nil }
        let modeTag = cropToFill ? "fill" : "fit"
        let urlsTag = candidates.map(\.absoluteString).joined(separator: ",")
        if let targetSize {
            return "\(urlsTag)|\(Int(targetSize.width))x\(Int(targetSize.height))|\(modeTag)"
        }
        return "\(urlsTag)|\(modeTag)"
    }

    private var activeImage: UIImage? {
        if let loadedImage, loadedKey == requestKey {
            return loadedImage
        }
        if keepPreviousWhileLoading, loadedKey != nil, let loadedImage {
            return loadedImage
        }
        for candidate in candidateURLs {
            if let cached = AuraImageCache.shared.cachedUIImage(for: candidate, targetSize: targetSize, cropToFill: cropToFill) {
                return cached
            }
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
                    .opacity(crossfadeDuration > 0 && loadedKey == requestKey ? imageOpacity : 1.0)
            } else if !keepPreviousWhileLoading || previousImage == nil {
                placeholder()
            }
        }
        .task(id: requestKey) {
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

            if keepPreviousWhileLoading, let oldImage, loadedKey != currentKey {
                previousImage = oldImage
            }

            for candidate in candidates {
                if let hit = AuraImageCache.shared.cachedUIImage(for: candidate, targetSize: targetSize, cropToFill: cropToFill) {
                    guard AuraImageLoadResolver.shouldApplyAsyncResult(
                        activeKey: requestKey,
                        expectedKey: currentKey,
                        isCancelled: Task.isCancelled
                    ) else { return }
                    await applyResolvedImage(hit, resolvedURL: candidate, forKey: currentKey)
                    return
                }
            }

            if let resolved = await AuraImageLoadResolver.resolveFirstAvailable(candidates: candidates, loader: { candidate in
                await AuraImageCache.shared.loadUIImage(for: candidate, targetSize: targetSize, cropToFill: cropToFill)
            }) {
                guard AuraImageLoadResolver.shouldApplyAsyncResult(
                    activeKey: requestKey,
                    expectedKey: currentKey,
                    isCancelled: Task.isCancelled
                ) else { return }
                await applyResolvedImage(resolved.image, resolvedURL: resolved.url, forKey: currentKey)
            }
        }
    }

    @MainActor
    private func applyResolvedImage(_ image: UIImage, resolvedURL: URL, forKey currentKey: String) async {
        if crossfadeDuration > 0, (!keepPreviousWhileLoading || (loadedKey != nil && loadedKey != currentKey) || previousImage != nil) {
            imageOpacity = 0.0
            loadedImage = image
            loadedKey = currentKey
            withAnimation(.easeInOut(duration: crossfadeDuration)) {
                imageOpacity = 1.0
            }
            onImageLoaded?(image)
            onImageURLResolved?(resolvedURL)
            try? await Task.sleep(for: .seconds(crossfadeDuration))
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
