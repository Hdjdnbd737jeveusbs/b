import Foundation
import Observation
import os

// MARK: - AIOStreams Service Errors

enum AIOStreamsError: LocalizedError, Sendable {
    case missingManifestURL
    case invalidURL
    case invalidJSONURL
    case invalidJSONPayload
    case missingIMDbId
    case httpError(statusCode: Int)
    case decodingError(Error)
    case networkError(Error)
    case noStreamsFound

    var errorDescription: String? {
        switch self {
        case .missingManifestURL:
            return "No enabled stream addon URL is configured. Add a .json addon in Settings → Library."
        case .invalidURL:
            return "Invalid addon URL."
        case .invalidJSONURL:
            return AIOStreamsService.invalidJSONURLErrorMessage
        case .invalidJSONPayload:
            return "The fetched response is not valid JSON."
        case .missingIMDbId:
            return "Could not find IMDb ID for this title."
        case .httpError(let code):
            return "Addon server returned HTTP \(code)."
        case .decodingError(let error):
            return "Failed to parse response: \(error.localizedDescription)"
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        case .noStreamsFound:
            return "No streams found for this title."
        }
    }
}

// MARK: - AIOStreams Service

@MainActor
@Observable
final class AIOStreamsService {

    static let shared = AIOStreamsService()
    nonisolated static let invalidJSONURLErrorMessage = "Please enter a valid .json URL"

    nonisolated static let installedAddonsDefaultsKey = "AuraInstalledJSONAddons_v1"
    nonisolated static let managedAddonsFlagKey = "AuraHasManagedJSONAddons_v1"

    var installedAddons: [InstalledJSONAddon] = []
    var addonsRevision: Int = 0

    var manifestURL: String = ""
    var additionalManifestURLs: String = ""

