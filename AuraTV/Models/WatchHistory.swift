import Foundation
import SwiftData

@Model
class WatchHistory {
    var tmdbId: Int = 0
    var mediaType: String = "movie"
    var title: String = ""
    var posterPath: String?
    var backdropPath: String?
    var currentTime: Double = 0
    var totalDuration: Double = 0
    var seasonNumber: Int?
    var episodeNumber: Int?
    var episodeTitle: String?
    var episodeStillPath: String?
    var lastWatched: Date = Date()
    var isCompleted: Bool = false

    // MARK: - Computed Properties

    /// Progress between 0 and 1.
    var progress: Double {
        guard totalDuration > 0 else { return 0 }
        return min(max(currentTime / totalDuration, 0), 1)
    }

    /// Remaining time formatted as "1h 43m" or "43m".
    var remainingTimeFormatted: String {
        let remaining = max(totalDuration - currentTime, 0)
        let totalMinutes = Int(remaining / 60)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            return "\(hours)h \(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }

    // MARK: - Init

    init(
        tmdbId: Int = 0,
        mediaType: String = "movie",
        title: String = "",
        posterPath: String? = nil,
        backdropPath: String? = nil,
        currentTime: Double = 0,
        totalDuration: Double = 0,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        episodeTitle: String? = nil,
        episodeStillPath: String? = nil,
        lastWatched: Date = Date(),
        isCompleted: Bool = false
    ) {
        self.tmdbId = tmdbId
        self.mediaType = mediaType
        self.title = title
        self.posterPath = posterPath
        self.backdropPath = backdropPath
        self.currentTime = currentTime
        self.totalDuration = totalDuration
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.episodeTitle = episodeTitle
        self.episodeStillPath = episodeStillPath
        self.lastWatched = lastWatched
        self.isCompleted = isCompleted
    }
}

// MARK: - Per-Episode Watched State Store (Spoiler Protection & Progress Sync)

enum EpisodeWatchedStore {
    static let keyPrefix = "auratv.watchedEpisodes."

    private static func storageKey(tmdbId: Int) -> String {
        "\(keyPrefix)\(tmdbId)"
    }

    private static func token(season: Int, episode: Int) -> String {
        "S\(season)E\(episode)"
    }

    static func watchedTokens(tmdbId: Int) -> Set<String> {
        let arr = UserDefaults.standard.stringArray(forKey: storageKey(tmdbId: tmdbId)) ?? []
        return Set(arr)
    }

    static func isWatched(tmdbId: Int, season: Int, episode: Int) -> Bool {
        watchedTokens(tmdbId: tmdbId).contains(token(season: season, episode: episode))
    }

    static func markWatched(tmdbId: Int, season: Int, episode: Int, watched: Bool = true) {
        var set = watchedTokens(tmdbId: tmdbId)
        let key = token(season: season, episode: episode)
        if watched {
            set.insert(key)
        } else {
            set.remove(key)
        }
        UserDefaults.standard.set(Array(set), forKey: storageKey(tmdbId: tmdbId))
    }

    @discardableResult
    static func toggleWatched(tmdbId: Int, season: Int, episode: Int) -> Bool {
        let next = !isWatched(tmdbId: tmdbId, season: season, episode: episode)
        markWatched(tmdbId: tmdbId, season: season, episode: episode, watched: next)
        return next
    }
}

// MARK: - Remembered Playback Preferences (Audio Language + Series Addon / Quality)

struct SeriesPlaybackPreference: Codable, Equatable, Sendable {
    var audioLanguage: String?
    var audioTrackNameHint: String?
    var audioChannels: Int? = nil
    var audioCodecHint: String? = nil
    var audioPreferAtmos: Bool? = nil
    var audioPreferDTSX: Bool? = nil
    var preferredProvider: String?
    var preferredResolution: String?
    var subtitleLanguage: String?
    var subtitleTrackNameHint: String? = nil
    var subtitlePreferHearingImpaired: Bool? = nil
    var subtitlePreferForced: Bool? = nil
    var subtitlePreferEmbedded: Bool? = nil
    var subtitleExternalSource: String? = nil
    var updatedAt: Date = Date()
}

struct AudioTrackCandidate: Sendable, Equatable {
    let id: Int
    let name: String
    var rawName: String? = nil
    let language: String?
    var codec: String? = nil
    var channels: Int = 0
    var isAtmos: Bool = false
    var isDTSX: Bool = false
    var isDefault: Bool = false
}

struct SubtitleTrackCandidate: Sendable, Equatable {
    let id: Int
    let name: String
    var rawName: String? = nil
    let language: String?
    var codec: String? = nil
    var isHearingImpaired: Bool = false
    var isForced: Bool = false
    var isDefault: Bool = false
}

enum SeriesPlaybackPreferencesStore {
    static let globalAudioKey = "auratv.global.preferredAudioLanguage"
    static let seriesKeyPrefix = "auratv.seriesPreference."

