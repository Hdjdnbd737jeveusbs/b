import Foundation

// MARK: - Stremio Manifest

struct StremioManifest: Codable, Sendable {
    let id: String?
    let name: String?
    let description: String?
    let version: String?
    let catalogs: [StremioCatalog]?
    let resources: [StremioResource]?
    let types: [String]?
    let idPrefixes: [String]?

    private enum CodingKeys: String, CodingKey {
        case id, name, description, version, catalogs, resources, types, idPrefixes
    }

    init(
        id: String? = nil,
        name: String? = nil,
        description: String? = nil,
        version: String? = nil,
        catalogs: [StremioCatalog]? = nil,
        resources: [StremioResource]? = nil,
        types: [String]? = nil,
        idPrefixes: [String]? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.version = version
        self.catalogs = catalogs
        self.resources = resources
        self.types = types
        self.idPrefixes = idPrefixes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id)
        self.name = try container.decodeIfPresent(String.self, forKey: .name)
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.version = try container.decodeIfPresent(String.self, forKey: .version)
        self.catalogs = Self.decodeLossyArray(StremioCatalog.self, from: container, forKey: .catalogs)
        self.resources = Self.decodeLossyArray(StremioResource.self, from: container, forKey: .resources)
        self.types = try? container.decodeIfPresent([String].self, forKey: .types)
        self.idPrefixes = try? container.decodeIfPresent([String].self, forKey: .idPrefixes)
    }

    private static func decodeLossyArray<T: Decodable>(
        _ type: T.Type,
        from container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) -> [T]? {
        guard var arrayContainer = try? container.nestedUnkeyedContainer(forKey: key) else {
            return nil
        }
        var items: [T] = []
        while !arrayContainer.isAtEnd {
            if let decoded = try? arrayContainer.decode(T.self) {
                items.append(decoded)
            } else {
                _ = try? arrayContainer.decode(JSONSkipValue.self)
            }
        }
        return items
    }
}

private struct JSONSkipValue: Decodable {}

struct StremioCatalogExtra: Codable, Hashable, Sendable {
    let name: String?
    let isRequired: Bool?
    let options: [String]?

    private enum CodingKeys: String, CodingKey {
        case name, isRequired, options
    }

    init(name: String? = nil, isRequired: Bool? = nil, options: [String]? = nil) {
        self.name = name
        self.isRequired = isRequired
        self.options = options
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let nameStr = try? single.decode(String.self) {
            self.name = nameStr
            self.isRequired = nil
            self.options = nil
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try? container.decodeIfPresent(String.self, forKey: .name)
        self.isRequired = try? container.decodeIfPresent(Bool.self, forKey: .isRequired)
        self.options = try? container.decodeIfPresent([String].self, forKey: .options)
    }
}

struct StremioCatalog: Codable, Hashable, Sendable {
    let type: String?
    let id: String?
    let name: String?
    let extra: [StremioCatalogExtra]?
    let extraSupported: [String]?
    let extraRequired: [String]?

    private enum CodingKeys: String, CodingKey {
        case type, id, name, extra, extraSupported, extraRequired
    }

    init(
        type: String? = nil,
        id: String? = nil,
        name: String? = nil,
        extra: [StremioCatalogExtra]? = nil,
        extraSupported: [String]? = nil,
        extraRequired: [String]? = nil
    ) {
        self.type = type
        self.id = id
        self.name = name
        self.extra = extra
        self.extraSupported = extraSupported
        self.extraRequired = extraRequired
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.type = try? container.decodeIfPresent(String.self, forKey: .type)
        self.id = try? container.decodeIfPresent(String.self, forKey: .id)
        self.name = try? container.decodeIfPresent(String.self, forKey: .name)
        self.extra = try? container.decodeIfPresent([StremioCatalogExtra].self, forKey: .extra)
        self.extraSupported = try? container.decodeIfPresent([String].self, forKey: .extraSupported)
        self.extraRequired = try? container.decodeIfPresent([String].self, forKey: .extraRequired)
    }
}

struct StremioResource: Codable, Sendable {
    let name: String?
    let types: [String]?
    let idPrefixes: [String]?