    var combinedManifestInput: String {
        let urls = allManifestURLs
        if !urls.isEmpty {
            return urls.joined(separator: "\n")
        }
        let extra = additionalManifestURLs.trimmingCharacters(in: .whitespacesAndNewlines)
        if extra.isEmpty { return manifestURL }
        if manifestURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return extra }
        return "\(manifestURL)\n\(extra)"
    }

    var allManifestURLs: [String] {
        if UserDefaults.standard.bool(forKey: Self.managedAddonsFlagKey) || !installedAddons.isEmpty {
            return enabledStreamAddons.map(\.url)
        }
        return legacyManifestURLs(primary: manifestURL, additional: additionalManifestURLs)
    }

    var enabledAddons: [InstalledJSONAddon] {
        installedAddons.filter(\.isEnabled)
    }

    var enabledCatalogAddons: [InstalledJSONAddon] {
        enabledAddons.filter { $0.supports(.catalog) }
    }

    var enabledSubtitleAddons: [InstalledJSONAddon] {
        enabledAddons.filter { $0.supports(.subtitles) }
    }

    var enabledStreamAddons: [InstalledJSONAddon] {
        enabledAddons.filter { $0.supports(.stream) || $0.capabilities.isEmpty }
    }

    var enabledMetaAddons: [InstalledJSONAddon] {
        enabledAddons.filter { $0.supports(.meta) }
    }

    private func legacyManifestURLs(primary: String, additional: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        let rawList = ([primary] + additional.components(separatedBy: CharacterSet.newlines.union(CharacterSet(charactersIn: ","))))
        for item in rawList {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    var baseURL: String {
        Self.normalizedBaseURL(from: manifestURL)
    }

    private nonisolated static func normalizedBaseURL(from rawURL: String) -> String {
        var url = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if url.lowercased().hasPrefix("stremio://") {
            url = "https://" + String(url.dropFirst("stremio://".count))
        }
        while url.hasSuffix("/") { url = String(url.dropLast()) }
        if url.lowercased().hasSuffix("/manifest.json") {
            url = String(url.dropLast("/manifest.json".count))
        }
        return url
    }

    nonisolated static func normalizedManifestURL(from rawURL: String) -> String {
        let base = normalizedBaseURL(from: rawURL)
        guard !base.isEmpty else { return "" }
        return "\(base)/manifest.json"
    }

    /// Strict validator: trims whitespace/newlines and ONLY accepts valid http:// or https:// URLs whose path ends with .json.
    nonisolated static func validatedStrictJSONURL(from rawInput: String) -> URL? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        let path = url.path
        let lowerPath = path.lowercased()
        let lastComponent = url.lastPathComponent.lowercased()
        guard lowerPath.hasSuffix(".json"), lastComponent != ".json", lastComponent.count > 5 else {
            return nil
        }
        return url
    }

    /// Builds a Stremio resource endpoint URL while preserving any query parameters on the addon URL.
    nonisolated static func endpointURL(forAddonURL rawAddonURL: String, endpointPath: String) -> URL? {
        let trimmed = rawAddonURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var components = URLComponents(string: trimmed) else {
            return nil
        }
        var basePath = components.path
        while basePath.hasSuffix("/") {
            basePath.removeLast()
        }
        if basePath.lowercased().hasSuffix("/manifest.json") {
            basePath = String(basePath.dropLast("/manifest.json".count))
        }
        let cleanEndpoint = endpointPath.hasPrefix("/") ? String(endpointPath.dropFirst()) : endpointPath
        components.path = "\(basePath)/\(cleanEndpoint)"
        return components.url
    }

    var isLoading: Bool = false
    var streams: [StremioStream] = []
    var error: String?

    private struct PrefetchedStreamsEntry: Sendable {
        let streams: [StremioStream]
        let timestamp: Date
    }

    private struct RuntimeCaches: Sendable {
        var prefetchedStreamsCache: [String: PrefetchedStreamsEntry] = [:]
        var cachedImdbByTmdbKey: [String: String] = [:]
    }

    private let session: URLSession
    private nonisolated let runtimeCacheLock = OSAllocatedUnfairLock(initialState: RuntimeCaches())
    private nonisolated let streamCacheTTL: TimeInterval = 480
    private var activeStreamRequestID: UUID?

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        self.session = URLSession(configuration: config)
        self.installedAddons = Self.loadPersistedAddons()
        syncLegacyStringsFromInstalledAddons()
    }

    // MARK: - Persistence & Migration

    private static func loadPersistedAddons() -> [InstalledJSONAddon] {
        guard let data = UserDefaults.standard.data(forKey: installedAddonsDefaultsKey),
              let decoded = try? JSONDecoder().decode([InstalledJSONAddon].self, from: data) else {
            return []
        }
        return decoded
    }

    private func persistAddons() {
        UserDefaults.standard.set(true, forKey: Self.managedAddonsFlagKey)
        if let data = try? JSONEncoder().encode(installedAddons) {
            UserDefaults.standard.set(data, forKey: Self.installedAddonsDefaultsKey)
        }
        syncLegacyStringsFromInstalledAddons()
        clearAddonRuntimeCaches()
        addonsRevision &+= 1
    }

    private func syncLegacyStringsFromInstalledAddons() {
        let enabledURLs = enabledAddons.map(\.url)
        manifestURL = enabledURLs.first ?? ""
        additionalManifestURLs = enabledURLs.dropFirst().joined(separator: "\n")
    }

    func migrateLegacyManifestsIfNeeded(primary: String, additional: String) {
        self.manifestURL = primary
        self.additionalManifestURLs = additional
        guard !UserDefaults.standard.bool(forKey: Self.managedAddonsFlagKey),
              installedAddons.isEmpty else {
            syncLegacyStringsFromInstalledAddons()
            return
        }

        let legacy = legacyManifestURLs(primary: primary, additional: additional)
        guard !legacy.isEmpty else { return }

        var migrated: [InstalledJSONAddon] = []
        for raw in legacy {
            let normalized = Self.normalizedManifestURL(from: raw)
            guard !normalized.isEmpty,
                  let validURL = Self.validatedStrictJSONURL(from: normalized) else { continue }
            let hostName = validURL.host ?? "Stream Addon"
            migrated.append(
                InstalledJSONAddon(
                    url: validURL.absoluteString,
                    name: hostName,
                    capabilities: [.stream],
                    isEnabled: true
                )
            )
        }
        if !migrated.isEmpty {
            installedAddons = migrated
            persistAddons()
            let urlsToRefresh = migrated.map(\.url)
            Task { [weak self] in
                for urlStr in urlsToRefresh {
                    _ = try? await self?.installJSONAddon(from: urlStr, preserveExistingOrderAndEnablement: true)
                }
            }
        } else {
            UserDefaults.standard.set(true, forKey: Self.managedAddonsFlagKey)
        }
    }

    func upsertInstalledAddon(_ addon: InstalledJSONAddon, preserveEnablementIfExisting: Bool = false) {
        if let existingIndex = installedAddons.firstIndex(where: { $0.url.caseInsensitiveCompare(addon.url) == .orderedSame }) {
            var updated = addon
            if preserveEnablementIfExisting {
                updated.isEnabled = installedAddons[existingIndex].isEnabled
            }
            updated.addedAt = installedAddons[existingIndex].addedAt
            installedAddons[existingIndex] = updated
        } else {
            installedAddons.append(addon)
        }
        persistAddons()
        invalidatePrefetchCache()
    }

    func setAddonEnabled(_ url: String, isEnabled: Bool) {
        guard let idx = installedAddons.firstIndex(where: { $0.url.caseInsensitiveCompare(url) == .orderedSame }) else {
            return
        }
        installedAddons[idx].isEnabled = isEnabled
        persistAddons()
        invalidatePrefetchCache()
    }

    func removeInstalledAddon(_ url: String) {
        installedAddons.removeAll { $0.url.caseInsensitiveCompare(url) == .orderedSame }
        persistAddons()
        invalidatePrefetchCache()
    }

    @MainActor
    func reloadFromPersistedDefaults() {
        self.installedAddons = Self.loadPersistedAddons()
        syncLegacyStringsFromInstalledAddons()
        clearAddonRuntimeCaches()
        addonsRevision &+= 1
    }

    func syncFromPhoneSetup(urls: [String]) async {
        for raw in urls {
            if let strict = Self.validatedStrictJSONURL(from: raw) {
                if let installed = try? await installJSONAddon(from: strict.absoluteString, preserveExistingOrderAndEnablement: false) {
                    upsertInstalledAddon(installed)
                } else {
                    let fallback = InstalledJSONAddon(
                        url: strict.absoluteString,
                        name: strict.host ?? "JSON Addon",
                        capabilities: [.stream],
                        isEnabled: true
                    )
                    upsertInstalledAddon(fallback)
                }
            }
        }
    }

    private nonisolated func cachedImdbId(for key: String) -> String? {
        runtimeCacheLock.withLock { $0.cachedImdbByTmdbKey[key] }
    }

    private nonisolated func storeImdbId(_ imdbId: String, for key: String) {
        runtimeCacheLock.withLock { $0.cachedImdbByTmdbKey[key] = imdbId }
    }

    private nonisolated func cachedStreams(for cacheKey: String) -> [StremioStream]? {
        runtimeCacheLock.withLock { state in
            guard let entry = state.prefetchedStreamsCache[cacheKey] else { return nil }
            if Date().timeIntervalSince(entry.timestamp) > streamCacheTTL {
                state.prefetchedStreamsCache.removeValue(forKey: cacheKey)
                return nil
            }
            return entry.streams
        }
    }

    private nonisolated func storeStreams(_ streams: [StremioStream], for cacheKey: String) {
        let entry = PrefetchedStreamsEntry(streams: streams, timestamp: Date())
        runtimeCacheLock.withLock { $0.prefetchedStreamsCache[cacheKey] = entry }
    }

    nonisolated func invalidatePrefetchCache() {
        runtimeCacheLock.withLock { $0.prefetchedStreamsCache.removeAll() }
    }

    // MARK: - Strict JSON Addon Validation & Installation

    @discardableResult
    func installJSONAddon(
        from rawInput: String,
        preserveExistingOrderAndEnablement: Bool = false
    ) async throws -> InstalledJSONAddon {
        guard let url = Self.validatedStrictJSONURL(from: rawInput) else {
            throw AIOStreamsError.invalidJSONURL
        }

        let (data, response) = try await fetchData(from: url)
        try Task.checkCancellation()
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw AIOStreamsError.httpError(statusCode: http.statusCode)
        }

        let parsed = try await Self.parseInstalledAddon(from: data, url: url)
        upsertInstalledAddon(parsed, preserveEnablementIfExisting: preserveExistingOrderAndEnablement)
        return parsed
    }

    private nonisolated static func parseInstalledAddon(from data: Data, url: URL) async throws -> InstalledJSONAddon {
        try Task.checkCancellation()
        guard let rawJSON = try? JSONSerialization.jsonObject(with: data, options: []) else {
            throw AIOStreamsError.invalidJSONPayload
        }

        if let dict = rawJSON as? [String: Any] {
            let bgDecoder = JSONDecoder()
            let manifest = try? bgDecoder.decode(StremioManifest.self, from: data)
            var capabilities = manifest?.resolvedCapabilities ?? []
            var isDirectFeed = false

            if capabilities.isEmpty {
                if dict["metas"] != nil {
                    capabilities.append(.catalog)
                    isDirectFeed = true
                }
                if dict["subtitles"] != nil {
                    capabilities.append(.subtitles)
                    isDirectFeed = true
                }
                if dict["streams"] != nil {
                    capabilities.append(.stream)
                    isDirectFeed = true
                }
                if dict["meta"] != nil {
                    capabilities.append(.meta)
                    isDirectFeed = true
                }
            }

            // Allow valid Stremio JSON manifests that advertise types/id even with minimal resources,
            // while rejecting empty/unrelated JSON objects.
            let hasKnownAddonKeys = !capabilities.isEmpty
                || dict["id"] != nil
                || dict["name"] != nil
                || dict["resources"] != nil
                || dict["catalogs"] != nil
                || dict["types"] != nil
            guard hasKnownAddonKeys else {
                throw AIOStreamsError.invalidJSONPayload
            }

            let resolvedName: String = {
                if let name = manifest?.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                    return name
                }
                if let host = url.host, !host.isEmpty {
                    if isDirectFeed {
                        let stem = url.deletingPathExtension().lastPathComponent
                        return stem.isEmpty ? host : "\(host) · \(stem)"
                    }
                    return host
                }
                return "JSON Addon"
            }()

            return InstalledJSONAddon(
                url: url.absoluteString,
                name: resolvedName,
                addonId: manifest?.id,
                version: manifest?.version,
                description: manifest?.description,
                capabilities: capabilities.sorted { $0.sortOrder < $1.sortOrder },
                catalogs: manifest?.catalogs ?? [],
                types: manifest?.types ?? [],
                idPrefixes: manifest?.resolvedIdPrefixes ?? [],
                isDirectFeed: isDirectFeed,
                isEnabled: true
            )
        } else if let array = rawJSON as? [Any], let first = array.first as? [String: Any] {
            var caps: [JSONAddonCapability] = []
            if first["url"] != nil && (first["lang"] != nil || first["language"] != nil) {
                caps = [.subtitles]
            } else if first["id"] != nil && (first["name"] != nil || first["title"] != nil) {
                caps = [.catalog]
            } else if first["url"] != nil || first["infoHash"] != nil {
                caps = [.stream]
            } else {
                throw AIOStreamsError.invalidJSONPayload
            }

            let stem = url.deletingPathExtension().lastPathComponent
            let displayName = (url.host ?? "Feed") + (stem.isEmpty ? "" : " · \(stem)")
            return InstalledJSONAddon(
                url: url.absoluteString,
                name: displayName,
                capabilities: caps,
                isDirectFeed: true,
                isEnabled: true
            )
        } else {
            throw AIOStreamsError.invalidJSONPayload
        }
    }

    func validateManifest(at rawURL: String) async throws -> (normalizedURL: String, manifest: StremioManifest) {
        guard let url = Self.validatedStrictJSONURL(from: rawURL) else {
            throw AIOStreamsError.invalidJSONURL
        }
        let endpoint = url.absoluteString

        let (data, response) = try await fetchData(from: url)
        try Task.checkCancellation()
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw AIOStreamsError.httpError(statusCode: http.statusCode)
        }

        do {
            let manifest = try await Self.decodeManifestOffMain(from: data)
            return (endpoint, manifest)
        } catch let err as AIOStreamsError {
            throw err
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw AIOStreamsError.decodingError(error)
        }
    }

    private nonisolated static func decodeManifestOffMain(from data: Data) async throws -> StremioManifest {
        try Task.checkCancellation()
        guard (try? JSONSerialization.jsonObject(with: data)) != nil else {
            throw AIOStreamsError.invalidJSONPayload
        }
        return try JSONDecoder().decode(StremioManifest.self, from: data)
    }

    func fetchManifest() async throws -> StremioManifest {
        try await validateManifest(at: manifestURL).manifest
    }

    // MARK: - Fetch Streams (Parallel + Off-MainActor Progressive Streaming)

    private struct StreamRequestTarget: Sendable {
        let url: String
        let isDirectFeed: Bool
    }

    func fetchStreamsProgressive(
        type: String,
        stremioId: String,
        onPartialResults: (@MainActor @Sendable ([StremioStream], Bool) -> Void)? = nil
    ) async throws -> [StremioStream] {
        let streamTargets: [StreamRequestTarget]
        if UserDefaults.standard.bool(forKey: Self.managedAddonsFlagKey) || !installedAddons.isEmpty {
            streamTargets = enabledStreamAddons.map { StreamRequestTarget(url: $0.url, isDirectFeed: $0.isDirectFeed) }
        } else {
            streamTargets = allManifestURLs.map { StreamRequestTarget(url: $0, isDirectFeed: false) }
        }

        guard !streamTargets.isEmpty else {
            throw AIOStreamsError.missingManifestURL
        }

        let (finalStreams, firstError) = await Self.performFetchStreamsProgressive(
            targets: streamTargets,
            type: type,
            stremioId: stremioId,
            session: session,
            onPartialResults: onPartialResults
        )

        try Task.checkCancellation()
        if finalStreams.isEmpty, let firstError {
            throw firstError
        }
        return finalStreams
    }

    private nonisolated static func performFetchStreamsProgressive(
        targets: [StreamRequestTarget],
        type: String,
        stremioId: String,
        session: URLSession,
        onPartialResults: (@MainActor @Sendable ([StremioStream], Bool) -> Void)?
    ) async -> ([StremioStream], Error?) {
        var resultsByIndex: [Int: [StremioStream]] = [:]
        var earliestError: Error?
        var completedCount = 0
        let totalCount = targets.count

        await withTaskGroup(of: (Int, [StremioStream]?, Error?).self) { group in
            for (index, target) in targets.enumerated() {
                group.addTask {
                    let resolvedURL: URL? = target.isDirectFeed
                        ? URL(string: target.url)
                        : Self.endpointURL(forAddonURL: target.url, endpointPath: "stream/\(type)/\(stremioId).json")
                    guard let url = resolvedURL else {
                        return (index, nil, AIOStreamsError.invalidURL)
                    }

                    do {
                        let (data, response) = try await session.data(from: url)
                        try Task.checkCancellation()
                        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                            return (index, nil, AIOStreamsError.httpError(statusCode: http.statusCode))
                        }
                        let bgDecoder = JSONDecoder()
                        bgDecoder.keyDecodingStrategy = .convertFromSnakeCase
                        let decoded = try bgDecoder.decode(StremioStreamResponse.self, from: data)
                        return (index, decoded.streams ?? [], nil)
                    } catch is CancellationError {
                        return (index, nil, CancellationError())
                    } catch let urlError as URLError where urlError.code == .cancelled {
                        return (index, nil, CancellationError())
                    } catch let err as AIOStreamsError {
                        return (index, nil, err)
                    } catch {
                        return (index, nil, AIOStreamsError.decodingError(error))
                    }
                }
            }

            for await (index, items, err) in group {
                completedCount += 1
                if let items {
                    resultsByIndex[index] = items
                } else if let err, !(err is CancellationError), earliestError == nil {
                    earliestError = err
                }

                let orderedSoFar = (0..<totalCount).compactMap { resultsByIndex[$0] }.flatMap { $0 }
                let isStillLoading = completedCount < totalCount
                if let onPartialResults, !orderedSoFar.isEmpty, !Task.isCancelled {
                    await onPartialResults(orderedSoFar, isStillLoading)
                }
            }
        }

        let orderedFinal = (0..<totalCount).compactMap { resultsByIndex[$0] }.flatMap { $0 }
        return (orderedFinal, earliestError)
    }

    func fetchStreams(type: String, stremioId: String) async throws -> [StremioStream] {
        try await fetchStreamsProgressive(type: type, stremioId: stremioId)
    }

    // MARK: - High-Level: Movie & Series

    private func resolveMovieImdbId(tmdbId: Int) async throws -> String {
        let key = "movie-\(tmdbId)"
        if let hit = cachedImdbId(for: key) { return hit }
        let externalIds = try await TMDBService.shared.fetchMovieExternalIds(id: tmdbId)
        try Task.checkCancellation()
        guard let imdbId = externalIds.imdbId, !imdbId.isEmpty else {
            throw AIOStreamsError.missingIMDbId
        }
        storeImdbId(imdbId, for: key)
        return imdbId
    }

    private func resolveSeriesImdbId(tmdbId: Int) async throws -> String {
        let key = "series-\(tmdbId)"
        if let hit = cachedImdbId(for: key) { return hit }
        let externalIds = try await TMDBService.shared.fetchSeriesExternalIds(id: tmdbId)
        try Task.checkCancellation()
        guard let imdbId = externalIds.imdbId, !imdbId.isEmpty else {
            throw AIOStreamsError.missingIMDbId
        }
        storeImdbId(imdbId, for: key)
        return imdbId
    }

    nonisolated func cachedPrefetchedMovieStreams(tmdbId: Int) -> [StremioStream]? {
        cachedStreams(for: "movie-\(tmdbId)")
    }

    nonisolated func cachedPrefetchedEpisodeStreams(tmdbId: Int, season: Int, episode: Int) -> [StremioStream]? {
        cachedStreams(for: "series-\(tmdbId)-S\(season)E\(episode)")
    }

    /// Silently fetches and sorts movie streams in the background (never sets error/loading flags).
    @discardableResult
    func prefetchStreamsForMovie(
        tmdbId: Int,
        preferredQuality: String = "4K",
        preferredProvider: String? = nil
    ) async -> [StremioStream] {
        guard !allManifestURLs.isEmpty else { return [] }
        let cacheKey = "movie-\(tmdbId)"
        if let hit = cachedStreams(for: cacheKey), !hit.isEmpty {
            return hit
        }
        do {
            let imdbId = try await resolveMovieImdbId(tmdbId: tmdbId)
            let raw = try await fetchStreamsProgressive(type: "movie", stremioId: imdbId)
            try Task.checkCancellation()
            let sorted = await Self.sortStreamsOffMain(
                raw,
                preferredQuality: preferredQuality,
                preferredProvider: preferredProvider
            )
            if !sorted.isEmpty {
                storeStreams(sorted, for: cacheKey)
            }
            return sorted
        } catch {
            return []
        }
    }

    /// Silently fetches and sorts episode streams in the background (never sets error/loading flags).
    @discardableResult
    func prefetchStreamsForEpisode(
        tmdbId: Int,
        season: Int,
        episode: Int,
        preferredQuality: String = "4K",
        preferredProvider: String? = nil
    ) async -> [StremioStream] {
        guard !allManifestURLs.isEmpty else { return [] }
        let cacheKey = "series-\(tmdbId)-S\(season)E\(episode)"
        if let hit = cachedStreams(for: cacheKey), !hit.isEmpty {
            return hit
        }
        do {
            let imdbId = try await resolveSeriesImdbId(tmdbId: tmdbId)
            let raw = try await fetchStreamsProgressive(type: "series", stremioId: "\(imdbId):\(season):\(episode)")
            try Task.checkCancellation()
            let sorted = await Self.sortStreamsOffMain(
                raw,
                preferredQuality: preferredQuality,
                preferredProvider: preferredProvider
            )
            if !sorted.isEmpty {
                storeStreams(sorted, for: cacheKey)
            }
            return sorted
        } catch {
            return []
        }
    }

    func fetchStreamsProgressiveForMovie(
        tmdbId: Int,
        preferredQuality: String = "4K",
        preferredProvider: String? = nil,
        bypassCache: Bool = false,
        onUpdate: @escaping @MainActor @Sendable ([StremioStream], Bool) -> Void
    ) async throws -> [StremioStream] {
        try await runProgressiveStreamFetch(
            cacheKey: "movie-\(tmdbId)",
            streamType: "movie",
            preferredQuality: preferredQuality,
            preferredProvider: preferredProvider,
            bypassCache: bypassCache,
            resolveStremioId: { try await self.resolveMovieImdbId(tmdbId: tmdbId) },
            onUpdate: onUpdate
        )
    }

    func fetchStreamsProgressiveForEpisode(
        tmdbId: Int,
        season: Int,
        episode: Int,
        preferredQuality: String = "4K",
        preferredProvider: String? = nil,
        bypassCache: Bool = false,
        onUpdate: @escaping @MainActor @Sendable ([StremioStream], Bool) -> Void
    ) async throws -> [StremioStream] {
        try await runProgressiveStreamFetch(
            cacheKey: "series-\(tmdbId)-S\(season)E\(episode)",
            streamType: "series",
            preferredQuality: preferredQuality,
            preferredProvider: preferredProvider,
            bypassCache: bypassCache,
            resolveStremioId: {
                let imdbId = try await self.resolveSeriesImdbId(tmdbId: tmdbId)
                return "\(imdbId):\(season):\(episode)"
            },
            onUpdate: onUpdate
        )
    }

    private func runProgressiveStreamFetch(
        cacheKey: String,
        streamType: String,
        preferredQuality: String,
        preferredProvider: String?,
        bypassCache: Bool,
        resolveStremioId: () async throws -> String,
        onUpdate: @escaping @MainActor @Sendable ([StremioStream], Bool) -> Void
    ) async throws -> [StremioStream] {
        if !bypassCache, let hit = cachedStreams(for: cacheKey), !hit.isEmpty {
            activeStreamRequestID = nil
            streams = hit
            isLoading = false
            onUpdate(hit, false)
            return hit
        }

        let requestID = UUID()
        activeStreamRequestID = requestID
        isLoading = true
        error = nil
        streams = []
        defer {
            if activeStreamRequestID == requestID {
                isLoading = false
            }
        }

        let stremioId = try await resolveStremioId()
        try Task.checkCancellation()
        guard activeStreamRequestID == requestID else {
            throw CancellationError()
        }

        let rawResult = try await fetchStreamsProgressive(type: streamType, stremioId: stremioId) { [weak self] partial, stillLoading in
            let sortedPartial = Self.sortStreams(partial, preferredQuality: preferredQuality, preferredProvider: preferredProvider)
            guard let self, self.activeStreamRequestID == requestID, !Task.isCancelled else { return }
            self.streams = sortedPartial
            onUpdate(sortedPartial, stillLoading)
        }

        try Task.checkCancellation()
        guard activeStreamRequestID == requestID else {
            throw CancellationError()
        }

        let result = await Self.sortStreamsOffMain(
            rawResult,
            preferredQuality: preferredQuality,
            preferredProvider: preferredProvider
        )
        try Task.checkCancellation()
        guard activeStreamRequestID == requestID else {
            throw CancellationError()
        }
        guard !result.isEmpty else {
            throw AIOStreamsError.noStreamsFound
        }

        storeStreams(result, for: cacheKey)
        streams = result
        return result
    }

    private nonisolated static func sortStreamsOffMain(
        _ streams: [StremioStream],
        preferredQuality: String,
        preferredProvider: String?
    ) async -> [StremioStream] {
        sortStreams(streams, preferredQuality: preferredQuality, preferredProvider: preferredProvider)
    }

    func fetchStreamsForMovie(tmdbId: Int, preferredQuality: String = "4K") async throws -> [StremioStream] {
        try await fetchStreamsProgressiveForMovie(tmdbId: tmdbId, preferredQuality: preferredQuality) { _, _ in }
    }

    @MainActor
    func fetchStreamsForEpisode(
        tmdbId: Int,
        season: Int,
        episode: Int,
        preferredQuality: String = "4K"
    ) async throws -> [StremioStream] {
        try await fetchStreamsProgressiveForEpisode(
            tmdbId: tmdbId,
            season: season,
            episode: episode,
            preferredQuality: preferredQuality
        ) { _, _ in }
    }

    // MARK: - Auto-Selection & Off-MainActor Sorting

    /// Returns the best playable stream honoring `preferredProvider` and `preferredQuality`.
    nonisolated func bestStream(matching preferredQuality: String, preferredProvider: String? = nil, in candidates: [StremioStream]) -> StremioStream? {
        Self.sortStreams(candidates, preferredQuality: preferredQuality, preferredProvider: preferredProvider)
            .first(where: { $0.url != nil && !($0.url?.isEmpty ?? true) })
    }

    nonisolated func sortedStreams(_ streams: [StremioStream], preferredQuality: String = "4K") -> [StremioStream] {
        Self.sortStreams(streams, preferredQuality: preferredQuality, preferredProvider: nil)
    }

    nonisolated static func sortStreams(
        _ streams: [StremioStream],
        preferredQuality: String = "4K",
        preferredProvider: String? = nil
    ) -> [StremioStream] {
        let targetRes = StreamResolution(rawValue: preferredQuality) ?? .uhd4k
        let normalizedProvider = preferredProvider?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return streams.sorted { a, b in
            let infoA = a.parsedInfo
            let infoB = b.parsedInfo

            // 1. Remembered series addon/provider match comes first when configured
            if let normalizedProvider, !normalizedProvider.isEmpty {
                let provA = infoA.providerName?.lowercased() == normalizedProvider
                let provB = infoB.providerName?.lowercased() == normalizedProvider
                if provA != provB {
                    return provA
                }
            }

            // 2. Exact preferred quality tier
            let matchA = infoA.resolution == targetRes
            let matchB = infoB.resolution == targetRes
            if matchA != matchB {
                return matchA
            }

            // 3. Otherwise sort descending resolution order (4K -> 1080p -> 720p -> ...)
            if infoA.qualitySortOrder != infoB.qualitySortOrder {
                return infoA.qualitySortOrder < infoB.qualitySortOrder
            }

            // 4. Cached debrid streams first
            if infoA.isCached != infoB.isCached {
                return infoA.isCached
            }

            // 5. REMUX / HDR boost
            let remuxA = infoA.releaseType == "REMUX"
            let remuxB = infoB.releaseType == "REMUX"
            if remuxA != remuxB {
                return remuxA
            }

            return (infoA.hdrType != nil) && (infoB.hdrType == nil)
        }
    }

    func groupedByResolution() -> [(resolution: StreamResolution, streams: [StremioStream])] {
        let grouped = Dictionary(grouping: streams) { $0.parsedInfo.resolution }
        let order: [StreamResolution] = [.uhd4k, .fhd1080p, .hd720p, .sd480p, .unknown]
        return order.compactMap { resolution in
            guard let group = grouped[resolution], !group.isEmpty else { return nil }
            return (resolution: resolution, streams: group)
        }
    }

    // MARK: - Private Network Helper

    @discardableResult
    private nonisolated func clearCachedSnapshotHelper() -> CatalogsSnapshot? {
        Self.catalogCacheLock.withLock { state in
            let old = state
            state = nil
            return old
        }
    }

    private func fetchData(from url: URL) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(from: url)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch {
            throw AIOStreamsError.networkError(error)
        }
    }
}