    private static func key(for seriesId: Int) -> String {
        "\(seriesKeyPrefix)\(seriesId)"
    }

    static var globalPreferredAudioLanguage: String? {
        get { UserDefaults.standard.string(forKey: globalAudioKey) }
        set { UserDefaults.standard.set(newValue, forKey: globalAudioKey) }
    }

    static func load(seriesId: Int, defaults: UserDefaults = .standard) -> SeriesPlaybackPreference? {
        guard seriesId > 0, let data = defaults.data(forKey: key(for: seriesId)) else {
            return nil
        }
        return try? JSONDecoder().decode(SeriesPlaybackPreference.self, from: data)
    }

    static func save(_ pref: SeriesPlaybackPreference, for seriesId: Int, defaults: UserDefaults = .standard) {
        guard seriesId > 0 else { return }
        var updated = pref
        updated.updatedAt = Date()
        if let data = try? JSONEncoder().encode(updated) {
            defaults.set(data, forKey: key(for: seriesId))
        }
    }

    static func recordAudioChoice(
        seriesId: Int,
        mediaType: String,
        language: String?,
        trackName: String?,
        channels: Int = 0,
        codec: String? = nil,
        isAtmos: Bool = false,
        isDTSX: Bool = false,
        defaults: UserDefaults = .standard
    ) {
        let normalized = SubtitleLanguageMatcher.canonicalCode(from: language, fallbackName: trackName)
        if let normalized, !normalized.isEmpty {
            defaults.set(normalized, forKey: globalAudioKey)
        }
        guard mediaType == "series", seriesId > 0 else { return }
        var pref = load(seriesId: seriesId, defaults: defaults) ?? SeriesPlaybackPreference()
        if let normalized, !normalized.isEmpty {
            pref.audioLanguage = normalized
        }
        if let trackName, !trackName.isEmpty {
            pref.audioTrackNameHint = trackName
        }
        if channels > 0 {
            pref.audioChannels = channels
        }
        if let codec, !codec.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            pref.audioCodecHint = codec.lowercased()
        }
        pref.audioPreferAtmos = isAtmos
        pref.audioPreferDTSX = isDTSX
        save(pref, for: seriesId, defaults: defaults)
    }

    static func recordSubtitleChoice(
        seriesId: Int,
        mediaType: String,
        language: String?,
        trackName: String?,
        isOff: Bool,
        isHearingImpaired: Bool = false,
        isForced: Bool = false,
        isEmbedded: Bool = true,
        source: String? = nil,
        defaults: UserDefaults = .standard
    ) {
        guard mediaType == "series", seriesId > 0 else { return }
        var pref = load(seriesId: seriesId, defaults: defaults) ?? SeriesPlaybackPreference()
        if isOff {
            pref.subtitleLanguage = "off"
            pref.subtitleTrackNameHint = nil
            pref.subtitlePreferHearingImpaired = nil
            pref.subtitlePreferForced = nil
            pref.subtitlePreferEmbedded = nil
            pref.subtitleExternalSource = nil
        } else {
            let normalized = SubtitleLanguageMatcher.canonicalCode(from: language, fallbackName: trackName)
                ?? language?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if let normalized, !normalized.isEmpty {
                pref.subtitleLanguage = normalized
            }
            if let trackName, !trackName.isEmpty {
                pref.subtitleTrackNameHint = trackName
            }
            pref.subtitlePreferHearingImpaired = isHearingImpaired
            pref.subtitlePreferForced = isForced
            pref.subtitlePreferEmbedded = isEmbedded
            pref.subtitleExternalSource = source
        }
        save(pref, for: seriesId, defaults: defaults)
    }

    static func recordStreamChoice(
        seriesId: Int,
        mediaType: String,
        provider: String?,
        resolution: String?,
        defaults: UserDefaults = .standard
    ) {
        guard mediaType == "series", seriesId > 0 else { return }
        var pref = load(seriesId: seriesId, defaults: defaults) ?? SeriesPlaybackPreference()
        if let provider, !provider.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            pref.preferredProvider = provider.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let resolution, !resolution.isEmpty, resolution != "Unknown" {
            pref.preferredResolution = resolution
        }
        save(pref, for: seriesId, defaults: defaults)
    }

