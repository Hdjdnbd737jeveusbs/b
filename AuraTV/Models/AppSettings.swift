import Foundation
import SwiftData
import Security
import os

// MARK: - Keychain Credential Storage (Public Apple Security Framework)

enum AuraCredentialKey: String, CaseIterable, Sendable {
    case tmdbApiKey = "tmdb_api_key"
    case mdblistApiKey = "mdblist_api_key"
    case omdbApiKey = "omdb_api_key"
    case subdlApiKey = "subdl_api_key"
    case openSubtitlesApiKey = "opensubtitles_api_key"
    case aiTranslationApiKey = "ai_translation_api_key"
}

struct AuraStoredCredentials: Equatable, Sendable {
    var tmdbApiKey: String = ""
    var mdblistApiKey: String = ""
    var omdbApiKey: String = ""
    var subdlApiKey: String = ""
    var openSubtitlesApiKey: String = ""
    var aiTranslationApiKey: String = ""
}

enum AuraCredentialError: LocalizedError {
    case unavailable
    var errorDescription: String? { "Could not access or save credentials in Keychain." }
}

protocol AuraCredentialStorage: Sendable {
    func checkedString(for key: AuraCredentialKey) throws -> String?
    func string(for key: AuraCredentialKey) -> String?
    @discardableResult
    func set(_ value: String, for key: AuraCredentialKey) -> Bool
    @discardableResult
    func remove(for key: AuraCredentialKey) -> Bool
}

extension AuraCredentialStorage {
    func checkedString(for key: AuraCredentialKey) throws -> String? { string(for: key) }
}

final class InMemoryAuraCredentialStorage: AuraCredentialStorage, Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: [AuraCredentialKey: String]())

    init(initialValues: [AuraCredentialKey: String] = [:]) {
        lock.withLock { $0 = initialValues }
    }

    func string(for key: AuraCredentialKey) -> String? {
        lock.withLock { $0[key] }
    }

    @discardableResult
    func set(_ value: String, for key: AuraCredentialKey) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.withLock { state in
            if trimmed.isEmpty {
                state.removeValue(forKey: key)
            } else {
                state[key] = trimmed
            }
        }
        return true
    }

    @discardableResult
    func remove(for key: AuraCredentialKey) -> Bool {
        lock.withLock { _ = $0.removeValue(forKey: key) }
        return true
    }
}

final class AuraKeychainStore: AuraCredentialStorage, Sendable {
    static let shared = AuraKeychainStore()

    let service: String

    init(service: String = "com.auratv.AuraTV.credentials") {
        self.service = service
    }

    func string(for key: AuraCredentialKey) -> String? {
        try? checkedString(for: key)
    }

