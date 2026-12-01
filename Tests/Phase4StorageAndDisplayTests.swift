import Foundation
import XCTest
@testable import AuraTV

final class Phase4StorageAndDisplayTests: XCTestCase {

    // MARK: - 1. Session Cache Hard Limits & Free Reserve

    func testSessionCacheHardLimitBytesAcrossConfiguredOptions() {
        let gib = AuraPlaybackLoadSpec.bytesPerGiB
        let expectedReserve = 2 * 1024 * 1024 * 1024

        let limit2GB = AuraPlaybackLoadSpec.resolve(
            seekCacheEnabled: true,
            sessionCacheLimitGB: 2,
            bufferAheadMode: "Standard",
            matchContentFrameRate: true,
            hdrEnabled: true,
            dolbyVisionEnabled: true,
            dolbyVisionP7ToHDR10Fallback: true,
            audioSyncOffsetMs: 0
        )
        XCTAssertEqual(limit2GB.sessionCacheHardLimitBytes, 2 * gib)
        XCTAssertEqual(limit2GB.sessionCacheByteBudget, 2 * gib)
        XCTAssertEqual(limit2GB.sessionCacheFreeReserveBytes, expectedReserve)
        XCTAssertTrue(limit2GB.usesDiskPacketCache)
        XCTAssertFalse(limit2GB.retainsSessionCacheAfterStop)
        XCTAssertEqual(limit2GB.forwardBufferSegments, 10)

        let limit4GB = AuraPlaybackLoadSpec.resolve(
            seekCacheEnabled: true,
            sessionCacheLimitGB: 4,
            bufferAheadMode: "Standard",
            matchContentFrameRate: true,
            hdrEnabled: true,
            dolbyVisionEnabled: true,
            dolbyVisionP7ToHDR10Fallback: true,
            audioSyncOffsetMs: 0
        )
        XCTAssertEqual(limit4GB.sessionCacheHardLimitBytes, 4 * gib)
        XCTAssertEqual(limit4GB.sessionCacheByteBudget, 4 * gib)
        XCTAssertEqual(limit4GB.sessionCacheFreeReserveBytes, expectedReserve)

        let limitCappedAt4GB = AuraPlaybackLoadSpec.resolve(
            seekCacheEnabled: true,
            sessionCacheLimitGB: 8,
            bufferAheadMode: "Extended",
            matchContentFrameRate: true,
            hdrEnabled: true,
            dolbyVisionEnabled: true,
            dolbyVisionP7ToHDR10Fallback: true,
            audioSyncOffsetMs: 0
        )
        XCTAssertEqual(limitCappedAt4GB.sessionCacheHardLimitBytes, 4 * gib)
        XCTAssertEqual(limitCappedAt4GB.sessionCacheByteBudget, 4 * gib)
        XCTAssertEqual(limitCappedAt4GB.sessionCacheFreeReserveBytes, expectedReserve)
        XCTAssertEqual(limitCappedAt4GB.forwardBufferSegments, 40)

        let limitSafeDefault = AuraPlaybackLoadSpec.resolve(
            seekCacheEnabled: true,
            sessionCacheLimitGB: 0,
            bufferAheadMode: "Unlimited",
            matchContentFrameRate: true,
            hdrEnabled: true,
            dolbyVisionEnabled: true,
            dolbyVisionP7ToHDR10Fallback: true,
            audioSyncOffsetMs: 0
        )
        XCTAssertEqual(limitSafeDefault.sessionCacheHardLimitBytes, 2 * gib)
        XCTAssertEqual(limitSafeDefault.sessionCacheByteBudget, 2 * gib)
        XCTAssertEqual(limitSafeDefault.sessionCacheFreeReserveBytes, expectedReserve)
        XCTAssertEqual(limitSafeDefault.forwardBufferSegments, 48)

        let cacheDisabled = AuraPlaybackLoadSpec.resolve(
            seekCacheEnabled: false,
            sessionCacheLimitGB: 8,
            bufferAheadMode: "Standard",
            matchContentFrameRate: true,
            hdrEnabled: true,
            dolbyVisionEnabled: true,
            dolbyVisionP7ToHDR10Fallback: true,
            audioSyncOffsetMs: 0
        )
        XCTAssertEqual(cacheDisabled.sessionCacheByteBudget, 0)
        XCTAssertNil(cacheDisabled.sessionCacheHardLimitBytes)
        XCTAssertEqual(cacheDisabled.sessionCacheFreeReserveBytes, expectedReserve)
        XCTAssertFalse(cacheDisabled.usesDiskPacketCache)
        XCTAssertFalse(cacheDisabled.retainsSessionCacheAfterStop)
    }

