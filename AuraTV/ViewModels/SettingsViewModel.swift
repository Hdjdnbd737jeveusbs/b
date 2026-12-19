import Foundation
import SwiftData
import Observation

// MARK: - Export / Import Codable Model

private struct WatchHistoryExport: Codable {
    let tmdbId: Int
    let mediaType: String
    let title: String
    let posterPath: String?
    let backdropPath: String?
    let currentTime: Double
    let totalDuration: Double
    let seasonNumber: Int?
    let episodeNumber: Int?
    let episodeTitle: String?
    let episodeStillPath: String?
    let lastWatched: Date
    let isCompleted: Bool
}

@Observable
@MainActor
final class SettingsViewModel {

    // MARK: - Published State

    private var loadedCredentials = AuraStoredCredentials()
    var tmdbApiKey: String = ""
    var aioStreamsUrl: String = ""
    var aioStreamsAdditionalUrls: String = ""
    var quickManifestInput: String = ""
    var libraryAddonURLInput: String = ""
    var mdblistApiKey: String = ""
    var omdbApiKey: String = ""
    var preferredQuality: String = "4K"
    var preferredLanguage: String = "en"
    var subtitleLanguage: String = "ar"
    var secondarySubtitleLanguage: String = "en"
    var subtitleAutoMode: String = "Preferred Languages"

    var subdlApiKey: String = ""
    var openSubtitlesApiKey: String = ""
    var subtitleFontSize: Double = 58.0
    var subtitleFontWeight: String = "Medium"
    var subtitleFontName: String = SubtitleStyle.defaultFontName
    var subtitleTextColor: String = "Light Gray"
    var subtitleTextOpacity: Double = 0.80
    var subtitleBackgroundOpacity: Double = 0.0
    var subtitleBottomOffset: Double = 56.0
    var fixArabicRTL: Bool = true
    var fixReversedPunctuation: Bool = true
    var autoSyncSubtitles: Bool = false

    // AI Live Subtitle Translation
    var aiTranslationEnabled: Bool = false
    var aiTranslationProvider: String = "OpenAI"
    var aiTranslationApiKey: String = ""
    var aiTranslationTargetLanguage: String = "ar"
    var aiTranslationCustomEndpoint: String = "http://localhost:11434/v1/chat/completions"
    var aiTranslationModel: String = ""

    // Playback
    var resumePlaybackBehavior: String = "Ask"
    var nextEpisodeBehavior: String = "On · 10 s"
    var playAtOnce: Bool = false
    var autoPlayBestStream: Bool = true
    var dialogueBoostEnabled: Bool = false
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

    // Skip Intro & Credits
    var skipIntroMode: String = "Skip After Delay"
    var skipRecapMode: String = "Skip After Delay"
    var skipCreditsMode: String = "Show Button"
    var skipDelaySeconds: Int = 8
    var useIntroDB: Bool = true

    // Appearance & Artwork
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
    var homeRowOrder: [String] = []

    // Trakt Preferences (Persisted in AppSettings & AuraBackupService)
    var traktUsername: String = ""
    var traktScrobbleEnabled: Bool = true

    var isSaving: Bool = false
    var isAddingJSONAddon: Bool = false
    var jsonAddonStatusMessage: String?
    var jsonAddonErrorMessage: String?
    var backupRestoreURLInput: String = ""
    var isRestoringBackup: Bool = false
    var backupRestoreStatusMessage: String?
    var backupRestoreErrorMessage: String?
    var statusMessage: String?
    var error: String?
    var connectionTestStatus: String?
    var isTestingConnection: Bool = false

    var installedAddons: [InstalledJSONAddon] {
        AIOStreamsService.shared.installedAddons
    }

    // MARK: - Static Option Lists

