import Foundation
import SwiftUI

// MARK: - Subtitle Source

enum SubtitleSource: String, Codable, CaseIterable, Sendable {
    case embedded = "Embedded"
    case subdl = "SubDL"
    case openSubtitles = "OpenSubtitles"
    case wyzie = "Wyzie"
    case addon = "Addon"

    var badgeName: String {
        switch self {
        case .embedded: return "Stream"
        case .subdl: return "SubDL"
        case .openSubtitles: return "OpenSub"
        case .wyzie: return "Wyzie"
        case .addon: return "Addon"
        }
    }
}

// MARK: - Subtitle Track Item

struct SubtitleTrackItem: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let language: String
    let languageCode: String // "ar", "en", etc.
    let source: SubtitleSource
    let downloadURL: URL?
    let releaseInfo: String?
    let hearingImpaired: Bool
    let isEmbedded: Bool
    let embeddedTrackId: Int?
    let openSubtitlesFileId: Int?

    init(
        id: String,
        name: String,
        language: String,
        languageCode: String,
        source: SubtitleSource,
        downloadURL: URL?,
        releaseInfo: String?,
        hearingImpaired: Bool,
        isEmbedded: Bool,
        embeddedTrackId: Int?,
        openSubtitlesFileId: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.language = language
        self.languageCode = languageCode
        self.source = source
        self.downloadURL = downloadURL
        self.releaseInfo = releaseInfo
        self.hearingImpaired = hearingImpaired
        self.isEmbedded = isEmbedded
        self.embeddedTrackId = embeddedTrackId
        self.openSubtitlesFileId = openSubtitlesFileId
    }

    var displayName: String {
        var parts: [String] = []
        parts.append(language)
        if let rel = releaseInfo, !rel.isEmpty {
            parts.append(rel)
        } else if !name.isEmpty && name != language {
            parts.append(name)
        }
        parts.append("[\(source.badgeName)]")
        return parts.joined(separator: " · ")
    }

    /// Deterministic identifier across app restarts (independent of random UUIDs or Swift Hasher seeds).
    var syncPersistenceKey: String {
        if let fileId = openSubtitlesFileId {
            return "opensub_\(fileId)"
        }
        if let url = downloadURL {
            let path = url.path.trimmingCharacters(in: .whitespacesAndNewlines)
            if !path.isEmpty && path != "/" {
                return "\(source.rawValue)|\(languageCode.lowercased())|\(path.lowercased())"
            }
            return "\(source.rawValue)|\(languageCode.lowercased())|\(url.absoluteString.lowercased())"
        }
        let descriptor = (releaseInfo?.isEmpty == false ? releaseInfo! : name)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return "\(source.rawValue)|\(languageCode.lowercased())|\(descriptor)"
    }
}

// MARK: - Subtitle Cue

struct AuraSubtitleCue: Identifiable, Hashable, Sendable {
    let id: Int
    let startTime: TimeInterval
    let endTime: TimeInterval
    var text: String
    var processedText: String?
    var isArabic: Bool

    /// Check if this cue should be displayed at playback time `time` (with optional sync offset)
    func isActive(at time: TimeInterval, offset: TimeInterval = 0) -> Bool {
        let adjustedTime = time - offset
        return adjustedTime >= startTime && adjustedTime <= endTime
    }
}

/// Pure container-timestamp interval (`startTime`/`endTime` in seconds) used for language-independent sync
/// across text cues and bitmap cues (`PGS` / `VobSub` / `DVB`) where `cue.text` is nil.
struct SubtitleTimeInterval: Sendable, Hashable {
    let startTime: Double
    let endTime: Double
}

// MARK: - Subtitle Style Configuration

struct SubtitleColorPreset: Identifiable, Hashable {
    let name: String
    let subtitle: String
    let color: Color
    var id: String { name }
}

enum SubtitleEdgeStyle: String, Codable, CaseIterable, Hashable, Sendable {
    case dropShadow = "Drop Shadow"
    case outline = "Outline"
    case none = "None"

    static let defaultsKey = "com.auratv.subtitleEdgeStyle.v1"

