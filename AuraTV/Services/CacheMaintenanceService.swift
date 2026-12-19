import Foundation
import Observation
#if canImport(AetherEngine)
import AetherEngine
#endif

// MARK: - Cooperative Off-MainActor Background Work Helper

/// Executes non-MainActor CPU or file I/O work off the main actor while propagating parent task
/// cancellation immediately into the background worker (unlike bare `Task.detached`).
enum AuraBackgroundWork {
    nonisolated static func run<T: Sendable>(
        priority: TaskPriority? = .userInitiated,
        operation: @Sendable @escaping () async throws -> T
    ) async throws -> T {
        try Task.checkCancellation()
        let worker = Task.detached(priority: priority) {
            try Task.checkCancellation()
            return try await operation()
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    nonisolated static func runNonThrowing<T: Sendable>(
        priority: TaskPriority? = .userInitiated,
        operation: @Sendable @escaping () async -> T
    ) async -> T {
        let worker = Task.detached(priority: priority) {
            await operation()
        }
        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }
}

// MARK: - Cache Maintenance Service (Off-MainActor Size Calculation & Safe Cleanup)

@Observable
@MainActor
final class CacheMaintenanceService {
    static let shared = CacheMaintenanceService()

    private(set) var totalBytes: Int64 = 0
    private(set) var formattedSize: String = "0 MB"
    private(set) var isCalculating: Bool = false
    private(set) var isClearing: Bool = false
    private(set) var statusMessage: String?

    nonisolated static let streamCacheFolderName = "AuraStreamCache"
    nonisolated private static let protectedDirectoryNames: Set<String> = ["SubtitleFonts"]

    private static var activeOrphanCleanupTask: Task<Void, Never>?
    private static var pendingOrphanCleanupWork: (@Sendable () -> Void)?

    private init() {}

    /// Serializes and coalesces background orphan cache cleanup passes so rapid startup or
    /// playback-session teardowns never launch overlapping directory scans or delete races.
    @MainActor
    static func scheduleOrphanCacheCleanup(
        work: (@Sendable () -> Void)? = nil
    ) {
        let operation: @Sendable () -> Void = work ?? { cleanupOrphanStreamCaches() }
        if activeOrphanCleanupTask != nil {
            pendingOrphanCleanupWork = operation
            return
        }
        activeOrphanCleanupTask = Task { @MainActor in
            var nextOperation: (@Sendable () -> Void)? = operation
            while let currentOperation = nextOperation {
                pendingOrphanCleanupWork = nil
                await AuraBackgroundWork.runNonThrowing(priority: .utility) { () async -> Void in
                    currentOperation()
                }
                nextOperation = pendingOrphanCleanupWork
            }
            activeOrphanCleanupTask = nil
        }
    }

    @MainActor
    static func waitForPendingOrphanCleanup() async {
        while let current = activeOrphanCleanupTask {
            await current.value
        }
    }

    @MainActor
    static func purgePlaybackSessionCache() {
        #if canImport(AetherEngine)
        AetherEngine.discardRetainedSessionCache()
        #endif
        scheduleOrphanCacheCleanup()
    }

    nonisolated static func cleanupOrphanStreamCaches(
        in temporaryRoot: URL = FileManager.default.temporaryDirectory,
        cachesRoot: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
    ) {
        let fm = FileManager()
        let explicitTargets: [URL] = [
            temporaryRoot.appendingPathComponent(streamCacheFolderName, isDirectory: true),
            temporaryRoot.appendingPathComponent("aether-segments", isDirectory: true)
        ] + (cachesRoot.map { [$0.appendingPathComponent(streamCacheFolderName, isDirectory: true)] } ?? [])

        for target in explicitTargets {
            if fm.fileExists(atPath: target.path) {
                try? fm.removeItem(at: target)
            }
        }

        if let tempEntries = try? fm.contentsOfDirectory(at: temporaryRoot, includingPropertiesForKeys: nil) {
            for entry in tempEntries {
                let name = entry.lastPathComponent
                if name.hasPrefix("aether-") || name.hasPrefix("parked-") {
                    try? fm.removeItem(at: entry)
                }
            }
        }

        if let cachesRoot {
            trimDirectoryToSizeLimit(
                at: cachesRoot.appendingPathComponent("AuraDownsampledDiskCache", isDirectory: true),
                maxBytes: 160 * 1024 * 1024
            )
            trimDirectoryToSizeLimit(
                at: cachesRoot.appendingPathComponent("AuraSubtitles", isDirectory: true),
                maxBytes: 48 * 1024 * 1024
            )
        }
    }

    /// Enforces a hard disk budget on a cache directory by evicting least-recently-modified regular files first.
    @discardableResult
    nonisolated static func trimDirectoryToSizeLimit(
        at directory: URL,
        maxBytes: Int64,
        protectedFolderNames: Set<String> = ["SubtitleFonts"]
    ) -> Int64 {
        guard maxBytes > 0, !protectedFolderNames.contains(directory.lastPathComponent) else { return 0 }
        let fm = FileManager()
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDir), isDir.boolValue else { return 0 }

        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        guard let entries = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        var files: [(url: URL, size: Int64, modified: Date)] = []
        var totalSize: Int64 = 0
        for entry in entries {
            guard !protectedFolderNames.contains(entry.lastPathComponent),
                  let values = try? entry.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else {
                continue
            }
            let size = Int64(max(0, values.fileSize ?? 0))
            let modified = values.contentModificationDate ?? .distantPast
            files.append((entry, size, modified))
            totalSize += size
        }

        guard totalSize > maxBytes else { return 0 }
        files.sort { $0.modified < $1.modified }

        var reclaimed: Int64 = 0
        for file in files {
            guard totalSize > maxBytes else { break }
            if (try? fm.removeItem(at: file.url)) != nil {
                totalSize -= file.size
                reclaimed += file.size
            }
        }
        return reclaimed
    }

    func refreshCacheSize() async {
        guard !isCalculating else { return }
        isCalculating = true
        defer { isCalculating = false }

        let directories = activeCacheDirectories()
        let urlCacheBytes = Int64(max(0, URLCache.shared.currentDiskUsage))

        let measuredBytes = await AuraBackgroundWork.runNonThrowing(priority: .utility) {
            Self.totalCacheSizeBytes(directories: directories, additionalBytes: urlCacheBytes)
        }

        totalBytes = measuredBytes
        formattedSize = Self.formatByteCount(measuredBytes)
    }

    func clearAllCaches() async {
        guard !isClearing else { return }
        isClearing = true
        statusMessage = nil

        URLCache.shared.removeAllCachedResponses()
        AuraImageCache.shared.clearAllCaches()
        MDBListService.shared.clearMemoryCache()
        OMDbSeasonRatingsService.shared.clearMemoryCache()
        #if canImport(AetherEngine)
        AetherEngine.discardRetainedSessionCache()
        #endif

        let directories = activeCacheDirectories()
        await AuraBackgroundWork.runNonThrowing(priority: .userInitiated) {
            Self.clearDirectoriesContents(directories, protectedFolderNames: Self.protectedDirectoryNames)
        }

        isClearing = false
        await refreshCacheSize()
        statusMessage = "Cache cleared (\(formattedSize) remaining)"
    }

    func clearStatusMessage() {
        statusMessage = nil
    }

    private func activeCacheDirectories() -> [URL] {
        var dirs: [URL] = []
        let fm = FileManager.default
        if let cachesRoot = fm.urls(for: .cachesDirectory, in: .userDomainMask).first {
            dirs.append(cachesRoot.appendingPathComponent("AuraSubtitles", isDirectory: true))
            dirs.append(cachesRoot.appendingPathComponent("AuraMDBList", isDirectory: true))
            dirs.append(cachesRoot.appendingPathComponent("AuraOMDbSeasons", isDirectory: true))
            dirs.append(cachesRoot.appendingPathComponent(Self.streamCacheFolderName, isDirectory: true))
        }
        dirs.append(contentsOf: AuraImageCache.shared.diskCacheDirectories)
        dirs.append(fm.temporaryDirectory)
        return Self.deduplicatedDirectories(dirs)
    }

    // MARK: - Pure Nonisolated File Helpers (Swift 6 Safe & Unit Testable)

    nonisolated static func deduplicatedDirectories(_ directories: [URL]) -> [URL] {
        let sorted = directories.sorted { lhs, rhs in
            lhs.resolvingSymlinksInPath().standardizedFileURL.path.count
                < rhs.resolvingSymlinksInPath().standardizedFileURL.path.count
        }
        var acceptedPaths: [String] = []
        var unique: [URL] = []
        for dir in sorted {
            let path = dir.resolvingSymlinksInPath().standardizedFileURL.path
            let isCoveredByExisting = acceptedPaths.contains { existing in
                if path == existing { return true }
                let prefix = existing.hasSuffix("/") ? existing : existing + "/"
                return path.hasPrefix(prefix)
            }
            if !isCoveredByExisting {
                acceptedPaths.append(path)
                unique.append(dir)
            }
        }
        return unique
    }

    nonisolated static func directorySizeBytes(
        at directory: URL,
        protectedFolderNames: Set<String> = ["SubtitleFonts"]
    ) -> Int64 {
        guard !protectedFolderNames.contains(directory.lastPathComponent) else {
            return 0
        }
        let fm = FileManager()
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDir), isDir.boolValue else {
            return 0
        }

        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return 0
        }