// MARK: - Catalog, Subtitles & Meta JSON Addon Support

extension AIOStreamsService {
    private struct CatalogsSnapshot: Sendable {
        let key: String
        let catalogs: [LoadedAddonCatalog]
        let timestamp: Date
    }

    private nonisolated static let catalogCacheLock = OSAllocatedUnfairLock<CatalogsSnapshot?>(initialState: nil)

    private nonisolated static func readCachedCatalogs() -> CatalogsSnapshot? {
        catalogCacheLock.withLock { $0 }
    }

    private nonisolated static func writeCachedCatalogs(_ snapshot: CatalogsSnapshot?) {
        catalogCacheLock.withLock { $0 = snapshot }
    }

    nonisolated func clearAddonRuntimeCaches() {
        invalidatePrefetchCache()
        Self.writeCachedCatalogs(nil)
    }

    // MARK: - Catalog Addons

    private struct CatalogRequestTarget: Sendable {
        let order: Int
        let addonName: String
        let addonURL: String
        let addonId: String?
        let catalogId: String
        let catalogName: String
        let mediaType: String
        let url: URL
    }

    private func buildCatalogTargets(limit: Int?) -> [CatalogRequestTarget] {
        let catalogAddons = enabledCatalogAddons
        guard !catalogAddons.isEmpty else { return [] }

        var targets: [CatalogRequestTarget] = []
        var orderCounter = 0

        for addon in catalogAddons {
            if addon.isDirectFeed, let directURL = URL(string: addon.url) {
                let fallbackType = addon.types.first ?? "movie"
                targets.append(
                    CatalogRequestTarget(
                        order: orderCounter,
                        addonName: addon.name,
                        addonURL: addon.url,
                        addonId: addon.addonId,
                        catalogId: addon.url,
                        catalogName: addon.name,
                        mediaType: fallbackType,
                        url: directURL
                    )
                )
                orderCounter += 1
                if let limit, targets.count >= limit { break }
                continue
            }

            var seenKeys = Set<String>()
            for catalog in addon.catalogs {
                guard let type = catalog.type?.trimmingCharacters(in: .whitespacesAndNewlines), !type.isEmpty,
                      let catalogId = catalog.id?.trimmingCharacters(in: .whitespacesAndNewlines), !catalogId.isEmpty else {
                    continue
                }
                // Skip catalogs that strictly require search/filter extras on browse feeds
                let requiresInput = (catalog.extraRequired?.isEmpty == false)
                    || (catalog.extra?.contains(where: { $0.isRequired == true }) == true)
                if requiresInput { continue }

                let dedup = "\(type.lowercased())::\(catalogId)"
                guard seenKeys.insert(dedup).inserted else { continue }

                let encodedType = type.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? type
                let encodedId = catalogId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? catalogId
                guard let url = Self.endpointURL(forAddonURL: addon.url, endpointPath: "catalog/\(encodedType)/\(encodedId).json") else {
                    continue
                }

                let rawCatalogTitle = catalog.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let typeLabel = type.lowercased() == "series" ? "Series" : type.capitalized
                let displayCatalogName = rawCatalogTitle.isEmpty
                    ? "\(addon.name) · \(typeLabel)"
                    : (rawCatalogTitle.localizedCaseInsensitiveContains(addon.name) ? rawCatalogTitle : "\(addon.name) · \(rawCatalogTitle)")

                targets.append(
                    CatalogRequestTarget(
                        order: orderCounter,
                        addonName: addon.name,
                        addonURL: addon.url,
                        addonId: addon.addonId,
                        catalogId: catalogId,
                        catalogName: displayCatalogName,
                        mediaType: type,
                        url: url
                    )
                )
                orderCounter += 1
                if let limit, targets.count >= limit { break }
            }
            if let limit, targets.count >= limit { break }
        }

        return targets
    }