    static func loadPersisted() -> SubtitleEdgeStyle {
        guard let raw = UserDefaults.standard.string(forKey: defaultsKey),
              let parsed = SubtitleEdgeStyle(rawValue: raw) else {
            return .dropShadow
        }
        return parsed
    }

    func persist() {
        UserDefaults.standard.set(rawValue, forKey: Self.defaultsKey)
    }
}

enum SubtitleSyncStatusKind: String, Equatable, Sendable {
    case idle
    case syncing
    case succeeded
    case failed
    case unavailable
}

struct SubtitleStyle: Codable, Hashable {
    static let defaultFontName = "IBM Plex Sans Arabic"

    private static let retiredFontNames: Set<String> = [
        "the year of the camel",
        "theyearofthecamel",
        "theyearofthecamel-medium"
    ]

    static func normalizedFontName(_ rawName: String) -> String {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return defaultFontName }
        if retiredFontNames.contains(trimmed.lowercased()) {
            return defaultFontName
        }
        return trimmed
    }

    var fontSize: Double = 58.0
    var fontWeight: String = "Medium"
    var fontName: String = SubtitleStyle.defaultFontName
    var textColor: String = "Light Gray"
    var textOpacity: Double = 0.80
    var backgroundOpacity: Double = 0.0
    var bottomOffset: Double = 56.0
    var edgeStyle: SubtitleEdgeStyle = .dropShadow

    static let defaultStyle = SubtitleStyle()
    static let sizeOptions: [Double] = [34, 44, 54, 58, 64]
    static let weightOptions: [String] = ["Regular", "Medium", "Semibold", "Bold"]
    static let textOpacityOptions: [Double] = [0.60, 0.70, 0.75, 0.80, 0.85, 0.90, 1.0]
    static let backgroundOpacityOptions: [Double] = [0.0, 0.25, 0.50, 0.75]
    static let bottomOffsetOptions: [Double] = [40, 56, 100, 140]

    static let miniLEDPresets: [SubtitleColorPreset] = [
        SubtitleColorPreset(
            name: "Light Gray",
            subtitle: "#BFBFBF · Recommended",
            color: Color(red: 191 / 255, green: 191 / 255, blue: 191 / 255)
        ),
        SubtitleColorPreset(
            name: "Soft Gray",
            subtitle: "#CCCCCC · Low Bloom",
            color: Color(red: 204 / 255, green: 204 / 255, blue: 204 / 255)
        ),
        SubtitleColorPreset(
            name: "Warm Off-White",
            subtitle: "#D6D1C4 · Paper Warm",
            color: Color(red: 214 / 255, green: 209 / 255, blue: 196 / 255)
        ),
        SubtitleColorPreset(
            name: "Soft Cinema Yellow",
            subtitle: "#E5C76B · Classic Cinema",
            color: Color(red: 229 / 255, green: 199 / 255, blue: 107 / 255)
        )
    ]

    static let allColorNames: [String] = miniLEDPresets.map(\.name) + ["White"]

    enum CodingKeys: String, CodingKey {
        case fontSize
        case fontWeight
        case fontName
        case textColor
        case textOpacity
        case backgroundOpacity
        case bottomOffset
        case edgeStyle
    }

    init(
        fontSize: Double = 58.0,
        fontWeight: String = "Medium",
        fontName: String = SubtitleStyle.defaultFontName,
        textColor: String = "Light Gray",
        textOpacity: Double = 0.80,
        backgroundOpacity: Double = 0.0,
        bottomOffset: Double = 56.0,
        edgeStyle: SubtitleEdgeStyle = .dropShadow
    ) {
        self.fontSize = fontSize
        self.fontWeight = fontWeight
        self.fontName = Self.normalizedFontName(fontName)
        self.textColor = textColor
        self.textOpacity = textOpacity
        self.backgroundOpacity = backgroundOpacity
        self.bottomOffset = bottomOffset
        self.edgeStyle = edgeStyle
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 58.0
        self.fontWeight = try c.decodeIfPresent(String.self, forKey: .fontWeight) ?? "Medium"
        let decodedFont = try c.decodeIfPresent(String.self, forKey: .fontName) ?? Self.defaultFontName
        self.fontName = Self.normalizedFontName(decodedFont)
        self.textColor = try c.decodeIfPresent(String.self, forKey: .textColor) ?? "Light Gray"
        self.textOpacity = try c.decodeIfPresent(Double.self, forKey: .textOpacity) ?? 0.80
        self.backgroundOpacity = try c.decodeIfPresent(Double.self, forKey: .backgroundOpacity) ?? 0.0
        self.bottomOffset = try c.decodeIfPresent(Double.self, forKey: .bottomOffset) ?? 56.0
        self.edgeStyle = try c.decodeIfPresent(SubtitleEdgeStyle.self, forKey: .edgeStyle) ?? .dropShadow
    }

    var fontDisplayName: String {
        let resolved = Self.normalizedFontName(fontName)
        if resolved == "System" {
            return "San Francisco"
        }
        return resolved
    }

    var sizeDisplayLabel: String {
        switch Int(fontSize.rounded()) {
        case ...38: return "Small (\(Int(fontSize.rounded())) pt)"
        case 39...48: return "Standard (\(Int(fontSize.rounded())) pt)"
        case 49...55: return "Medium (\(Int(fontSize.rounded())) pt)"
        case 56...60: return "Large (\(Int(fontSize.rounded())) pt)"
        default: return "Extra Large (\(Int(fontSize.rounded())) pt)"
        }
    }

    var backgroundDisplayLabel: String {
        if backgroundOpacity <= 0.01 { return "Off" }
        let pct = Int((backgroundOpacity * 100).rounded())
        if pct <= 30 { return "Light (\(pct)%)" }
        if pct <= 60 { return "Medium (\(pct)%)" }
        return "Dark (\(pct)%)"
    }

    var baseColor: Color {
        switch textColor.lowercased() {
        case "light gray", "light gray (#bfbfbf)":
            return Color(red: 191 / 255, green: 191 / 255, blue: 191 / 255)
        case "soft gray", "soft gray (#cccccc)":
            return Color(red: 204 / 255, green: 204 / 255, blue: 204 / 255)
        case "warm off-white", "warm off-white (#d6d1c4)":
            return Color(red: 214 / 255, green: 209 / 255, blue: 196 / 255)
        case "soft cinema yellow", "soft cinema yellow (#e5c76b)", "yellow":
            return Color(red: 229 / 255, green: 199 / 255, blue: 107 / 255)
        case "green":
            return .green
        case "cyan":
            return Color(red: 0.2, green: 0.85, blue: 1.0)
        case "white":
            return .white
        default:
            return Color(red: 191 / 255, green: 191 / 255, blue: 191 / 255)
        }
    }

    var colorValue: Color {
        baseColor.opacity(min(max(textOpacity, 0.35), 1.0))
    }

    var font: Font {
        ImportedSubtitleFonts.restore()
        let weight: Font.Weight = {
            switch fontWeight.lowercased() {
            case "regular": return .regular
            case "medium": return .medium
            case "semibold": return .semibold
            case "heavy": return .heavy
            default: return .bold
            }
        }()

        let resolvedName = Self.normalizedFontName(fontName)
        if resolvedName == "System" {
            return .system(size: fontSize, weight: weight)
        } else if resolvedName == "IBM Plex Sans Arabic" {
            let psName: String
            switch fontWeight.lowercased() {
            case "regular": psName = "IBMPlexSansArabic-Regular"
            case "medium": psName = "IBMPlexSansArabic-Medium"
            default: psName = "IBMPlexSansArabic-Bold"
            }
            return .custom(psName, size: fontSize)
        } else if resolvedName == "Tajawal" {
            let psName: String
            switch fontWeight.lowercased() {
            case "regular": psName = "Tajawal-Regular"
            case "medium": psName = "Tajawal-Medium"
            default: psName = "Tajawal-Bold"
            }
            return .custom(psName, size: fontSize)
        } else {
            return .custom(resolvedName, size: fontSize)
        }
    }
}

