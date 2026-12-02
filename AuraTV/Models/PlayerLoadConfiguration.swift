import Foundation
#if canImport(AetherEngine)
import AetherEngine
#endif

// MARK: - Playback LoadOptions Policy (Bounded Disk Cache + Safe RAM Window + Display Criteria + HDR/DV Routing)

enum AuraDisplayCriteriaMode: String, Equatable, Sendable {
    case engine
    case host
}

enum AuraDolbyVisionMode: String, Equatable, Sendable {
    case automatic
    case baseLayerOnly
}

struct AuraPlaybackLoadSpec: Equatable, Sendable {
    static let bytesPerGiB: Int = 1024 * 1024 * 1024
    static let defaultFreeReserveBytes: Int = 2 * 1024 * 1024 * 1024
    /// Safe RAM cap (~384 MB) preventing tvOS Jetsam kills while forward disk cache handles multi-GB read-ahead.
    static let safeRAMCacheCapBytes: Int = 384 * 1024 * 1024
    static let minDiskCacheGB: Int = 2
    static let maxDiskCacheGB: Int = 4

    let displayCriteriaMode: AuraDisplayCriteriaMode
    let matchContentEnabled: Bool
    let attemptsHDRMasterOnUnprovenPanel: Bool
    let dolbyVisionMode: AuraDolbyVisionMode
    let preferDualLayerDolbyVision: Bool
    let forceDolbyVisionOnNonDVDisplay: Bool
    let preferHDR10PlusOverForcedDolbyVision: Bool
    let retainsSessionCacheAfterStop: Bool
    let usesDiskPacketCache: Bool
    let sessionCacheByteBudget: Int?
    let sessionCacheHardLimitBytes: Int?
    let sessionCacheFreeReserveBytes: Int
    let forwardBufferSegments: Int?
    let audioDelaySeconds: Double
    let dialogueBoostEnabled: Bool

    /// Ensures host `UIWindow.avDisplayManager.preferredDisplayCriteria` is cleared on teardown
    /// even when `displayCriteriaMode == .engine` (e.g. AetherEngine-owned mode transitions).
    var clearsHostDisplayCriteriaOnTeardown: Bool {
        matchContentEnabled || displayCriteriaMode == .engine
    }

    static func clampedDiskCacheGB(_ configuredGB: Int) -> Int {
        guard configuredGB > 0 else { return minDiskCacheGB }
        return min(max(configuredGB, minDiskCacheGB), maxDiskCacheGB)
    }

    static func resolve(
        seekCacheEnabled: Bool,
        sessionCacheLimitGB: Int,
        bufferAheadMode: String,
        matchContentFrameRate: Bool,
        hdrEnabled: Bool,
        dolbyVisionEnabled: Bool,
        dolbyVisionP7ToHDR10Fallback: Bool,
        audioSyncOffsetMs: Int,
        dialogueBoostEnabled: Bool = false
    ) -> AuraPlaybackLoadSpec {
        let byteBudget: Int?
        let hardLimit: Int?
        if seekCacheEnabled {
            let cappedBytes = clampedDiskCacheGB(sessionCacheLimitGB) * bytesPerGiB
            byteBudget = cappedBytes
            hardLimit = cappedBytes
        } else {
            byteBudget = 0
            hardLimit = nil
        }

        // Keep ahead segment window strictly bounded so in-memory segment/packet tables stay well inside ~300-480 MB RAM.
        let forwardSegments: Int?
        switch bufferAheadMode {
        case "Extended":
            forwardSegments = 40
        case "Unlimited":
            forwardSegments = 48
        default:
            forwardSegments = 10
        }

        let dvMode: AuraDolbyVisionMode = (hdrEnabled && dolbyVisionEnabled) ? .automatic : .baseLayerOnly
        let preferDualLayer = hdrEnabled && dolbyVisionEnabled && !dolbyVisionP7ToHDR10Fallback

        return AuraPlaybackLoadSpec(
            displayCriteriaMode: .engine,
            matchContentEnabled: matchContentFrameRate,
            attemptsHDRMasterOnUnprovenPanel: hdrEnabled,
            dolbyVisionMode: dvMode,
            preferDualLayerDolbyVision: preferDualLayer,
            forceDolbyVisionOnNonDVDisplay: false,
            preferHDR10PlusOverForcedDolbyVision: hdrEnabled,
            // Always discard temporary disk segment caches cleanly on stop/teardown rather than lingering after exit.
            retainsSessionCacheAfterStop: false,
            usesDiskPacketCache: seekCacheEnabled,
            sessionCacheByteBudget: byteBudget,
            sessionCacheHardLimitBytes: hardLimit,
            sessionCacheFreeReserveBytes: defaultFreeReserveBytes,
            forwardBufferSegments: forwardSegments,
            audioDelaySeconds: Double(audioSyncOffsetMs) / 1000.0,
            dialogueBoostEnabled: dialogueBoostEnabled
        )
    }

    #if canImport(AetherEngine)
    func makeAetherLoadOptions(
        preserveASSMarkup: Bool = true,
        losslessMultichannelAudio: Bool,
        objectAudioEnabled: Bool
    ) -> LoadOptions {
        var options = LoadOptions()
        options.preserveASSMarkup = preserveASSMarkup
        options.displayCriteriaOwner = displayCriteriaMode == .engine ? .engine : .host
        options.matchContentEnabled = matchContentEnabled
        options.attemptsHDRMasterOnUnprovenPanel = attemptsHDRMasterOnUnprovenPanel
        options.dolbyVisionHandling = dolbyVisionMode == .automatic ? .automatic : .baseLayerOnly
        options.preferDualLayerDolbyVision = preferDualLayerDolbyVision
        options.forceDolbyVisionOnNonDVDisplay = forceDolbyVisionOnNonDVDisplay
        options.preferHDR10PlusOverForcedDolbyVision = preferHDR10PlusOverForcedDolbyVision
        options.audioBridgeMode = losslessMultichannelAudio ? .lossless : .surroundCompat
        options.confirmAtmos = objectAudioEnabled
        options.objectAudioRendering = objectAudioEnabled ? .render(.l714) : .off
        options.audioShaping = DialogueBoostConfiguration.aetherShaping(enabled: dialogueBoostEnabled)
        options.softwarePacketCacheStorage = usesDiskPacketCache ? .disk : .memory
        options.retainsSessionCacheAfterStop = retainsSessionCacheAfterStop
        options.sessionCacheByteBudget = sessionCacheByteBudget
        options.sessionCacheHardLimitBytes = sessionCacheHardLimitBytes
        options.sessionCacheFreeReserveBytes = sessionCacheFreeReserveBytes
        options.forwardBufferSegments = forwardBufferSegments
        options.audioDelaySeconds = audioDelaySeconds
        return options
    }
    #endif
}