        var total: Int64 = 0
        while let fileURL = enumerator.nextObject() as? URL {
            let values = try? fileURL.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true, protectedFolderNames.contains(fileURL.lastPathComponent) {
                enumerator.skipDescendants()
                continue
            }
            guard values?.isRegularFile == true else { continue }
            if let size = values?.fileSize {
                total += Int64(max(0, size))
            } else if let allocated = values?.totalFileAllocatedSize {
                total += Int64(max(0, allocated))
            }
        }
        return total
    }

    nonisolated static func totalCacheSizeBytes(
        directories: [URL],
        additionalBytes: Int64 = 0,
        protectedFolderNames: Set<String> = ["SubtitleFonts"]
    ) -> Int64 {
        let uniqueDirs = deduplicatedDirectories(directories)
        let filesTotal = uniqueDirs.reduce(Int64(0)) { partial, dir in
            partial + directorySizeBytes(at: dir, protectedFolderNames: protectedFolderNames)
        }
        return max(0, filesTotal) + max(0, additionalBytes)
    }

    nonisolated static func clearDirectoriesContents(
        _ directories: [URL],
        protectedFolderNames: Set<String> = ["SubtitleFonts"]
    ) {
        let fm = FileManager()
        for dir in deduplicatedDirectories(directories) {
            guard !protectedFolderNames.contains(dir.lastPathComponent) else {
                continue
            }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            guard let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
                continue
            }
            for child in children {
                let name = child.lastPathComponent
                if protectedFolderNames.contains(name) {
                    continue
                }
                try? fm.removeItem(at: child)
            }
        }
    }

    nonisolated static func formatByteCount(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 MB" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = bytes >= 1024 * 1024 ? [.useMB, .useGB] : [.useKB]
        return formatter.string(fromByteCount: bytes)
    }
}