    enum CodingKeys: String, CodingKey {
        case name
        case types
        case idPrefixes
    }

    init(name: String? = nil, types: [String]? = nil, idPrefixes: [String]? = nil) {
        self.name = name
        self.types = types
        self.idPrefixes = idPrefixes
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let rawName = try? single.decode(String.self) {
            self.name = rawName
            self.types = nil
            self.idPrefixes = nil
            return
        }

        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try? container.decodeIfPresent(String.self, forKey: .name)
        self.types = try? container.decodeIfPresent([String].self, forKey: .types)
        self.idPrefixes = try? container.decodeIfPresent([String].self, forKey: .idPrefixes)
    }
}

// MARK: - Stremio Stream Response

struct StremioStreamResponse: Codable {
    let streams: [StremioStream]?
}

struct StremioStream: Codable, Identifiable, Hashable, Sendable {
    let name: String?
    let title: String?
    let description: String?
    let url: String?
    let infoHash: String?
    let fileIdx: Int?
    let behaviorHints: StreamBehaviorHints?
    private let cachedParsedInfo: ParsedStreamInfo?

    enum CodingKeys: String, CodingKey {
        case name, title, description, url, infoHash, fileIdx, behaviorHints
    }

    init(
        name: String? = nil,
        title: String? = nil,
        description: String? = nil,
        url: String? = nil,
        infoHash: String? = nil,
        fileIdx: Int? = nil,
        behaviorHints: StreamBehaviorHints? = nil
    ) {
        self.name = name
        self.title = title
        self.description = description
        self.url = url
        self.infoHash = infoHash
        self.fileIdx = fileIdx
        self.behaviorHints = behaviorHints
        self.cachedParsedInfo = ParsedStreamInfo(name: name, title: title, description: description, behaviorHints: behaviorHints)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let n = try c.decodeIfPresent(String.self, forKey: .name)
        let t = try c.decodeIfPresent(String.self, forKey: .title)
        let d = try c.decodeIfPresent(String.self, forKey: .description)
        let u = try c.decodeIfPresent(String.self, forKey: .url)
        let ih = try c.decodeIfPresent(String.self, forKey: .infoHash)
        let fi = try c.decodeIfPresent(Int.self, forKey: .fileIdx)
        let bh = try c.decodeIfPresent(StreamBehaviorHints.self, forKey: .behaviorHints)
        self.init(name: n, title: t, description: d, url: u, infoHash: ih, fileIdx: fi, behaviorHints: bh)
    }

    var id: String {
        url ?? infoHash ?? "\(name ?? "")_\(title ?? "")_\(description ?? "")"
    }

    /// Clean combined description/title text shown in stream rows (precomputed during off-MainActor decode)
    var displayDetails: String {
        parsedInfo.displayDetails
    }

    /// Returns cached stream metadata (precomputed off MainActor during JSON decoding)
    var parsedInfo: ParsedStreamInfo {
        cachedParsedInfo ?? ParsedStreamInfo(name: name, title: title, description: description, behaviorHints: behaviorHints)
    }
}

struct StreamBehaviorHints: Codable, Hashable, Sendable {
    let bingeGroup: String?
    let filename: String?
    let videoSize: Int?

