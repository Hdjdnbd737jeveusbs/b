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
        "addonseriesdetail",
        "addonmoviedetail",
        "homerecovery",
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
            || ProcessInfo.processInfo.arguments.contains("-previewStorageRecovery")
    }
    #endif

    private let initialModelContainer: ModelContainer?
    @State private var recoveredModelContainer: ModelContainer?

    nonisolated static func makeModelContainer(
        storeURL: URL? = nil,
        inMemory: Bool = false
    ) throws -> ModelContainer {
        let schema = Schema([
            WatchHistory.self,
            WatchlistItem.self,
            AppSettings.self,
            CustomArtwork.self
        ])

        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else if let storeURL {
            configuration = ModelConfiguration(schema: schema, url: storeURL, allowsSave: true)
        } else {
            configuration = ModelConfiguration(isStoredInMemoryOnly: false)
        }

        // An open error does not prove corruption. The app must never remove
        // the existing database or its journal to make a fresh store open.
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    nonisolated static func openModelContainer(inMemory: Bool = false) -> ModelContainer? {
        do {
            return try makeModelContainer(inMemory: inMemory)
        } catch {
            logger.error("Could not open the app store. No automatic reset attempted: \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }

    #if DEBUG
    // Test/fixture helper only. Production instead shows recovery and preserves the disk store.
    nonisolated static func makeResilientModelContainer(
        storeURL: URL? = nil, inMemory: Bool = false
    ) -> ModelContainer {
        if let requested = try? makeModelContainer(storeURL: storeURL, inMemory: inMemory) {
            return requested
        }
        guard let fixture = try? makeModelContainer(inMemory: true) else {
            preconditionFailure("Unable to create isolated test store")
        }
        return fixture
    }
    #endif

    init() {
        #if AURATV_CONTROL_LAB
        let isIsolatedPreview = true
        #elseif DEBUG
        let isIsolatedPreview = Self.isIsolatedPreviewFixtureLaunch
        #else
        let isIsolatedPreview = false
        #endif
        #if DEBUG && !AURATV_CONTROL_LAB
        let simulateUnavailableStore = ProcessInfo.processInfo.arguments.contains("-previewStorageRecovery")
        let opened = simulateUnavailableStore ? nil : Self.openModelContainer(inMemory: isIsolatedPreview)
        #else
        let opened = Self.openModelContainer(inMemory: isIsolatedPreview)
        #endif
        initialModelContainer = opened

        #if !AURATV_CONTROL_LAB
        if !isIsolatedPreview, let opened {
            // Normal startup side effects run only with a valid store.
            #if canImport(AetherEngine)
            AetherEngine.discardRetainedSessionCache()
            #endif
            CacheMaintenanceService.scheduleOrphanCacheCleanup()
            loadAPIKeyFromSettings(container: opened)
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let container = recoveredModelContainer ?? initialModelContainer {
                    appContent.modelContainer(container)
                } else {
                    storageRecoveryView
                }
            }
            .preferredColorScheme(.dark)
        }
    }

    @ViewBuilder
    private var appContent: some View {
        #if AURATV_CONTROL_LAB
        NativeControlLaboratoryRootView()
        #elseif DEBUG
        if Self.rawScreenshotTabArgument()?.lowercased() == "nativecontrollab" {
            NativeControlLaboratoryRootView()
        } else {
            ContentView().dynamicTypeSize(.small ... .large)
        }
        #else
        ContentView().dynamicTypeSize(.small ... .large)
        #endif
    }

    private var storageRecoveryView: some View {
        ContentUnavailableView {
            Label("Couldn’t Open Library", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text("AuraTV did not reset your saved data. Try opening it again.")
        } actions: {
            Button("Try Again") {
                #if AURATV_CONTROL_LAB
                recoveredModelContainer = Self.openModelContainer(inMemory: true)
                #elseif DEBUG
                let inMemory = Self.isIsolatedPreviewFixtureLaunch
                if let opened = Self.openModelContainer(inMemory: inMemory) {
                    if !inMemory { loadAPIKeyFromSettings(container: opened) }
                    recoveredModelContainer = opened
                }
                #else
                if let opened = Self.openModelContainer() {
                    loadAPIKeyFromSettings(container: opened)
                    recoveredModelContainer = opened
                }
                #endif
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("startup-storage-retry")
        }
    }

    // MARK: - Helpers

    #if !AURATV_CONTROL_LAB
    private func loadAPIKeyFromSettings(container: ModelContainer) {
        let context = container.mainContext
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