    // MARK: - Characteristic-Based Track Matching (Never Raw Index Alone)

    static func bestMatchingAudioTrack(
        in candidates: [AudioTrackCandidate],
        preference: SeriesPlaybackPreference?,
        globalLanguage: String
    ) -> Int? {
        guard !candidates.isEmpty else { return nil }
        let rawLang = (preference?.audioLanguage?.isEmpty == false)
            ? preference!.audioLanguage!
            : (globalLanguage.isEmpty ? "en" : globalLanguage)
        let targetLang = SubtitleLanguageMatcher.canonicalCode(from: rawLang) ?? rawLang.lowercased()

        let langMatches = candidates.filter {
            SubtitleLanguageMatcher.matches(code: $0.language, name: $0.rawName ?? $0.name, preferred: targetLang)
        }
        guard !langMatches.isEmpty else { return nil }

        let hint = preference?.audioTrackNameHint?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let wantedChannels = preference?.audioChannels ?? 0
        let wantedCodec = preference?.audioCodecHint?.lowercased()

        var bestCandidate: AudioTrackCandidate?
        var bestScore = Int.min

        for candidate in langMatches {
            var score = 100
            let candidateName = (candidate.rawName ?? candidate.name).lowercased()
            let candidateDisplay = candidate.name.lowercased()

            if let hint, !hint.isEmpty {
                if candidateName == hint || candidateDisplay == hint {
                    score += 60
                } else if candidateDisplay.contains(hint) || hint.contains(candidateDisplay) {
                    score += 28
                }
            }
            if preference?.audioPreferAtmos == true && candidate.isAtmos {
                score += 40
            }
            if preference?.audioPreferDTSX == true && candidate.isDTSX {
                score += 40
            }
            if wantedChannels > 0 {
                if candidate.channels == wantedChannels {
                    score += 30
                } else if candidate.channels >= wantedChannels {
                    score += 12
                }
            }
            if let wantedCodec, !wantedCodec.isEmpty,
               let candCodec = candidate.codec?.lowercased(),
               candCodec == wantedCodec {
                score += 24
            }
            if preference?.audioPreferAtmos == nil && candidate.isAtmos {
                score += 6
            }
            if preference?.audioChannels == nil && candidate.channels >= 6 {
                score += 4
            }
            if candidate.isDefault {
                score += 2
            }

            if score > bestScore {
                bestScore = score
                bestCandidate = candidate
            }
        }
        return bestCandidate?.id
    }

    static func bestMatchingEmbeddedSubtitleTrack(
        in candidates: [SubtitleTrackCandidate],
        preference: SeriesPlaybackPreference?,
        globalPrimaryLanguage: String,
        autoMode: String
    ) -> Int? {
        guard !candidates.isEmpty else { return nil }
        let rawSeriesSub = preference?.subtitleLanguage?.trimmingCharacters(in: .whitespacesAndNewlines)
        if rawSeriesSub?.lowercased() == "off" {
            return nil
        }

        let hasExplicitSeriesOverride = !(rawSeriesSub?.isEmpty ?? true)
        let targetLang: String
        if let seriesSub = rawSeriesSub, !seriesSub.isEmpty {
            targetLang = SubtitleLanguageMatcher.canonicalCode(from: seriesSub) ?? seriesSub.lowercased()
        } else {
            guard autoMode != "Off" else { return nil }
            let cleanGlobal = globalPrimaryLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
            targetLang = cleanGlobal.isEmpty ? "ar" : (SubtitleLanguageMatcher.canonicalCode(from: cleanGlobal) ?? cleanGlobal.lowercased())
        }

        let supported = candidates.filter { !SubtitleLanguageMatcher.isClosedCaptionOrUnsupportedCodec($0.codec) }
        var pool = supported.filter {
            SubtitleLanguageMatcher.matches(code: $0.language, name: $0.rawName ?? $0.name, preferred: targetLang)
        }
        if pool.isEmpty && !hasExplicitSeriesOverride {
            pool = supported.filter {
                SubtitleLanguageMatcher.isArabic(code: $0.language, name: $0.rawName ?? $0.name)
            }
        }
        guard !pool.isEmpty else { return nil }

        let hint = preference?.subtitleTrackNameHint?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let preferHI = preference?.subtitlePreferHearingImpaired ?? false
        let preferForced = preference?.subtitlePreferForced ?? false

        var bestCandidate: SubtitleTrackCandidate?
        var bestScore = Int.min

        for candidate in pool {
            var score = 100
            let candName = (candidate.rawName ?? candidate.name).lowercased()
            let candDisplay = candidate.name.lowercased()

            if let hint, !hint.isEmpty {
                if candName == hint || candDisplay == hint {
                    score += 50
                } else if candDisplay.contains(hint) || hint.contains(candDisplay) {
                    score += 24
                }
            }

            if candidate.isHearingImpaired == preferHI {
                score += preferHI ? 26 : 12
            } else if candidate.isHearingImpaired && !preferHI {
                score -= 10
            }

            if candidate.isForced == preferForced {
                score += preferForced ? 26 : 18
            } else if candidate.isForced && !preferForced {
                score -= 22
            }

            if !SubtitleLanguageMatcher.isBitmapCodec(candidate.codec) {
                score += 12
            }
            if candidate.isDefault {
                score += 4
            }

            if score > bestScore {
                bestScore = score
                bestCandidate = candidate
            }
        }
        return bestCandidate?.id
    }