    nonisolated static let qualityOptions = ["4K", "1080p", "720p", "480p"]
    nonisolated static let homeLayoutOptions = ["Ambient", "Spotlight"]
    nonisolated static let moviesLayoutOptions = ["Grid", "List"]
    nonisolated static let backgroundStyleOptions = AuraBackgroundStyle.allCases.map(\.rawValue)
    nonisolated static let resumeOptions = ["Ask", "Resume", "Start Over"]
    nonisolated static let nextEpisodeOptions = ["On · 10 s", "On · 5 s", "Off"]
    nonisolated static let playerEngineOptions = ["AetherEngine", "AVPlayer"]
    nonisolated static let audioModeOptions = ["Dolby Digital Plus 5.1", "Stereo"]
    nonisolated static let sessionCacheLimitOptions = [2, 3, 4]
    nonisolated static let bufferAheadOptions = ["Standard", "Extended", "Unlimited"]
    nonisolated static let rewindOnResumeOptions = [0, 3, 5, 10]
    nonisolated static let externalPlayerOptions = ["Built-in AetherEngine", "Infuse", "VidHub", "VLC", "SenPlayer"]
    nonisolated static let subtitleAutoOptions = ["Preferred Languages", "Always On", "Off"]
    nonisolated static let subtitleSizeOptions: [Double] = [34, 44, 54, 58, 64]
    nonisolated static let fontWeightOptions = ["Regular", "Medium", "Semibold", "Bold"]
    nonisolated static var fontNameOptions: [String] { SubtitleProcessor.availableFonts }
    nonisolated static let subtitleColorOptions = SubtitleStyle.allColorNames
    nonisolated static let subtitleBackgroundOpacityOptions: [Double] = [0.0, 0.25, 0.5, 0.75]
    nonisolated static let subtitleBottomOffsetOptions: [Double] = [40, 56, 80, 110, 140]
    nonisolated static let aiTranslationProviderOptions = [
        "OpenAI",
        "Gemini",
        "Claude",
        "Groq",
        "Custom (Ollama / OpenAI)"
    ]
    nonisolated static let skipModeOptions = ["Skip After Delay", "Show Button", "Off"]
    nonisolated static let skipDelayOptions = [3, 5, 8, 10]
    nonisolated static let artworkLanguageOptions = ["English", "Arabic", "All Languages"]

    nonisolated static let languageOptions: [(code: String, name: String)] = [
        ("en", "English"),
        ("ar", "Arabic"),
        ("es", "Spanish"),
        ("fr", "French"),
        ("de", "German"),
        ("it", "Italian"),
        ("ja", "Japanese"),
        ("ko", "Korean"),
        ("pt", "Portuguese"),
        ("tr", "Turkish")
    ]

    func defaultAIModelPlaceholder(for provider: String) -> String {
        switch provider {
        case "Gemini": return "gemini-2.0-flash (default)"
        case "Claude": return "claude-3-5-haiku-latest (default)"
        case "Groq": return "llama-3.3-70b-versatile (default)"
        case "Custom (Ollama / OpenAI)": return "llama3.2 (default)"
        default: return "gpt-4o-mini (default)"
        }
    }

    func displayLanguageName(for code: String) -> String {
        Self.languageOptions.first(where: { $0.code == code })?.name ?? code.uppercased()
    }

    func displayRewindOnResume(_ seconds: Int) -> String {
        seconds == 0 ? "Off" : "\(seconds) s"
    }

    func formatAudioSyncOffset(_ ms: Int) -> String {
        if ms == 0 { return "0 ms" }
        return ms > 0 ? "+\(ms) ms" : "\(ms) ms"
    }

    func adjustAudioSyncOffset(by deltaMs: Int) {
        audioSyncOffsetMs = max(-2000, min(2000, audioSyncOffsetMs + deltaMs))
    }

    // MARK: - Load Settings

    @MainActor
    func loadSettings(context: ModelContext) {
        let descriptor = FetchDescriptor<AppSettings>(
            predicate: #Predicate<AppSettings> { settings in
                settings.id == "default"
            }
        )