// MARK: - Language Matching Helper (ISO 639-1 & 639-2 + Display Names)

enum SubtitleLanguageMatcher {
    private static let aliases: [String: Set<String>] = [
        "ar": ["ar", "ara", "arb", "arabic", "العربية"],
        "en": ["en", "eng", "english"],
        "es": ["es", "spa", "spanish", "español", "espanol"],
        "fr": ["fr", "fra", "fre", "french", "français", "francais"],
        "de": ["de", "deu", "ger", "german", "deutsch"],
        "it": ["it", "ita", "italian", "italiano"],
        "ja": ["ja", "jpn", "japanese", "日本語"],
        "ko": ["ko", "kor", "korean", "한국어"],
        "pt": ["pt", "por", "portuguese", "português", "portugues"],
        "tr": ["tr", "tur", "turkish", "türkçe", "turkce"]
    ]

    static func canonicalCode(from code: String?, fallbackName: String? = nil) -> String? {
        let rawValues = [code, fallbackName].compactMap { $0?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        for raw in rawValues {
            let prefix = raw.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? raw
            for (canonical, set) in aliases {
                if set.contains(raw) || set.contains(prefix) {
                    return canonical
                }
            }
            if raw.contains("arab") || raw.contains("عرب") { return "ar" }
            if raw.contains("engl") { return "en" }
            if raw.contains("japan") { return "ja" }
            if raw.contains("kore") { return "ko" }
        }
        return code?.lowercased()
    }

    static func matches(code: String?, name: String? = nil, preferred: String) -> Bool {
        let target = canonicalCode(from: preferred) ?? preferred.lowercased()
        let rawCode = code?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawName = name?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if rawCode == target || rawCode.hasPrefix("\(target)-") || rawCode.hasPrefix("\(target)_") {
            return true
        }
        if let tokens = aliases[target] {
            if tokens.contains(rawCode) || tokens.contains(rawName) {
                return true
            }
            let codePrefix = rawCode.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
            if tokens.contains(codePrefix) {
                return true
            }
            for token in tokens where token.count >= 3 && rawName.contains(token) {
                return true
            }
        }
        return false
    }

    static func isArabic(code: String?, name: String? = nil) -> Bool {
        matches(code: code, name: name, preferred: "ar")
    }

    static func isEnglish(code: String?, name: String? = nil) -> Bool {
        matches(code: code, name: name, preferred: "en")
    }

    static func isBitmapCodec(_ codec: String?) -> Bool {
        guard let raw = codec?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return false
        }
        return raw.contains("pgs")
            || raw.contains("hdmv")
            || raw.contains("dvd")
            || raw.contains("vob")
            || raw.contains("dvb")
            || raw.contains("xsub")
            || raw.contains("bitmap")
            || raw.contains("image")
    }

