import Foundation
import AVFoundation
import CoreMedia
import MediaToolbox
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

    /// Builds an `AVMutableAudioMix` with a real-time `MTAudioProcessingTap` applying
    /// the speech-clarity filter (150 Hz high-pass bass cut + 2.2 kHz vocal boost + soft limiting)
    /// for native `AVPlayer` playback. Returns `nil` when disabled so bitstream/Spatial passthrough stays untouched.
    @MainActor
    static func makeAVPlayerAudioMix(for asset: AVAsset, enabled: Bool) async -> AVAudioMix? {
        guard enabled else { return nil }
        guard let tracks = try? await asset.loadTracks(withMediaType: .audio), !tracks.isEmpty else {
            return nil
        }

        let spec = DialogueBoostConfiguration.standard
        var inputParameters: [AVMutableAudioMixInputParameters] = []

        for track in tracks {
            let tapContext = DialogueBoostTapContext(spec: spec)
            var callbacks = MTAudioProcessingTapCallbacks(
                version: kMTAudioProcessingTapCallbacksVersion_0,
                clientInfo: Unmanaged.passRetained(tapContext).toOpaque(),
                init: { _, clientInfo, tapStorageOut in
                    tapStorageOut.pointee = clientInfo
                },
                finalize: { tap in
                    let storage = MTAudioProcessingTapGetStorage(tap)
                    Unmanaged<DialogueBoostTapContext>.fromOpaque(storage).release()
                },
                prepare: { tap, _, processingFormat in
                    let asbd = processingFormat.pointee
                    let context = Unmanaged<DialogueBoostTapContext>
                        .fromOpaque(MTAudioProcessingTapGetStorage(tap))
                        .takeUnretainedValue()
                    context.prepare(
                        sampleRate: asbd.mSampleRate,
                        channelCount: Int(asbd.mChannelsPerFrame),
                        isFloat: (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0,
                        isNonInterleaved: (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0,
                        bitsPerChannel: Int(asbd.mBitsPerChannel)
                    )
                },
                unprepare: { tap in
                    let context = Unmanaged<DialogueBoostTapContext>
                        .fromOpaque(MTAudioProcessingTapGetStorage(tap))
                        .takeUnretainedValue()
                    context.reset()
                },
                process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                    let status = MTAudioProcessingTapGetSourceAudio(
                        tap,
                        numberFrames,
                        bufferListInOut,
                        flagsOut,
                        nil,
                        numberFramesOut
                    )
                    guard status == noErr else { return }
                    let context = Unmanaged<DialogueBoostTapContext>
                        .fromOpaque(MTAudioProcessingTapGetStorage(tap))
                        .takeUnretainedValue()
                    context.process(
                        bufferListInOut: bufferListInOut,
                        frameCount: Int(numberFramesOut.pointee)
                    )
                }
            )

            var tap: MTAudioProcessingTap?
            let flags = MTAudioProcessingTapCreationFlags(kMTAudioProcessingTapCreationFlag_PostEffects)
            let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, flags, &tap)
            if status == noErr, let tap {
                let params = AVMutableAudioMixInputParameters(track: track)
                params.audioTapProcessor = tap
                inputParameters.append(params)
            }
        }

        guard !inputParameters.isEmpty else { return nil }
        let mix = AVMutableAudioMix()
        mix.inputParameters = inputParameters
        return mix
    }
}

// MARK: - Real-Time Audio Render Thread Biquad Processor for AVPlayer Dialogue Boost

private final class DialogueBoostTapContext {
    private struct BiquadCoefficients {
        let b0: Float
        let b1: Float
        let b2: Float
        let a1: Float
        let a2: Float
    }

    private struct BiquadState {
        var z1: Float = 0
        var z2: Float = 0

        mutating func process(_ x: Float, coeffs c: BiquadCoefficients) -> Float {
            let y = c.b0 * x + z1
            z1 = c.b1 * x - c.a1 * y + z2
            z2 = c.b2 * x - c.a2 * y
            return y
        }
    }

    private let highPassCutoffHz: Double
    private let speechCenterHz: Double
    private let speechBandwidthOctaves: Double
    private let speechGainDB: Double

    private var highPassCoeffs = BiquadCoefficients(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)
    private var peakCoeffs = BiquadCoefficients(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)
    private var highPassStates: [BiquadState] = []
    private var peakStates: [BiquadState] = []
    private var isSupportedFloat32 = false
    private var isNonInterleaved = true
    private var channelCount = 2

    init(spec: DialogueBoostConfiguration) {
        self.highPassCutoffHz = Double(spec.highPassCutoffHz)
        self.speechCenterHz = Double(spec.speechBandCenterHz)
        self.speechBandwidthOctaves = Double(spec.speechBandBandwidthOctaves)
        self.speechGainDB = Double(spec.speechBandGainDB)
    }