    // MARK: - 2. CacheMaintenanceService & Backward-Compatible Backup Decoding

    func testCacheSizeCalculationAndSafeClearPreservesProtectedAndNonCacheFiles() throws {
        let fm = FileManager.default
        let sandbox = fm.temporaryDirectory.appendingPathComponent("AuraPhase4CacheTest-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: sandbox, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: sandbox) }

        let tempCachesLike = sandbox.appendingPathComponent("CachesRoot", isDirectory: true)
        let imageCacheDir = tempCachesLike.appendingPathComponent("AuraNukeDiskCache", isDirectory: true)
        let subtitlesCacheDir = tempCachesLike.appendingPathComponent("AuraSubtitles", isDirectory: true)
        let protectedFontsDir = tempCachesLike.appendingPathComponent("SubtitleFonts", isDirectory: true)
        let appSupportDir = sandbox.appendingPathComponent("ApplicationSupport", isDirectory: true)

        try fm.createDirectory(at: imageCacheDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: subtitlesCacheDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: protectedFontsDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: appSupportDir, withIntermediateDirectories: true)

        let fileA = imageCacheDir.appendingPathComponent("poster.img")
        let fileB = subtitlesCacheDir.appendingPathComponent("sub.srt")
        let customFontFile = protectedFontsDir.appendingPathComponent("custom.font")
        let swiftDataLikeFile = appSupportDir.appendingPathComponent("default.store")

        try Data(repeating: 0xAA, count: 1024).write(to: fileA)
        try Data(repeating: 0xBB, count: 2048).write(to: fileB)
        try Data(repeating: 0xCC, count: 512).write(to: customFontFile)
        try Data("sqlite".utf8).write(to: swiftDataLikeFile)

        // SubtitleFonts must be excluded from size calculation and clearing even if nested inside a scanned directory
        let measured = CacheMaintenanceService.totalCacheSizeBytes(
            directories: [imageCacheDir, subtitlesCacheDir, tempCachesLike],
            additionalBytes: 4096
        )
        XCTAssertEqual(measured, 1024 + 2048 + 4096)
        XCTAssertEqual(CacheMaintenanceService.formatByteCount(0), "0 MB")
        XCTAssertFalse(CacheMaintenanceService.formatByteCount(142 * 1024 * 1024).isEmpty)

        CacheMaintenanceService.clearDirectoriesContents([imageCacheDir, subtitlesCacheDir, tempCachesLike])

        XCTAssertFalse(fm.fileExists(atPath: fileA.path))
        XCTAssertFalse(fm.fileExists(atPath: fileB.path))
        XCTAssertTrue(fm.fileExists(atPath: customFontFile.path))
        XCTAssertTrue(fm.fileExists(atPath: swiftDataLikeFile.path))
    }

    @MainActor
    func testBackupAppSettingsDTOBackwardCompatibleWhenSessionCacheLimitGBOmitted() throws {
        let model = AppSettings()
        model.sessionCacheLimitGB = 8
        let snapshotWithField = AuraBackupSnapshot(
            schemaVersion: AuraBackupSnapshot.currentSchemaVersion,
            exportedAt: Date(timeIntervalSince1970: 1_760_000_000),
            appVersion: "1.0",
            settings: BackupAppSettingsDTO(from: model),
            watchHistory: [],
            watchlist: [],
            customArtwork: [],
            installedAddons: [],
            hasManagedAddons: false,
            homeCatalogLayout: [],
            subtitleSyncOffsets: [:],
            globalPreferredAudioLanguage: nil,
            recentSearches: [],
            watchedEpisodesBySeries: [:],
            seriesPreferencesBySeries: [:]
        )

        let encoded = try AuraBackupService.encodeSnapshot(snapshotWithField)
        var rootObject = try XCTUnwrap(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var settingsObject = try XCTUnwrap(rootObject["settings"] as? [String: Any])
        XCTAssertEqual(settingsObject["sessionCacheLimitGB"] as? Int, 8)

        // Simulate a legacy Phase 2 v1 backup JSON missing sessionCacheLimitGB
        settingsObject.removeValue(forKey: "sessionCacheLimitGB")
        rootObject["settings"] = settingsObject
        let legacyData = try JSONSerialization.data(withJSONObject: rootObject)

        let decodedLegacy = try AuraBackupService.decodeAndValidate(legacyData)
        XCTAssertEqual(decodedLegacy.settings?.sessionCacheLimitGB, 2)

        // Explicit 8 GB still restores faithfully
        let decodedWith8GB = try AuraBackupService.decodeAndValidate(encoded)
        XCTAssertEqual(decodedWith8GB.settings?.sessionCacheLimitGB, 8)
    }

    // MARK: - 3. Display Criteria & HDR / HDR10+ / Dolby Vision LoadOptions Mapping

    func testDisplayCriteriaAndHDRRoutingMapping() {
        let matchOnHDR = AuraPlaybackLoadSpec.resolve(
            seekCacheEnabled: true,
            sessionCacheLimitGB: 4,
            bufferAheadMode: "Standard",
            matchContentFrameRate: true,
            hdrEnabled: true,
            dolbyVisionEnabled: true,
            dolbyVisionP7ToHDR10Fallback: true,
            audioSyncOffsetMs: 0
        )
        XCTAssertEqual(matchOnHDR.displayCriteriaMode, .engine)
        XCTAssertTrue(matchOnHDR.matchContentEnabled)
        XCTAssertEqual(matchOnHDR.dolbyVisionMode, .automatic)
        XCTAssertFalse(matchOnHDR.preferDualLayerDolbyVision)
        XCTAssertTrue(matchOnHDR.attemptsHDRMasterOnUnprovenPanel)
        XCTAssertTrue(matchOnHDR.preferHDR10PlusOverForcedDolbyVision)

        let matchOffStillEngineOwned = AuraPlaybackLoadSpec.resolve(
            seekCacheEnabled: true,
            sessionCacheLimitGB: 4,
            bufferAheadMode: "Standard",
            matchContentFrameRate: false,
            hdrEnabled: true,
            dolbyVisionEnabled: false,
            dolbyVisionP7ToHDR10Fallback: true,
            audioSyncOffsetMs: 0
        )
        XCTAssertEqual(matchOffStillEngineOwned.displayCriteriaMode, .engine)
        XCTAssertFalse(matchOffStillEngineOwned.matchContentEnabled)
        XCTAssertEqual(matchOffStillEngineOwned.dolbyVisionMode, .baseLayerOnly)
        XCTAssertFalse(matchOffStillEngineOwned.forceDolbyVisionOnNonDVDisplay)
        XCTAssertTrue(matchOffStillEngineOwned.preferHDR10PlusOverForcedDolbyVision)

        // Match Frame Rate ON even when HDR is OFF keeps matchContentEnabled = true for frame rate matching
        let matchOnSDR = AuraPlaybackLoadSpec.resolve(
            seekCacheEnabled: true,
            sessionCacheLimitGB: 4,
            bufferAheadMode: "Standard",
            matchContentFrameRate: true,
            hdrEnabled: false,
            dolbyVisionEnabled: true,
            dolbyVisionP7ToHDR10Fallback: false,
            audioSyncOffsetMs: -100
        )
        XCTAssertEqual(matchOnSDR.displayCriteriaMode, .engine)
        XCTAssertTrue(matchOnSDR.matchContentEnabled)
        XCTAssertEqual(matchOnSDR.dolbyVisionMode, .baseLayerOnly)
        XCTAssertFalse(matchOnSDR.preferDualLayerDolbyVision)
        XCTAssertFalse(matchOnSDR.attemptsHDRMasterOnUnprovenPanel)
        XCTAssertEqual(matchOnSDR.audioDelaySeconds, -0.1, accuracy: 0.001)
    }
}
