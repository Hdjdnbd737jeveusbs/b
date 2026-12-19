import Foundation
import os

// MARK: - Typed Media Rating Scale (Letterboxd /5 vs IMDb & TMDB /10)

enum AuraRatingScale: Int, Codable, Equatable, Hashable, Sendable {
    case five = 5
    case ten = 10
}

struct AuraResolvedRating: Codable, Equatable, Hashable, Sendable {
    let value: Double
    let scale: AuraRatingScale

    var formattedScore: String {
        switch scale {
        case .five:
            return "\(String(format: "%.1f", value))/5"
        case .ten:
            return String(format: "%.1f", value)
        }
    }

    var accessibleScore: String {
        "★ \(formattedScore)"
    }
}

// MARK: - MDBList Ratings Model

struct MDBListRatingsSummary: Codable, Equatable, Sendable {
    let imdb: Double?
    let rottenTomatoes: Int?
    let metacritic: Int?
    let letterboxd: Double?

    var isEmpty: Bool {
        imdb == nil && rottenTomatoes == nil && metacritic == nil && letterboxd == nil
    }
}

private struct CachedMDBListRecord: Codable, Sendable {
    let timestamp: Date
    let summary: MDBListRatingsSummary
}

// MARK: - MDBList Service (With In-Memory & Disk Cache, Coalescing & 429 Backoff)

final class MDBListService: Sendable {
    static let shared = MDBListService()

    private struct State: Sendable {
        var apiKey: String = ""
        var memoryCache: [String: CachedMDBListRecord] = [:]
        var rateLimitedUntil: Date? = nil
        var inFlightTasks: [String: Task<MDBListRatingsSummary?, Never>] = [:]
    }

    var apiKey: String {
        get { state.withLock { $0.apiKey } }
        set { state.withLock { $0.apiKey = newValue } }
    }

    private let session: URLSession
    private let cacheDirectory: URL
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let cacheTTL: TimeInterval = 24 * 60 * 60
    private let rateLimitBackoff: TimeInterval = 15 * 60

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        self.session = URLSession(configuration: config)

        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheDirectory = caches.appendingPathComponent("AuraMDBList", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    /// Synchronous non-blocking lookup for Movie cards/shelves: prefers cached Letterboxd (`/5`)
    /// when already loaded in memory, otherwise falls back cleanly to IMDb/TMDB (`/10`).
    nonisolated func cachedMovieRating(tmdbId: Int, fallbackVoteAverage: Double?) -> AuraResolvedRating? {
        let key = "movie_\(tmdbId)"
        let cached: MDBListRatingsSummary? = state.withLock { st in
            guard let record = st.memoryCache[key], Date().timeIntervalSince(record.timestamp) < cacheTTL else {
                return nil
            }
            return record.summary
        }
        if let lb = cached?.letterboxd, lb > 0 {
            return AuraResolvedRating(value: lb, scale: .five)
        }
        if let imdb = cached?.imdb, imdb > 0 {
            return AuraResolvedRating(value: imdb, scale: .ten)
        }
        if let fallbackVoteAverage, fallbackVoteAverage > 0 {
            return AuraResolvedRating(value: fallbackVoteAverage, scale: .ten)
        }
        return nil
    }

    func fetchRatings(tmdbId: Int, mediaType: String) async -> MDBListRatingsSummary? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }

        let typeSlug = (mediaType == "series" || mediaType == "tv") ? "show" : "movie"
        let cacheKey = "\(typeSlug)_\(tmdbId)"

        if let cached = readCachedSummary(for: cacheKey) {
            return cached.isEmpty ? nil : cached
        }

        let isRateLimited: Bool = state.withLock { st in
            guard let until = st.rateLimitedUntil else { return false }
            if Date() < until { return true }
            st.rateLimitedUntil = nil
            return false
        }
        guard !isRateLimited else { return nil }

        if let existingTask = state.withLock({ $0.inFlightTasks[cacheKey] }) {
            return await existingTask.value
        }