    func expectedHomeCatalogDescriptors() -> [HomeCatalogRowDescriptor] {
        buildCatalogTargets(limit: nil).map { target in
            HomeCatalogRowDescriptor(
                id: HomeCatalogRowConfig.addonCatalogID(
                    addonId: target.addonId,
                    addonURL: target.addonURL,
                    mediaType: target.mediaType,
                    catalogId: target.catalogId
                ),
                kind: .addon,
                defaultTitle: target.catalogName,
                addonName: target.addonName,
                mediaType: target.mediaType
            )
        }
    }

    func fetchAllEnabledCatalogs(forceRefresh: Bool = false) async -> [LoadedAddonCatalog] {
        let catalogAddons = enabledCatalogAddons
        guard !catalogAddons.isEmpty else { return [] }

        let cacheKey = catalogAddons.map(\.url).joined(separator: "|")
        if !forceRefresh,
           let cached = Self.readCachedCatalogs(),
           cached.key == cacheKey,
           Date().timeIntervalSince(cached.timestamp) < 300 {
            return cached.catalogs
        }

        let targets = buildCatalogTargets(limit: 16)
        guard !targets.isEmpty else { return [] }

        let loaded = await Self.performFetchCatalogs(targets: targets, session: session)
        if !Task.isCancelled {
            Self.writeCachedCatalogs(CatalogsSnapshot(key: cacheKey, catalogs: loaded, timestamp: Date()))
        }
        return loaded
    }

