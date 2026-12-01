import Foundation

// MARK: - Instant Launch Home Snapshot Cache (Library/Caches/AuraHomeSnapshot.json)

struct AuraHomeSnapshot: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let savedAt: Date
    let spotlightItems: [TMDBMovie]
    let spotlightLogos: [Int: String]
    let spotlightRuntimes: [Int: Int]
    let spotlightCertifications: [Int: String]
    let spotlightRatings: [Int: Double]
    let rowLogos: [String: String]
    let trendingMovies: [TMDBMovie]
    let trendingSeries: [TMDBSeries]
    let addonCatalogs: [LoadedAddonCatalog]

    init(
        schemaVersion: Int = Self.currentSchemaVersion,
        savedAt: Date = Date(),
        spotlightItems: [TMDBMovie],
        spotlightLogos: [Int: String],
        spotlightRuntimes: [Int: Int],
        spotlightCertifications: [Int: String],
        spotlightRatings: [Int: Double],
        rowLogos: [String: String],
        trendingMovies: [TMDBMovie],
        trendingSeries: [TMDBSeries],
        addonCatalogs: [LoadedAddonCatalog]
    ) {
        self.schemaVersion = schemaVersion
        self.savedAt = savedAt
        self.spotlightItems = spotlightItems
        self.spotlightLogos = spotlightLogos
        self.spotlightRuntimes = spotlightRuntimes
        self.spotlightCertifications = spotlightCertifications
        self.spotlightRatings = spotlightRatings
        self.rowLogos = rowLogos
        self.trendingMovies = trendingMovies
        self.trendingSeries = trendingSeries
        self.addonCatalogs = addonCatalogs
    }
}

enum AuraHomeSnapshotStore {
    private static let fileName = "AuraHomeSnapshot.json"

    static func defaultFileURL(cachesDirectory: URL? = nil) -> URL? {
        let base = cachesDirectory
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        return base?.appendingPathComponent(fileName, isDirectory: false)
    }

    static func load(cachesDirectory: URL? = nil) -> AuraHomeSnapshot? {
        guard let url = defaultFileURL(cachesDirectory: cachesDirectory),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(AuraHomeSnapshot.self, from: data),
              decoded.schemaVersion == AuraHomeSnapshot.currentSchemaVersion else {
            return nil
        }
        return decoded
    }

    static func save(_ snapshot: AuraHomeSnapshot, cachesDirectory: URL? = nil) {
        guard let url = defaultFileURL(cachesDirectory: cachesDirectory) else { return }
        do {
            let parent = url.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: parent.path) {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            let encoder = JSONEncoder()
            let data = try encoder.encode(snapshot)
            try data.write(to: url, options: .atomic)
        } catch {
            // Non-fatal cache write failure
        }
    }
}
