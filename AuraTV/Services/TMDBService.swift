import Foundation
import os
#if canImport(UIKit)
import UIKit
#endif
import CoreGraphics

// MARK: - Errors

enum TMDBError: LocalizedError, Sendable {
    case missingAPIKey
    case invalidURL
    case httpError(statusCode: Int)
    case decodingError(Error)
    case networkError(Error)
    case noData

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "TMDB API key is not configured. Please set it in Settings."
        case .invalidURL:
            return "Invalid request URL."
        case .httpError(let code):
            return "Server returned HTTP \(code)."
        case .decodingError(let error):
            return "Failed to decode response: \(error.localizedDescription)"
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        case .noData:
            return "No data received from server."
        }
    }
}

// MARK: - TMDBService

final class TMDBService: Sendable {

    // MARK: Singleton

    static let shared = TMDBService()

    // MARK: Configuration

    private let baseURL = "https://api.themoviedb.org/3/"
    private let imageBaseURL = "https://image.tmdb.org/t/p/"

    private struct State: Sendable {
        var apiKey: String = ""
        var logoCache: [String: String] = [:]
        var noLogoKeys: Set<String> = []
        var inFlightLogoTasks: [String: Task<String?, Never>] = [:]
    }

    private static let maxLogoCacheEntries: Int = 600

    /// The user-configured TMDB v3 API key loaded from Keychain via Settings.
    /// Requests fail gracefully with `TMDBError.missingAPIKey` until configured.
    var apiKey: String {
        get { state.withLock { $0.apiKey } }
        set { state.withLock { $0.apiKey = newValue.trimmingCharacters(in: .whitespacesAndNewlines) } }
    }

    // MARK: Private