    private nonisolated static func performFetchCatalogs(
        targets: [CatalogRequestTarget],
        session: URLSession
    ) async -> [LoadedAddonCatalog] {
        var results: [(Int, LoadedAddonCatalog)] = []

        await withTaskGroup(of: (Int, LoadedAddonCatalog?).self) { group in
            for target in targets {
                group.addTask {
                    do {
                        let (data, response) = try await session.data(from: target.url)
                        guard !Task.isCancelled,
                              let http = response as? HTTPURLResponse,
                              (200...299).contains(http.statusCode) else {
                            return (target.order, nil)
                        }
                        let bgDecoder = JSONDecoder()
                        let metas: [StremioMetaPreview]
                        if let wrapped = try? bgDecoder.decode(StremioCatalogResponse.self, from: data),
                           let list = wrapped.metas {
                            metas = list
                        } else if let directArray = try? bgDecoder.decode([StremioMetaPreview].self, from: data) {
                            metas = directArray
                        } else {
                            return (target.order, nil)
                        }

                        let filtered = Array(metas.prefix(24))
                        guard !filtered.isEmpty else { return (target.order, nil) }

                        let loadedCatalog = LoadedAddonCatalog(
                            addonName: target.addonName,
                            addonURL: target.addonURL,
                            addonId: target.addonId,
                            catalogId: target.catalogId,
                            catalogName: target.catalogName,
                            mediaType: target.mediaType,
                            items: filtered
                        )
                        return (target.order, loadedCatalog)
                    } catch {
                        return (target.order, nil)
                    }
                }
            }

            for await (order, catalog) in group {
                if let catalog {
                    results.append((order, catalog))
                }
            }
        }

        return results.sorted { $0.0 < $1.0 }.map(\.1)
    }