    /// Video size formatted as human-readable string
    var formattedSize: String? {
        guard let size = videoSize, size > 0 else { return nil }
        let gb = Double(size) / 1_073_741_824.0
        if gb >= 1.0 {
            return String(format: "%.1f GB", gb)
        }
        let mb = Double(size) / 1_048_576.0
        return String(format: "%.0f MB", mb)
    }
}

// MARK: - Parsed Stream Info

struct ParsedStreamInfo: Hashable, Sendable {
    private static let fileSizeRegex = try? NSRegularExpression(pattern: #"(\d+\.?\d*)\s*(TB|GB|MB)"#, options: .caseInsensitive)

    let resolution: StreamResolution
    let hdrType: StreamHDR?
    let releaseType: String?
    let audioCodec: String?
    let fileSize: String?
    let isCached: Bool
    let providerName: String?
    let qualitySortOrder: Int
    let displayDetails: String

    init(name: String?, title: String?, description: String? = nil, behaviorHints: StreamBehaviorHints? = nil) {
        let combinedOriginal = [name, title, description, behaviorHints?.filename]
            .compactMap { $0 }
            .joined(separator: " ")
        let combined = combinedOriginal.uppercased()

        self.displayDetails = [title, description]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " • ")

        // Resolution
        if combined.contains("2160") || combined.contains("4K") || combined.contains("UHD") {
            self.resolution = .uhd4k
            self.qualitySortOrder = 0
        } else if combined.contains("1080") {
            self.resolution = .fhd1080p
            self.qualitySortOrder = 1
        } else if combined.contains("720") {
            self.resolution = .hd720p
            self.qualitySortOrder = 2
        } else if combined.contains("480") {
            self.resolution = .sd480p
            self.qualitySortOrder = 3
        } else {
            self.resolution = .unknown
            self.qualitySortOrder = 4
        }

        // Source / Release Type (REMUX, BluRay, WEB-DL)
        if combined.contains("REMUX") {
            self.releaseType = "REMUX"
        } else if combined.contains("BLURAY") || combined.contains("BLU-RAY") || combined.contains("BDRIP") || combined.contains("BRRIP") {
            self.releaseType = "BluRay"
        } else if combined.contains("WEB-DL") || combined.contains("WEBDL") || combined.contains("WEB.DL") {
            self.releaseType = "WEB-DL"
        } else if combined.contains("WEBRIP") || combined.contains("WEB-RIP") {
            self.releaseType = "WEBRip"
        } else {
            self.releaseType = nil
        }

        // HDR
        if combined.contains("HDR10+") || combined.contains("HDR10PLUS") {
            self.hdrType = .hdr10Plus
        } else if combined.contains("DOLBY VISION") || combined.contains("DOVI") || combined.range(of: #"\bDV\b"#, options: .regularExpression) != nil || combined.contains("DOLBYVISION") {
            self.hdrType = .dolbyVision
        } else if combined.contains("HDR10") || combined.contains("HDR") {
            self.hdrType = .hdr10
        } else if combined.range(of: #"\bHLG\b"#, options: .regularExpression) != nil {
            self.hdrType = .hlg
        } else {
            self.hdrType = nil
        }

        // Audio
        if combined.contains("ATMOS") {
            self.audioCodec = "Atmos"
        } else if combined.contains("TRUEHD") || combined.contains("TRUE HD") {
            self.audioCodec = "TrueHD"
        } else if combined.contains("DTS-HD") || combined.contains("DTS HD") {
            self.audioCodec = "DTS-HD"
        } else if combined.contains("DTS") {
            self.audioCodec = "DTS"
        } else if combined.contains("DD+") || combined.contains("EAC3") || combined.contains("DDP") || combined.contains("DDPLUS") {
            self.audioCodec = "DD+"
        } else if combined.contains("DD5.1") || combined.contains("AC3") || combined.contains("5.1") {
            self.audioCodec = "5.1"
        } else if combined.contains("AAC") {
            self.audioCodec = "AAC"
        } else {
            self.audioCodec = nil
        }

        // File size
        if let match = Self.fileSizeRegex?.firstMatch(
            in: combinedOriginal,
            range: NSRange(combinedOriginal.startIndex..., in: combinedOriginal)
        ),
           let nr = Range(match.range(at: 1), in: combinedOriginal),
           let ur = Range(match.range(at: 2), in: combinedOriginal) {
            self.fileSize = "\(combinedOriginal[nr]) \(combinedOriginal[ur].uppercased())"
        } else {
            self.fileSize = behaviorHints?.formattedSize
        }

        // Cached (debrid)
        let hasNegativeCache = combined.contains("⏳")
            || combined.contains("🐢")
            || combined.contains("UNCACHED")
            || combined.contains("P2P")
            || combined.contains("[RD DOWNLOAD]")
        self.isCached = !hasNegativeCache && (
            combined.contains("⚡")
            || combined.contains("CACHED")
            || combined.contains("INSTANT")
            || combined.contains("[RD+]")
            || combined.contains("[AD+]")
            || combined.contains("[PM+]")
            || combined.contains("[TB+]")
            || combined.contains("[DL+]")
        )

        // Provider name (first line of `name`)
        self.providerName = name?
            .components(separatedBy: "\n")
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Compact technical badges list for Player HUD top bar
    var techBadges: [String] {
        var list: [String] = []
        if resolution != .unknown { list.append(resolution.displayName) }
        if let hdrType { list.append(hdrType.displayName) }
        if let releaseType { list.append(releaseType) }
        if let audioCodec { list.append(audioCodec) }
        return list
    }
}

// MARK: - Enums

enum StreamResolution: String, Hashable, CaseIterable, Sendable {
    case uhd4k = "4K"
    case fhd1080p = "1080p"
    case hd720p = "720p"
    case sd480p = "480p"
    case unknown = "Unknown"

