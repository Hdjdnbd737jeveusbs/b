import Foundation
import CoreGraphics
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Smooth Scrub Acceleration (Pure & Deterministic)

struct ScrubAccelerator: Sendable {
    static let minimumStepSeconds: Double = 1.0
    static let baseTapStepSeconds: Double = 10.0

    /// Computes instantaneous scrub velocity (seconds of media per real-time second)
    /// while holding Left/Right or repeating move commands across any duration.
    static func holdVelocitySecondsPerSecond(holdElapsed: TimeInterval, totalDuration: Double) -> Double {
        let clampedElapsed = max(0, holdElapsed)
        let safeDuration = max(totalDuration, 60.0)
        let maxTopSpeed = min(max(120.0, safeDuration / 10.0), 360.0)

        if clampedElapsed < 0.45 {
            return 15.0
        } else if clampedElapsed < 1.35 {
            let t = (clampedElapsed - 0.45) / 0.90
            return 15.0 + t * (45.0 - 15.0)
        } else if clampedElapsed < 2.60 {
            let t = (clampedElapsed - 1.35) / 1.25
            return 45.0 + t * (120.0 - 45.0)
        } else {
            let t = min(1.0, (clampedElapsed - 2.60) / 1.40)
            return 120.0 + t * (maxTopSpeed - 120.0)
        }
    }

    /// Computes target seek delta in seconds for a touch-surface horizontal pan gesture.
    static func panSeekDeltaSeconds(
        translationDeltaX: CGFloat,
        velocityX: CGFloat,
        surfaceWidth: CGFloat,
        totalDuration: Double
    ) -> Double {
        guard totalDuration.isFinite, totalDuration > 0, surfaceWidth > 0 else { return 0 }
        let normalizedDelta = Double(translationDeltaX / surfaceWidth)
        let speedMultiplier: Double
        let absVel = abs(velocityX)
        if absVel > 1600 {
            speedMultiplier = 1.65
        } else if absVel > 800 {
            speedMultiplier = 1.25
        } else {
            speedMultiplier = 0.75
        }
        // Full trackpad swipe spans a meaningful window scaling smoothly with total duration
        let spanSeconds = min(totalDuration, max(120.0, totalDuration * 0.35))
        return normalizedDelta * spanSeconds * speedMultiplier
    }
}

// MARK: - Strict LRU Memory Cache for Scrub Preview Thumbnails (Max 24 Items / ~15 MB)

struct SeekThumbnailEntry: @unchecked Sendable {
    let key: Int
    let image: CGImage
    let byteCost: Int
}

struct SeekThumbnailLRUCache: Sendable {
    static let defaultMaxCount = 24
    static let defaultMaxMemoryBytes = 15 * 1024 * 1024

    let maxCount: Int
    let maxMemoryBytes: Int
    private var entries: [SeekThumbnailEntry] = []
    private(set) var totalBytes: Int = 0

    init(
        maxCount: Int = SeekThumbnailLRUCache.defaultMaxCount,
        maxMemoryBytes: Int = SeekThumbnailLRUCache.defaultMaxMemoryBytes
    ) {
        self.maxCount = max(1, maxCount)
        self.maxMemoryBytes = max(1, maxMemoryBytes)
    }

    var count: Int { entries.count }

    mutating func image(forKey key: Int) -> CGImage? {
        guard let idx = entries.firstIndex(where: { $0.key == key }) else { return nil }
        let item = entries.remove(at: idx)
        entries.append(item)
        return item.image
    }

    func containsKey(_ key: Int) -> Bool {
        entries.contains(where: { $0.key == key })
    }

    mutating func insert(_ image: CGImage, forKey key: Int, explicitByteCost: Int? = nil) {
        let computedCost = explicitByteCost ?? max(1, image.bytesPerRow * image.height)
        if let existingIdx = entries.firstIndex(where: { $0.key == key }) {
            totalBytes -= entries[existingIdx].byteCost
            entries.remove(at: existingIdx)
        }
        // Never allow a single oversized frame to blow the cache if larger than budget
        guard computedCost <= maxMemoryBytes else {
            trimToBudget()
            return
        }
        entries.append(SeekThumbnailEntry(key: key, image: image, byteCost: computedCost))
        totalBytes += computedCost
        trimToBudget()
    }

    mutating func removeAll() {
        entries.removeAll(keepingCapacity: false)
        totalBytes = 0
    }

    private mutating func trimToBudget() {
        while entries.count > maxCount || totalBytes > maxMemoryBytes {
            guard !entries.isEmpty else {
                totalBytes = 0
                break
            }
            let evicted = entries.removeFirst()
            totalBytes = max(0, totalBytes - evicted.byteCost)
        }
    }
}

// MARK: - Cancellation Token Helper (Thread-Safe across Extraction Tasks)