    func searchEnabledCatalogs(query: String) async -> [StremioMetaPreview] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let catalogAddons = enabledCatalogAddons
        guard !catalogAddons.isEmpty else { return [] }

        let encodedQuery = trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trimmed
        var searchURLs: [URL] = []

        for addon in catalogAddons where !addon.isDirectFeed {
            for catalog in addon.catalogs {
                guard let type = catalog.type, !type.isEmpty,
                      let catalogId = catalog.id, !catalogId.isEmpty else { continue }
                let supportsSearch = (catalog.extraSupported?.contains("search") == true)
                    || (catalog.extra?.contains(where: { $0.name == "search" }) == true)
                guard supportsSearch else { continue }

                let encodedType = type.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? type
                let encodedId = catalogId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? catalogId
                if let url = Self.endpointURL(
                    forAddonURL: addon.url,
                    endpointPath: "catalog/\(encodedType)/\(encodedId)/search=\(encodedQuery).json"
                ) {
                    searchURLs.append(url)
                }
                if searchURLs.count >= 6 { break }
            }
            if searchURLs.count >= 6 { break }
        }

        guard !searchURLs.isEmpty else { return [] }
        return await Self.performSearchCatalogs(urls: searchURLs, session: session)
    }

    private nonisolated static func performSearchCatalogs(
        urls: [URL],
        session: URLSession
    ) async -> [StremioMetaPreview] {
        var seenIds = Set<String>()
        var combined: [StremioMetaPreview] = []

        await withTaskGroup(of: [StremioMetaPreview].self) { group in
            for url in urls {
                group.addTask {
                    guard !Task.isCancelled,
                          let (data, response) = try? await session.data(from: url),
                          let http = response as? HTTPURLResponse,
                          (200...299).contains(http.statusCode),
                          let decoded = try? JSONDecoder().decode(StremioCatalogResponse.self, from: data) else {
                        return []
                    }
                    return Array((decoded.metas ?? []).prefix(15))
                }
            }

            for await items in group {
                for item in items where seenIds.insert("\(item.normalizedMediaType)::\(item.id)").inserted {
                    combined.append(item)
                }
            }
        }
        return combined
    }

    // MARK: - Subtitles Addons

    private struct AddonURLTarget: Sendable {
        let addonName: String
        let url: URL
    }

    func fetchAddonSubtitles(
        type: String,
        stremioId: String,
        season: Int? = nil,
        episode: Int? = nil
    ) async -> [SubtitleTrackItem] {
        let subtitleAddons = enabledSubtitleAddons
        guard !subtitleAddons.isEmpty, !stremioId.isEmpty else { return [] }

        let targetType = type.lowercased() == "tv" ? "series" : type.lowercased()
        let fullId: String
        if targetType == "series", let season, let episode, !stremioId.contains(":") {
            fullId = "\(stremioId):\(season):\(episode)"
        } else {
            fullId = stremioId
        }

        var targets: [AddonURLTarget] = []
        for addon in subtitleAddons {
            if !addon.types.isEmpty {
                let normalizedTypes = Set(addon.types.map { $0.lowercased() })
                if !normalizedTypes.contains(targetType) && !(targetType == "series" && normalizedTypes.contains("tv")) {
                    continue
                }
            }
            if !addon.idPrefixes.isEmpty {
                let matchesPrefix = addon.idPrefixes.contains { prefix in
                    !prefix.isEmpty && fullId.lowercased().hasPrefix(prefix.lowercased())
                }
                if !matchesPrefix { continue }
            }

            if addon.isDirectFeed, let directURL = URL(string: addon.url) {
                targets.append(AddonURLTarget(addonName: addon.name, url: directURL))
            } else if let endpoint = Self.endpointURL(forAddonURL: addon.url, endpointPath: "subtitles/\(targetType)/\(fullId).json") {
                targets.append(AddonURLTarget(addonName: addon.name, url: endpoint))
            }
        }

        guard !targets.isEmpty else { return [] }
        return await Self.performFetchAddonSubtitles(targets: targets, session: session)
    }

    private nonisolated static func performFetchAddonSubtitles(
        targets: [AddonURLTarget],
        session: URLSession
    ) async -> [SubtitleTrackItem] {
        var tracks: [SubtitleTrackItem] = []

        await withTaskGroup(of: [SubtitleTrackItem].self) { group in
            for target in targets {
                group.addTask {
                    do {
                        let (data, response) = try await session.data(from: target.url)
                        guard !Task.isCancelled,
                              let http = response as? HTTPURLResponse,
                              (200...299).contains(http.statusCode) else {
                            return []
                        }

                        let bgDecoder = JSONDecoder()
                        let items: [StremioSubtitleItem]
                        if let wrapped = try? bgDecoder.decode(StremioSubtitleResponse.self, from: data),
                           let list = wrapped.subtitles {
                            items = list
                        } else if let array = try? bgDecoder.decode([StremioSubtitleItem].self, from: data) {
                            items = array
                        } else {
                            return []
                        }

                        return items.enumerated().compactMap { idx, item -> SubtitleTrackItem? in
                            guard let urlStr = item.url?.trimmingCharacters(in: .whitespacesAndNewlines),
                                  let dlURL = URL(string: urlStr),
                                  let scheme = dlURL.scheme?.lowercased(),
                                  scheme == "http" || scheme == "https" else {
                                return nil
                            }

                            let normalized = Self.normalizeAddonLanguage(item.lang)
                            let titlePart = [item.subFileName, item.title, item.name, item.releaseInfo, item.author]
                                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                                .first(where: { !$0.isEmpty })
                            let releaseText: String = {
                                if let titlePart {
                                    return "\(target.addonName) · \(titlePart)"
                                }
                                return target.addonName
                            }()

                            let safeAddonSlug = String(target.addonName.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.prefix(24))
                            let trackId = "addon_\(safeAddonSlug.isEmpty ? "ext" : safeAddonSlug)_\(idx)_\(abs(urlStr.hashValue))"
                            return SubtitleTrackItem(
                                id: trackId,
                                name: titlePart ?? "\(normalized.name) (\(target.addonName))",
                                language: normalized.name,
                                languageCode: normalized.code,
                                source: .addon,
                                downloadURL: dlURL,
                                releaseInfo: releaseText,
                                hearingImpaired: (titlePart ?? "").localizedCaseInsensitiveContains("sdh")
                                    || (titlePart ?? "").localizedCaseInsensitiveContains("hi"),
                                isEmbedded: false,
                                embeddedTrackId: nil
                            )
                        }
                    } catch {
                        return []
                    }
                }
            }

            for await groupTracks in group {
                tracks.append(contentsOf: groupTracks)
            }
        }

        return tracks
    }

    private nonisolated static func normalizeAddonLanguage(_ raw: String?) -> (code: String, name: String) {
        let cleaned = (raw ?? "en").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch cleaned {
        case "ar", "ara", "arb", "arabic", "العربية":
            return ("ar", "Arabic")
        case "en", "eng", "english":
            return ("en", "English")
        case "fr", "fre", "fra", "french":
            return ("fr", "French")
        case "es", "spa", "spanish":
            return ("es", "Spanish")
        case "de", "ger", "deu", "german":
            return ("de", "German")
        case "it", "ita", "italian":
            return ("it", "Italian")
        case "pt", "por", "pob", "portuguese":
            return ("pt", "Portuguese")
        case "tr", "tur", "turkish":
            return ("tr", "Turkish")
        case "ja", "jpn", "japanese":
            return ("ja", "Japanese")
        case "ko", "kor", "korean":
            return ("ko", "Korean")
        case "ru", "rus", "russian":
            return ("ru", "Russian")
        case "nl", "dut", "nld", "dutch":
            return ("nl", "Dutch")
        case "pl", "pol", "polish":
            return ("pl", "Polish")
        default:
            let shortCode = cleaned.count >= 2 ? String(cleaned.prefix(2)) : "en"
            let display = cleaned.isEmpty ? "English" : cleaned.capitalized
            return (shortCode, display)
        }
    }

    // MARK: - Meta Addons

    func fetchMetaFromEnabledAddons(
        type: String,
        stremioId: String,
        preferPlayableEpisodes: Bool = false
    ) async -> (addonName: String, meta: StremioMeta)? {
        let metaAddons = enabledMetaAddons
        guard !metaAddons.isEmpty, !stremioId.isEmpty else { return nil }

        let targetType = type.lowercased() == "tv" ? "series" : type.lowercased()
        let encodedId = stremioId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? stremioId

        var targets: [AddonURLTarget] = []
        for addon in metaAddons {
            if !addon.types.isEmpty {
                let normalizedTypes = Set(addon.types.map { $0.lowercased() })
                if !normalizedTypes.contains(targetType) && !(targetType == "series" && normalizedTypes.contains("tv")) {
                    continue
                }
            }
            if !addon.idPrefixes.isEmpty {
                let matchesPrefix = addon.idPrefixes.contains { prefix in
                    !prefix.isEmpty && stremioId.lowercased().hasPrefix(prefix.lowercased())
                }
                if !matchesPrefix { continue }
            }

            if addon.isDirectFeed, let directURL = URL(string: addon.url) {
                targets.append(AddonURLTarget(addonName: addon.name, url: directURL))
            } else if let url = Self.endpointURL(forAddonURL: addon.url, endpointPath: "meta/\(targetType)/\(encodedId).json") {
                targets.append(AddonURLTarget(addonName: addon.name, url: url))
            }
        }

        guard !targets.isEmpty else { return nil }
        return await Self.performFetchMeta(
            targets: targets, session: session,
            episodeSeriesID: preferPlayableEpisodes && targetType == "series" ? stremioId : nil
        )
    }

    private nonisolated static func performFetchMeta(
        targets: [AddonURLTarget],
        session: URLSession,
        episodeSeriesID: String?
    ) async -> (String, StremioMeta)? {
        var candidates: [(addonName: String, meta: StremioMeta)] = []

        await withTaskGroup(of: (String, StremioMeta)?.self) { group in
            for target in targets {
                group.addTask {
                    await Self.fetchSingleMeta(targetName: target.addonName, url: target.url, session: session)
                }
            }

            for await match in group {
                if let match {
                    candidates.append((match.0, match.1))
                }
            }
        }

        var best: (addonName: String, meta: StremioMeta)?
        var bestPlayableCount = -1
        var bestRichness = -1
        for candidate in candidates {
            var playableCount = 0
            if let seriesID = episodeSeriesID {
                playableCount = AuraAddonEpisode.resolve(candidate.meta.videos ?? [], seriesID: seriesID).count
            }
            let richness = Self.metaRichnessScore(candidate.meta)
            let winsTie = best.map { candidate.addonName < $0.addonName } ?? true
            if playableCount > bestPlayableCount
                || (playableCount == bestPlayableCount && richness > bestRichness)
                || (playableCount == bestPlayableCount && richness == bestRichness && winsTie) {
                best = candidate
                bestPlayableCount = playableCount
                bestRichness = richness
            }
        }
        return best
    }

    private nonisolated static func fetchSingleMeta(
        targetName: String,
        url: URL,
        session: URLSession
    ) async -> (String, StremioMeta)? {
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            return nil
        }
        let bgDecoder = JSONDecoder()
        if let wrapped = try? bgDecoder.decode(StremioMetaResponse.self, from: data),
           let meta = wrapped.meta {
            return (targetName, meta)
        }
        if let directMeta = try? bgDecoder.decode(StremioMeta.self, from: data),
           (directMeta.name != nil || directMeta.description != nil || directMeta.id != nil) {
            return (targetName, directMeta)
        }
        return nil
    }

    private nonisolated static func metaRichnessScore(_ meta: StremioMeta) -> Int {
        let descCount = meta.description?.count ?? 0
        let castCount = (meta.cast?.count ?? 0) * 20
        let videosCount = (meta.videos?.count ?? 0) * 10
        return descCount + castCount + videosCount
    }
}