    static func isBitmapExternalURL(_ url: URL?) -> Bool {
        guard let ext = url?.pathExtension.lowercased(), !ext.isEmpty else { return false }
        return ["sup", "idx", "pgs", "vob"].contains(ext)
    }

    static func isClosedCaptionOrUnsupportedCodec(_ codec: String?) -> Bool {
        guard let raw = codec?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return false
        }
        return raw.contains("eia_608")
            || raw.contains("cea")
            || raw.contains("cc")
            || raw.contains("xsub")
    }

    static func textSubtitlePriorityScore(url: URL?, hearingImpaired: Bool, source: SubtitleSource) -> Int {
        var score = 0
        let ext = url?.pathExtension.lowercased() ?? ""
        switch ext {
        case "srt": score += 120
        case "vtt": score += 110
        case "ass", "ssa": score += 45
        case "sup", "idx", "pgs": score -= 500
        default: score += 70 // e.g. SubDL .zip or OpenSubtitles endpoint containing .srt/.vtt
        }
        if !hearingImpaired { score += 15 }
        switch source {
        case .addon: score += 10
        case .subdl: score += 8
        case .openSubtitles: score += 6
        case .wyzie: score += 4
        case .embedded: break
        }
        return score
    }
}

// MARK: - Subtitle Sync Settings