    var displayName: String { rawValue }
}

enum StreamHDR: String, Hashable, Sendable {
    case hdr10 = "HDR10"
    case hdr10Plus = "HDR10+"
    case hlg = "HLG"
    case dolbyVision = "Dolby Vision"

    var displayName: String { rawValue }
}


// MARK: - Installed JSON Addons (Catalog, Subtitles, Stream, Meta)

enum JSONAddonCapability: String, Codable, CaseIterable, Hashable, Sendable {
    case catalog = "Catalog"
    case subtitles = "Subtitles"
    case stream = "Stream"
    case meta = "Meta"

    var sortOrder: Int {
        switch self {
        case .catalog: return 0
        case .subtitles: return 1
        case .stream: return 2
        case .meta: return 3
        }
    }
}

struct InstalledJSONAddon: Codable, Identifiable, Hashable, Sendable {
    var id: String { url }
    let url: String
    var name: String
    var addonId: String?
    var version: String?
    var description: String?
    var capabilities: [JSONAddonCapability]
    var catalogs: [StremioCatalog]
    var types: [String]
    var idPrefixes: [String]
    var isDirectFeed: Bool
    var isEnabled: Bool
    var addedAt: Date

    init(
        url: String,
        name: String,
        addonId: String? = nil,
        version: String? = nil,
        description: String? = nil,
        capabilities: [JSONAddonCapability],
        catalogs: [StremioCatalog] = [],
        types: [String] = [],
        idPrefixes: [String] = [],
        isDirectFeed: Bool = false,
        isEnabled: Bool = true,
        addedAt: Date = Date()
    ) {
        self.url = url
        self.name = name
        self.addonId = addonId
        self.version = version
        self.description = description
        self.capabilities = capabilities
        self.catalogs = catalogs
        self.types = types
        self.idPrefixes = idPrefixes
        self.isDirectFeed = isDirectFeed
        self.isEnabled = isEnabled
        self.addedAt = addedAt
    }

    func supports(_ capability: JSONAddonCapability) -> Bool {
        capabilities.contains(capability)
    }
}

extension StremioManifest {
    var resolvedCapabilities: [JSONAddonCapability] {
        var set: Set<JSONAddonCapability> = []

        for resource in resources ?? [] {
            switch (resource.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "catalog":
                set.insert(.catalog)
            case "subtitles", "subtitle":
                set.insert(.subtitles)
            case "stream":
                set.insert(.stream)
            case "meta":
                set.insert(.meta)
            default:
                break
            }
        }

        if let catalogs, !catalogs.isEmpty {
            set.insert(.catalog)
        }

        return set.sorted { $0.sortOrder < $1.sortOrder }
    }