        let task = Task<MDBListRatingsSummary?, Never> { [self] in
            defer {
                state.withLock { _ = $0.inFlightTasks.removeValue(forKey: cacheKey) }
            }

            guard !Task.isCancelled,
                  let encodedKey = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let url = URL(string: "https://api.mdblist.com/tmdb/\(typeSlug)/\(tmdbId)?apikey=\(encodedKey)") else {
                return nil
            }

            do {
                let (data, response) = try await session.data(from: url)
                guard !Task.isCancelled, let http = response as? HTTPURLResponse else {
                    return nil
                }
                if http.statusCode == 429 {
                    state.withLock { $0.rateLimitedUntil = Date().addingTimeInterval(rateLimitBackoff) }
                    return nil
                }
                guard (200...299).contains(http.statusCode) else {
                    return nil
                }

                if let summary = Self.parseRatings(from: data) {
                    writeCachedSummary(summary, for: cacheKey)
                    return summary.isEmpty ? nil : summary
                }
            } catch {
                // Gracefully omit ratings when offline, cancelled, or API fails
            }

            return nil
        }

        state.withLock { $0.inFlightTasks[cacheKey] = task }
        return await task.value
    }

    // MARK: - Response Parsing & Scale Normalization

    /// Normalizes a raw MDBList Letterboxd payload (`value` and/or `score`) strictly onto `0.0...5.0`.
    /// Handles native 0–5 values (`4.2`), 0–10 values (`8.4` → `4.2`), and 0–100 percentages (`84` → `4.2`).
    nonisolated static func normalizeLetterboxdScore(value: Double?, score: Double?) -> Double? {
        if let v = value, v.isFinite, v > 0 {
            if v <= 5.0 {
                return min(5.0, (v * 10.0).rounded() / 10.0)
            } else if v <= 10.0 {
                return min(5.0, ((v / 2.0) * 10.0).rounded() / 10.0)
            } else if v <= 100.0 {
                return min(5.0, ((v / 20.0) * 10.0).rounded() / 10.0)
            }
        }
        if let s = score, s.isFinite, s > 0 {
            if s <= 5.0 {
                return min(5.0, (s * 10.0).rounded() / 10.0)
            } else if s <= 100.0 {
                return min(5.0, ((s / 20.0) * 10.0).rounded() / 10.0)
            }
        }
        return nil
    }

    nonisolated static func parseRatings(from data: Data) -> MDBListRatingsSummary? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        guard let ratings = root["ratings"] as? [[String: Any]] else {
            return MDBListRatingsSummary(imdb: nil, rottenTomatoes: nil, metacritic: nil, letterboxd: nil)
        }

        var imdb: Double?
        var rottenTomatoes: Int?
        var metacritic: Int?
        var letterboxd: Double?

        for entry in ratings {
            let source = (entry["source"] as? String ?? "").lowercased()
            let val = numericDouble(entry["value"])
            let score = numericDouble(entry["score"])

            switch source {
            case "imdb":
                if let v = val, v.isFinite, v > 0, v <= 10.0 {
                    imdb = (v * 10.0).rounded() / 10.0
                } else if let s = score, s.isFinite, s > 0, s <= 100.0 {
                    imdb = ((s / 10.0) * 10.0).rounded() / 10.0
                }
            case "tomatoes", "rotten_tomatoes":
                let resolved = Int((val ?? score ?? 0).rounded())
                if resolved > 0 {
                    rottenTomatoes = resolved
                }
            case "metacritic":
                let resolved = Int((val ?? score ?? 0).rounded())
                if resolved > 0 {
                    metacritic = resolved
                }
            case "letterboxd":
                letterboxd = normalizeLetterboxdScore(value: val, score: score)
            default:
                break
            }
        }

        return MDBListRatingsSummary(
            imdb: imdb,
            rottenTomatoes: rottenTomatoes,
            metacritic: metacritic,
            letterboxd: letterboxd
        )
    }

    private nonisolated static func numericDouble(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        if let s = any as? String { return Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }

    // MARK: - Local Caching

    private func memoryCachedRecord(for key: String) -> CachedMDBListRecord? {
        state.withLock { $0.memoryCache[key] }
    }

    private func storeMemoryCachedRecord(_ record: CachedMDBListRecord, for key: String) {
        state.withLock { $0.memoryCache[key] = record }
    }

    private func readCachedSummary(for key: String) -> MDBListRatingsSummary? {
        let now = Date()

        if let inMem = memoryCachedRecord(for: key), now.timeIntervalSince(inMem.timestamp) < cacheTTL {
            return inMem.summary
        }

        let fileURL = cacheDirectory.appendingPathComponent("\(key).json")
        guard let data = try? Data(contentsOf: fileURL),
              let record = try? JSONDecoder().decode(CachedMDBListRecord.self, from: data),
              now.timeIntervalSince(record.timestamp) < cacheTTL else {
            return nil
        }

        storeMemoryCachedRecord(record, for: key)
        return record.summary
    }

    private func writeCachedSummary(_ summary: MDBListRatingsSummary, for key: String) {
        let record = CachedMDBListRecord(timestamp: Date(), summary: summary)
        storeMemoryCachedRecord(record, for: key)

        let fileURL = cacheDirectory.appendingPathComponent("\(key).json")
        if let data = try? JSONEncoder().encode(record) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func clearMemoryCache() {
        state.withLock {
            $0.memoryCache.removeAll()
            $0.rateLimitedUntil = nil
        }
    }
}

// MARK: - OMDb Season IMDb Episode Ratings Service (1 Request Per Season + 7-Day Cache)

private struct CachedOMDbSeasonRecord: Codable, Sendable {
    let timestamp: Date
    let ratingsByEpisode: [Int: Double]
}

final class OMDbSeasonRatingsService: Sendable {
    static let shared = OMDbSeasonRatingsService()

    private struct State: Sendable {
        var apiKey: String = ""
        var memoryCache: [String: CachedOMDbSeasonRecord] = [:]
        var rateLimitedUntil: Date? = nil
        var inFlightTasks: [String: Task<[Int: Double], Never>] = [:]
    }

    var apiKey: String {
        get { state.withLock { $0.apiKey } }
        set { state.withLock { $0.apiKey = newValue } }
    }

    private let cacheDirectory: URL
    private let cacheTTL: TimeInterval
    private let rateLimitBackoff: TimeInterval = 15 * 60
    private let fetchData: @Sendable (URL) async throws -> (Data, Int)
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(
        cacheDirectory: URL? = nil,
        cacheTTL: TimeInterval = 7 * 24 * 60 * 60,
        fetchData: (@Sendable (URL) async throws -> (Data, Int))? = nil
    ) {
        let resolvedDir: URL
        if let cacheDirectory {
            resolvedDir = cacheDirectory
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            resolvedDir = caches.appendingPathComponent("AuraOMDbSeasons", isDirectory: true)
        }
        self.cacheDirectory = resolvedDir
        self.cacheTTL = cacheTTL
        try? FileManager.default.createDirectory(at: resolvedDir, withIntermediateDirectories: true)

        if let fetchData {
            self.fetchData = fetchData
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 12
            config.timeoutIntervalForResource = 18
            let session = URLSession(configuration: config)
            self.fetchData = { url in
                let (data, response) = try await session.data(from: url)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                return (data, code)
            }
        }
    }

    /// Fetches IMDb ratings for EVERY episode in a season via ONE OMDb Season API request,
    /// backed by a 7-day in-memory + disk cache and in-flight request coalescing.
    func fetchSeasonRatings(imdbId: String, seasonNumber: Int, now: Date = Date()) async -> [Int: Double] {
        let cleanImdb = imdbId.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanImdb.isEmpty, seasonNumber > 0, !key.isEmpty else { return [:] }

        let cacheKey = Self.makeCacheKey(imdbId: cleanImdb, seasonNumber: seasonNumber)
        if let cached = readCachedSeason(for: cacheKey, now: now) {
            return cached
        }

        let isRateLimited: Bool = state.withLock { st in
            guard let until = st.rateLimitedUntil else { return false }
            if now < until { return true }
            st.rateLimitedUntil = nil
            return false
        }
        guard !isRateLimited else { return [:] }

        if let existingTask = state.withLock({ $0.inFlightTasks[cacheKey] }) {
            return await existingTask.value
        }

        let task = Task<[Int: Double], Never> { [self] in
            defer {
                state.withLock { _ = $0.inFlightTasks.removeValue(forKey: cacheKey) }
            }

            guard !Task.isCancelled,
                  let encodedImdb = cleanImdb.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let encodedKey = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let url = URL(string: "https://www.omdbapi.com/?i=\(encodedImdb)&Season=\(seasonNumber)&apikey=\(encodedKey)") else {
                return [:]
            }

            do {
                let (data, statusCode) = try await fetchData(url)
                guard !Task.isCancelled else { return [:] }
                if statusCode == 429 {
                    state.withLock { $0.rateLimitedUntil = now.addingTimeInterval(rateLimitBackoff) }
                    return [:]
                }
                guard (200...299).contains(statusCode) else { return [:] }

                if let parsed = Self.parseSeasonRatings(from: data) {
                    writeCachedSeason(parsed, for: cacheKey, now: now)
                    return parsed
                }
            } catch {
                // Gracefully omit episode IMDb ratings when offline or unavailable
            }

            return [:]
        }

        state.withLock { $0.inFlightTasks[cacheKey] = task }
        return await task.value
    }

    nonisolated static func makeCacheKey(imdbId: String, seasonNumber: Int) -> String {
        let sanitized = imdbId.replacingOccurrences(of: "/", with: "_")
        return "\(sanitized)_s\(seasonNumber)"
    }

    /// Parses OMDb Season JSON (`{ "Response": "True", "Episodes": [{ "Episode": "1", "imdbRating": "9.1" }] }`).
    /// Filters out `"N/A"`, invalid, or out-of-range ratings cleanly without failing the season.
    nonisolated static func parseSeasonRatings(from data: Data) -> [Int: Double]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let responseFlag = root["Response"] as? String,
           responseFlag.caseInsensitiveCompare("False") == .orderedSame {
            return nil
        }
        guard let episodes = root["Episodes"] as? [[String: Any]] else {
            return [:]
        }

        var result: [Int: Double] = [:]
        result.reserveCapacity(episodes.count)

        for ep in episodes {
            let epNum: Int? = {
                if let i = ep["Episode"] as? Int { return i }
                if let s = ep["Episode"] as? String {
                    return Int(s.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                return nil
            }()
            guard let epNum, epNum > 0 else { continue }

            let rawRating = (ep["imdbRating"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawRating.isEmpty,
                  rawRating.caseInsensitiveCompare("N/A") != .orderedSame,
                  let score = Double(rawRating),
                  score.isFinite,
                  score > 0,
                  score <= 10.0 else {
                continue
            }
            result[epNum] = (score * 10.0).rounded() / 10.0
        }
        return result
    }

    private func readCachedSeason(for key: String, now: Date) -> [Int: Double]? {
        if let inMem = state.withLock({ $0.memoryCache[key] }),
           now.timeIntervalSince(inMem.timestamp) < cacheTTL {
            return inMem.ratingsByEpisode
        }

        let fileURL = cacheDirectory.appendingPathComponent("\(key).json")
        guard let data = try? Data(contentsOf: fileURL),
              let record = try? JSONDecoder().decode(CachedOMDbSeasonRecord.self, from: data),
              now.timeIntervalSince(record.timestamp) < cacheTTL else {
            return nil
        }

        state.withLock { $0.memoryCache[key] = record }
        return record.ratingsByEpisode
    }

    private func writeCachedSeason(_ ratings: [Int: Double], for key: String, now: Date) {
        let record = CachedOMDbSeasonRecord(timestamp: now, ratingsByEpisode: ratings)
        state.withLock { $0.memoryCache[key] = record }

        let fileURL = cacheDirectory.appendingPathComponent("\(key).json")
        if let data = try? JSONEncoder().encode(record) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func clearMemoryCache() {
        state.withLock {
            $0.memoryCache.removeAll()
            $0.rateLimitedUntil = nil
        }
    }
}