        do {
            let results = try context.fetch(descriptor)
            if let settings = results.first {
                var needsMigrationSave = AuraKeychainStore.migrateLegacyCredentials(from: settings)
                let normalizedFont = SubtitleStyle.normalizedFontName(settings.subtitleFontName)
                if settings.subtitleFontName != normalizedFont {
                    settings.subtitleFontName = normalizedFont
                    needsMigrationSave = true
                }
                if needsMigrationSave {
                    try? context.save()
                }
                let credentials = AuraKeychainStore.loadCredentials(for: settings)
                loadedCredentials = credentials
                tmdbApiKey = credentials.tmdbApiKey
                AIOStreamsService.shared.migrateLegacyManifestsIfNeeded(
                    primary: settings.aioStreamsUrl,
                    additional: settings.aioStreamsAdditionalUrls
                )
                aioStreamsUrl = AIOStreamsService.shared.manifestURL
                aioStreamsAdditionalUrls = AIOStreamsService.shared.additionalManifestURLs
                mdblistApiKey = credentials.mdblistApiKey
                omdbApiKey = credentials.omdbApiKey
                preferredQuality = settings.preferredQuality
                preferredLanguage = settings.preferredLanguage
                subtitleLanguage = settings.subtitleLanguage
                secondarySubtitleLanguage = settings.secondarySubtitleLanguage
                subtitleAutoMode = settings.subtitleAutoMode

                subdlApiKey = credentials.subdlApiKey
                openSubtitlesApiKey = credentials.openSubtitlesApiKey
                subtitleFontSize = settings.subtitleFontSize
                subtitleFontWeight = settings.subtitleFontWeight
                subtitleFontName = normalizedFont
                subtitleTextColor = Self.subtitleColorOptions.contains(settings.subtitleTextColor)
                    ? settings.subtitleTextColor
                    : "Light Gray"
                subtitleTextOpacity = settings.subtitleTextOpacity > 0.1 ? settings.subtitleTextOpacity : 0.80
                subtitleBackgroundOpacity = settings.subtitleBackgroundOpacity
                subtitleBottomOffset = settings.subtitleBottomOffset
                fixArabicRTL = settings.fixArabicRTL
                fixReversedPunctuation = settings.fixReversedPunctuation
                autoSyncSubtitles = settings.autoSyncSubtitles

                aiTranslationEnabled = settings.aiTranslationEnabled
                aiTranslationProvider = Self.aiTranslationProviderOptions.contains(settings.aiTranslationProvider)
                    ? settings.aiTranslationProvider
                    : "OpenAI"
                aiTranslationApiKey = credentials.aiTranslationApiKey
                aiTranslationTargetLanguage = settings.aiTranslationTargetLanguage.isEmpty ? "ar" : settings.aiTranslationTargetLanguage
                aiTranslationCustomEndpoint = settings.aiTranslationCustomEndpoint.isEmpty
                    ? "http://localhost:11434/v1/chat/completions"
                    : settings.aiTranslationCustomEndpoint
                aiTranslationModel = settings.aiTranslationModel

                resumePlaybackBehavior = settings.resumePlaybackBehavior
                nextEpisodeBehavior = settings.nextEpisodeBehavior
                playAtOnce = settings.playAtOnce
                autoPlayBestStream = settings.autoPlayBestStream
                dialogueBoostEnabled = settings.dialogueBoostEnabled
                playerEngineName = Self.playerEngineOptions.contains(settings.playerEngineName) ? settings.playerEngineName : "AetherEngine"
                audioOutputMode = settings.audioOutputMode
                dolbyVisionEnabled = settings.dolbyVisionEnabled
                dolbyVisionP7ToHDR10Fallback = settings.dolbyVisionP7ToHDR10Fallback
                hdrEnabled = settings.hdrEnabled
                matchContentFrameRate = settings.matchContentFrameRate
                losslessMultichannelAudio = settings.losslessMultichannelAudio
                objectAudioEnabled = settings.objectAudioEnabled
                seekCacheEnabled = settings.seekCacheEnabled
                sessionCacheLimitGB = Self.sessionCacheLimitOptions.contains(settings.sessionCacheLimitGB) ? settings.sessionCacheLimitGB : 2
                bufferAheadMode = Self.bufferAheadOptions.contains(settings.bufferAheadMode) ? settings.bufferAheadMode : "Standard"
                rewindOnResumeSeconds = Self.rewindOnResumeOptions.contains(settings.rewindOnResumeSeconds) ? settings.rewindOnResumeSeconds : 5
                audioSyncOffsetMs = max(-2000, min(2000, settings.audioSyncOffsetMs))
                externalPlayer = Self.externalPlayerOptions.contains(settings.externalPlayer) ? settings.externalPlayer : "Built-in AetherEngine"

                skipIntroMode = settings.skipIntroMode
                skipRecapMode = settings.skipRecapMode
                skipCreditsMode = settings.skipCreditsMode
                skipDelaySeconds = settings.skipDelaySeconds
                useIntroDB = settings.useIntroDB

                homeHeroStyle = settings.homeHeroStyle
                moviesLayoutStyle = settings.moviesLayoutStyle
                showWatchedIndicators = settings.showWatchedIndicators
                blurUnwatchedEpisodeThumbnails = settings.blurUnwatchedEpisodeThumbnails
                hideUnwatchedEpisodeDescriptions = settings.hideUnwatchedEpisodeDescriptions
                backgroundStyle = Self.backgroundStyleOptions.contains(settings.backgroundStyle) ? settings.backgroundStyle : "Soft Glow"
                autoPlayMutedTrailers = settings.autoPlayMutedTrailers
                includeLogosInHome = settings.includeLogosInHome
                preferredArtworkLanguage = settings.preferredArtworkLanguage
                traktUsername = settings.traktUsername
                traktScrobbleEnabled = settings.traktScrobbleEnabled

                let savedLayout = HomeCatalogRowConfig.load(from: .standard)
                let settingsAtDefault = settings.showHomeTVShowsRow && settings.showHomeMoviesRow && settings.homeRowOrder.isEmpty
                if settingsAtDefault && !savedLayout.isEmpty {
                    showHomeTVShowsRow = HomeCatalogRowConfig.isBuiltInRowVisible(HomeCatalogRowConfig.tvShowsID, in: savedLayout)
                    showHomeMoviesRow = HomeCatalogRowConfig.isBuiltInRowVisible(HomeCatalogRowConfig.moviesID, in: savedLayout)
                    homeRowOrder = savedLayout.map(\.id)
                } else {
                    showHomeTVShowsRow = settings.showHomeTVShowsRow
                    showHomeMoviesRow = settings.showHomeMoviesRow
                    homeRowOrder = settings.homeRowOrder
                    HomeCatalogLayoutStore.shared.applyPreferences(
                        showTVShows: showHomeTVShowsRow,
                        showMovies: showHomeMoviesRow,
                        orderedIds: homeRowOrder
                    )
                }
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - Save Settings

    @MainActor
    func saveSettings(context: ModelContext) {
        isSaving = true
        error = nil

        let descriptor = FetchDescriptor<AppSettings>(
            predicate: #Predicate<AppSettings> { settings in
                settings.id == "default"
            }
        )

        do {
            let results = try context.fetch(descriptor)
            let settings: AppSettings

            if let existing = results.first {
                settings = existing
            } else {
                settings = AppSettings()
                context.insert(settings)
            }

            let enabledUrls = AIOStreamsService.shared.enabledAddons.map(\.url)
            aioStreamsUrl = enabledUrls.first ?? ""
            aioStreamsAdditionalUrls = enabledUrls.dropFirst().joined(separator: "\n")

            let credentials = AuraStoredCredentials(
                tmdbApiKey: tmdbApiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                mdblistApiKey: mdblistApiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                omdbApiKey: omdbApiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                subdlApiKey: subdlApiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                openSubtitlesApiKey: openSubtitlesApiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                aiTranslationApiKey: aiTranslationApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            // Saving unrelated preferences must not require Keychain access.
            if credentials != loadedCredentials {
                try AuraKeychainStore.saveCredentials(credentials, clearing: settings)
                loadedCredentials = credentials
            }

            settings.aioStreamsUrl = aioStreamsUrl
            settings.aioStreamsAdditionalUrls = aioStreamsAdditionalUrls
            settings.preferredQuality = preferredQuality
            settings.preferredLanguage = preferredLanguage
            settings.subtitleLanguage = subtitleLanguage
            settings.secondarySubtitleLanguage = secondarySubtitleLanguage
            settings.subtitleAutoMode = subtitleAutoMode

            settings.subtitleFontSize = subtitleFontSize
            settings.subtitleFontWeight = subtitleFontWeight
            subtitleFontName = SubtitleStyle.normalizedFontName(subtitleFontName)
            settings.subtitleFontName = subtitleFontName
            settings.subtitleTextColor = subtitleTextColor
            settings.subtitleTextOpacity = min(max(subtitleTextOpacity, 0.40), 1.0)
            settings.subtitleBackgroundOpacity = subtitleBackgroundOpacity
            settings.subtitleBottomOffset = subtitleBottomOffset
            settings.fixArabicRTL = fixArabicRTL
            settings.fixReversedPunctuation = fixReversedPunctuation
            settings.autoSyncSubtitles = autoSyncSubtitles

            settings.aiTranslationEnabled = aiTranslationEnabled
            settings.aiTranslationProvider = aiTranslationProvider
            settings.aiTranslationTargetLanguage = aiTranslationTargetLanguage
            settings.aiTranslationCustomEndpoint = aiTranslationCustomEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            settings.aiTranslationModel = aiTranslationModel.trimmingCharacters(in: .whitespacesAndNewlines)

            settings.resumePlaybackBehavior = resumePlaybackBehavior
            settings.nextEpisodeBehavior = nextEpisodeBehavior
            settings.playAtOnce = playAtOnce
            settings.autoPlayBestStream = autoPlayBestStream
            settings.dialogueBoostEnabled = dialogueBoostEnabled
            settings.playerEngineName = playerEngineName
            settings.audioOutputMode = audioOutputMode
            settings.dolbyVisionEnabled = dolbyVisionEnabled
            settings.dolbyVisionP7ToHDR10Fallback = dolbyVisionP7ToHDR10Fallback
            settings.hdrEnabled = hdrEnabled
            settings.matchContentFrameRate = matchContentFrameRate
            settings.losslessMultichannelAudio = losslessMultichannelAudio
            settings.objectAudioEnabled = objectAudioEnabled
            settings.seekCacheEnabled = seekCacheEnabled
            settings.sessionCacheLimitGB = sessionCacheLimitGB
            settings.bufferAheadMode = bufferAheadMode
            settings.rewindOnResumeSeconds = rewindOnResumeSeconds
            settings.audioSyncOffsetMs = audioSyncOffsetMs
            settings.externalPlayer = externalPlayer

            settings.skipIntroMode = skipIntroMode
            settings.skipRecapMode = skipRecapMode
            settings.skipCreditsMode = skipCreditsMode
            settings.skipDelaySeconds = skipDelaySeconds
            settings.useIntroDB = useIntroDB

            settings.homeHeroStyle = homeHeroStyle
            settings.moviesLayoutStyle = moviesLayoutStyle
            settings.showWatchedIndicators = showWatchedIndicators
            settings.blurUnwatchedEpisodeThumbnails = blurUnwatchedEpisodeThumbnails
            settings.hideUnwatchedEpisodeDescriptions = hideUnwatchedEpisodeDescriptions
            settings.backgroundStyle = backgroundStyle
            settings.autoPlayMutedTrailers = autoPlayMutedTrailers
            settings.includeLogosInHome = includeLogosInHome
            settings.preferredArtworkLanguage = preferredArtworkLanguage
            settings.traktUsername = traktUsername.trimmingCharacters(in: .whitespacesAndNewlines)
            settings.traktScrobbleEnabled = traktScrobbleEnabled

            HomeCatalogLayoutStore.shared.applyPreferences(
                showTVShows: showHomeTVShowsRow,
                showMovies: showHomeMoviesRow,
                orderedIds: homeRowOrder
            )
            let resolvedOrder = HomeCatalogLayoutStore.shared.orderedRowIDs
            if !resolvedOrder.isEmpty {
                homeRowOrder = resolvedOrder
            }
            settings.showHomeTVShowsRow = showHomeTVShowsRow
            settings.showHomeMoviesRow = showHomeMoviesRow
            settings.homeRowOrder = homeRowOrder

            try context.save()

            TMDBService.shared.apiKey = credentials.tmdbApiKey
            AIOStreamsService.shared.manifestURL = settings.aioStreamsUrl
            AIOStreamsService.shared.additionalManifestURLs = settings.aioStreamsAdditionalUrls
            MDBListService.shared.apiKey = credentials.mdblistApiKey
            OMDbSeasonRatingsService.shared.apiKey = credentials.omdbApiKey
            SubtitleService.shared.subdlApiKey = credentials.subdlApiKey
            SubtitleService.shared.openSubtitlesApiKey = credentials.openSubtitlesApiKey
        } catch {
            self.error = error.localizedDescription
        }

        isSaving = false
    }

    @MainActor
    func syncHomeLayoutFromStore(_ store: HomeCatalogLayoutStore? = nil, context: ModelContext) {
        let resolvedStore = store ?? HomeCatalogLayoutStore.shared
        showHomeTVShowsRow = resolvedStore.showTVShowsRow
        showHomeMoviesRow = resolvedStore.showMoviesRow
        homeRowOrder = resolvedStore.orderedRowIDs
        saveSettings(context: context)
    }

    // MARK: - Option Cycling Helper

    func nextValue<T: Equatable>(after current: T, in list: [T]) -> T {
        guard let idx = list.firstIndex(of: current) else {
            return list.first ?? current
        }
        return list[(idx + 1) % list.count]
    }

    func displaySessionCacheLimit(_ gb: Int) -> String {
        gb <= 0 ? "Auto" : "\(gb) GB"
    }

    // MARK: - Export / Import / Clear Watch History

    @MainActor
    func exportWatchHistory(context: ModelContext) -> Data? {
        let descriptor = FetchDescriptor<WatchHistory>(
            sortBy: [SortDescriptor(\.lastWatched, order: .reverse)]
        )

        do {
            let items = try context.fetch(descriptor)
            let exportItems = items.map { item in
                WatchHistoryExport(
                    tmdbId: item.tmdbId,
                    mediaType: item.mediaType,
                    title: item.title,
                    posterPath: item.posterPath,
                    backdropPath: item.backdropPath,
                    currentTime: item.currentTime,
                    totalDuration: item.totalDuration,
                    seasonNumber: item.seasonNumber,
                    episodeNumber: item.episodeNumber,
                    episodeTitle: item.episodeTitle,
                    episodeStillPath: item.episodeStillPath,
                    lastWatched: item.lastWatched,
                    isCompleted: item.isCompleted
                )
            }

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601

            let data = try encoder.encode(exportItems)
            statusMessage = "Exported \(items.count) items to JSON."
            return data
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    @MainActor
    func clearWatchHistory(context: ModelContext) {
        let descriptor = FetchDescriptor<WatchHistory>()
        do {
            let items = try context.fetch(descriptor)
            for item in items { context.delete(item) }
            try context.save()
            statusMessage = "Watch history cleared."
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor
    func clearWatchlist(context: ModelContext) {
        let descriptor = FetchDescriptor<WatchlistItem>()
        do {
            let items = try context.fetch(descriptor)
            for item in items { context.delete(item) }
            try context.save()
            statusMessage = "Watchlist cleared."
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor
    func clearCustomArtwork(context: ModelContext) {
        let descriptor = FetchDescriptor<CustomArtwork>()
        do {
            let items = try context.fetch(descriptor)
            for item in items { context.delete(item) }
            try context.save()
            statusMessage = "Restored default TMDB artwork for \(items.count) titles."
        } catch {
            self.error = error.localizedDescription
        }
    }

    var configuredManifestURLs: [String] {
        installedAddons.map(\.url)
    }

    private static func splitManifestEntries(_ raw: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        let parts = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: CharacterSet.newlines.union(CharacterSet(charactersIn: ",")))
        for part in parts {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    @MainActor
    func addStrictJSONAddon(_ rawInput: String, context: ModelContext) async {
        jsonAddonStatusMessage = nil
        jsonAddonErrorMessage = nil

        guard AIOStreamsService.validatedStrictJSONURL(from: rawInput) != nil else {
            jsonAddonErrorMessage = AIOStreamsService.invalidJSONURLErrorMessage
            return
        }

        isAddingJSONAddon = true
        defer { isAddingJSONAddon = false }

        do {
            let installed = try await AIOStreamsService.shared.installJSONAddon(from: rawInput)
            libraryAddonURLInput = ""
            saveSettings(context: context)
            let capsSummary = installed.capabilities.map(\.rawValue).joined(separator: ", ")
            if capsSummary.isEmpty {
                jsonAddonStatusMessage = "Added \"\(installed.name)\""
            } else {
                jsonAddonStatusMessage = "Added \"\(installed.name)\" (\(capsSummary))"
            }
            statusMessage = jsonAddonStatusMessage
        } catch {
            jsonAddonErrorMessage = error.localizedDescription
        }
    }

    @MainActor
    func toggleJSONAddon(_ addon: InstalledJSONAddon, context: ModelContext) {
        AIOStreamsService.shared.setAddonEnabled(addon.url, isEnabled: !addon.isEnabled)
        saveSettings(context: context)
        let stateLabel = !addon.isEnabled ? "Enabled" : "Disabled"
        jsonAddonStatusMessage = "\(stateLabel) \"\(addon.name)\""
        jsonAddonErrorMessage = nil
    }

    @MainActor
    func removeJSONAddon(_ addon: InstalledJSONAddon, context: ModelContext) {
        AIOStreamsService.shared.removeInstalledAddon(addon.url)
        saveSettings(context: context)
        jsonAddonStatusMessage = "Removed \"\(addon.name)\""
        jsonAddonErrorMessage = nil
    }

    @MainActor
    func addAndValidateManifestURL(_ rawInput: String, context: ModelContext) async {
        await addStrictJSONAddon(rawInput, context: context)
        connectionTestStatus = jsonAddonErrorMessage ?? jsonAddonStatusMessage
    }

    @MainActor
    func removeManifestURL(_ targetURL: String, context: ModelContext) {
        AIOStreamsService.shared.removeInstalledAddon(targetURL)
        saveSettings(context: context)
        let remaining = installedAddons.count
        connectionTestStatus = remaining == 0
            ? "Removed addon URL."
            : "Removed addon. \(remaining) addon(s) remaining."
    }

    @MainActor
    func testAIOStreamsConnection() async {
        isTestingConnection = true
        connectionTestStatus = nil
        let targets = installedAddons.filter(\.isEnabled)
        guard !targets.isEmpty else {
            connectionTestStatus = "No enabled JSON addons configured."
            isTestingConnection = false
            return
        }

        var passedNames: [String] = []
        var firstError: String?

        for addon in targets {
            do {
                let refreshed = try await AIOStreamsService.shared.installJSONAddon(
                    from: addon.url,
                    preserveExistingOrderAndEnablement: true
                )
                passedNames.append(refreshed.name)
            } catch {
                if firstError == nil {
                    firstError = "\(addon.name): \(error.localizedDescription)"
                }
            }
        }

        if let firstError, passedNames.isEmpty {
            connectionTestStatus = firstError
        } else if let firstError {
            connectionTestStatus = "Verified \(passedNames.joined(separator: ", ")) · Failed: \(firstError)"
        } else {
            connectionTestStatus = "Connected to \(passedNames.count) JSON addon(s): \(passedNames.joined(separator: ", "))"
        }

        isTestingConnection = false
    }

    // MARK: - Sideload-Safe URL Backup Restore

    @MainActor
    func restoreBackupFromURL(_ rawInput: String, context: ModelContext) async {
        backupRestoreStatusMessage = nil
        backupRestoreErrorMessage = nil

        guard AIOStreamsService.validatedStrictJSONURL(from: rawInput) != nil else {
            backupRestoreErrorMessage = AuraBackupError.invalidBackupURL.localizedDescription
            return
        }

        isRestoringBackup = true
        defer { isRestoringBackup = false }

        do {
            let summary = try await AuraBackupService.restoreFromBackupURL(rawInput, context: context)
            loadSettings(context: context)
            backupRestoreURLInput = ""
            backupRestoreStatusMessage = summary.conciseDescription
            statusMessage = summary.conciseDescription
        } catch {
            backupRestoreErrorMessage = error.localizedDescription
        }
    }
}
