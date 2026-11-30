import Darwin
import Foundation
import Observation
#if canImport(AetherEngine)
import AetherEngine
#endif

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

    private static let protectedDirectoryNames: Set<String> = ["SubtitleFonts"]

    private init() {}

    func refreshCacheSize() async {
        guard !isCalculating else { return }
        isCalculating = true
        defer { isCalculating = false }

        let directories = activeCacheDirectories()
        let urlCacheBytes = Int64(max(0, URLCache.shared.currentDiskUsage))

        let measuredBytes = await Task.detached(priority: .utility) {
            Self.totalCacheSizeBytes(directories: directories, additionalBytes: urlCacheBytes)
        }.value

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
        #if canImport(AetherEngine)
        AetherEngine.discardRetainedSessionCache()
        #endif

        let directories = activeCacheDirectories()
        await Task.detached(priority: .userInitiated) {
            Self.clearDirectoriesContents(directories, protectedFolderNames: Self.protectedDirectoryNames)
        }.value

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
        }
        dirs.append(contentsOf: AuraImageCache.shared.diskCacheDirectories)
        dirs.append(fm.temporaryDirectory)
        return Self.deduplicatedDirectories(dirs)
    }

    // MARK: - Pure Nonisolated File Helpers (Swift 6 Safe & Unit Testable)

    nonisolated static func deduplicatedDirectories(_ directories: [URL]) -> [URL] {
        var seen = Set<String>()
        var unique: [URL] = []
        for dir in directories {
            let standardized = dir.standardizedFileURL.path
            if seen.insert(standardized).inserted {
                unique.append(dir)
            }
        }
        return unique
    }

    nonisolated static func directorySizeBytes(
        at directory: URL,
        protectedFolderNames: Set<String> = ["SubtitleFonts"]
    ) -> Int64 {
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
                if name == "aether-segments" {
                    clearAetherSegmentsDirectory(child, fileManager: fm)
                    continue
                }
                try? fm.removeItem(at: child)
            }
        }
    }

    nonisolated private static func clearAetherSegmentsDirectory(_ root: URL, fileManager: FileManager) {
        guard let sessions = try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else {
            return
        }
        for sessionDir in sessions {
            if isSessionDirectoryLocked(sessionDir) {
                continue
            }
            try? fileManager.removeItem(at: sessionDir)
        }
    }

    nonisolated private static func isSessionDirectoryLocked(_ sessionDir: URL) -> Bool {
        let lockPath = sessionDir.appendingPathComponent("session.lock").path
        let fd = Darwin.open(lockPath, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }
        if Darwin.flock(fd, LOCK_EX | LOCK_NB) == 0 {
            Darwin.flock(fd, LOCK_UN)
            return false
        }
        return true
    }

    nonisolated static func formatByteCount(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 MB" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = bytes >= 1024 * 1024 ? [.useMB, .useGB] : [.useKB]
        return formatter.string(fromByteCount: bytes)
    }
}