    func checkedString(for key: AuraCredentialKey) throws -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key.rawValue,
            kSecReturnData: kCFBooleanTrue as Any,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else {
            throw AuraCredentialError.unavailable
        }
        return value
    }

    @discardableResult
    func set(_ value: String, for key: AuraCredentialKey) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return remove(for: key)
        }
        let encoded = Data(trimmed.utf8)
        let baseQuery: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key.rawValue
        ]
        let attributes: [CFString: Any] = [
            kSecValueData: encoded,
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return true
        }
        if updateStatus == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData] = encoded
            addQuery[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
        }
        return false
    }

    @discardableResult
    func remove(for key: AuraCredentialKey) -> Bool {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key.rawValue
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    /// Migrates any legacy plaintext credentials stored in SwiftData `AppSettings` into Keychain
    /// and clears the plaintext SwiftData fields. Returns `true` if `settings` was modified.
    @MainActor
    @discardableResult
    static func migrateLegacyCredentials(
        from settings: AppSettings,
        store: AuraCredentialStorage = AuraKeychainStore.shared
    ) -> Bool {
        var didModify = false

        func migrate(_ legacyValue: String, key: AuraCredentialKey, clear: () -> Void) {
            let trimmed = legacyValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            guard let existing = try? (store.checkedString(for: key) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            guard !existing.isEmpty || store.set(trimmed, for: key) else { return }
            clear()
            didModify = true
        }

        migrate(settings.tmdbApiKey, key: .tmdbApiKey) { settings.tmdbApiKey = "" }
        migrate(settings.mdblistApiKey, key: .mdblistApiKey) { settings.mdblistApiKey = "" }
        migrate(settings.omdbApiKey, key: .omdbApiKey) { settings.omdbApiKey = "" }
        migrate(settings.subdlApiKey, key: .subdlApiKey) { settings.subdlApiKey = "" }
        migrate(settings.openSubtitlesApiKey, key: .openSubtitlesApiKey) { settings.openSubtitlesApiKey = "" }
        migrate(settings.aiTranslationApiKey, key: .aiTranslationApiKey) { settings.aiTranslationApiKey = "" }

        return didModify
    }

    @MainActor
    static func loadCredentials(
        for settings: AppSettings? = nil,
        store: AuraCredentialStorage = AuraKeychainStore.shared
    ) -> AuraStoredCredentials {
        func resolved(_ key: AuraCredentialKey, fallback: String) -> String {
            let stored = (store.string(for: key) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !stored.isEmpty { return stored }
            return fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return AuraStoredCredentials(
            tmdbApiKey: resolved(.tmdbApiKey, fallback: settings?.tmdbApiKey ?? ""),
            mdblistApiKey: resolved(.mdblistApiKey, fallback: settings?.mdblistApiKey ?? ""),
            omdbApiKey: resolved(.omdbApiKey, fallback: settings?.omdbApiKey ?? ""),
            subdlApiKey: resolved(.subdlApiKey, fallback: settings?.subdlApiKey ?? ""),
            openSubtitlesApiKey: resolved(.openSubtitlesApiKey, fallback: settings?.openSubtitlesApiKey ?? ""),
            aiTranslationApiKey: resolved(.aiTranslationApiKey, fallback: settings?.aiTranslationApiKey ?? "")
        )
    }

    @MainActor
    static func saveCredentials(
        _ credentials: AuraStoredCredentials,
        clearing settings: AppSettings? = nil,
        store: AuraCredentialStorage = AuraKeychainStore.shared,
        preserveEmpty: Bool = false
    ) throws {
        func persist(_ value: String, key: AuraCredentialKey, clear: () -> Void) throws {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if preserveEmpty && trimmed.isEmpty { return }
            let existing = try store.checkedString(for: key)
            if existing != trimmed {
                guard store.set(trimmed, for: key) else { throw AuraCredentialError.unavailable }
            }
            clear()
        }

        try persist(credentials.tmdbApiKey, key: .tmdbApiKey) { settings?.tmdbApiKey = "" }
        try persist(credentials.mdblistApiKey, key: .mdblistApiKey) { settings?.mdblistApiKey = "" }
        try persist(credentials.omdbApiKey, key: .omdbApiKey) { settings?.omdbApiKey = "" }
        try persist(credentials.subdlApiKey, key: .subdlApiKey) { settings?.subdlApiKey = "" }
        try persist(credentials.openSubtitlesApiKey, key: .openSubtitlesApiKey) { settings?.openSubtitlesApiKey = "" }
        try persist(credentials.aiTranslationApiKey, key: .aiTranslationApiKey) { settings?.aiTranslationApiKey = "" }
    }
}

@Model
class AppSettings {
    @Attribute(.unique) var id: String = "default"
    // Legacy plaintext credential fields retained empty for SwiftData schema migration compatibility;
    // active credentials are stored in Apple Keychain Services via AuraKeychainStore.
    var tmdbApiKey: String = ""
    var aioStreamsUrl: String = ""
    var aioStreamsAdditionalUrls: String = ""
    var mdblistApiKey: String = ""
    var omdbApiKey: String = ""
    var preferredQuality: String = "4K"
    var preferredLanguage: String = "en"
    var subtitleLanguage: String = "ar"

    // MARK: - Subtitles & Arabic Settings
    var subdlApiKey: String = ""
    var openSubtitlesApiKey: String = ""
    var subtitleFontSize: Double = 58.0
    var subtitleFontWeight: String = "Medium"
    var subtitleFontName: String = "IBM Plex Sans Arabic"
    var subtitleTextColor: String = "Light Gray"
    var subtitleTextOpacity: Double = 0.80
    var subtitleBackgroundOpacity: Double = 0.0
    var subtitleBottomOffset: Double = 56.0
    var fixArabicRTL: Bool = true
    var fixReversedPunctuation: Bool = true
    var autoSyncSubtitles: Bool = false
    var subtitleAutoMode: String = "Preferred Languages"
    var secondarySubtitleLanguage: String = "en"

    // MARK: - AI Live Subtitle Translation
    var aiTranslationEnabled: Bool = false
    var aiTranslationProvider: String = "OpenAI"
    var aiTranslationApiKey: String = ""
    var aiTranslationTargetLanguage: String = "ar"
    var aiTranslationCustomEndpoint: String = "http://localhost:11434/v1/chat/completions"
    var aiTranslationModel: String = ""

    // MARK: - Playback Settings
    var resumePlaybackBehavior: String = "Ask"
    var nextEpisodeBehavior: String = "On · 10 s"
    var playAtOnce: Bool = false
    var autoPlayBestStream: Bool = true
    var dialogueBoostEnabled: Bool = false
    var seekPreviewThumbnailsEnabled: Bool = true
    var playerEngineName: String = "AetherEngine"
    var audioOutputMode: String = "Dolby Digital Plus 5.1"
    var dolbyVisionEnabled: Bool = true
    var dolbyVisionP7ToHDR10Fallback: Bool = true
    var hdrEnabled: Bool = true
    var matchContentFrameRate: Bool = true
    var losslessMultichannelAudio: Bool = true
    var objectAudioEnabled: Bool = true
    var seekCacheEnabled: Bool = true
    var sessionCacheLimitGB: Int = 2
    var bufferAheadMode: String = "Standard"
    var rewindOnResumeSeconds: Int = 5
    var audioSyncOffsetMs: Int = 0
    var externalPlayer: String = "Built-in AetherEngine"

    // MARK: - Skip Intro & Credits
    var skipIntroMode: String = "Skip After Delay"
    var skipRecapMode: String = "Skip After Delay"
    var skipCreditsMode: String = "Show Button"
    var skipDelaySeconds: Int = 8
    var useIntroDB: Bool = true

    // MARK: - Appearance & Artwork
    var homeHeroStyle: String = "Ambient"
    var moviesLayoutStyle: String = "Grid"
    var showWatchedIndicators: Bool = true
    var blurUnwatchedEpisodeThumbnails: Bool = false
    var hideUnwatchedEpisodeDescriptions: Bool = false
    var backgroundStyle: String = "Soft Glow"
    var autoPlayMutedTrailers: Bool = true
    var includeLogosInHome: Bool = true
    var preferredArtworkLanguage: String = "English"
    var showHomeTVShowsRow: Bool = true
    var showHomeMoviesRow: Bool = true
    var homeRowOrderSerialized: String = ""

    var homeRowOrder: [String] {
        get { Self.decodeHomeRowOrder(homeRowOrderSerialized) }
        set { homeRowOrderSerialized = Self.encodeHomeRowOrder(newValue) }
    }

    static func decodeHomeRowOrder(_ raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return decoded
    }

    static func encodeHomeRowOrder(_ order: [String]) -> String {
        guard !order.isEmpty,
              let data = try? JSONEncoder().encode(order),
              let json = String(data: data, encoding: .utf8) else {
            return ""
        }
        return json
    }

    // MARK: - Legacy Stored Properties (Retained for SwiftData Schema Migration Compatibility)
    var traktUsername: String = ""
    var traktScrobbleEnabled: Bool = true

    // MARK: - Init

    init(
        id: String = "default",
        tmdbApiKey: String = "",
        aioStreamsUrl: String = "",
        aioStreamsAdditionalUrls: String = "",
        mdblistApiKey: String = "",
        omdbApiKey: String = "",
        preferredQuality: String = "4K",
        preferredLanguage: String = "en",
        subtitleLanguage: String = "ar",
        subdlApiKey: String = "",
        openSubtitlesApiKey: String = "",
        subtitleFontSize: Double = 58.0,
        subtitleFontWeight: String = "Medium",
        subtitleFontName: String = "IBM Plex Sans Arabic",
        subtitleTextColor: String = "Light Gray",
        subtitleTextOpacity: Double = 0.80,
        subtitleBackgroundOpacity: Double = 0.0,
        subtitleBottomOffset: Double = 56.0,
        fixArabicRTL: Bool = true,
        fixReversedPunctuation: Bool = true,
        autoSyncSubtitles: Bool = false,
        subtitleAutoMode: String = "Preferred Languages",
        secondarySubtitleLanguage: String = "en",
        aiTranslationEnabled: Bool = false,
        aiTranslationProvider: String = "OpenAI",
        aiTranslationApiKey: String = "",
        aiTranslationTargetLanguage: String = "ar",
        aiTranslationCustomEndpoint: String = "http://localhost:11434/v1/chat/completions",
        aiTranslationModel: String = "",
        resumePlaybackBehavior: String = "Ask",
        nextEpisodeBehavior: String = "On · 10 s",
        playAtOnce: Bool = false,
        autoPlayBestStream: Bool = true,
        dialogueBoostEnabled: Bool = false,
        seekPreviewThumbnailsEnabled: Bool = true,
        playerEngineName: String = "AetherEngine",
        audioOutputMode: String = "Dolby Digital Plus 5.1",
        dolbyVisionEnabled: Bool = true,
        dolbyVisionP7ToHDR10Fallback: Bool = true,
        hdrEnabled: Bool = true,
        matchContentFrameRate: Bool = true,
        losslessMultichannelAudio: Bool = true,
        objectAudioEnabled: Bool = true,
        seekCacheEnabled: Bool = true,
        sessionCacheLimitGB: Int = 2,
        bufferAheadMode: String = "Standard",
        rewindOnResumeSeconds: Int = 5,
        audioSyncOffsetMs: Int = 0,
        externalPlayer: String = "Built-in AetherEngine",
        skipIntroMode: String = "Skip After Delay",
        skipRecapMode: String = "Skip After Delay",
        skipCreditsMode: String = "Show Button",
        skipDelaySeconds: Int = 8,
        useIntroDB: Bool = true,
        homeHeroStyle: String = "Ambient",
        moviesLayoutStyle: String = "Grid",
        showWatchedIndicators: Bool = true,
        blurUnwatchedEpisodeThumbnails: Bool = false,
        hideUnwatchedEpisodeDescriptions: Bool = false,
        backgroundStyle: String = "Soft Glow",
        autoPlayMutedTrailers: Bool = true,
        includeLogosInHome: Bool = true,
        preferredArtworkLanguage: String = "English",
        showHomeTVShowsRow: Bool = true,
        showHomeMoviesRow: Bool = true,
        homeRowOrder: [String] = [],
        traktUsername: String = "",
        traktScrobbleEnabled: Bool = true
    ) {
        self.id = id
        self.tmdbApiKey = tmdbApiKey
        self.aioStreamsUrl = aioStreamsUrl
        self.aioStreamsAdditionalUrls = aioStreamsAdditionalUrls
        self.mdblistApiKey = mdblistApiKey
        self.omdbApiKey = omdbApiKey
        self.preferredQuality = preferredQuality
        self.preferredLanguage = preferredLanguage
        self.subtitleLanguage = subtitleLanguage
        self.subdlApiKey = subdlApiKey
        self.openSubtitlesApiKey = openSubtitlesApiKey
        self.subtitleFontSize = subtitleFontSize
        self.subtitleFontWeight = subtitleFontWeight
        self.subtitleFontName = subtitleFontName
        self.subtitleTextColor = subtitleTextColor
        self.subtitleTextOpacity = subtitleTextOpacity
        self.subtitleBackgroundOpacity = subtitleBackgroundOpacity
        self.subtitleBottomOffset = subtitleBottomOffset
        self.fixArabicRTL = fixArabicRTL
        self.fixReversedPunctuation = fixReversedPunctuation
        self.autoSyncSubtitles = autoSyncSubtitles
        self.subtitleAutoMode = subtitleAutoMode
        self.secondarySubtitleLanguage = secondarySubtitleLanguage
        self.aiTranslationEnabled = aiTranslationEnabled
        self.aiTranslationProvider = aiTranslationProvider
        self.aiTranslationApiKey = aiTranslationApiKey
        self.aiTranslationTargetLanguage = aiTranslationTargetLanguage
        self.aiTranslationCustomEndpoint = aiTranslationCustomEndpoint
        self.aiTranslationModel = aiTranslationModel
        self.resumePlaybackBehavior = resumePlaybackBehavior
        self.nextEpisodeBehavior = nextEpisodeBehavior
        self.playAtOnce = playAtOnce
        self.autoPlayBestStream = autoPlayBestStream
        self.dialogueBoostEnabled = dialogueBoostEnabled
        self.seekPreviewThumbnailsEnabled = seekPreviewThumbnailsEnabled
        self.playerEngineName = playerEngineName
        self.audioOutputMode = audioOutputMode
        self.dolbyVisionEnabled = dolbyVisionEnabled
        self.dolbyVisionP7ToHDR10Fallback = dolbyVisionP7ToHDR10Fallback
        self.hdrEnabled = hdrEnabled
        self.matchContentFrameRate = matchContentFrameRate
        self.losslessMultichannelAudio = losslessMultichannelAudio
        self.objectAudioEnabled = objectAudioEnabled
        self.seekCacheEnabled = seekCacheEnabled
        self.sessionCacheLimitGB = sessionCacheLimitGB
        self.bufferAheadMode = bufferAheadMode
        self.rewindOnResumeSeconds = rewindOnResumeSeconds
        self.audioSyncOffsetMs = audioSyncOffsetMs
        self.externalPlayer = externalPlayer
        self.skipIntroMode = skipIntroMode
        self.skipRecapMode = skipRecapMode
        self.skipCreditsMode = skipCreditsMode
        self.skipDelaySeconds = skipDelaySeconds
        self.useIntroDB = useIntroDB
        self.homeHeroStyle = homeHeroStyle
        self.moviesLayoutStyle = moviesLayoutStyle
        self.showWatchedIndicators = showWatchedIndicators
        self.blurUnwatchedEpisodeThumbnails = blurUnwatchedEpisodeThumbnails
        self.hideUnwatchedEpisodeDescriptions = hideUnwatchedEpisodeDescriptions
        self.backgroundStyle = backgroundStyle
        self.autoPlayMutedTrailers = autoPlayMutedTrailers
        self.includeLogosInHome = includeLogosInHome
        self.preferredArtworkLanguage = preferredArtworkLanguage
        self.showHomeTVShowsRow = showHomeTVShowsRow
        self.showHomeMoviesRow = showHomeMoviesRow
        self.homeRowOrderSerialized = Self.encodeHomeRowOrder(homeRowOrder)
        self.traktUsername = traktUsername
        self.traktScrobbleEnabled = traktScrobbleEnabled
    }
}