    static func bestMatchingExternalSubtitleTrack(
        in tracks: [SubtitleTrackItem],
        preference: SeriesPlaybackPreference?,
        globalPrimaryLanguage: String,
        autoMode: String
    ) -> SubtitleTrackItem? {
        guard !tracks.isEmpty else { return nil }
        let rawSeriesSub = preference?.subtitleLanguage?.trimmingCharacters(in: .whitespacesAndNewlines)
        if rawSeriesSub?.lowercased() == "off" {
            return nil
        }
        if preference?.subtitlePreferEmbedded == true {
            return nil
        }

        let hasExplicitSeriesOverride = !(rawSeriesSub?.isEmpty ?? true)
        let targetLang: String
        if let seriesSub = rawSeriesSub, !seriesSub.isEmpty {
            targetLang = SubtitleLanguageMatcher.canonicalCode(from: seriesSub) ?? seriesSub.lowercased()
        } else {
            guard autoMode != "Off" else { return nil }
            let cleanGlobal = globalPrimaryLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
            targetLang = cleanGlobal.isEmpty ? "ar" : (SubtitleLanguageMatcher.canonicalCode(from: cleanGlobal) ?? cleanGlobal.lowercased())
        }

        var pool = tracks.filter {
            SubtitleLanguageMatcher.matches(code: $0.languageCode, name: $0.language, preferred: targetLang)
        }
        if pool.isEmpty && !hasExplicitSeriesOverride {
            pool = tracks.filter {
                SubtitleLanguageMatcher.isArabic(code: $0.languageCode, name: $0.language)
            }
        }
        guard !pool.isEmpty else { return nil }

        let hint = preference?.subtitleTrackNameHint?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let preferHI = preference?.subtitlePreferHearingImpaired ?? false
        let preferredSource = preference?.subtitleExternalSource

        return pool.max { lhs, rhs in
            let scoreL = externalSubtitleScore(lhs, hint: hint, preferHI: preferHI, preferredSource: preferredSource)
            let scoreR = externalSubtitleScore(rhs, hint: hint, preferHI: preferHI, preferredSource: preferredSource)
            return scoreL < scoreR
        }
    }

    private static func externalSubtitleScore(
        _ track: SubtitleTrackItem,
        hint: String?,
        preferHI: Bool,
        preferredSource: String?
    ) -> Int {
        var score = SubtitleLanguageMatcher.textSubtitlePriorityScore(
            url: track.downloadURL,
            hearingImpaired: track.hearingImpaired,
            source: track.source
        )
        if let hint, !hint.isEmpty {
            let trackName = track.name.lowercased()
            if trackName == hint {
                score += 45
            } else if trackName.contains(hint) || hint.contains(trackName) {
                score += 20
            }
        }
        if track.hearingImpaired == preferHI {
            score += preferHI ? 20 : 8
        }
        if let preferredSource, !preferredSource.isEmpty, track.source.badgeName == preferredSource {
            score += 15
        }
        return score
    }
}

// MARK: - Smart Recent Searches Store

enum RecentSearchStore {
    static let storageKey = "auratv.recentSearches"
    private static let maxEntries = 8

    static func load() -> [String] {
        UserDefaults.standard.stringArray(forKey: storageKey) ?? []
    }

    static func add(_ query: String) -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return load() }
        var list = load().filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        list.insert(trimmed, at: 0)
        if list.count > maxEntries {
            list = Array(list.prefix(maxEntries))
        }
        UserDefaults.standard.set(list, forKey: storageKey)
        return list
    }

    static func remove(_ query: String) -> [String] {
        let list = load().filter { $0.caseInsensitiveCompare(query) != .orderedSame }
        UserDefaults.standard.set(list, forKey: storageKey)
        return list
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: storageKey)
    }
}
