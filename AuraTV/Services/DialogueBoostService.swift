import Foundation
import AVFoundation
#if canImport(AetherEngine)
import AetherEngine
#endif

// MARK: - Dialogue Boost Audio Clarity Configuration & DSP Preset

/// Lightweight vocal-clarity configuration:
/// - Boosts speech presence (~1 kHz–4 kHz, centered at 2.2 kHz)
/// - Attenuates low-end rumble / sub-bass (< 150 Hz)
/// - Applies gentle dynamic range compression + lookahead peak limiting to tame loud effects
///   without distortion or A/V desync.
struct DialogueBoostConfiguration: Equatable, Sendable {
    let isEnabled: Bool
    let highPassCutoffHz: Float
    let highPassAttenuationDB: Double
    let speechBandCenterHz: Float
    let speechBandBandwidthOctaves: Float
    let speechBandGainDB: Float
    let dialogueLiftDB: Double
    let compressorThresholdDB: Double
    let compressorRatio: Double
    let compressorMakeupGainDB: Double
    let compressorAttackMs: Double
    let compressorReleaseMs: Double
    let loudnessTargetLUFS: Double?

    static let off = DialogueBoostConfiguration(
        isEnabled: false,
        highPassCutoffHz: 150,
        highPassAttenuationDB: 0,
        speechBandCenterHz: 2200,
        speechBandBandwidthOctaves: 2.0,
        speechBandGainDB: 0,
        dialogueLiftDB: 0,
        compressorThresholdDB: 0,
        compressorRatio: 1.0,
        compressorMakeupGainDB: 0,
        compressorAttackMs: 10,
        compressorReleaseMs: 250,
        loudnessTargetLUFS: nil
    )

    static let standard = DialogueBoostConfiguration(
        isEnabled: true,
        highPassCutoffHz: 150,
        highPassAttenuationDB: -12.0,
        speechBandCenterHz: 2200,
        speechBandBandwidthOctaves: 2.0, // Spans ~1.1 kHz – 4.4 kHz vocal clarity band
        speechBandGainDB: 5.0,
        dialogueLiftDB: 5.5,
        compressorThresholdDB: -26.0,
        compressorRatio: 3.0,
        compressorMakeupGainDB: 4.5,
        compressorAttackMs: 6.0,
        compressorReleaseMs: 220.0,
        loudnessTargetLUFS: -22.0
    )

    static func preset(enabled: Bool) -> DialogueBoostConfiguration {
        enabled ? .standard : .off
    }

    #if canImport(AetherEngine)
    /// Builds AetherEngine's latency-compensated `AudioShaping` preset.
    /// Uses AetherEngine's sample-counter aligned `AudioShapingMatrix` / `AudioShapingGraph`
    /// (front-center boost + `dialoguenhance` + gentle `acompressor` + lookahead `-1 dBFS` `alimiter`)
    /// so dialogue clarity improves without clipping or A/V clock drift.
    static func aetherShaping(enabled: Bool) -> AudioShaping {
        guard enabled else {
            return AudioShaping()
        }
        let spec = DialogueBoostConfiguration.standard
        return AudioShaping(
            maxChannels: nil,
            dialogueGainDB: spec.dialogueLiftDB,
            compressor: AudioShaping.Compressor(
                thresholdDB: spec.compressorThresholdDB,
                ratio: spec.compressorRatio,
                makeupGainDB: spec.compressorMakeupGainDB,
                attackMilliseconds: spec.compressorAttackMs,
                releaseMilliseconds: spec.compressorReleaseMs,
                kneeDB: 6.0
            ),
            loudnessTargetLUFS: spec.loudnessTargetLUFS,
            lfeMixDB: spec.highPassAttenuationDB,
            binaural: false
        )
    }
    #endif

    /// Configures a 2-band `AVAudioUnitEQ` with the exact speech-clarity curve
    /// (150 Hz high-pass bass cut + 1–4 kHz vocal boost) for any `AVAudioEngine` node chain.
    static func configureAVAudioUnitEQ(_ eqNode: AVAudioUnitEQ, enabled: Bool) {
        let spec = preset(enabled: enabled)
        if eqNode.bands.count >= 2 {
            let lowCut = eqNode.bands[0]
            lowCut.filterType = .highPass
            lowCut.frequency = spec.highPassCutoffHz
            lowCut.bypass = !spec.isEnabled

            let speechBoost = eqNode.bands[1]
            speechBoost.filterType = .parametric
            speechBoost.frequency = spec.speechBandCenterHz
            speechBoost.bandwidth = spec.speechBandBandwidthOctaves
            speechBoost.gain = spec.speechBandGainDB
            speechBoost.bypass = !spec.isEnabled
        }
        eqNode.bypass = !spec.isEnabled
    }
}
