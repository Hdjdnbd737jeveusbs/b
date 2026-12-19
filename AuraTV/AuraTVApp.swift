import SwiftUI
import SwiftData
import os
#if canImport(AetherEngine)
import AetherEngine
#endif

@main
struct AuraTVApp: App {
    private nonisolated static let logger = Logger(subsystem: "com.auratv.AuraTV", category: "App")

    #if DEBUG
    private nonisolated static let previewFixtureArguments: Set<String> = [
        "moviedetail",
        "seriesdetail",
        "persondetail",
        "streampicker",
        "playerhud",
        "subtitlesmenu",
        "subtitlesync",
        "playbackloading",
        "changeartwork",
        "nativecontrolgallery",
        "nativecontrollab"
    ]

    nonisolated static func rawScreenshotTabArgument(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        defaults: UserDefaults = .standard
    ) -> String? {
        let raw: String?
        if let idx = arguments.firstIndex(of: "-screenshotTab"), arguments.indices.contains(idx + 1) {
            raw = arguments[idx + 1]
        } else {
            raw = defaults.string(forKey: "screenshotTab")
        }
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    nonisolated static func isPreviewFixtureArgument(_ rawValue: String?) -> Bool {
        guard let normalized = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !normalized.isEmpty else {
            return false
        }
        return previewFixtureArguments.contains(normalized)
    }

    nonisolated static var isIsolatedPreviewFixtureLaunch: Bool {
        isPreviewFixtureArgument(rawScreenshotTabArgument())
            || ProcessInfo.processInfo.arguments.contains("-previewCatalogSeed")
    }
    #endif

    var sharedModelContainer: ModelContainer = {
        #if AURATV_CONTROL_LAB
        return AuraTVApp.makeResilientModelContainer(inMemory: true)
        #elseif DEBUG
        if AuraTVApp.isIsolatedPreviewFixtureLaunch {
            return AuraTVApp.makeResilientModelContainer(inMemory: true)
        }
        return AuraTVApp.makeResilientModelContainer()
        #else
        return AuraTVApp.makeResilientModelContainer()
        #endif
    }()

    nonisolated static func makeResilientModelContainer(
        storeURL: URL? = nil,
        inMemory: Bool = false
    ) -> ModelContainer {
        let schema = Schema([
            WatchHistory.self,
            WatchlistItem.self,
            AppSettings.self,
            CustomArtwork.self
        ])

        let persistentConfig: ModelConfiguration
        if inMemory {
            persistentConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else if let storeURL {
            persistentConfig = ModelConfiguration(schema: schema, url: storeURL, allowsSave: true)
        } else {
            persistentConfig = ModelConfiguration(isStoredInMemoryOnly: false)
        }

        do {
            return try ModelContainer(for: schema, configurations: [persistentConfig])
        } catch {
            logger.error("Initial ModelContainer open failed: \(error.localizedDescription, privacy: .public). Attempting store recovery...")
            if !inMemory {
                removeCorruptStoreArtifacts(at: persistentConfig.url)
            }

            do {
                let recoveredConfig: ModelConfiguration
                if inMemory {
                    recoveredConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
                } else if let storeURL {
                    recoveredConfig = ModelConfiguration(schema: schema, url: storeURL, allowsSave: true)
                } else {
                    recoveredConfig = ModelConfiguration(isStoredInMemoryOnly: false)
                }
                return try ModelContainer(for: schema, configurations: [recoveredConfig])
            } catch {
                logger.error("Recovered ModelContainer open failed: \(error.localizedDescription, privacy: .public). Falling back to in-memory store.")
                let memoryConfig = ModelConfiguration(isStoredInMemoryOnly: true)
                if let memoryContainer = try? ModelContainer(for: schema, configurations: [memoryConfig]) {
                    return memoryContainer
                }
                // Guaranteed minimal in-memory schema fallback without crashing
                let fallbackSchema = Schema([AppSettings.self])
                let minimalMemory = ModelConfiguration(isStoredInMemoryOnly: true)
                return try! ModelContainer(for: fallbackSchema, configurations: [minimalMemory])
            }
        }
    }

    private nonisolated static func removeCorruptStoreArtifacts(at storeURL: URL) {
        let fm = FileManager.default
        let basePath = storeURL.path
        let candidates = [
            storeURL,
            URL(fileURLWithPath: basePath + "-shm"),
            URL(fileURLWithPath: basePath + "-wal"),
            URL(fileURLWithPath: basePath + "-journal")
        ]
        for candidate in candidates {
            if fm.fileExists(atPath: candidate.path) {
                try? fm.removeItem(at: candidate)
            }
        }
    }

    init() {
        #if !AURATV_CONTROL_LAB
        #if DEBUG
        let isIsolatedPreview = Self.isIsolatedPreviewFixtureLaunch
        #else
        let isIsolatedPreview = false
        #endif
        if !isIsolatedPreview {
            // Clean up any orphaned temporary streaming cache from interrupted sessions on startup.
            #if canImport(AetherEngine)
            AetherEngine.discardRetainedSessionCache()
            #endif
            CacheMaintenanceService.scheduleOrphanCacheCleanup()
            // Load API key from persisted settings into the shared service.
            loadAPIKeyFromSettings()
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            #if AURATV_CONTROL_LAB
            NativeControlLaboratoryRootView()
                .preferredColorScheme(.dark)
            #elseif DEBUG
            if Self.rawScreenshotTabArgument()?.lowercased() == "nativecontrollab" {
                NativeControlLaboratoryRootView()
                    .preferredColorScheme(.dark)
            } else {
                ContentView()
                    .preferredColorScheme(.dark)
                    .dynamicTypeSize(.small ... .large)
            }
            #else
            ContentView()
                .preferredColorScheme(.dark)
                .dynamicTypeSize(.small ... .large)
            #endif
        }
        .modelContainer(sharedModelContainer)
    }

    // MARK: - Helpers

    #if !AURATV_CONTROL_LAB
    private func loadAPIKeyFromSettings() {
        let context = sharedModelContainer.mainContext
        let descriptor = FetchDescriptor<AppSettings>()

        do {
            let all = try context.fetch(descriptor)
            if let settings = all.first {
                var needsSave = AuraKeychainStore.migrateLegacyCredentials(from: settings)
                let normalizedFont = SubtitleStyle.normalizedFontName(settings.subtitleFontName)
                if settings.subtitleFontName != normalizedFont {
                    settings.subtitleFontName = normalizedFont
                    needsSave = true
                }
                if !SettingsViewModel.playerEngineOptions.contains(settings.playerEngineName) {
                    settings.playerEngineName = "AetherEngine"
                    needsSave = true
                }
                if needsSave {
                    do {
                        try context.save()
                    } catch {
                        Self.logger.error("Failed to save normalized AppSettings: \(error.localizedDescription, privacy: .public)")
                    }
                }
                let credentials = AuraKeychainStore.loadCredentials(for: settings)
                TMDBService.shared.apiKey = credentials.tmdbApiKey
                AIOStreamsService.shared.manifestURL = settings.aioStreamsUrl
                AIOStreamsService.shared.additionalManifestURLs = settings.aioStreamsAdditionalUrls
                AIOStreamsService.shared.migrateLegacyManifestsIfNeeded(
                    primary: settings.aioStreamsUrl,
                    additional: settings.aioStreamsAdditionalUrls
                )
                MDBListService.shared.apiKey = credentials.mdblistApiKey
                OMDbSeasonRatingsService.shared.apiKey = credentials.omdbApiKey
                SubtitleService.shared.subdlApiKey = credentials.subdlApiKey
                SubtitleService.shared.openSubtitlesApiKey = credentials.openSubtitlesApiKey
                Self.logger.notice("Loaded existing AppSettings (TMDB key configured: \(!credentials.tmdbApiKey.isEmpty))")
            } else {
                let defaults = AppSettings(
                    subtitleFontSize: 58,
                    subtitleFontWeight: "Medium",
                    subtitleFontName: SubtitleStyle.defaultFontName
                )
                context.insert(defaults)
                try? context.save()
                let credentials = AuraKeychainStore.loadCredentials(for: defaults)
                TMDBService.shared.apiKey = credentials.tmdbApiKey
                MDBListService.shared.apiKey = credentials.mdblistApiKey
                OMDbSeasonRatingsService.shared.apiKey = credentials.omdbApiKey
                SubtitleService.shared.subdlApiKey = credentials.subdlApiKey
                SubtitleService.shared.openSubtitlesApiKey = credentials.openSubtitlesApiKey
                Self.logger.notice("First launch - inserted default AppSettings")
            }
        } catch {
            Self.logger.error("Failed to load AppSettings: \(error.localizedDescription, privacy: .public)")
        }
    }
    #endif
}