    func prepare(
        sampleRate: Double,
        channelCount: Int,
        isFloat: Bool,
        isNonInterleaved: Bool,
        bitsPerChannel: Int
    ) {
        self.isSupportedFloat32 = isFloat && bitsPerChannel == 32 && sampleRate > 0 && channelCount > 0
        self.isNonInterleaved = isNonInterleaved
        self.channelCount = max(1, channelCount)
        self.highPassStates = Array(repeating: BiquadState(), count: self.channelCount)
        self.peakStates = Array(repeating: BiquadState(), count: self.channelCount)

        guard self.isSupportedFloat32 else { return }
        self.highPassCoeffs = Self.makeHighPass(sampleRate: sampleRate, cutoffHz: highPassCutoffHz)
        self.peakCoeffs = Self.makePeakingEQ(
            sampleRate: sampleRate,
            centerHz: speechCenterHz,
            bandwidthOctaves: speechBandwidthOctaves,
            gainDB: speechGainDB
        )
    }

    func reset() {
        for index in highPassStates.indices {
            highPassStates[index] = BiquadState()
        }
        for index in peakStates.indices {
            peakStates[index] = BiquadState()
        }
    }

    func process(bufferListInOut: UnsafeMutablePointer<AudioBufferList>, frameCount: Int) {
        guard isSupportedFloat32, frameCount > 0 else { return }
        let buffers = UnsafeMutableAudioBufferListPointer(bufferListInOut)

        if isNonInterleaved {
            let activeBuffers = min(buffers.count, channelCount)
            for channel in 0..<activeBuffers {
                guard let raw = buffers[channel].mData else { continue }
                let count = min(frameCount, Int(buffers[channel].mDataByteSize) / MemoryLayout<Float>.size)
                let samples = raw.assumingMemoryBound(to: Float.self)
                for idx in 0..<count {
                    let hp = highPassStates[channel].process(samples[idx], coeffs: highPassCoeffs)
                    let eq = peakStates[channel].process(hp, coeffs: peakCoeffs)
                    samples[idx] = Self.softLimit(eq)
                }
            }
        } else if let buffer = buffers.first, let raw = buffer.mData {
            let totalSamples = min(frameCount * channelCount, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
            let samples = raw.assumingMemoryBound(to: Float.self)
            var idx = 0
            while idx < totalSamples {
                let channel = idx % channelCount
                let hp = highPassStates[channel].process(samples[idx], coeffs: highPassCoeffs)
                let eq = peakStates[channel].process(hp, coeffs: peakCoeffs)
                samples[idx] = Self.softLimit(eq)
                idx += 1
            }
        }
    }

    private static func softLimit(_ sample: Float) -> Float {
        let absVal = abs(sample)
        guard absVal > 0.85 else { return sample }
        let sign: Float = sample < 0 ? -1 : 1
        let excess = absVal - 0.85
        return sign * (0.85 + (0.14 * (excess / (0.14 + excess))))
    }

    private static func makeHighPass(sampleRate: Double, cutoffHz: Double) -> BiquadCoefficients {
        let clampedFreq = min(max(cutoffHz, 20.0), sampleRate * 0.45)
        let w0 = 2.0 * Double.pi * clampedFreq / sampleRate
        let cosW0 = cos(w0)
        let alpha = sin(w0) / sqrt(2.0)
        let a0 = 1.0 + alpha
        return BiquadCoefficients(
            b0: Float(((1.0 + cosW0) * 0.5) / a0),
            b1: Float((-(1.0 + cosW0)) / a0),
            b2: Float(((1.0 + cosW0) * 0.5) / a0),
            a1: Float((-2.0 * cosW0) / a0),
            a2: Float((1.0 - alpha) / a0)
        )
    }

    private static func makePeakingEQ(
        sampleRate: Double,
        centerHz: Double,
        bandwidthOctaves: Double,
        gainDB: Double
    ) -> BiquadCoefficients {
        let clampedFreq = min(max(centerHz, 80.0), sampleRate * 0.45)
        let w0 = 2.0 * Double.pi * clampedFreq / sampleRate
        let sinW0 = max(sin(w0), 1e-6)
        let cosW0 = cos(w0)
        let amplitude = pow(10.0, gainDB / 40.0)
        let alpha = sinW0 * sinh((log(2.0) * 0.5) * bandwidthOctaves * (w0 / sinW0))
        let a0 = 1.0 + (alpha / amplitude)
        return BiquadCoefficients(
            b0: Float((1.0 + (alpha * amplitude)) / a0),
            b1: Float((-2.0 * cosW0) / a0),
            b2: Float((1.0 - (alpha * amplitude)) / a0),
            a1: Float((-2.0 * cosW0) / a0),
            a2: Float((1.0 - (alpha / amplitude)) / a0)
        )
    }
}