struct SubtitleSyncSettings: Codable, Hashable {
    var manualOffset: Double = 0.0
    var autoSyncEnabled: Bool = false
    var fixRTL: Bool = true
    var fixReversedPunctuation: Bool = true

    static let defaultSettings = SubtitleSyncSettings()
}

/// Isolated observable toast state for non-intrusive HUD feedback during subtitle auto-sync.
@Observable
@MainActor
final class SubtitleSyncToastState {
    var message: String? = nil
    var isBusy: Bool = false
    var isError: Bool = false

    func reset() {
        message = nil
        isBusy = false
        isError = false
    }
}

// MARK: - Per-File + Subtitle Offset Persistence

struct StoredSyncOffsetEntry: Codable, Sendable {
    let offset: Double
    let updatedAt: TimeInterval
}

enum SubtitleSyncOffsetStore {
    static let defaultsKey = "com.auratv.subtitleSyncOffsets.v1"
    private static let maxEntries = 200

    static func load(fileKey: String, subtitleKey: String) -> Double? {
        guard !fileKey.isEmpty, !subtitleKey.isEmpty else { return nil }
        let storage = loadAll()
        return storage["\(fileKey)||\(subtitleKey)"]?.offset
    }

    static func save(offset: Double, fileKey: String, subtitleKey: String) {
        guard !fileKey.isEmpty, !subtitleKey.isEmpty else { return }
        var storage = loadAll()
        let compositeKey = "\(fileKey)||\(subtitleKey)"

        if abs(offset) < 0.005 {
            storage.removeValue(forKey: compositeKey)
        } else {
            let rounded = (offset * 100.0).rounded() / 100.0
            storage[compositeKey] = StoredSyncOffsetEntry(
                offset: rounded,
                updatedAt: Date().timeIntervalSince1970
            )
            if storage.count > maxEntries {
                let pruned = storage.sorted { $0.value.updatedAt > $1.value.updatedAt }.prefix(maxEntries)
                storage = Dictionary(uniqueKeysWithValues: pruned.map { ($0.key, $0.value) })
            }
        }

        if let data = try? JSONEncoder().encode(storage) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    private static func loadAll() -> [String: StoredSyncOffsetEntry] {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode([String: StoredSyncOffsetEntry].self, from: data) else {
            return [:]
        }
        return decoded
    }
}

// MARK: - SubDL API Response Models

struct SubDLResponse: Codable {
    let status: Bool?
    let results: [SubDLItem]?
    let subtitles: [SubDLSubtitle]?
}

struct SubDLItem: Codable {
    let sdId: Int?
    let type: String?
    let name: String?
    let imdbId: String?
    let tmdbId: Int?
    let year: Int?
    let subtitles: [SubDLSubtitle]?
}

struct SubDLSubtitle: Codable {
    let releaseName: String?
    let name: String?
    let lang: String?
    let author: String?
    let url: String?
    let hi: Bool?
}

// MARK: - OpenSubtitles API Response Models

struct OpenSubtitlesResponse: Codable {
    let totalPages: Int?
    let totalCount: Int?
    let data: [OpenSubtitlesData]?
}

struct OpenSubtitlesData: Codable {
    let id: String?
    let attributes: OpenSubtitlesAttributes?
}

struct OpenSubtitlesAttributes: Codable {
    let subtitleId: String?
    let language: String?
    let release: String?
    let hearingImpaired: Bool?
    let votes: Int?
    let ratings: Double?
    let files: [OpenSubtitlesFile]?
}

struct OpenSubtitlesFile: Codable {
    let fileId: Int?
    let cdNumber: Int?
    let fileName: String?
}

struct OpenSubtitlesDownloadResponse: Codable {
    let link: String?
    let fileName: String?
    let requests: Int?
    let remaining: Int?
    let message: String?
}

// MARK: - Wyzie API Response Models

struct WyzieSubtitleItem: Codable {
    let id: String?
    let language: String?
    let title: String?
    let url: String?
    let format: String?
}