    private static let logger = Logger(subsystem: "com.auratv.AuraTV", category: "TMDB")
    private let session: URLSession
    private let state = OSAllocatedUnfairLock(initialState: State())

    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        self.session = URLSession(configuration: configuration)
    }

    // MARK: - Image Helper

    /// Build a full TMDB image URL.
    /// - Parameters:
    ///   - path: The path returned by the API (e.g. "/abc123.jpg").
    ///   - size: One of the documented size strings such as "w500" or "original".
    /// - Returns: A complete URL, or `nil` when `path` is nil or empty.
    func imageURL(path: String?, size: String = "w500") -> URL? {
        guard let path, !path.isEmpty else { return nil }
        if path.hasPrefix("http://") || path.hasPrefix("https://") {
            return URL(string: path)
        }
        return URL(string: "\(imageBaseURL)\(size)\(path)")
    }

    // MARK: - Movies

    func fetchTrendingMovies(page: Int = 1) async throws -> TMDBResponse<TMDBMovie> {
        try await request(endpoint: "trending/movie/day", queryItems: [.init(name: "page", value: "\(page)")])
    }

    func fetchPopularMovies(page: Int = 1) async throws -> TMDBResponse<TMDBMovie> {
        try await request(endpoint: "movie/popular", queryItems: [.init(name: "page", value: "\(page)")])
    }

    func fetchTopRatedMovies(page: Int = 1) async throws -> TMDBResponse<TMDBMovie> {
        try await request(endpoint: "movie/top_rated", queryItems: [.init(name: "page", value: "\(page)")])
    }

    func fetchNowPlayingMovies(page: Int = 1) async throws -> TMDBResponse<TMDBMovie> {
        try await request(endpoint: "movie/now_playing", queryItems: [.init(name: "page", value: "\(page)")])
    }

    func fetchUpcomingMovies(page: Int = 1) async throws -> TMDBResponse<TMDBMovie> {
        try await request(endpoint: "movie/upcoming", queryItems: [.init(name: "page", value: "\(page)")])
    }

    func fetchMovieDetails(id: Int) async throws -> TMDBMovieDetail {
        try await request(
            endpoint: "movie/\(id)",
            queryItems: [.init(name: "append_to_response", value: "credits,release_dates")]
        )
    }

    func fetchMovieCredits(id: Int) async throws -> TMDBCredits {
        try await request(endpoint: "movie/\(id)/credits")
    }

    func fetchCollection(id: Int) async throws -> TMDBCollectionDetail {
        try await request(endpoint: "collection/\(id)")
    }

    func fetchSimilarMovies(id: Int) async throws -> [TMDBMovie] {
        do {
            let recs: TMDBResponse<TMDBMovie> = try await request(
                endpoint: "movie/\(id)/recommendations",
                queryItems: [.init(name: "page", value: "1")]
            )
            let primary = Self.filterRecommendedMovies(recs.results, excludingMovieId: id, limit: 10)
            if primary.count >= 5 {
                return primary
            }
            let fallback: TMDBResponse<TMDBMovie>? = try? await request(
                endpoint: "movie/\(id)/similar",
                queryItems: [.init(name: "page", value: "1")]
            )
            return Self.filterRecommendedMovies(
                primary + (fallback?.results ?? []),
                excludingMovieId: id,
                limit: 10
            )
        } catch TMDBError.missingAPIKey {
            throw TMDBError.missingAPIKey
        } catch {
            let fallback: TMDBResponse<TMDBMovie> = try await request(
                endpoint: "movie/\(id)/similar",
                queryItems: [.init(name: "page", value: "1")]
            )
            return Self.filterRecommendedMovies(fallback.results, excludingMovieId: id, limit: 10)
        }
    }

    /// Exclude collection siblings before applying the shelf limit. If the
    /// primary feed was mostly sequels, fill from real related titles.
    func supplementMovieRecommendations(
        id: Int, known: [TMDBMovie], collectionIDs: Set<Int>
    ) async -> [TMDBMovie] {
        let visible = Self.filterRecommendedMovies(known, excludingMovieId: id, excludingCollectionIDs: collectionIDs)
        guard visible.count < 5, visible.count < known.count, !Task.isCancelled else { return visible }
        let related: TMDBResponse<TMDBMovie>? = try? await request(
            endpoint: "movie/\(id)/similar",
            queryItems: [.init(name: "page", value: "1")]
        )
        return Self.filterRecommendedMovies(
            visible + (related?.results ?? []), excludingMovieId: id, excludingCollectionIDs: collectionIDs
        )
    }

    nonisolated static func filterRecommendedMovies(
        _ candidates: [TMDBMovie],
        excludingMovieId: Int,
        excludingCollectionIDs: Set<Int> = [],
        limit: Int = 10
    ) -> [TMDBMovie] {
        guard limit > 0 else { return [] }
        var seen = excludingCollectionIDs
        seen.insert(excludingMovieId)
        var result: [TMDBMovie] = []
        result.reserveCapacity(min(limit, candidates.count))
        for movie in candidates {
            let hasArtwork = (movie.backdropPath?.isEmpty == false) || (movie.posterPath?.isEmpty == false)
            guard hasArtwork, !movie.title.isEmpty, seen.insert(movie.id).inserted else { continue }
            result.append(movie)
            if result.count >= limit { break }
        }
        return result
    }

    // MARK: - Series

    func fetchTrendingSeries(page: Int = 1) async throws -> TMDBResponse<TMDBSeries> {
        try await request(endpoint: "trending/tv/day", queryItems: [.init(name: "page", value: "\(page)")])
    }

    func fetchPopularSeries(page: Int = 1) async throws -> TMDBResponse<TMDBSeries> {
        try await request(endpoint: "tv/popular", queryItems: [.init(name: "page", value: "\(page)")])
    }

    func fetchTopRatedSeries(page: Int = 1) async throws -> TMDBResponse<TMDBSeries> {
        try await request(endpoint: "tv/top_rated", queryItems: [.init(name: "page", value: "\(page)")])
    }

    func fetchAiringTodaySeries(page: Int = 1) async throws -> TMDBResponse<TMDBSeries> {
        try await request(endpoint: "tv/airing_today", queryItems: [.init(name: "page", value: "\(page)")])
    }

    func fetchOnTheAirSeries(page: Int = 1) async throws -> TMDBResponse<TMDBSeries> {
        try await request(endpoint: "tv/on_the_air", queryItems: [.init(name: "page", value: "\(page)")])
    }

    func fetchSeriesDetails(id: Int) async throws -> TMDBSeriesDetail {
        try await request(
            endpoint: "tv/\(id)",
            queryItems: [.init(name: "append_to_response", value: "credits,content_ratings")]
        )
    }

    func fetchSimilarSeries(id: Int) async throws -> [TMDBSeries] {
        do {
            let recs: TMDBResponse<TMDBSeries> = try await request(
                endpoint: "tv/\(id)/recommendations",
                queryItems: [.init(name: "page", value: "1")]
            )
            let primary = Self.filterRecommendedSeries(recs.results, excludingSeriesId: id, limit: 10)
            if primary.count >= 5 {
                return primary
            }
            let fallback: TMDBResponse<TMDBSeries>? = try? await request(
                endpoint: "tv/\(id)/similar",
                queryItems: [.init(name: "page", value: "1")]
            )
            return Self.filterRecommendedSeries(
                primary + (fallback?.results ?? []),
                excludingSeriesId: id,
                limit: 10
            )
        } catch TMDBError.missingAPIKey {
            throw TMDBError.missingAPIKey
        } catch {
            let fallback: TMDBResponse<TMDBSeries> = try await request(
                endpoint: "tv/\(id)/similar",
                queryItems: [.init(name: "page", value: "1")]
            )
            return Self.filterRecommendedSeries(fallback.results, excludingSeriesId: id, limit: 10)
        }
    }

    nonisolated static func filterRecommendedSeries(
        _ candidates: [TMDBSeries],
        excludingSeriesId: Int,
        limit: Int = 10
    ) -> [TMDBSeries] {
        var seen = Set<Int>([excludingSeriesId])
        var result: [TMDBSeries] = []
        result.reserveCapacity(min(limit, candidates.count))
        for series in candidates {
            let hasArtwork = (series.backdropPath?.isEmpty == false) || (series.posterPath?.isEmpty == false)
            guard hasArtwork, !series.name.isEmpty, seen.insert(series.id).inserted else { continue }
            result.append(series)
            if result.count >= limit { break }
        }
        return result
    }

    func fetchSeasonDetails(seriesId: Int, seasonNumber: Int) async throws -> TMDBSeasonDetail {
        try await request(endpoint: "tv/\(seriesId)/season/\(seasonNumber)")
    }

    // MARK: - External IDs

    func fetchMovieExternalIds(id: Int) async throws -> TMDBExternalIds {
        try await request(endpoint: "movie/\(id)/external_ids")
    }

    func fetchSeriesExternalIds(id: Int) async throws -> TMDBExternalIds {
        try await request(endpoint: "tv/\(id)/external_ids")
    }

    // MARK: - Videos / Trailers

    func fetchVideos(mediaType: String, id: Int) async throws -> TMDBVideosResponse {
        let normalizedType = mediaType == "series" ? "tv" : mediaType
        return try await request(endpoint: "\(normalizedType)/\(id)/videos")
    }

    // MARK: - Images & Title Logos

    /// Fetch available logos, backdrops, and posters for a movie or TV series.
    func fetchImages(mediaType: String, id: Int) async throws -> TMDBImagesResponse {
        let normalizedType = mediaType == "series" ? "tv" : mediaType
        return try await request(
            endpoint: "\(normalizedType)/\(id)/images",
            queryItems: [.init(name: "include_image_language", value: "en,null")]
        )
    }

    /// Fetch full multi-language artwork sets (posters, backdrops, logos) for ChangeArtworkView.
    func fetchAllArtwork(mediaType: String, id: Int) async throws -> TMDBImagesResponse {
        let normalizedType = mediaType == "series" ? "tv" : mediaType
        return try await request(
            endpoint: "\(normalizedType)/\(id)/images",
            queryItems: [.init(name: "include_image_language", value: "en,ar,null")]
        )
    }

    private func readCachedLogo(for key: String) -> (found: Bool, path: String?) {
        state.withLock { state in
            if let cached = state.logoCache[key] {
                return (true, cached)
            }
            if state.noLogoKeys.contains(key) {
                return (true, nil)
            }
            return (false, nil)
        }
    }

    private func writeCachedLogo(_ path: String?, for key: String) {
        state.withLock { state in
            if state.logoCache.count >= Self.maxLogoCacheEntries {
                state.logoCache.removeAll(keepingCapacity: true)
            }
            if state.noLogoKeys.count >= Self.maxLogoCacheEntries {
                state.noLogoKeys.removeAll(keepingCapacity: true)
            }
            if let path {
                state.logoCache[key] = path
                state.noLogoKeys.remove(key)
            } else {
                state.noLogoKeys.insert(key)
            }
        }
    }

    func clearLogoCache() {
        let tasksToCancel = state.withLock { state -> [Task<String?, Never>] in
            let tasks = Array(state.inFlightLogoTasks.values)
            state.inFlightLogoTasks.removeAll()
            state.logoCache.removeAll()
            state.noLogoKeys.removeAll()
            return tasks
        }
        for task in tasksToCancel {
            task.cancel()
        }
    }

    /// Returns the best raster (non-SVG) transparent TMDB logo path that is visible on a dark canvas.
    /// Coalesces concurrent lookups for the same media item to prevent duplicate `/images` and `w300` fetches.
    func fetchBestLogoPath(mediaType: String, id: Int) async -> String? {
        let normalizedType = mediaType == "series" ? "tv" : mediaType
        let cacheKey = "\(normalizedType)-\(id)"

        let cached = readCachedLogo(for: cacheKey)
        if cached.found {
            return cached.path
        }

        let coalescedTask: Task<String?, Never> = state.withLock { state in
            if let existing = state.inFlightLogoTasks[cacheKey] {
                return existing
            }
            let task = Task<String?, Never> {
                defer {
                    _ = self.state.withLock { $0.inFlightLogoTasks.removeValue(forKey: cacheKey) }
                }
                do {
                    try Task.checkCancellation()
                    let images = try await self.fetchImages(mediaType: normalizedType, id: id)
                    let candidates = (images.logos ?? []).filter {
                        let lower = $0.filePath.lowercased()
                        return !lower.hasSuffix(".svg")
                    }

                    // Order preferred English landscape logos first, then neutral raster logos
                    var ordered: [TMDBImageAsset] = []
                    ordered.append(contentsOf: candidates.filter { $0.iso6391 == "en" && ($0.aspectRatio ?? 2.0) >= 1.1 })
                    for asset in candidates where !ordered.contains(where: { $0.filePath == asset.filePath }) {
                        ordered.append(asset)
                    }

                    // Pick the first candidate whose opaque pixels aren't dark ink on dark backgrounds.
                    var selectedPath = ordered.first?.filePath
                    for asset in ordered.prefix(5) {
                        if Task.isCancelled { return nil }
                        if let lum = await self.measureLogoLuminance(path: asset.filePath), lum >= 0.35 {
                            selectedPath = asset.filePath
                            break
                        }
                    }

                    guard !Task.isCancelled else { return nil }
                    self.writeCachedLogo(selectedPath, for: cacheKey)
                    return selectedPath
                } catch {
                    return nil
                }
            }
            state.inFlightLogoTasks[cacheKey] = task
            return task
        }

        return await coalescedTask.value
    }

    /// Computes average perceived luminance of non-transparent pixels in a w300 logo preview.
    private func measureLogoLuminance(path: String) async -> Double? {
        guard let url = imageURL(path: path, size: "w300"),
              let (data, _) = try? await session.data(from: url) else {
            return nil
        }
        #if canImport(UIKit)
        return await AuraBackgroundWork.runNonThrowing(priority: .utility) {
            guard !Task.isCancelled, let cgImage = UIImage(data: data)?.cgImage else { return nil }
            let width = min(cgImage.width, 64)
            let height = min(cgImage.height, 32)
            guard width > 0, height > 0 else { return nil }

            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: &pixels,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return nil
            }

            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

            var lumSum: Double = 0
            var opaqueCount: Int = 0
            for i in stride(from: 0, to: pixels.count, by: 4) {
                let alpha = Int(pixels[i + 3])
                guard alpha > 32 else { continue }
                let a = Double(alpha) / 255.0
                let r = min(Double(pixels[i]) / 255.0 / a, 1.0)
                let g = min(Double(pixels[i + 1]) / 255.0 / a, 1.0)
                let b = min(Double(pixels[i + 2]) / 255.0 / a, 1.0)
                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                lumSum += lum
                opaqueCount += 1
            }
            guard opaqueCount > 0 else { return nil }
            return lumSum / Double(opaqueCount)
        }
        #else
        return nil
        #endif
    }

    func findByIMDbId(_ imdbId: String) async throws -> TMDBFindResponse {
        let clean = imdbId.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await request(
            endpoint: "find/\(clean)",
            queryItems: [.init(name: "external_source", value: "imdb_id")]
        )
    }

    // MARK: - Search

    func searchMulti(query: String, page: Int = 1) async throws -> TMDBSearchResponse {
        try await request(
            endpoint: "search/multi",
            queryItems: [
                .init(name: "query", value: query),
                .init(name: "page", value: "\(page)"),
                .init(name: "include_adult", value: "false")
            ]
        )
    }

    func searchCollections(query: String, page: Int = 1) async throws -> TMDBResponse<TMDBCollectionSummary> {
        try await request(
            endpoint: "search/collection",
            queryItems: [
                .init(name: "query", value: query),
                .init(name: "page", value: "\(page)"),
                .init(name: "include_adult", value: "false")
            ]
        )
    }

    func searchCompanies(query: String, page: Int = 1) async throws -> TMDBResponse<TMDBCompany> {
        try await request(
            endpoint: "search/company",
            queryItems: [
                .init(name: "query", value: query),
                .init(name: "page", value: "\(page)")
            ]
        )
    }

    func discoverMovies(companyId: Int, page: Int = 1) async throws -> TMDBResponse<TMDBMovie> {
        try await request(
            endpoint: "discover/movie",
            queryItems: [
                .init(name: "with_companies", value: "\(companyId)"),
                .init(name: "sort_by", value: "popularity.desc"),
                .init(name: "page", value: "\(page)"),
                .init(name: "include_adult", value: "false")
            ]
        )
    }

    func discoverSeries(networkId: Int, page: Int = 1) async throws -> TMDBResponse<TMDBSeries> {
        try await request(
            endpoint: "discover/tv",
            queryItems: [
                .init(name: "with_networks", value: "\(networkId)"),
                .init(name: "sort_by", value: "popularity.desc"),
                .init(name: "page", value: "\(page)"),
                .init(name: "include_adult", value: "false")
            ]
        )
    }

    func discoverSeries(companyId: Int, page: Int = 1) async throws -> TMDBResponse<TMDBSeries> {
        try await request(
            endpoint: "discover/tv",
            queryItems: [
                .init(name: "with_companies", value: "\(companyId)"),
                .init(name: "sort_by", value: "popularity.desc"),
                .init(name: "page", value: "\(page)"),
                .init(name: "include_adult", value: "false")
            ]
        )
    }

    // MARK: - Person / Actor Details & Combined Credits

    func fetchPersonDetails(id: Int) async throws -> TMDBPersonDetail {
        try await request(
            endpoint: "person/\(id)",
            queryItems: [
                .init(name: "append_to_response", value: "combined_credits,images,tagged_images")
            ]
        )
    }

    /// Strips sensitive query credentials (such as `api_key=...`) from error messages before logging.
    nonisolated static func sanitizedErrorDescription(_ error: Error) -> String {
        if let urlError = error as? URLError {
            return "URLError(\(urlError.code.rawValue))"
        }
        return redactSecrets(in: error.localizedDescription)
    }

    nonisolated static func redactSecrets(in text: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: "(?i)(api_key|token|key|secret)=([^&\\s\"']+)",
            options: []
        ) else {
            return text
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "$1=<redacted>")
    }

    // MARK: - Generic Request

    private func request<T: Decodable>(
        endpoint: String,
        queryItems: [URLQueryItem] = []
    ) async throws -> T {
        let snapshotKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !snapshotKey.isEmpty else {
            throw TMDBError.missingAPIKey
        }

        guard var components = URLComponents(string: "\(baseURL)\(endpoint)") else {
            throw TMDBError.invalidURL
        }

        var items = queryItems
        items.append(URLQueryItem(name: "api_key", value: snapshotKey))
        components.queryItems = items

        guard let url = components.url else {
            throw TMDBError.invalidURL
        }

        let data: Data
        let response: URLResponse

        do {
            (data, response) = try await session.data(from: url)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch {
            let safeDetail = Self.sanitizedErrorDescription(error)
            Self.logger.error("Network error for \(endpoint, privacy: .public): \(safeDetail, privacy: .public)")
            throw TMDBError.networkError(error)
        }

        try Task.checkCancellation()

        if let httpResponse = response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            Self.logger.error("HTTP \(httpResponse.statusCode) for \(endpoint, privacy: .public)")
            throw TMDBError.httpError(statusCode: httpResponse.statusCode)
        }

        do {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            return try decoder.decode(T.self, from: data)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let safeDetail = Self.sanitizedErrorDescription(error)
            Self.logger.error("Decoding error for \(endpoint, privacy: .public): \(safeDetail, privacy: .public)")
            throw TMDBError.decodingError(error)
        }
    }
}
