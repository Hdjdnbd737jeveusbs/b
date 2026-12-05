import SwiftUI
import SwiftData
import os
#if canImport(AetherEngine)
import AetherEngine
#endif

@main
struct AuraTVApp: App {
    private nonisolated static let logger = Logger(subsystem: "com.auratv.AuraTV", category: "App")

    var sharedModelContainer: ModelContainer = AuraTVApp.makeResilientModelContainer()

    nonisolated static func makeResilientModelContainer(storeURL: URL? = nil) -> ModelContainer {
        let schema = Schema([
            WatchHistory.self,
            WatchlistItem.self,
            AppSettings.self,
            CustomArtwork.self
        ])

        let persistentConfig: ModelConfiguration
        if let storeURL {
            persistentConfig = ModelConfiguration(schema: schema, url: storeURL, allowsSave: true)
        } else {
            persistentConfig = ModelConfiguration(isStoredInMemoryOnly: false)
        }

        do {
            return try ModelContainer(for: schema, configurations: [persistentConfig])
        } catch {
            logger.error("Initial ModelContainer open failed: \(error.localizedDescription, privacy: .public). Attempting store recovery...")
            print("[AuraTV] Initial ModelContainer open failed: \(error). Removing store and retrying.")
            removeCorruptStoreArtifacts(at: persistentConfig.url)

            do {
                let recoveredConfig: ModelConfiguration
                if let storeURL {
                    recoveredConfig = ModelConfiguration(schema: schema, url: storeURL, allowsSave: true)
                } else {
                    recoveredConfig = ModelConfiguration(isStoredInMemoryOnly: false)
                }
                return try ModelContainer(for: schema, configurations: [recoveredConfig])
            } catch {
                logger.error("Recovered ModelContainer open failed: \(error.localizedDescription, privacy: .public). Falling back to in-memory store.")
                print("[AuraTV] Recovered ModelContainer failed: \(error). Falling back to in-memory store.")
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
        // Clean up any orphaned temporary streaming cache from interrupted sessions on startup.
        #if canImport(AetherEngine)
        AetherEngine.discardRetainedSessionCache()
        #endif
        Task.detached(priority: .utility) {
            CacheMaintenanceService.cleanupOrphanStreamCaches()
        }
        // Load API key from persisted settings into the shared service.
        loadAPIKeyFromSettings()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
                .dynamicTypeSize(.small ... .large)
        }
        .modelContainer(sharedModelContainer)
    }

    // MARK: - Helpers

    private func loadAPIKeyFromSettings() {
        let context = sharedModelContainer.mainContext
        let descriptor = FetchDescriptor<AppSettings>()

        do {
            let all = try context.fetch(descriptor)
            if let settings = all.first {
                // Existing row: use persisted key only if the user has set one;
                // otherwise fall back to the built-in default already on TMDBService.
                if !settings.tmdbApiKey.isEmpty {
                    TMDBService.shared.apiKey = settings.tmdbApiKey
                }
                // Always keep the row's key in sync with the service default
                // so Settings shows the correct value.
                if settings.tmdbApiKey.isEmpty {
                    settings.tmdbApiKey = TMDBService.shared.apiKey
                    try? context.save()
                }
                if !SettingsViewModel.playerEngineOptions.contains(settings.playerEngineName) {
                    settings.playerEngineName = "AetherEngine"
                    try? context.save()
                }
                AIOStreamsService.shared.manifestURL = settings.aioStreamsUrl
                AIOStreamsService.shared.additionalManifestURLs = settings.aioStreamsAdditionalUrls
                AIOStreamsService.shared.migrateLegacyManifestsIfNeeded(
                    primary: settings.aioStreamsUrl,
                    additional: settings.aioStreamsAdditionalUrls
                )
                MDBListService.shared.apiKey = settings.mdblistApiKey
                SubtitleService.shared.subdlApiKey = settings.subdlApiKey
                SubtitleService.shared.openSubtitlesApiKey = settings.openSubtitlesApiKey
                Self.logger.notice("Loaded existing AppSettings (TMDB key present: \(!TMDBService.shared.apiKey.isEmpty))")
            } else {
                // First launch – no AppSettings row yet.
                // Insert one carrying the built-in default key so Settings shows it.
                let defaults = AppSettings(subtitleFontSize: 58, subtitleFontWeight: "Medium", subtitleFontName: "The Year of The Camel")
                // AppSettings.init() already sets tmdbApiKey = default key.
                context.insert(defaults)
                try? context.save()
                // TMDBService.shared.apiKey already equals the default; nothing to override.
                Self.logger.notice("First launch - inserted default AppSettings")
                print("[AuraTV] First launch – inserted default AppSettings (TMDB key: \(TMDBService.shared.apiKey.prefix(8))...)")
            }
        } catch {
            Self.logger.error("Failed to load AppSettings: \(error.localizedDescription, privacy: .public)")
            print("[AuraTV] Failed to load AppSettings: \(error)")
        }
    }
}