final class SeekCancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        let val = cancelled
        lock.unlock()
        return val
    }
}

// MARK: - On-Demand Scrub Keyframe Thumbnail Coordinator

@MainActor
final class SeekThumbnailCoordinator {
    nonisolated static let maxWidth: Int = 320
    nonisolated static let maxHeight: Int = 180
    nonisolated static let debounceNanoseconds: UInt64 = 180_000_000 // 180ms
    nonisolated static let extractionTimeoutNanoseconds: UInt64 = 1_200_000_000 // 1.2s silent fallback

    typealias KeyframeExtractor = @MainActor (_ seconds: Double, _ cancelFlag: SeekCancellationFlag) async -> CGImage?
    typealias DecoderReleaser = @MainActor () async -> Void

    private var cache: SeekThumbnailLRUCache
    private let debounceNs: UInt64
    private let timeoutNs: UInt64
    private var activeTask: Task<Void, Never>?
    private var activeCancelFlag: SeekCancellationFlag?
    private var activeRequestToken: UInt64 = 0

    var cacheCount: Int { cache.count }
    var cacheTotalBytes: Int { cache.totalBytes }

    init(
        maxCount: Int = SeekThumbnailLRUCache.defaultMaxCount,
        maxMemoryBytes: Int = SeekThumbnailLRUCache.defaultMaxMemoryBytes,
        debounceNanoseconds: UInt64 = SeekThumbnailCoordinator.debounceNanoseconds,
        extractionTimeoutNanoseconds: UInt64 = SeekThumbnailCoordinator.extractionTimeoutNanoseconds
    ) {
        self.cache = SeekThumbnailLRUCache(maxCount: maxCount, maxMemoryBytes: maxMemoryBytes)
        self.debounceNs = debounceNanoseconds
        self.timeoutNs = extractionTimeoutNanoseconds
    }

    /// Bucket timestamp into 2-second keyframe grid so slight finger jitters reuse cached stills.
    static func bucketKey(for seconds: Double) -> Int {
        guard seconds.isFinite, seconds >= 0 else { return 0 }
        return Int((seconds / 2.0).rounded()) * 2
    }

    /// Requests a keyframe thumbnail for `seconds`, returning immediately from LRU cache on hit,
    /// otherwise debouncing (`180ms`) and extracting with a silent `1.2s` timeout fallback.
    func requestThumbnail(
        at seconds: Double,
        extractor: @escaping KeyframeExtractor,
        onResolved: @escaping @MainActor (Int, CGImage?) -> Void
    ) {
        let bucket = Self.bucketKey(for: seconds)
        if let cached = cache.image(forKey: bucket) {
            cancelPendingExtraction()
            onResolved(bucket, cached)
            return
        }

        cancelPendingExtraction()
        activeRequestToken &+= 1
        let requestToken = activeRequestToken
        let cancelFlag = SeekCancellationFlag()
        activeCancelFlag = cancelFlag
        let debounceDelay = debounceNs
        let timeoutDelay = timeoutNs

        activeTask = Task { @MainActor [weak self] in
            if debounceDelay > 0 {
                try? await Task.sleep(nanoseconds: debounceDelay)
            }
            guard let self,
                  !Task.isCancelled,
                  !cancelFlag.isCancelled,
                  self.activeRequestToken == requestToken else { return }

            let extractTask = Task { @MainActor in
                await extractor(Double(bucket), cancelFlag)
            }
            let timeoutTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: timeoutDelay)
                cancelFlag.cancel()
                extractTask.cancel()
            }

            let image = await withTaskCancellationHandler {
                await extractTask.value
            } onCancel: {
                cancelFlag.cancel()
                extractTask.cancel()
                timeoutTask.cancel()
            }
            timeoutTask.cancel()

            guard !Task.isCancelled,
                  self.activeRequestToken == requestToken else {
                return
            }

            if let image {
                self.cache.insert(image, forKey: bucket)
                onResolved(bucket, image)
            } else {
                onResolved(bucket, nil)
            }
        }
    }

    /// Cancels in-flight keyframe extraction and releases native scrub decoders when scrubbing finishes.
    func onScrubEnded(releaseDecoders: DecoderReleaser?) {
        cancelPendingExtraction()
        if let releaseDecoders {
            Task { @MainActor in
                await releaseDecoders()
            }
        }
    }

    /// Clears all LRU thumbnails and cancels any in-flight work (called on stream switch / teardown).
    func clear(releaseDecoders: DecoderReleaser? = nil) {
        cancelPendingExtraction()
        cache.removeAll()
        if let releaseDecoders {
            Task { @MainActor in
                await releaseDecoders()
            }
        }
    }

    private func cancelPendingExtraction() {
        activeRequestToken &+= 1
        activeCancelFlag?.cancel()
        activeCancelFlag = nil
        activeTask?.cancel()
        activeTask = nil
    }
}
