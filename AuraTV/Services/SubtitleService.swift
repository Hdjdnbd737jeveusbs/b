import Foundation
import os
#if canImport(zlib)
import zlib
#endif

// MARK: - Subtitle Service

final class SubtitleService: Sendable {

    // MARK: Singleton
    static let shared = SubtitleService()

    // MARK: Configuration
    private struct Credentials: Sendable {
        var subdlApiKey: String = ""
        var openSubtitlesApiKey: String = ""
    }

    var subdlApiKey: String {
        get { credentialsLock.withLock { $0.subdlApiKey } }
        set { credentialsLock.withLock { $0.subdlApiKey = newValue } }
    }

    var openSubtitlesApiKey: String {
        get { credentialsLock.withLock { $0.openSubtitlesApiKey } }
        set { credentialsLock.withLock { $0.openSubtitlesApiKey = newValue } }
    }

    enum SubtitleLoadError: LocalizedError, Equatable, Sendable {
        case payloadTooLarge(limitBytes: Int)
        case malformedArchive

        var errorDescription: String? {
            switch self {
            case .payloadTooLarge(let limit):
                return "Subtitle file exceeds maximum allowed size (\(limit / (1024 * 1024)) MB)."
            case .malformedArchive:
                return "Subtitle archive is corrupted or unsupported."
            }
        }
    }

    static let maxDownloadBytes: Int = 8 * 1024 * 1024
    static let maxMetadataResponseBytes: Int = 1 * 1024 * 1024
    static let maxDecompressedBytes: Int = 12 * 1024 * 1024
    static let maxZipEntries: Int = 64
    static let maxCueCount: Int = 25_000

    private static let srtTimestampRegex = try? NSRegularExpression(
        pattern: #"(\d{1,2}:)?(\d{2}):(\d{2})[,.](\d{3})\s*-->\s*(\d{1,2}:)?(\d{2}):(\d{2})[,.](\d{3})"#
    )