    var resolvedIdPrefixes: [String] {
        var prefixes: [String] = idPrefixes ?? []
        for resource in resources ?? [] {
            if let rPrefixes = resource.idPrefixes {
                for p in rPrefixes where !prefixes.contains(p) {
                    prefixes.append(p)
                }
            }
        }
        return prefixes
    }
}

// MARK: - Stremio Catalog & Meta Responses

private enum FlexibleStringDecoding {
    static func decodeStringOrNumber<K: CodingKey>(
        from container: KeyedDecodingContainer<K>,
        forKey key: K
    ) -> String? {
        if let str = try? container.decodeIfPresent(String.self, forKey: key) {
            return str
        }
        if let intVal = try? container.decodeIfPresent(Int.self, forKey: key) {
            return "\(intVal)"
        }
        if let doubleVal = try? container.decodeIfPresent(Double.self, forKey: key) {
            return String(format: "%.1f", doubleVal)
        }
        return nil
    }
}

struct StremioMetaPreview: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let type: String?
    let name: String?
    let title: String?
    let poster: String?
    let posterShape: String?
    let background: String?
    let logo: String?
    let description: String?
    let releaseInfo: String?
    let imdbRating: String?
    let genres: [String]?
    let year: String?

    var displayName: String {
        let candidate = (name?.isEmpty == false ? name : title) ?? ""
        return candidate.isEmpty ? id : candidate
    }

    var normalizedMediaType: String {
        let lower = (type ?? "movie").lowercased()
        if lower == "series" || lower == "tv" || lower == "anime" {
            return "series"
        }
        return "movie"
    }

    var imdbIdIfAvailable: String? {
        if id.lowercased().hasPrefix("tt") {
            return id
        }
        return nil
    }

    var tmdbIdIfAvailable: Int? {
        let lower = id.lowercased()
        if lower.hasPrefix("tmdb:") {
            return Int(lower.replacingOccurrences(of: "tmdb:", with: "").split(separator: ":").first ?? "")
        }
        return Int(id)
    }

    private enum CodingKeys: String, CodingKey {
        case id, type, name, title, poster, posterShape, background, logo, description, releaseInfo, imdbRating, genres, year
    }

    init(
        id: String,
        type: String? = nil,
        name: String? = nil,
        title: String? = nil,
        poster: String? = nil,
        posterShape: String? = nil,
        background: String? = nil,
        logo: String? = nil,
        description: String? = nil,
        releaseInfo: String? = nil,
        imdbRating: String? = nil,
        genres: [String]? = nil,
        year: String? = nil
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.title = title
        self.poster = poster
        self.posterShape = posterShape
        self.background = background
        self.logo = logo
        self.description = description
        self.releaseInfo = releaseInfo
        self.imdbRating = imdbRating
        self.genres = genres
        self.year = year
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? container.decode(String.self, forKey: .id)) ?? UUID().uuidString
        self.type = try? container.decodeIfPresent(String.self, forKey: .type)
        self.name = try? container.decodeIfPresent(String.self, forKey: .name)
        self.title = try? container.decodeIfPresent(String.self, forKey: .title)
        self.poster = try? container.decodeIfPresent(String.self, forKey: .poster)
        self.posterShape = try? container.decodeIfPresent(String.self, forKey: .posterShape)
        self.background = try? container.decodeIfPresent(String.self, forKey: .background)
        self.logo = try? container.decodeIfPresent(String.self, forKey: .logo)
        self.description = try? container.decodeIfPresent(String.self, forKey: .description)
        self.releaseInfo = FlexibleStringDecoding.decodeStringOrNumber(from: container, forKey: .releaseInfo)
        self.imdbRating = FlexibleStringDecoding.decodeStringOrNumber(from: container, forKey: .imdbRating)
        self.genres = try? container.decodeIfPresent([String].self, forKey: .genres)
        self.year = FlexibleStringDecoding.decodeStringOrNumber(from: container, forKey: .year)
    }
}

struct StremioCatalogResponse: Codable, Sendable {
    let metas: [StremioMetaPreview]?
}