    // MARK: Private
    private let session: URLSession
    private let cacheDirectory: URL
    private let credentialsLock = OSAllocatedUnfairLock(initialState: Credentials())

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config)

        let fm = FileManager.default
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        self.cacheDirectory = caches.appendingPathComponent("AuraSubtitles", isDirectory: true)
        try? fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    private func credentialSnapshot() -> (subdlApiKey: String, openSubtitlesApiKey: String) {
        credentialsLock.withLock { ($0.subdlApiKey, $0.openSubtitlesApiKey) }
    }

    private static func normalizedQueryIDs(for imdbId: String) -> (addonStremioId: String, cleanImdb: String?) {
        let trimmedId = imdbId.trimmingCharacters(in: .whitespacesAndNewlines)
        let isTMDBPrefixed = trimmedId.lowercased().hasPrefix("tmdb:")
        let hasImdbPrefix = trimmedId.lowercased().hasPrefix("tt")
        let cleanImdb: String? = {
            if hasImdbPrefix { return trimmedId }
            if !isTMDBPrefixed, trimmedId.allSatisfy(\.isNumber), !trimmedId.isEmpty {
                return "tt\(trimmedId)"
            }
            return nil
        }()
        return (trimmedId, cleanImdb)
    }

    private func fetchAllProviderTracks(
        imdbId: String,
        season: Int?,
        episode: Int?
    ) async -> [SubtitleTrackItem] {
        let (addonStremioId, cleanImdb) = Self.normalizedQueryIDs(for: imdbId)
        guard !addonStremioId.isEmpty else { return [] }

        let addonMediaType = (season != nil && episode != nil) ? "series" : "movie"
        let (subdlKey, openSubKey) = credentialSnapshot()

        // Structured task group replaces async let and guarantees parent cancellation propagates to all providers.
        return await withTaskGroup(of: (Int, [SubtitleTrackItem]).self) { group in
            group.addTask {
                let tracks = await AIOStreamsService.shared.fetchAddonSubtitles(
                    type: addonMediaType,
                    stremioId: addonStremioId,
                    season: season,
                    episode: episode
                )
                return (0, tracks)
            }
            if let cleanImdb {
                group.addTask {
                    (1, await self.fetchFromWyzie(imdbId: cleanImdb, season: season, episode: episode))
                }
                if !subdlKey.isEmpty {
                    group.addTask {
                        (2, await self.fetchFromSubDL(imdbId: cleanImdb, apiKey: subdlKey, season: season, episode: episode))
                    }
                }
                if !openSubKey.isEmpty {
                    group.addTask {
                        (3, await self.fetchFromOpenSubtitles(imdbId: cleanImdb, apiKey: openSubKey, season: season, episode: episode))
                    }
                }
            }

            var buckets: [Int: [SubtitleTrackItem]] = [:]
            for await (order, tracks) in group {
                buckets[order] = tracks
            }
            return (0...3).flatMap { buckets[$0] ?? [] }
        }
    }

    // MARK: - Search All Subtitles

    /// Fetch external subtitles across SubDL, OpenSubtitles, and Wyzie
    func fetchSubtitles(
        imdbId: String,
        season: Int? = nil,
        episode: Int? = nil,
        preferredLanguage: String = "ar"
    ) async -> [SubtitleTrackItem] {
        let combined = await fetchAllProviderTracks(imdbId: imdbId, season: season, episode: episode)
        guard !Task.isCancelled else { return [] }

        return combined.sorted { a, b in
            let aPref = a.languageCode.lowercased() == preferredLanguage.lowercased()
            let bPref = b.languageCode.lowercased() == preferredLanguage.lowercased()
            if aPref != bPref { return aPref }

            let aEng = a.languageCode.lowercased() == "en"
            let bEng = b.languageCode.lowercased() == "en"
            if aEng != bEng { return aEng }

            return a.name < b.name
        }
    }

    /// Background-only English `.srt`/`.vtt` reference discovery for subtitle sync alignment.
    func fetchEnglishReferenceTracks(
        imdbId: String,
        season: Int? = nil,
        episode: Int? = nil
    ) async -> [SubtitleTrackItem] {
        let combined = await fetchAllProviderTracks(imdbId: imdbId, season: season, episode: episode)
        guard !Task.isCancelled else { return [] }

        return combined
            .filter {
                SubtitleLanguageMatcher.isEnglish(code: $0.languageCode, name: $0.language)
                    && !SubtitleLanguageMatcher.isBitmapExternalURL($0.downloadURL)
            }
            .sorted { a, b in
                let scoreA = SubtitleLanguageMatcher.textSubtitlePriorityScore(
                    url: a.downloadURL,
                    hearingImpaired: a.hearingImpaired,
                    source: a.source
                )
                let scoreB = SubtitleLanguageMatcher.textSubtitlePriorityScore(
                    url: b.downloadURL,
                    hearingImpaired: b.hearingImpaired,
                    source: b.source
                )
                if scoreA != scoreB { return scoreA > scoreB }
                return a.name < b.name
            }
    }

    private static func deterministicTrackID(prefix: String, uniqueSeed: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in uniqueSeed.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return "\(prefix)_\(String(hash, radix: 16))"
    }

    // MARK: - Wyzie Provider

    private func fetchFromWyzie(imdbId: String, season: Int?, episode: Int?) async -> [SubtitleTrackItem] {
        var urlComponents = URLComponents(string: "https://sub.wyzie.ru/search")
        var queryItems = [
            URLQueryItem(name: "id", value: imdbId),
            URLQueryItem(name: "language", value: "ar,en")
        ]
        if let s = season, let e = episode {
            queryItems.append(URLQueryItem(name: "season", value: "\(s)"))
            queryItems.append(URLQueryItem(name: "episode", value: "\(e)"))
        }
        urlComponents?.queryItems = queryItems

        guard let url = urlComponents?.url else { return [] }

        do {
            let (data, response) = try await session.data(from: url)
            guard !Task.isCancelled,
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return []
            }

            let items = try JSONDecoder().decode([WyzieSubtitleItem].self, from: data)
            return items.compactMap { item -> SubtitleTrackItem? in
                guard let dlUrlString = item.url, let dlUrl = URL(string: dlUrlString) else { return nil }
                let langCode = item.language?.lowercased() ?? "en"
                let langName = langCode == "ar" ? "Arabic" : "English"
                let stableKey = item.id ?? Self.deterministicTrackID(prefix: "wyzie", uniqueSeed: dlUrlString)
                return SubtitleTrackItem(
                    id: stableKey.hasPrefix("wyzie_") ? stableKey : "wyzie_\(stableKey)",
                    name: item.title ?? "\(langName) Subtitle",
                    language: langName,
                    languageCode: langCode,
                    source: .wyzie,
                    downloadURL: dlUrl,
                    releaseInfo: item.title,
                    hearingImpaired: false,
                    isEmbedded: false,
                    embeddedTrackId: nil
                )
            }
        } catch {
            return []
        }
    }

    // MARK: - SubDL Provider

    private func fetchFromSubDL(imdbId: String, apiKey: String, season: Int?, episode: Int?) async -> [SubtitleTrackItem] {
        guard !apiKey.isEmpty else { return [] }

        var urlComponents = URLComponents(string: "https://api.subdl.com/api/v1/subtitles")
        var queryItems = [
            URLQueryItem(name: "api_key", value: apiKey),
            URLQueryItem(name: "imdb_id", value: imdbId),
            URLQueryItem(name: "languages", value: "ar,en")
        ]
        if let s = season, let e = episode {
            queryItems.append(URLQueryItem(name: "type", value: "tv"))
            queryItems.append(URLQueryItem(name: "season_number", value: "\(s)"))
            queryItems.append(URLQueryItem(name: "episode_number", value: "\(e)"))
        } else {
            queryItems.append(URLQueryItem(name: "type", value: "movie"))
        }
        urlComponents?.queryItems = queryItems

        guard let url = urlComponents?.url else { return [] }

        do {
            let (data, response) = try await session.data(from: url)
            guard !Task.isCancelled,
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return []
            }

            let responseObj = try JSONDecoder().decode(SubDLResponse.self, from: data)
            let subList = responseObj.subtitles ?? responseObj.results?.first?.subtitles ?? []

            return subList.compactMap { item -> SubtitleTrackItem? in
                guard let subUrlStr = item.url else { return nil }
                let fullUrlStr = subUrlStr.hasPrefix("http") ? subUrlStr : "https://dl.subdl.com\(subUrlStr)"
                guard let dlUrl = URL(string: fullUrlStr) else { return nil }

                let lang = item.lang ?? "Arabic"
                let langCode = lang.lowercased().contains("arab") ? "ar" : "en"

                return SubtitleTrackItem(
                    id: Self.deterministicTrackID(prefix: "subdl", uniqueSeed: fullUrlStr),
                    name: item.name ?? item.releaseName ?? "SubDL Subtitle",
                    language: lang,
                    languageCode: langCode,
                    source: .subdl,
                    downloadURL: dlUrl,
                    releaseInfo: item.releaseName,
                    hearingImpaired: item.hi ?? false,
                    isEmbedded: false,
                    embeddedTrackId: nil
                )
            }
        } catch {
            return []
        }
    }

    // MARK: - OpenSubtitles Provider

    private func fetchFromOpenSubtitles(imdbId: String, apiKey: String, season: Int?, episode: Int?) async -> [SubtitleTrackItem] {
        guard !apiKey.isEmpty else { return [] }

        let cleanImdbNumeric = imdbId.replacingOccurrences(of: "tt", with: "")
        var urlComponents = URLComponents(string: "https://api.opensubtitles.com/api/v1/subtitles")
        var queryItems = [
            URLQueryItem(name: "imdb_id", value: cleanImdbNumeric),
            URLQueryItem(name: "languages", value: "ar,en")
        ]
        if let s = season, let e = episode {
            queryItems.append(URLQueryItem(name: "season_number", value: "\(s)"))
            queryItems.append(URLQueryItem(name: "episode_number", value: "\(e)"))
        }
        urlComponents?.queryItems = queryItems

        guard let url = urlComponents?.url else { return [] }

        var request = URLRequest(url: url)
        request.addValue(apiKey, forHTTPHeaderField: "Api-Key")
        request.addValue("AuraTV v1.0", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            guard !Task.isCancelled,
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return []
            }

            let result = try JSONDecoder().decode(OpenSubtitlesResponse.self, from: data)
            guard let items = result.data else { return [] }

            return items.compactMap { item -> SubtitleTrackItem? in
                guard let file = item.attributes?.files?.first, let fileId = file.fileId else { return nil }
                let langCode = item.attributes?.language?.lowercased() ?? "en"
                let langName = langCode == "ar" ? "Arabic" : "English"
                let release = item.attributes?.release ?? file.fileName
                let downloadUrl = URL(string: "https://api.opensubtitles.com/api/v1/download?file_id=\(fileId)")

                return SubtitleTrackItem(
                    id: "opensub_\(item.id ?? "\(fileId)")",
                    name: release ?? "\(langName) Subtitle",
                    language: langName,
                    languageCode: langCode,
                    source: .openSubtitles,
                    downloadURL: downloadUrl,
                    releaseInfo: release,
                    hearingImpaired: item.attributes?.hearingImpaired ?? false,
                    isEmbedded: false,
                    embeddedTrackId: nil,
                    openSubtitlesFileId: fileId
                )
            }
        } catch {
            return []
        }
    }

    // MARK: - Download & Parse Subtitles

    struct LoadedSubtitleTrack: Sendable {
        let cues: [AuraSubtitleCue]
        let rawASSContent: String?
    }

    /// Download external subtitle file and parse into structured cues
    func loadAndParseCues(for track: SubtitleTrackItem) async throws -> [AuraSubtitleCue] {
        try await loadSubtitleTrack(for: track).cues
    }

    /// Streams bytes from an `AsyncSequence` (such as `URLSession.AsyncBytes`) while enforcing
    /// `maxBytes` during receipt for both declared and unknown/chunked content lengths.
    nonisolated static func readBoundedBytes<S: AsyncSequence>(
        from byteStream: S,
        expectedContentLength: Int64 = -1,
        maxBytes: Int = SubtitleService.maxDownloadBytes
    ) async throws -> Data where S.Element == UInt8 {
        try Task.checkCancellation()
        guard maxBytes >= 0 else {
            throw SubtitleLoadError.payloadTooLarge(limitBytes: 0)
        }
        if expectedContentLength > Int64(maxBytes) {
            throw SubtitleLoadError.payloadTooLarge(limitBytes: maxBytes)
        }

        var output = Data()
        if expectedContentLength > 0 {
            output.reserveCapacity(min(Int(expectedContentLength), maxBytes))
        }

        let chunkCapacity = 16_384
        var chunk = [UInt8]()
        chunk.reserveCapacity(chunkCapacity)
        var totalReceived = 0

        var iterator = byteStream.makeAsyncIterator()
        while let byte = try await iterator.next() {
            totalReceived += 1
            if totalReceived > maxBytes {
                throw SubtitleLoadError.payloadTooLarge(limitBytes: maxBytes)
            }
            chunk.append(byte)
            if chunk.count == chunkCapacity {
                try Task.checkCancellation()
                output.append(contentsOf: chunk)
                chunk.removeAll(keepingCapacity: true)
            }
        }

        try Task.checkCancellation()
        if !chunk.isEmpty {
            output.append(contentsOf: chunk)
        }
        return output
    }

    /// Performs a streaming bounded HTTP download that cancels the underlying `URLSessionTask`
    /// immediately on non-2xx responses, oversized `Content-Length` headers, oversized chunked streams,
    /// or parent task cancellation.
    nonisolated static func downloadBoundedData(
        for request: URLRequest,
        using activeSession: URLSession,
        maxBytes: Int
    ) async throws -> Data {
        try Task.checkCancellation()
        let asyncBytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (asyncBytes, response) = try await activeSession.bytes(for: request)
        } catch {
            if Task.isCancelled {
                throw CancellationError()
            }
            throw error
        }

        do {
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                asyncBytes.task.cancel()
                throw URLError(.badServerResponse)
            }
            let headerLength = http.value(forHTTPHeaderField: "Content-Length")
                .flatMap { Int64($0.trimmingCharacters(in: .whitespaces)) }
            let declaredLength = max(response.expectedContentLength, headerLength ?? -1)
            if declaredLength > Int64(maxBytes) {
                asyncBytes.task.cancel()
                throw SubtitleLoadError.payloadTooLarge(limitBytes: maxBytes)
            }
            return try await readBoundedBytes(
                from: asyncBytes,
                expectedContentLength: declaredLength,
                maxBytes: maxBytes
            )
        } catch {
            asyncBytes.task.cancel()
            if Task.isCancelled {
                throw CancellationError()
            }
            throw error
        }
    }

    func loadSubtitleTrack(
        for track: SubtitleTrackItem,
        cacheDirectoryOverride: URL? = nil,
        sessionOverride: URLSession? = nil,
        maxDownloadBytesOverride: Int = SubtitleService.maxDownloadBytes,
        dataFetcher: (@Sendable (SubtitleTrackItem) async throws -> Data)? = nil
    ) async throws -> LoadedSubtitleTrack {
        try Task.checkCancellation()
        let openSubKey = openSubtitlesApiKey
        let activeSession = sessionOverride ?? session
        let activeMaxDownloadBytes = max(1, maxDownloadBytesOverride)
        let activeCacheDir = cacheDirectoryOverride ?? cacheDirectory
        let safeId = track.id.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        let cacheFile = activeCacheDir.appendingPathComponent("\(safeId).v2.subcache")
        let isArabicHint = SubtitleLanguageMatcher.isArabic(code: track.languageCode, name: track.language)

        let cachedContent: String? = try await AuraBackgroundWork.run(priority: .userInitiated) {
            try Task.checkCancellation()
            guard FileManager.default.fileExists(atPath: cacheFile.path) else {
                return nil
            }
            let cachedData = try Data(contentsOf: cacheFile)
            try Task.checkCancellation()
            guard cachedData.count <= Self.maxDecompressedBytes else {
                try? FileManager.default.removeItem(at: cacheFile)
                return nil
            }
            return ArabicSubtitleSanitizer.decodeText(from: cachedData)
        }

        let rawContent: String
        if let cachedContent, !cachedContent.isEmpty {
            rawContent = cachedContent
        } else {
            let downloadData: Data
            if let dataFetcher {
                downloadData = try await dataFetcher(track)
                try Task.checkCancellation()
            } else if track.source == .openSubtitles, let fileId = track.openSubtitlesFileId, !openSubKey.isEmpty,
               let downloadEndpoint = URL(string: "https://api.opensubtitles.com/api/v1/download") {
                var postReq = URLRequest(url: downloadEndpoint)
                postReq.httpMethod = "POST"
                postReq.addValue(openSubKey, forHTTPHeaderField: "Api-Key")
                postReq.addValue("AuraTV v1.0", forHTTPHeaderField: "User-Agent")
                postReq.addValue("application/json", forHTTPHeaderField: "Content-Type")
                postReq.addValue("application/json", forHTTPHeaderField: "Accept")
                let body = ["file_id": fileId]
                postReq.httpBody = try? JSONSerialization.data(withJSONObject: body)

                let postData = try await Self.downloadBoundedData(
                    for: postReq,
                    using: activeSession,
                    maxBytes: Self.maxMetadataResponseBytes
                )

                let dlResult = try JSONDecoder().decode(OpenSubtitlesDownloadResponse.self, from: postData)
                guard let link = dlResult.link,
                      let directUrl = URL(string: link),
                      let directScheme = directUrl.scheme?.lowercased(),
                      directScheme == "http" || directScheme == "https" else {
                    throw URLError(.cannotParseResponse)
                }

                downloadData = try await Self.downloadBoundedData(
                    for: URLRequest(url: directUrl),
                    using: activeSession,
                    maxBytes: activeMaxDownloadBytes
                )
            } else {
                guard let url = track.downloadURL else {
                    return LoadedSubtitleTrack(cues: [], rawASSContent: nil)
                }
                guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                    throw URLError(.unsupportedURL)
                }
                var request = URLRequest(url: url)
                if track.source == .openSubtitles && !openSubKey.isEmpty {
                    request.addValue(openSubKey, forHTTPHeaderField: "Api-Key")
                    request.addValue("AuraTV v1.0", forHTTPHeaderField: "User-Agent")
                }

                downloadData = try await Self.downloadBoundedData(
                    for: request,
                    using: activeSession,
                    maxBytes: activeMaxDownloadBytes
                )
            }

            guard downloadData.count <= activeMaxDownloadBytes else {
                throw SubtitleLoadError.payloadTooLarge(limitBytes: activeMaxDownloadBytes)
            }

            let rawPayload = downloadData
            let destCacheFile = cacheFile
            rawContent = try await AuraBackgroundWork.run(priority: .userInitiated) { [weak self] in
                try Task.checkCancellation()
                var payload = rawPayload
                if payload.count > 4 && payload.prefix(4) == Data([0x50, 0x4B, 0x03, 0x04]) {
                    guard let self else { throw CancellationError() }
                    guard let extractedData = try self.extractSubtitleDataFromZip(payload) else {
                        throw SubtitleLoadError.malformedArchive
                    }
                    payload = extractedData
                }
                try Task.checkCancellation()
                guard payload.count <= Self.maxDecompressedBytes else {
                    throw SubtitleLoadError.payloadTooLarge(limitBytes: Self.maxDecompressedBytes)
                }
                let decoded = ArabicSubtitleSanitizer.decodeText(from: payload)
                try Task.checkCancellation()
                if !decoded.isEmpty {
                    let parentDir = destCacheFile.deletingLastPathComponent()
                    try? FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
                    // Only commit atomic cache file when task has not been cancelled
                    try Task.checkCancellation()
                    try? decoded.write(to: destCacheFile, atomically: true, encoding: .utf8)
                }
                return decoded
            }
        }

        try Task.checkCancellation()
        return try await AuraBackgroundWork.run(priority: .userInitiated) { [weak self] in
            try Task.checkCancellation()
            guard let self else { throw CancellationError() }
            if self.isASSScript(rawContent) {
                let sanitizedASS = ArabicSubtitleSanitizer.sanitizeExternalASSContent(rawContent)
                try Task.checkCancellation()
                let cues = self.parseASS(sanitizedASS, isArabicHint: isArabicHint)
                try Task.checkCancellation()
                return LoadedSubtitleTrack(cues: cues, rawASSContent: sanitizedASS)
            } else {
                let cues = self.parseSRTorVTT(rawContent, isArabicHint: isArabicHint)
                try Task.checkCancellation()
                return LoadedSubtitleTrack(cues: cues, rawASSContent: nil)
            }
        }
    }

    // MARK: - Zip Extraction Helper (SubDL ZIP Support with Decompression & Entry Limits)

    func extractSubtitleDataFromZip(
        _ data: Data,
        maxOutputBytes: Int = SubtitleService.maxDecompressedBytes
    ) throws -> Data? {
        var offset = 0
        var entriesVisited = 0
        while offset + 30 <= data.count {
            try Task.checkCancellation()
            entriesVisited += 1
            guard entriesVisited <= Self.maxZipEntries else {
                throw SubtitleLoadError.malformedArchive
            }

            let sig = data.subdata(in: offset..<offset+4)
            if sig != Data([0x50, 0x4B, 0x03, 0x04]) {
                break
            }

            let compressionMethod = data.subdata(in: offset+8..<offset+10).withUnsafeBytes { $0.load(as: UInt16.self) }
            let compressedSizeU32 = data.subdata(in: offset+18..<offset+22).withUnsafeBytes { $0.load(as: UInt32.self) }
            let uncompressedSizeU32 = data.subdata(in: offset+22..<offset+26).withUnsafeBytes { $0.load(as: UInt32.self) }
            let fileNameLen = Int(data.subdata(in: offset+26..<offset+28).withUnsafeBytes { $0.load(as: UInt16.self) })
            let extraFieldLen = Int(data.subdata(in: offset+28..<offset+30).withUnsafeBytes { $0.load(as: UInt16.self) })

            let compressedSize = Int(compressedSizeU32)
            let uncompressedSize = Int(uncompressedSizeU32)
            let fileDataStart = offset + 30 + fileNameLen + extraFieldLen
            guard compressedSize >= 0,
                  fileDataStart >= offset + 30,
                  fileDataStart <= data.count,
                  compressedSize <= data.count - fileDataStart else {
                throw SubtitleLoadError.malformedArchive
            }

            let fileNameData = data.subdata(in: offset+30..<offset+30+fileNameLen)
            let fileName = String(data: fileNameData, encoding: .utf8) ?? ""

            let lowerName = fileName.lowercased()
            if lowerName.hasSuffix(".srt") || lowerName.hasSuffix(".vtt") || lowerName.hasSuffix(".ass") || lowerName.hasSuffix(".ssa") || lowerName.hasSuffix(".sub") {
                if uncompressedSize > maxOutputBytes {
                    throw SubtitleLoadError.payloadTooLarge(limitBytes: maxOutputBytes)
                }
                let fileCompressedData = data.subdata(in: fileDataStart..<fileDataStart+compressedSize)
                if compressionMethod == 0 {
                    guard fileCompressedData.count <= maxOutputBytes else {
                        throw SubtitleLoadError.payloadTooLarge(limitBytes: maxOutputBytes)
                    }
                    return fileCompressedData
                } else if compressionMethod == 8 {
                    #if canImport(zlib)
                    if let decompressed = try decompressRawDeflate(
                        fileCompressedData,
                        expectedSize: uncompressedSize,
                        maxOutputBytes: maxOutputBytes
                    ) {
                        return decompressed
                    }
                    #endif
                    throw SubtitleLoadError.malformedArchive
                }
            }

            offset = fileDataStart + compressedSize
        }
        return nil
    }

    #if canImport(zlib)
    private func decompressRawDeflate(
        _ data: Data,
        expectedSize: Int,
        maxOutputBytes: Int
    ) throws -> Data? {
        if expectedSize > maxOutputBytes {
            throw SubtitleLoadError.payloadTooLarge(limitBytes: maxOutputBytes)
        }

        var stream = z_stream()
        var status = inflateInit2_(&stream, -15, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard status == Z_OK else { return nil }
        defer { inflateEnd(&stream) }

        let chunkSize = 64 * 1024

        return try data.withUnsafeBytes { rawIn -> Data? in
            guard let inPtr = rawIn.baseAddress?.assumingMemoryBound(to: Bytef.self) else { return nil }
            stream.next_in = UnsafeMutablePointer(mutating: inPtr)
            stream.avail_in = uInt(data.count)

            var outputData = Data()
            if expectedSize > 0 {
                outputData.reserveCapacity(min(expectedSize, maxOutputBytes))
            }
            var buffer = [UInt8](repeating: 0, count: chunkSize)

            while stream.avail_in > 0 || status == Z_OK {
                try Task.checkCancellation()
                var bytesWritten = 0
                buffer.withUnsafeMutableBytes { rawOut in
                    guard let outPtr = rawOut.baseAddress?.assumingMemoryBound(to: Bytef.self) else { return }
                    stream.next_out = outPtr
                    stream.avail_out = uInt(chunkSize)

                    status = inflate(&stream, Z_NO_FLUSH)
                    bytesWritten = chunkSize - Int(stream.avail_out)
                }

                if bytesWritten > 0 {
                    if outputData.count + bytesWritten > maxOutputBytes {
                        throw SubtitleLoadError.payloadTooLarge(limitBytes: maxOutputBytes)
                    }
                    outputData.append(contentsOf: buffer.prefix(bytesWritten))
                }

                if status == Z_STREAM_END { break }
                if status == Z_BUF_ERROR && stream.avail_in == 0 { break }
                if status != Z_OK && status != Z_BUF_ERROR { return nil }
            }

            return outputData.isEmpty ? nil : outputData
        }
    }
    #endif

    // MARK: - SRT / VTT Parser

    /// Parses raw SRT or WebVTT content into [AuraSubtitleCue]
    func parseSRTorVTT(_ content: String, isArabicHint: Bool = false) -> [AuraSubtitleCue] {
        var cues: [AuraSubtitleCue] = []

        // Normalize line breaks
        let normalized = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        // Split by empty lines
        let blocks = normalized.components(separatedBy: "\n\n")
        cues.reserveCapacity(min(blocks.count, Self.maxCueCount))
        var cueIndex = 1
        let timeRegex = Self.srtTimestampRegex

        for (blockIdx, block) in blocks.enumerated() {
            if blockIdx & 0xFF == 0, Task.isCancelled { break }
            if cues.count >= Self.maxCueCount { break }
            let lines = block.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")
            guard !lines.isEmpty else { continue }

            // Find line with timestamp
            let timeLineIndex = lines.firstIndex { line in
                guard line.contains("-->"), let timeRegex else { return false }
                let range = NSRange(line.startIndex..., in: line)
                return timeRegex.firstMatch(in: line, options: [], range: range) != nil
            }

            guard let tIndex = timeLineIndex else { continue }

            let timeLine = lines[tIndex]

            // Extract start & end times
            let parts = timeLine.components(separatedBy: "-->")
            guard parts.count >= 2 else { continue }

            let startStr = parts[0].trimmingCharacters(in: .whitespaces)
            let endStr = parts[1].trimmingCharacters(in: .whitespaces).components(separatedBy: " ").first ?? ""

            guard let startTime = parseTimestamp(startStr),
                  let endTime = parseTimestamp(endStr),
                  startTime.isFinite, endTime.isFinite, endTime > startTime else { continue }

            // Content lines (all lines after timestamp line) — strip inline formatting markup while preserving raw
            // punctuation so Fix RTL and Fix Reversed Punctuation remain independently controllable at render time.
            let textLines = lines.dropFirst(tIndex + 1)
            let rawText = textLines.joined(separator: "\n")
            let cleanedText = ArabicSubtitleSanitizer.stripInlineFormattingTags(rawText)

            guard !cleanedText.isEmpty else { continue }

            let isArabic = isArabicHint || containsArabic(cleanedText)

            let cue = AuraSubtitleCue(
                id: cueIndex,
                startTime: startTime,
                endTime: endTime,
                text: cleanedText,
                processedText: nil,
                isArabic: isArabic
            )

            cues.append(cue)
            cueIndex += 1
        }

        return cues
    }

    // MARK: - ASS / SSA Detector & Plain Cue Parser

    func isASSScript(_ content: String) -> Bool {
        let lower = content.prefix(4096).lowercased()
        return (lower.contains("[script info]") && lower.contains("[events]"))
            || content.contains("Dialogue:")
    }

    /// Parses ASS/SSA `Dialogue:` events into `[AuraSubtitleCue]` for sync-to-line & auto-sync correlation
    func parseASS(_ content: String, isArabicHint: Bool = false) -> [AuraSubtitleCue] {
        var cues: [AuraSubtitleCue] = []
        let normalized = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var formatColumns: [String] = ["Layer", "Start", "End", "Style", "Name", "MarginL", "MarginR", "MarginV", "Effect", "Text"]
        var inEvents = false
        var cueIndex = 1

        for (lineIdx, rawLine) in normalized.components(separatedBy: "\n").enumerated() {
            if lineIdx & 0xFF == 0, Task.isCancelled { break }
            if cues.count >= Self.maxCueCount { break }
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("[") {
                inEvents = line.lowercased() == "[events]"
                continue
            }
            guard inEvents || line.hasPrefix("Dialogue:") else { continue }

            if line.lowercased().hasPrefix("format:") {
                let spec = line.dropFirst("format:".count)
                formatColumns = spec.split(separator: ",").map {
                    $0.trimmingCharacters(in: .whitespaces).lowercased()
                }
                continue
            }

            guard line.lowercased().hasPrefix("dialogue:") else { continue }
            let body = String(line.dropFirst("dialogue:".count)).trimmingCharacters(in: .whitespaces)
            let maxSplits = max(0, formatColumns.count - 1)
            let fields = body.split(separator: ",", maxSplits: maxSplits, omittingEmptySubsequences: false)
                .map { String($0) }
            guard fields.count == formatColumns.count else { continue }

            guard let startIdx = formatColumns.firstIndex(of: "start"),
                  let endIdx = formatColumns.firstIndex(of: "end"),
                  let textIdx = formatColumns.firstIndex(of: "text"),
                  let startTime = parseTimestamp(fields[startIdx]),
                  let endTime = parseTimestamp(fields[endIdx]) else {
                continue
            }

            let cleanedText = ArabicSubtitleSanitizer.stripInlineFormattingTags(fields[textIdx])
            guard !cleanedText.isEmpty else { continue }

            cues.append(AuraSubtitleCue(
                id: cueIndex,
                startTime: startTime,
                endTime: endTime,
                text: cleanedText,
                processedText: nil,
                isArabic: isArabicHint || containsArabic(cleanedText)
            ))
            cueIndex += 1
        }

        return cues.sorted { $0.startTime < $1.startTime }
    }

    // MARK: - Helper Functions

    /// Convert "00:01:23,456" or "01:23.456" to seconds
    private func parseTimestamp(_ str: String) -> TimeInterval? {
        let clean = str.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        let parts = clean.components(separatedBy: ":")

        if parts.count == 3 {
            guard let h = Double(parts[0]),
                  let m = Double(parts[1]),
                  let s = Double(parts[2]) else { return nil }
            return (h * 3600.0) + (m * 60.0) + s
        } else if parts.count == 2 {
            guard let m = Double(parts[0]),
                  let s = Double(parts[1]) else { return nil }
            return (m * 60.0) + s
        }
        return nil
    }

    /// Strip HTML and ASS/SSA tags
    private func cleanSubtitleFormatting(_ text: String) -> String {
        ArabicSubtitleSanitizer.stripInlineFormattingTags(text)
    }

    /// Check if text contains Arabic Unicode characters
    private func containsArabic(_ text: String) -> Bool {
        ArabicSubtitleSanitizer.containsArabic(text)
    }
}