struct StremioMetaVideo: Codable, Identifiable, Hashable, Sendable {
    var id: String { rawId ?? "\(season ?? 0):\(episode ?? 0):\(displayTitle)" }
    let rawId: String?
    let title: String?
    let name: String?
    let season: Int?
    let episode: Int?
    let overview: String?
    let thumbnail: String?
    let released: String?

    var displayTitle: String {
        (title?.isEmpty == false ? title : name) ?? "Episode \(episode ?? 0)"
    }

    private enum CodingKeys: String, CodingKey {
        case rawId = "id"
        case title, name, season, episode, overview, thumbnail, released
    }
}

/// A separate, deterministic local identity for the existing watch-history and watchlist stores.
enum AuraAddonSeriesIdentity {
    static func localID(for seriesID: String) -> Int {
        let hash = seriesID.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        return -Int((hash & 0x3FFF_FFFF_FFFF_FFFF) + 1)
    }

    static func remember(_ item: StremioMetaPreview) {
        if let data = try? JSONEncoder().encode(item) {
            UserDefaults.standard.set(data, forKey: "auratv.addonSeries.\(localID(for: item.id))")
        }
    }

    static func item(forLocalID id: Int) -> StremioMetaPreview? {
        guard id < 0, let data = UserDefaults.standard.data(forKey: "auratv.addonSeries.\(id)"),
              let item = try? JSONDecoder().decode(StremioMetaPreview.self, from: data),
              localID(for: item.id) == id else { return nil }
        return item
    }
}

/// A playable episode resolved from addon metadata, not from a TMDB series lookup.
struct AuraAddonEpisode: Identifiable, Hashable, Sendable {
    let id: String
    let season: Int
    let number: Int
    let video: StremioMetaVideo

    static func resolve(_ videos: [StremioMetaVideo], seriesID: String) -> [Self] {
        let imdbNumber = seriesID.dropFirst(2)
        let canDeriveIMDbID = seriesID.hasPrefix("tt") && !imdbNumber.isEmpty
            && imdbNumber.utf8.allSatisfy { (48...57).contains($0) }
        var seen = Set<String>()
        return videos.compactMap { video -> Self? in
            let providedID = video.rawId?.trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = providedID?.split(separator: ":", omittingEmptySubsequences: false) ?? []
            let canReadIMDbCoordinates = canDeriveIMDbID && parts.count == 3 && parts[0] == seriesID
            let idSeason = canReadIMDbCoordinates ? Int(parts[1]) : nil
            let idEpisode = canReadIMDbCoordinates ? Int(parts[2]) : nil
            guard let season = video.season ?? idSeason, season >= 0,
                  let number = video.episode ?? idEpisode, number >= 0 else { return nil }
            if let idSeason, let idEpisode, idSeason != season || idEpisode != number { return nil }

            // Keep provider-specific IDs intact. Only derive the documented IMDb episode ID.
            let streamID: String
            if let providedID, !providedID.isEmpty, providedID != seriesID {
                streamID = providedID
            } else if canDeriveIMDbID {
                streamID = "\(seriesID):\(season):\(number)"
            } else {
                return nil
            }
            guard seen.insert(streamID).inserted else { return nil }
            return Self(id: streamID, season: season, number: number, video: video)
        }.sorted {
            if $0.season != $1.season { return $0.season < $1.season }
            if $0.number != $1.number { return $0.number < $1.number }
            return $0.id < $1.id
        }
    }
}

struct StremioMeta: Codable, Hashable, Sendable {
    let id: String?
    let type: String?
    let name: String?
    let poster: String?
    let background: String?
    let logo: String?
    let description: String?
    let releaseInfo: String?
    let runtime: String?
    let imdbRating: String?
    let genres: [String]?
    let cast: [String]?
    let director: [String]?
    let videos: [StremioMetaVideo]?

    /// An add-on may report names without person IDs. Keep those names display-only.
    var displayCastNames: [String] {
        var seen = Set<String>()
        var names: [String] = []
        for rawName in cast ?? [] {
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { continue }
            names.append(name)
            if names.count == 20 { break }
        }
        return names
    }

    private enum CodingKeys: String, CodingKey {
        case id, type, name, poster, background, logo, description, releaseInfo, runtime, imdbRating, genres, cast, director, videos
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try? container.decodeIfPresent(String.self, forKey: .id)
        self.type = try? container.decodeIfPresent(String.self, forKey: .type)
        self.name = try? container.decodeIfPresent(String.self, forKey: .name)
        self.poster = try? container.decodeIfPresent(String.self, forKey: .poster)
        self.background = try? container.decodeIfPresent(String.self, forKey: .background)
        self.logo = try? container.decodeIfPresent(String.self, forKey: .logo)
        self.description = try? container.decodeIfPresent(String.self, forKey: .description)
        self.releaseInfo = FlexibleStringDecoding.decodeStringOrNumber(from: container, forKey: .releaseInfo)
        self.runtime = FlexibleStringDecoding.decodeStringOrNumber(from: container, forKey: .runtime)
        self.imdbRating = FlexibleStringDecoding.decodeStringOrNumber(from: container, forKey: .imdbRating)
        self.genres = try? container.decodeIfPresent([String].self, forKey: .genres)
        self.cast = try? container.decodeIfPresent([String].self, forKey: .cast)
        self.director = try? container.decodeIfPresent([String].self, forKey: .director)
        self.videos = try? container.decodeIfPresent([StremioMetaVideo].self, forKey: .videos)
    }
}

struct StremioMetaResponse: Codable, Sendable {
    let meta: StremioMeta?
}

struct LoadedAddonCatalog: Identifiable, Hashable, Codable, Sendable {
    var id: String { "\(addonURL)::\(mediaType)::\(catalogId)" }
    let addonName: String
    let addonURL: String
    let addonId: String?
    let catalogId: String
    let catalogName: String
    let mediaType: String
    let items: [StremioMetaPreview]

    var homeConfigID: String {
        HomeCatalogRowConfig.addonCatalogID(
            addonId: addonId,
            addonURL: addonURL,
            mediaType: mediaType,
            catalogId: catalogId
        )
    }

    init(
        addonName: String,
        addonURL: String,
        addonId: String? = nil,
        catalogId: String,
        catalogName: String,
        mediaType: String,
        items: [StremioMetaPreview]
    ) {
        self.addonName = addonName
        self.addonURL = addonURL
        self.addonId = addonId
        self.catalogId = catalogId
        self.catalogName = catalogName
        self.mediaType = mediaType
        self.items = items
    }
}

// MARK: - Stremio Subtitles Response

struct StremioSubtitleItem: Codable, Hashable, Sendable {
    let id: String?
    let url: String?
    let lang: String?
    let title: String?
    let name: String?
    let releaseInfo: String?
    let author: String?
    let subFileName: String?
    let format: String?

    private enum CodingKeys: String, CodingKey {
        case id, url, lang, title, name, releaseInfo, author
        case subFileName = "SubFileName"
        case format
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = FlexibleStringDecoding.decodeStringOrNumber(from: container, forKey: .id)
        self.url = try? container.decodeIfPresent(String.self, forKey: .url)
        self.lang = try? container.decodeIfPresent(String.self, forKey: .lang)
        self.title = try? container.decodeIfPresent(String.self, forKey: .title)
        self.name = try? container.decodeIfPresent(String.self, forKey: .name)
        self.releaseInfo = try? container.decodeIfPresent(String.self, forKey: .releaseInfo)
        self.author = try? container.decodeIfPresent(String.self, forKey: .author)
        self.subFileName = try? container.decodeIfPresent(String.self, forKey: .subFileName)
        self.format = try? container.decodeIfPresent(String.self, forKey: .format)
    }
}

struct StremioSubtitleResponse: Codable, Sendable {
    let subtitles: [StremioSubtitleItem]?
}
