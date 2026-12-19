import Foundation
import SwiftData
import Observation
import CoreGraphics
import UIKit
import os

// MARK: - Aspect Ratio & Live Playback Stats

enum AspectRatioMode: String, CaseIterable {
    case fit = "Fit"
    case fill = "Fill"
    case stretch = "Stretch"
}

struct PlaybackStats: Equatable, Sendable {
    var videoCodec: String = "—"
    var resolution: String = "—"
    var dynamicRange: String = "—"
    var dolbyVisionStatus: String = "—"
    var sourceFrameRate: String = "—"
    var observedFPS: String = "—"
    var videoBitrate: String = "—"
    var droppedFrames: Int = 0
    var audioCodec: String = "—"
    var audioChannels: String = "—"
    var audioBitrate: String = "—"
    var containerFormat: String = "—"
    var forwardBuffer: String = "—"
    var throughput: String = "—"
    var avSyncGap: String = "—"
    var activeEngine: String = "AetherEngine"
}

// MARK: - Truthful Audio Track Presentation Formatter

enum AuraAudioTrackFormatter: Sendable {
    private static let iso639Map: [String: String] = [
        "en": "English", "eng": "English",
        "ar": "Arabic", "ara": "Arabic",
        "fr": "French", "fra": "French", "fre": "French",
        "es": "Spanish", "spa": "Spanish",
        "de": "German", "deu": "German", "ger": "German",
        "it": "Italian", "ita": "Italian",
        "ja": "Japanese", "jpn": "Japanese",
        "ko": "Korean", "kor": "Korean",
        "pt": "Portuguese", "por": "Portuguese",
        "ru": "Russian", "rus": "Russian",
        "zh": "Chinese", "zho": "Chinese", "chi": "Chinese",
        "hi": "Hindi", "hin": "Hindi",
        "tr": "Turkish", "tur": "Turkish",
        "nl": "Dutch", "nld": "Dutch", "dut": "Dutch",
        "pl": "Polish", "pol": "Polish",
        "sv": "Swedish", "swe": "Swedish"
    ]

    static func localizedLanguageName(for codeOrName: String?) -> String? {
        guard let raw = codeOrName?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let lowered = raw.lowercased()
        if lowered == "und" || lowered == "unk" || lowered == "unknown" || lowered == "none" {
            return nil
        }
        if let mapped = iso639Map[lowered] {
            return mapped
        }
        let primaryToken = lowered.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? lowered
        if let mapped = iso639Map[primaryToken] {
            return mapped
        }
        if raw.count <= 3, let localized = Locale(identifier: "en").localizedString(forLanguageCode: primaryToken), !localized.isEmpty {
            return localized.prefix(1).uppercased() + localized.dropFirst()
        }
        return raw
    }

    static func channelLayoutLabel(for channels: Int) -> String? {
        switch channels {
        case ...0: return nil
        case 1: return "Mono"
        case 2: return "2.0"
        case 3: return "2.1"
        case 6: return "5.1"
        case 7: return "6.1"
        case 8: return "7.1"
        default: return "\(channels)ch"
        }
    }

    static func normalizedCodecLabel(for codec: String?, isAtmos: Bool, isDTSX: Bool) -> String? {
        let trimmed = codec?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let upper = trimmed.uppercased()
        var base: String?
        if upper.isEmpty {
            base = nil
        } else if upper.contains("TRUEHD") || upper == "MLP" {
            base = "TrueHD"
        } else if upper.contains("EAC3") || upper.contains("EC-3") || upper.contains("DD+") || upper.contains("DDP") || upper.contains("DOLBY DIGITAL PLUS") {
            base = "Dolby Digital Plus"
        } else if upper.contains("AC3") || upper.contains("AC-3") || upper == "DOLBY DIGITAL" {
            base = "Dolby Digital"
        } else if upper.contains("DTS-HD MA") || upper.contains("DTSHDMA") || upper.contains("DTS-HD") {
            base = "DTS-HD MA"
        } else if upper.contains("DTS") {
            base = "DTS"
        } else if upper.contains("AAC") || upper == "MP4A" {
            base = "AAC"
        } else if upper.contains("FLAC") {
            base = "FLAC"
        } else if upper.contains("OPUS") {
            base = "Opus"
        } else if upper.contains("PCM") || upper.contains("LPCM") {
            base = "PCM"
        } else {
            base = trimmed
        }

        if isAtmos {
            if let existing = base {
                return existing.localizedCaseInsensitiveContains("Atmos") ? existing : "\(existing) Atmos"
            }
            return "Dolby Atmos"
        }
        if isDTSX {
            if let existing = base {
                return existing.localizedCaseInsensitiveContains("DTS:X") ? existing : "\(existing) DTS:X"
            }
            return "DTS:X"
        }
        return base
    }

    static func primaryTitle(for track: MediaTrack) -> String {
        let language = localizedLanguageName(for: track.language)
        let candidateRaw = (track.rawName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? track.rawName!.trimmingCharacters(in: .whitespacesAndNewlines)
            : track.name.trimmingCharacters(in: .whitespacesAndNewlines)

        let strippedName = stripLeadingLanguagePrefix(from: candidateRaw, languageName: language, languageCode: track.language)

        if let language {
            if strippedName.isEmpty || strippedName.localizedCaseInsensitiveCompare(language) == .orderedSame {
                return language
            }
            return "\(language) · \(strippedName)"
        }
        if !strippedName.isEmpty {
            return strippedName
        }
        return "Audio Track \(track.id)"
    }

    static func technicalSubtitle(for track: MediaTrack) -> String? {
        let titleLower = primaryTitle(for: track).lowercased()
        var parts: [String] = []

        if let codec = normalizedCodecLabel(for: track.codec, isAtmos: track.isAtmos, isDTSX: track.isDTSX) {
            let codecAlreadyInTitle = titleLower.contains(codec.lowercased())
                || (codec == "Dolby Digital Plus" && (titleLower.contains("eac3") || titleLower.contains("dd+") || titleLower.contains("ddp")))
                || (codec == "Dolby Digital" && (titleLower.contains("ac3") || titleLower.contains("ac-3")))
                || (codec == "TrueHD Atmos" && titleLower.contains("truehd") && titleLower.contains("atmos"))
            if !codecAlreadyInTitle {
                parts.append(codec)
            }
        }

        if let layout = channelLayoutLabel(for: track.channels),
           !titleLower.contains(layout.lowercased()) {
            parts.append(layout)
        }

        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func accessibleLabel(for track: MediaTrack) -> String {
        let primary = primaryTitle(for: track)
        if let subtitle = technicalSubtitle(for: track), !subtitle.isEmpty {
            return "\(primary), \(subtitle)"
        }
        return primary
    }

    private static func stripLeadingLanguagePrefix(from text: String, languageName: String?, languageCode: String?) -> String {
        guard !text.isEmpty else { return "" }
        let separators = [" · ", " - ", " — ", ": ", " | "]
        let prefixes = [languageName, languageCode]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        for prefix in prefixes {
            if text.localizedCaseInsensitiveCompare(prefix) == .orderedSame {
                return ""
            }
            for sep in separators {
                let candidate = prefix + sep
                if text.lowercased().hasPrefix(candidate.lowercased()) {
                    return String(text.dropFirst(candidate.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        return text
    }
}

// MARK: - Truthful, Sanitized Source Information Builder (Runtime Media vs Source Metadata)

struct AuraSourceInfoRow: Identifiable, Equatable, Sendable {
    let id: String
    let label: String
    let value: String
}

struct AuraSourceInfoSnapshot: Equatable, Sendable {
    let activeEngine: String?
    let headerBadge: String?
    let runtimeRows: [AuraSourceInfoRow]
    let sourceRows: [AuraSourceInfoRow]

    /// True only when at least one verified runtime media property or sanitized source attribute exists.
    var hasMediaMetadata: Bool {
        !runtimeRows.isEmpty || !sourceRows.isEmpty
    }
}

enum AuraSourceInfoBuilder: Sendable {
    private static let allowedContainers: [String: String] = [
        "mkv": "MKV",
        "mp4": "MP4",
        "m4v": "MP4",
        "mov": "MOV",
        "m3u8": "HLS",
        "mpd": "DASH",
        "ts": "MPEG-TS",
        "m2ts": "M2TS",
        "webm": "WebM",
        "avi": "AVI"
    ]

    private static let urlPattern = try? NSRegularExpression(
        pattern: #"(?:https?|magnet|rtmps?|rtsp|ftps?|stremio):[^\s,;]+"#,
        options: .caseInsensitive
    )
    private static let userInfoHostPattern = try? NSRegularExpression(
        pattern: #"\b[^\s/@:]+:[^\s/@]+@[^\s/]+"#,
        options: .caseInsensitive
    )
    private static let jwtPattern = try? NSRegularExpression(
        pattern: #"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}(?:\.[A-Za-z0-9_-]{4,})?\b"#,
        options: []
    )
    private static let credentialQueryPattern = try? NSRegularExpression(
        pattern: #"(?i)\b(?:token|access_token|apikey|api_key|auth|password|pass|secret|sig|signature|expires|rd_key|debrid_key|key)\s*[:=]\s*[^\s&;,]+"#,
        options: []
    )
    private static let bearerPattern = try? NSRegularExpression(
        pattern: #"(?i)\bbearer\s+[A-Za-z0-9._~+/=-]{8,}"#,
        options: []
    )
    private static let longOpaqueTokenPattern = try? NSRegularExpression(
        pattern: #"\b[A-Fa-f0-9]{24,}\b|\b[A-Za-z0-9_-]{36,}\b"#,
        options: []
    )

    static func cleanRuntimeValue(_ value: String?) -> String? {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if raw == "—" || raw == "-" || raw == "--" || raw.caseInsensitiveCompare("unknown") == .orderedSame {
            return nil
        }
        return sanitizeForDisplay(raw)
    }

    static func safeContainerFormat(from rawString: String?) -> String? {
        guard let raw = rawString?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let direct = allowedContainers[raw.lowercased()] {
            return direct
        }
        if let url = URL(string: raw), !url.pathExtension.isEmpty {
            let ext = url.pathExtension.lowercased()
            if let mapped = allowedContainers[ext] {
                return mapped
            }
        }
        let withoutQuery = raw.components(separatedBy: CharacterSet(charactersIn: "?#")).first ?? raw
        let pathLast = (withoutQuery as NSString).lastPathComponent
        let ext = (pathLast as NSString).pathExtension.lowercased()
        if let mapped = allowedContainers[ext] {
            return mapped
        }
        return nil
    }

    static func sanitizeForDisplay(_ raw: String?) -> String? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        let patterns = [
            urlPattern,
            userInfoHostPattern,
            jwtPattern,
            credentialQueryPattern,
            bearerPattern,
            longOpaqueTokenPattern
        ]
        for regex in patterns {
            guard let regex else { continue }
            let range = NSRange(text.startIndex..., in: text)
            text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: " ")
        }
        let collapsed = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ·-|•,:;"))
        return collapsed.isEmpty ? nil : collapsed
    }

    static func sanitizedStreamLabel(from stream: StremioStream) -> String? {
        let candidates: [String?] = [
            stream.behaviorHints?.filename,
            stream.title?.components(separatedBy: "\n").first,
            stream.description?.components(separatedBy: "\n").first
        ]
        for candidate in candidates {
            if let cleaned = sanitizeForDisplay(candidate) {
                return cleaned
            }
        }
        return nil
    }

    static func declaredCacheStatus(for stream: StremioStream) -> String? {
        let combined = [stream.name, stream.title, stream.description]
            .compactMap { $0 }
            .joined(separator: " ")
            .uppercased()
        if stream.parsedInfo.isCached {
            return "Cached (Instant)"
        }
        if combined.contains("⏳")
            || combined.contains("🐢")
            || combined.contains("UNCACHED")
            || combined.contains("P2P")
            || combined.contains("[RD DOWNLOAD]") {
            return "Uncached / P2P"
        }
        return nil
    }

    static func build(
        stream: StremioStream?,
        stats: PlaybackStats,
        activeEngine: String?,
        activeAudioTrack: MediaTrack?
    ) -> AuraSourceInfoSnapshot {
        let resolvedEngine = cleanRuntimeValue(stats.activeEngine) ?? cleanRuntimeValue(activeEngine)

        var runtimeRows: [AuraSourceInfoRow] = []

        if let res = cleanRuntimeValue(stats.resolution) {
            runtimeRows.append(AuraSourceInfoRow(id: "rt-resolution", label: "Resolution", value: res))
        }
        // Strictly use decoded/media frame rate — NEVER Apple TV display refresh rate.
        if let fps = cleanRuntimeValue(stats.sourceFrameRate) ?? cleanRuntimeValue(stats.observedFPS) {
            runtimeRows.append(AuraSourceInfoRow(id: "rt-fps", label: "Frame Rate", value: fps))
        }
        if let videoCodec = cleanRuntimeValue(stats.videoCodec) {
            runtimeRows.append(AuraSourceInfoRow(id: "rt-video-codec", label: "Video Codec", value: videoCodec))
        }
        if let hdr = cleanRuntimeValue(stats.dynamicRange) {
            runtimeRows.append(AuraSourceInfoRow(id: "rt-hdr", label: "HDR Format", value: hdr))
        }
        if let dv = cleanRuntimeValue(stats.dolbyVisionStatus) {
            runtimeRows.append(AuraSourceInfoRow(id: "rt-dv", label: "Dolby Vision", value: dv))
        }

        let audioCodecValue = cleanRuntimeValue(stats.audioCodec)
            ?? activeAudioTrack.flatMap { AuraAudioTrackFormatter.normalizedCodecLabel(for: $0.codec, isAtmos: $0.isAtmos, isDTSX: $0.isDTSX) }
        if let audioCodecValue {
            runtimeRows.append(AuraSourceInfoRow(id: "rt-audio-codec", label: "Audio Codec", value: audioCodecValue))
        }

        let audioChannelsValue = cleanRuntimeValue(stats.audioChannels)
            ?? activeAudioTrack.flatMap { AuraAudioTrackFormatter.channelLayoutLabel(for: $0.channels) }
        if let audioChannelsValue {
            runtimeRows.append(AuraSourceInfoRow(id: "rt-audio-channels", label: "Audio Channels", value: audioChannelsValue))
        }

        if let bitrate = cleanRuntimeValue(stats.videoBitrate) ?? cleanRuntimeValue(stats.throughput) {
            runtimeRows.append(AuraSourceInfoRow(id: "rt-bitrate", label: "Bitrate", value: bitrate))
        }

        let runtimeContainer = safeContainerFormat(from: stats.containerFormat)
        if let runtimeContainer {
            runtimeRows.append(AuraSourceInfoRow(id: "rt-container", label: "Container", value: runtimeContainer))
        }

        var sourceRows: [AuraSourceInfoRow] = []
        if let stream {
            let parsed = stream.parsedInfo
            if let provider = sanitizeForDisplay(parsed.providerName) {
                sourceRows.append(AuraSourceInfoRow(id: "src-provider", label: "Provider", value: provider))
            }
            if let activeLabel = sanitizedStreamLabel(from: stream) {
                sourceRows.append(AuraSourceInfoRow(id: "src-stream", label: "Active Stream", value: activeLabel))
            }
            if parsed.resolution != .unknown {
                let qualityText = [parsed.resolution.displayName, parsed.releaseType]
                    .compactMap { $0 }
                    .joined(separator: " · ")
                sourceRows.append(AuraSourceInfoRow(id: "src-quality", label: "Declared Quality", value: qualityText))
            }
            if let declaredHDR = parsed.hdrType?.displayName {
                sourceRows.append(AuraSourceInfoRow(id: "src-hdr", label: "Declared HDR", value: declaredHDR))
            }
            if let declaredAudio = parsed.audioCodec {
                sourceRows.append(AuraSourceInfoRow(id: "src-audio", label: "Declared Audio", value: declaredAudio))
            }
            if let size = sanitizeForDisplay(parsed.fileSize) {
                sourceRows.append(AuraSourceInfoRow(id: "src-size", label: "File Size", value: size))
            }
            if runtimeContainer == nil,
               let sourceContainer = safeContainerFormat(from: stream.behaviorHints?.filename)
                    ?? safeContainerFormat(from: stream.title)
                    ?? safeContainerFormat(from: stream.url) {
                sourceRows.append(AuraSourceInfoRow(id: "src-container", label: "Container", value: sourceContainer))
            }
            if let cacheStatus = declaredCacheStatus(for: stream) {
                sourceRows.append(AuraSourceInfoRow(id: "src-cache", label: "Cache Status", value: cacheStatus))
            }
        }

        let badge: String? = {
            if let rtRes = cleanRuntimeValue(stats.resolution) {
                if rtRes.contains("3840") || rtRes.contains("2160") { return "4K" }
                if rtRes.contains("1920") || rtRes.contains("1080") { return "1080p" }
                if rtRes.contains("1280") || rtRes.contains("720") { return "720p" }
                return rtRes
            }
            if let stream, stream.parsedInfo.resolution != .unknown {
                return stream.parsedInfo.resolution.displayName
            }
            return nil
        }()

        return AuraSourceInfoSnapshot(
            activeEngine: resolvedEngine,
            headerBadge: badge,
            runtimeRows: runtimeRows,
            sourceRows: sourceRows
        )
    }
}

// MARK: - Audio/Subtitle Track Model

struct MediaTrack: Identifiable, Hashable {
    let id: Int
    let name: String
    let language: String?
    let isDefault: Bool
    var codec: String? = nil
    var channels: Int = 0
    var isAtmos: Bool = false
    var isDTSX: Bool = false
    var isHearingImpaired: Bool = false
    var isForced: Bool = false
    var rawName: String? = nil

    var displayName: String {
        if let lang = language, !lang.isEmpty {
            return "\(lang) · \(name)"
        }
        return name
    }
}

// MARK: - Isolated Timeline State (Observed ONLY by Leaf Timeline Scrubber & Countdown Badges)

@Observable
@MainActor
final class TimelineState {
    var currentTime: Double = 0
    var totalDuration: Double = 0
    var bufferedTime: Double = 0
    var isSeekingActive: Bool = false
    var seekTargetTime: Double?
    var isScrubbing: Bool = false
    var scrubPreviewTime: Double = 0
    var scrubPreviewImage: UIImage? = nil
    var scrubChapterTitle: String? = nil
    var isLiveStream: Bool = false
    var skipIntroCountdownRemaining: Int? = nil
    var upNextCountdownRemaining: Int = 10

    var hasKnownDuration: Bool {
        totalDuration.isFinite && totalDuration > 0 && !isLiveStream
    }

    var displayTime: Double {
        isScrubbing ? scrubPreviewTime : currentTime
    }

    var progress: Double {
        guard hasKnownDuration else { return 0 }
        return min(max(currentTime / totalDuration, 0), 1)
    }

    var displayProgress: Double {
        guard hasKnownDuration else { return 0 }
        return min(max(displayTime / totalDuration, 0), 1)
    }

    var bufferedProgress: Double {
        guard hasKnownDuration else { return 0 }
        return min(max(bufferedTime / totalDuration, 0), 1)
    }

    var currentTimeFormatted: String {
        Self.formatTime(currentTime)
    }

    var displayCurrentTimeFormatted: String {
        Self.formatTime(displayTime)
    }

    var totalTimeFormatted: String {
        if isLiveStream { return "LIVE" }
        guard hasKnownDuration else { return "--:--" }
        return Self.formatTime(totalDuration)
    }

    var remainingTimeFormatted: String {
        if isLiveStream { return "LIVE" }
        guard hasKnownDuration else { return "--:--" }
        let remaining = max(totalDuration - currentTime, 0)
        return "-\(Self.formatTime(remaining))"
    }

    var displayRemainingTimeFormatted: String {
        if isLiveStream { return "LIVE" }
        guard hasKnownDuration else { return "--:--" }
        let remaining = max(totalDuration - displayTime, 0)
        return "-\(Self.formatTime(remaining))"
    }

    func update(
        currentTime: Double,
        totalDuration: Double,
        bufferedTime: Double,
        isSeekingActive: Bool,
        seekTargetTime: Double?,
        isLiveStream: Bool = false
    ) {
        if abs(self.currentTime - currentTime) >= 0.05 {
            self.currentTime = currentTime
        }
        if abs(self.totalDuration - totalDuration) >= 0.1 {
            self.totalDuration = totalDuration
        }
        if abs(self.bufferedTime - bufferedTime) >= 0.25 || (bufferedTime == 0 && self.bufferedTime != 0) {
            self.bufferedTime = bufferedTime
        }
        if self.isSeekingActive != isSeekingActive {
            self.isSeekingActive = isSeekingActive
        }
        if self.seekTargetTime != seekTargetTime {
            self.seekTargetTime = seekTargetTime
        }
        if self.isLiveStream != isLiveStream {
            self.isLiveStream = isLiveStream
        }
    }

    func updateCountdowns(skipIntro: Int?, upNext: Int) {
        if skipIntroCountdownRemaining != skipIntro {
            skipIntroCountdownRemaining = skipIntro
        }
        if upNextCountdownRemaining != upNext {
            upNextCountdownRemaining = upNext
        }
    }

    func reset() {
        if currentTime != 0 { currentTime = 0 }
        if totalDuration != 0 { totalDuration = 0 }
        if bufferedTime != 0 { bufferedTime = 0 }
        if isSeekingActive { isSeekingActive = false }
        if seekTargetTime != nil { seekTargetTime = nil }
        if isScrubbing { isScrubbing = false }
        if scrubPreviewTime != 0 { scrubPreviewTime = 0 }
        if scrubPreviewImage != nil { scrubPreviewImage = nil }
        if scrubChapterTitle != nil { scrubChapterTitle = nil }
        if isLiveStream { isLiveStream = false }
        if skipIntroCountdownRemaining != nil { skipIntroCountdownRemaining = nil }
        if upNextCountdownRemaining != 10 { upNextCountdownRemaining = 10 }
    }

    static func formatTime(_ seconds: Double) -> String {
        let totalSeconds = Int(max(seconds, 0))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let secs = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        } else {
            return String(format: "%d:%02d", minutes, secs)
        }
    }
}

// MARK: - Isolated Subtitle Render State (Observed ONLY by Subtitle Layer Host)

@Observable
@MainActor
final class SubtitleRenderState {
    var currentCue: AuraSubtitleCue?
    var currentBitmap: CGImage?
    var isHUDShifted: Bool = false

    func updateCue(_ cue: AuraSubtitleCue?) {
        if currentCue != cue {
            currentCue = cue
        }
    }

    func updateBitmap(_ bitmap: CGImage?) {
        let changed: Bool
        switch (currentBitmap, bitmap) {
        case (nil, nil):
            changed = false
        case let (lhs?, rhs?):
            changed = lhs !== rhs
        default:
            changed = true
        }
        if changed {
            currentBitmap = bitmap
        }
    }

    func updateHUDShifted(_ shifted: Bool) {
        if isHUDShifted != shifted {
            isHUDShifted = shifted
        }
    }

    func reset() {
        updateCue(nil)
        updateBitmap(nil)
        updateHUDShifted(false)
    }
}

// MARK: - Isolated Playback Telemetry State (Observed ONLY by Live Stats Overlay)

@Observable
@MainActor
final class PlaybackTelemetryState {
    var stats = PlaybackStats()

    func update(_ newStats: PlaybackStats) {
        if stats != newStats {
            stats = newStats
        }
    }

    func reset(activeEngine: String = "AetherEngine") {
        var initial = PlaybackStats()
        initial.activeEngine = activeEngine
        update(initial)
    }
}

// MARK: - HUD Focus Identifiers (Shared Between PlayerView & PlayerHUDView)

enum HUDFocusTarget: Hashable {
    case playPause
    case timeline
    case subtitles
    case subtitleStyle
    case audio
    case chapters
    case info
    case skipIntro
    case playNext
    case dismissUpNext
}

// MARK: - Player ViewModel

@MainActor
@Observable
final class PlayerViewModel {

    // MARK: - Isolated Sub-States (Zero Observation Blast Radius)

    let timeline = TimelineState()
    let subtitleState = SubtitleRenderState()
    let telemetry = PlaybackTelemetryState()

    // Non-reactive internal clock & tracking backing store (tick updates NEVER re-render PlayerView / buttons / popovers)
    @ObservationIgnored private var rawCurrentTime: Double = 0
    @ObservationIgnored private var rawTotalDuration: Double = 0
    @ObservationIgnored private var rawBufferedTime: Double = 0
    @ObservationIgnored private var rawIsLiveStream: Bool = false
    @ObservationIgnored private var rawIsSeekingActive: Bool = false
    @ObservationIgnored private var rawSeekTargetTime: Double?
    @ObservationIgnored private var lastClockPublishTime: CFAbsoluteTime = 0
    @ObservationIgnored private var lastSubtitleEvalTime: Double = -1
    @ObservationIgnored private var lastTranslationWindowCheckTime: Double = -10
    @ObservationIgnored private var lastEmbeddedRawText: String?
    @ObservationIgnored private var lastEmbeddedCueId: Int?
    @ObservationIgnored var onASSClockTick: ((Double) -> Void)?

    // MARK: - Playback State

    var streamURL: URL? {
        didSet {
            seekThumbnailService.configure(streamURL: streamURL)
        }
    }
    var isPlaying: Bool = false
    var isBuffering: Bool = true
    var playbackRate: Double = 1.0
    var seekTrigger: Double?
    var hasPlaybackEverStarted: Bool = false
    var isPreviewMode: Bool = false
    var isEnginePreferenceResolved: Bool = false
    var isResolvingStreams: Bool = false
    var isFadingToBlackForExit: Bool = false
    var playerEngineName: String = "AetherEngine"
    var audioOutputMode: String = "Dolby Digital Plus 5.1"
    var dialogueBoostEnabled: Bool = false
    var seekPreviewThumbnailsEnabled: Bool = true
    var autoPlayBestStream: Bool = true
    var dolbyVisionEnabled: Bool = true
    var dolbyVisionP7ToHDR10Fallback: Bool = true
    var hdrEnabled: Bool = true
    var matchContentFrameRate: Bool = true
    var losslessMultichannelAudio: Bool = true
    var objectAudioEnabled: Bool = true
    var seekCacheEnabled: Bool = true
    var sessionCacheLimitGB: Int = 2
    var bufferAheadMode: String = "Standard"
    var audioSyncOffsetMs: Int = 0
    var playbackError: String?
    var videoDynamicRangeBadge: String?
    var exitConfirmationMessage: String?

    @ObservationIgnored private var startupGate = StartupPlaybackGate()
    @ObservationIgnored private var didReportFirstFrameFromEngine: Bool = false
    @ObservationIgnored private var startupTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private var stallWatchdogTask: Task<Void, Never>?
    @ObservationIgnored private var stallAnchorTime: Double = -1
    @ObservationIgnored private var streamResolutionTask: Task<Void, Never>?
    @ObservationIgnored private var exitConfirmationState = ExitConfirmationState()
    @ObservationIgnored private var exitConfirmationTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private var preScrubTargetTime: Double? = nil
    @ObservationIgnored private let seekThumbnailService = SeekThumbnailService()
    @ObservationIgnored var onDialogueBoostChanged: (@MainActor (Bool) -> Void)?

    // Static stream summary labels (mutated ONLY on stream/format changes, never on stats ticks)
    var streamEngineLabel: String = "AetherEngine"
    var streamDynamicRangeLabel: String = "SDR"
    var streamResolutionLabel: String = "—"

    // MARK: - Live Stats & Quick Controls

    var showLiveStatsHUD: Bool = false
    var aspectRatioMode: AspectRatioMode = .fit
    static let speedOptions: [Double] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
    static let sleepTimerOptions: [Int] = [0, 15, 30, 45, 60, -1] // -1 = End of Episode
    var sleepTimerOption: Int = 0
    var sleepTimerRemainingSeconds: Int?
    @ObservationIgnored private var sleepTimerCountdown: Timer?

    var speedDisplayText: String {
        playbackRate == 1.0 ? "1.0x" : String(format: "%gx", playbackRate)
    }

    var sleepTimerDisplayText: String {
        if sleepTimerOption == 0 { return "Off" }
        if sleepTimerOption == -1 { return "End of Episode" }
        if let remaining = sleepTimerRemainingSeconds, remaining > 0 {
            let mins = remaining / 60
            let secs = remaining % 60
            return String(format: "%d:%02d", mins, secs)
        }
        return "\(sleepTimerOption)m"
    }

    // MARK: - Streams & Quality

    var availableStreams: [StremioStream] = []
    var selectedStream: StremioStream?
    var showStreamPicker: Bool = false
    var preferredQuality: String = "4K"
    @ObservationIgnored var rankedFallbackStreams: [StremioStream] = []
    @ObservationIgnored private var failedStreamIdentifiers: Set<String> = []
    @ObservationIgnored private var autoFallbackAttemptsCount: Int = 0
    @ObservationIgnored var playAtOnceEnabled: Bool = false

    // MARK: - Track Selection

    var availableAudioTracks: [MediaTrack] = []
    var availableSubtitleTracks: [MediaTrack] = []
    var selectedAudioTrackId: Int = 0
    var selectedSubtitleTrackId: Int = -1 // -1 = off
    var preferredAudioLanguage: String = "en"
    var preferredAudioTrackNameHint: String? = nil
    @ObservationIgnored var activeSeriesPlaybackPreference: SeriesPlaybackPreference? = nil
    var subtitleAutoMode: String = "Preferred Languages"

    // MARK: - Subtitles, Styling & Sync State

    var externalSubtitleTracks: [SubtitleTrackItem] = []
    var selectedExternalSubtitle: SubtitleTrackItem?
    @ObservationIgnored private var activeCues: [AuraSubtitleCue] = []
    @ObservationIgnored private var activeEmbeddedTextCue: AuraSubtitleCue?
    @ObservationIgnored private var referenceEmbeddedCues: [AuraSubtitleCue] = []
    var subtitleSyncSettings: SubtitleSyncSettings = .defaultSettings
    var subtitleStyle: SubtitleStyle = .defaultStyle
    var isFetchingSubtitles: Bool = false
    var isSyncingSubtitles: Bool = false
    var syncStatusKind: SubtitleSyncStatusKind = .idle
    var syncStatusMessage: String?
    let syncToastState = SubtitleSyncToastState()
    var showSubtitleStyleSheet: Bool = false
    var showSubtitleSyncSheet: Bool = false
    var showSyncToLineSheet: Bool = false
    var externalASSContent: String?
    var isActiveEmbeddedASS: Bool = false
    @ObservationIgnored var embeddedPlainCuesForSync: [AuraSubtitleCue] = []
    var aiTranslationConfig: SubtitleTranslationConfig = .disabled
    @ObservationIgnored private var translatedCueTexts: [Int: String] = [:]
    @ObservationIgnored private var translationTask: Task<Void, Never>?
    @ObservationIgnored private var nextEpisodePrefetchTask: Task<Void, Never>?
    @ObservationIgnored private var subtitleFetchTask: Task<Void, Never>?
    @ObservationIgnored private var externalSubtitleLoadTask: Task<Void, Never>?
    @ObservationIgnored private var prewarmTier1Task: Task<Void, Never>?
    @ObservationIgnored private var subtitleSelectionGeneration: UInt64 = 0
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var toastDismissTask: Task<Void, Never>?
    @ObservationIgnored private var activeSyncRunID: UInt64 = 0
    @ObservationIgnored var externalSubtitleLoader: (@Sendable (SubtitleTrackItem) async throws -> SubtitleService.LoadedSubtitleTrack)?
    @ObservationIgnored var fetchTier1EmbeddedReference: (@MainActor (_ excludingTrackId: Int?, _ anchorTime: Double) async -> [SubtitleTimeInterval])?
    @ObservationIgnored var clearTier1SecondaryTrack: (@MainActor () -> Void)?
    @ObservationIgnored var runTier2AudioDialogueSync: (@MainActor (_ targetCues: [AuraSubtitleCue]) async -> AudioDialogueSyncAnalyzer.AlignmentResult?)?
    @ObservationIgnored var canRunTier2AudioTap: (@MainActor () -> Bool)?
    @ObservationIgnored var stopTier2AudioTap: (@MainActor () -> Void)?
    @ObservationIgnored var onSubtitleOffsetApplied: (@MainActor (Double) -> Void)?
    @ObservationIgnored private var didStartSubtitleFetchForCurrentLoad: Bool = false
    @ObservationIgnored private var isPreferencesLoaded: Bool = false
    @ObservationIgnored private var inFlightTranslationIds: Set<Int> = []
    @ObservationIgnored private var activeEmbeddedTrackLanguageCode: String?
    var subtitleSearchText: String = ""
    var imdbId: String = ""
    var preferredSubtitleLanguage: String = "ar"

    var isASSTrackActive: Bool {
        externalASSContent != nil || (selectedExternalSubtitle == nil && isActiveEmbeddedASS)
    }

    var syncableCueCandidates: [AuraSubtitleCue] {
        !activeCues.isEmpty ? activeCues : embeddedPlainCuesForSync
    }

    var filteredSubtitleTracks: [SubtitleTrackItem] {
        if subtitleSearchText.isEmpty {
            return externalSubtitleTracks
        }
        return externalSubtitleTracks.filter {
            $0.name.localizedCaseInsensitiveContains(subtitleSearchText) ||
            $0.language.localizedCaseInsensitiveContains(subtitleSearchText) ||
            ($0.releaseInfo?.localizedCaseInsensitiveContains(subtitleSearchText) ?? false)
        }
    }

    // MARK: - HUD State & Focus Restoration

    var isHUDVisible: Bool = true
    var showAudioPicker: Bool = false
    var showSubtitlePicker: Bool = false
    var showOptionsMenu: Bool = false
    var showInfoPanel: Bool = false
    var requestedHUDFocusControl: HUDFocusTarget?
    var focusRestoreNonce: UInt = 0
    @ObservationIgnored var lastOpenedModalControl: HUDFocusTarget?

    var hasActiveModalOverlay: Bool {
        showAudioPicker || showSubtitlePicker || showOptionsMenu || showInfoPanel || showSubtitleSyncSheet || showSubtitleStyleSheet || showSyncToLineSheet || showStreamPicker || showPostMovieOverlay
    }

    @MainActor
    func refreshSubtitleHUDShift() {
        let shifted = hasStartedPlayback
            && isHUDVisible
            && !showSyncToLineSheet
        subtitleState.updateHUDShifted(shifted)
    }

    /// Computes and caches `processedText` once per cue/setting change so `SubtitleOverlayView`
    /// never re-runs `SubtitleProcessor` on unrelated SwiftUI redraws.
    func prepareCueForDisplay(_ cue: AuraSubtitleCue) -> AuraSubtitleCue {
        var prepared = cue
        if cue.isArabic {
            prepared.processedText = SubtitleProcessor.process(
                text: cue.text,
                isArabic: true,
                fixRTL: subtitleSyncSettings.fixRTL,
                fixReversedPunctuation: subtitleSyncSettings.fixReversedPunctuation
            )
        } else {
            prepared.processedText = cue.text
        }
        return prepared
    }

    @MainActor
    func reprocessDisplayedCueForCurrentSettings() {
        if let current = subtitleState.currentCue {
            subtitleState.updateCue(prepareCueForDisplay(current))
        }
    }

    @MainActor
    func dismissHUDPopover(defaultControl: HUDFocusTarget) {
        let target = lastOpenedModalControl ?? defaultControl
        lastOpenedModalControl = nil
        if showAudioPicker { showAudioPicker = false }
        if showSubtitlePicker { showSubtitlePicker = false }
        if showOptionsMenu { showOptionsMenu = false }
        if showInfoPanel { showInfoPanel = false }
        requestedHUDFocusControl = target
        focusRestoreNonce &+= 1
        resetHUDTimer()
        syncClockSnapshot(force: true)
        refreshSubtitleHUDShift()
    }

    // MARK: - Skip Intro / Credits & Up Next (Updated ONLY on State Transitions)

    var skipIntroMode: String = "Skip After Delay"
    var skipRecapMode: String = "Skip After Delay"
    var skipCreditsMode: String = "Show Button"
    var skipDelaySeconds: Int = 8
    var nextEpisodeBehavior: String = "On · 10 s"

    struct PrefetchedNextEpisodeResult: Sendable {
        let season: Int
        let episode: Int
        let streams: [StremioStream]
        let rankedStreams: [StremioStream]
        let selectedStream: StremioStream
        let streamURL: URL
    }

    var skipIntroDismissed: Bool = false
    var skipCreditsDismissed: Bool = false
    var upNextDismissed: Bool = false
    var nextEpisode: TMDBEpisode?
    @ObservationIgnored var seasonEpisodes: [TMDBEpisode] = []
    @ObservationIgnored var prefetchedNextEpisode: PrefetchedNextEpisodeResult?
    var isNextEpisodePrefetchStarted: Bool {
        nextEpisodePrefetchTask != nil || prefetchedNextEpisode != nil
    }
    @ObservationIgnored var onPlayNextEpisode: ((TMDBEpisode) -> Void)?
    var postMovieRecommendations: [TMDBMovie] = []
    var showPostMovieOverlay: Bool = false
    var isLoadingPostMovieRecommendations: Bool = false
    @ObservationIgnored var onSelectRecommendedMovie: ((TMDBMovie) -> Void)?
    @ObservationIgnored private var postMoviePrefetchTask: Task<Void, Never>?

    var showSkipIntroPill: Bool = false
    var showSkipCreditsPill: Bool = false
    var showUpNextOverlay: Bool = false

    var isCinematicUpNextActive: Bool {
        mediaType == "series"
            && showUpNextOverlay
            && nextEpisode != nil
            && !isHUDVisible
            && !hasActiveModalOverlay
            && !isPreviewMode
            && playbackError == nil
            && hasStartedPlayback
    }

    var upNextAutoPlayDurationSeconds: Double {
        if nextEpisodeBehavior == "Off" || sleepTimerOption == -1 { return 0 }
        return nextEpisodeBehavior.contains("5") ? 5.0 : 10.0
    }

    @ObservationIgnored private var didAutoSkipIntro: Bool = false
    @ObservationIgnored private var upNextTriggered: Bool = false
    @ObservationIgnored private var mediaChapters: [AuraMediaChapter] = []
    private(set) var availableChapters: [AuraMediaChapter] = []
    @ObservationIgnored private var activeIntroWindow: AuraSkipWindow?
    @ObservationIgnored private var activeCreditsWindow: AuraSkipWindow?

    var activeChapterId: Int? {
        guard !availableChapters.isEmpty else { return nil }
        let t = rawCurrentTime
        return availableChapters.last(where: { t >= $0.startSeconds })?.id
    }

    @MainActor
    func seekToChapter(_ chapter: AuraMediaChapter) {
        seek(to: chapter.startSeconds)
    }

    @MainActor
    func updateMediaChapters(_ chapters: [AuraMediaChapter], duration: Double) {
        if duration.isFinite, duration > 0, duration < Double(Int.max), rawTotalDuration <= 0 {
            rawTotalDuration = duration
        }
        let normalized = PlaybackChapterHelper.normalize(chapters, totalDuration: rawTotalDuration)
        guard normalized != mediaChapters else { return }
        mediaChapters = normalized
        availableChapters = normalized
        updateDiscreteOverlayStates()
    }

    private func updateDiscreteOverlayStates() {
        let introWindow = PlaybackChapterHelper.resolveIntroWindow(
            chapters: mediaChapters,
            mediaType: mediaType,
            totalDuration: rawTotalDuration
        )
        activeIntroWindow = introWindow

        let introVisible: Bool = {
            guard !skipIntroDismissed, skipIntroMode != "Off", let introWindow else { return false }
            return introWindow.contains(rawCurrentTime)
        }()

        let creditsWindow = PlaybackChapterHelper.resolveCreditsWindow(
            chapters: mediaChapters,
            totalDuration: rawTotalDuration
        )
        activeCreditsWindow = creditsWindow

        let inCreditsChapter = (creditsWindow?.isChapterBacked == true)
            && PlaybackChapterHelper.isCreditsActive(creditsWindow!, at: rawCurrentTime, totalDuration: rawTotalDuration)

        let upNextVisible = mediaType == "series"
            && nextEpisode != nil
            && !upNextDismissed
            && nextEpisodeBehavior != "Off"
            && rawTotalDuration > 180
            && (inCreditsChapter || (rawTotalDuration - rawCurrentTime) <= 60 || (rawCurrentTime / rawTotalDuration) >= 0.90)

        let configuredCountdown = nextEpisodeBehavior.contains("5") ? 5 : 10
        let remainingUntilEnd = max(0, Int(rawTotalDuration - rawCurrentTime))
        let upNextCountdown = min(configuredCountdown, max(0, remainingUntilEnd - (45 - configuredCountdown)))

        let creditsVisible: Bool = {
            guard !skipCreditsDismissed, skipCreditsMode != "Off", let creditsWindow else { return false }
            return PlaybackChapterHelper.isCreditsActive(creditsWindow, at: rawCurrentTime, totalDuration: rawTotalDuration)
        }()

        if showSkipIntroPill != introVisible { showSkipIntroPill = introVisible }
        if showUpNextOverlay != upNextVisible { showUpNextOverlay = upNextVisible }
        if showSkipCreditsPill != creditsVisible { showSkipCreditsPill = creditsVisible }
        timeline.updateCountdowns(skipIntro: nil, upNext: upNextCountdown)
    }

    // MARK: - Media Info

    var title: String = ""
    var overview: String = ""
    var backdropPath: String?
    var posterPath: String?
    var logoPath: String?
    var tmdbId: Int = 0
    var mediaType: String = "movie"
    var seasonNumber: Int?
    var episodeNumber: Int?
    var episodeTitle: String?
    var episodeStillPath: String?
    var cast: [TMDBCastMember] = []
    var releaseYear: String?
    var runtimeMinutes: Int?
    var genresSummary: String?

    // MARK: - Resume

    var resumeFromTime: Double = 0

    // MARK: - Non-Reactive Clock Accessors & Timers

    @ObservationIgnored private var hudHideTimer: Timer?
    @ObservationIgnored private var progressSaveTimer: Timer?
    @ObservationIgnored private var seekCommitTask: Task<Void, Never>?
    @ObservationIgnored private var ignoreClockUpdatesUntil: Date?
    @ObservationIgnored private var saveContext: ModelContext?

    var currentTime: Double { rawCurrentTime }
    var totalDuration: Double { rawTotalDuration }
    var progress: Double {
        guard rawTotalDuration > 0 else { return 0 }
        return min(max(rawCurrentTime / rawTotalDuration, 0), 1)
    }

    var hasStartedPlayback: Bool {
        hasPlaybackEverStarted || (isPreviewMode && !isBuffering)
    }

    @MainActor
    func updateTotalDuration(_ duration: Double) {
        guard duration.isFinite, duration > 0, duration < Double(Int.max) else { return }
        rawTotalDuration = duration
        syncClockSnapshot(force: true)
        updateDiscreteOverlayStates()
        AuraSystemMediaCoordinator.shared.refreshNowPlaying(viewModel: self, force: true)
    }

    @MainActor
    func syncClockSnapshot(force: Bool = false) {
        guard force || (isHUDVisible && !hasActiveModalOverlay) || rawIsSeekingActive else { return }
        let now = CFAbsoluteTimeGetCurrent()
        if !force && (now - lastClockPublishTime) < 0.25 {
            return
        }
        lastClockPublishTime = now
        timeline.update(
            currentTime: rawCurrentTime,
            totalDuration: rawTotalDuration,
            bufferedTime: rawBufferedTime,
            isSeekingActive: rawIsSeekingActive,
            seekTargetTime: rawSeekTargetTime,
            isLiveStream: rawIsLiveStream
        )
    }

    // MARK: - Setup

    func configure(
        url: URL,
        title: String,
        overview: String = "",
        backdropPath: String?,
        posterPath: String?,
        logoPath: String? = nil,
        tmdbId: Int,
        mediaType: String,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        episodeTitle: String? = nil,
        episodeStillPath: String? = nil,
        resumeFrom: Double = 0,
        imdbId: String = "",
        availableStreams: [StremioStream] = [],
        selectedStream: StremioStream? = nil,
        nextEpisode: TMDBEpisode? = nil,
        onPlayNextEpisode: ((TMDBEpisode) -> Void)? = nil,
        onSelectRecommendedMovie: ((TMDBMovie) -> Void)? = nil,
        seasonEpisodes: [TMDBEpisode] = [],
        rankedStreams: [StremioStream]? = nil,
        cast: [TMDBCastMember] = [],
        releaseYear: String? = nil,
        runtimeMinutes: Int? = nil,
        genresSummary: String? = nil
    ) {
        self.isPreviewMode = false
        self.isFadingToBlackForExit = false
        self.isResolvingStreams = false
        if !self.isPreferencesLoaded {
            self.isEnginePreferenceResolved = false
        }
        self.streamURL = url
        self.title = title
        self.overview = overview
        self.backdropPath = backdropPath
        self.posterPath = posterPath
        self.logoPath = logoPath
        self.tmdbId = tmdbId
        self.mediaType = mediaType
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.episodeTitle = episodeTitle
        self.episodeStillPath = episodeStillPath
        self.cast = cast
        self.releaseYear = releaseYear
        self.runtimeMinutes = runtimeMinutes
        self.genresSummary = genresSummary
        self.resumeFromTime = resumeFrom
        self.startupGate.reset(resumeFromTime: resumeFrom)
        self.didReportFirstFrameFromEngine = false
        self.startupTimeoutTask?.cancel()
        self.startupTimeoutTask = nil
        self.stallWatchdogTask?.cancel()
        self.stallWatchdogTask = nil
        self.stallAnchorTime = -1
        self.streamResolutionTask?.cancel()
        self.streamResolutionTask = nil
        self.preScrubTargetTime = nil
        self.exitConfirmationTimeoutTask?.cancel()
        self.exitConfirmationTimeoutTask = nil
        self.exitConfirmationState.disarm()
        self.exitConfirmationMessage = nil
        self.imdbId = imdbId
        self.availableStreams = availableStreams
        self.rankedFallbackStreams = rankedStreams ?? StreamAutoSelector.rankedCandidates(from: availableStreams)
        self.failedStreamIdentifiers.removeAll()
        self.autoFallbackAttemptsCount = 0
        self.selectedStream = selectedStream
        self.seasonEpisodes = seasonEpisodes
        self.nextEpisode = nextEpisode
        self.prefetchedNextEpisode = nil
        self.onPlayNextEpisode = onPlayNextEpisode
        self.onSelectRecommendedMovie = onSelectRecommendedMovie
        self.postMovieRecommendations = []
        self.showPostMovieOverlay = false
        self.isLoadingPostMovieRecommendations = false
        self.postMoviePrefetchTask?.cancel()
        self.postMoviePrefetchTask = nil
        self.isBuffering = true
        self.hasPlaybackEverStarted = false
        self.rawIsSeekingActive = false
        self.rawSeekTargetTime = nil
        self.rawBufferedTime = 0
        self.rawTotalDuration = 0
        self.mediaChapters = []
        self.activeIntroWindow = nil
        self.activeCreditsWindow = nil
        self.lastSubtitleEvalTime = -1
        self.lastTranslationWindowCheckTime = -10
        self.lastEmbeddedRawText = nil
        self.lastEmbeddedCueId = nil
        self.seekCommitTask?.cancel()
        self.seekCommitTask = nil
        self.syncTask?.cancel()
        self.syncTask = nil
        self.toastDismissTask?.cancel()
        self.toastDismissTask = nil
        self.activeSyncRunID &+= 1
        self.isSyncingSubtitles = false
        self.syncToastState.reset()
        self.ignoreClockUpdatesUntil = nil
        self.isPlaying = false
        self.playbackError = nil
        self.videoDynamicRangeBadge = nil
        self.activeEmbeddedTextCue = nil
        self.subtitleState.reset()
        self.telemetry.reset(activeEngine: playerEngineName)
        self.streamEngineLabel = playerEngineName
        self.streamDynamicRangeLabel = "—"
        self.streamResolutionLabel = selectedStream?.parsedInfo.resolution.displayName ?? "—"
        self.rawIsLiveStream = false
        self.mediaChapters = []
        self.availableChapters = []
        self.externalASSContent = nil
        self.isActiveEmbeddedASS = false
        self.embeddedPlainCuesForSync = []
        self.referenceEmbeddedCues = []
        self.syncStatusMessage = nil
        self.subtitleSyncSettings.manualOffset = 0.0
        self.translatedCueTexts = [:]
        self.inFlightTranslationIds = []
        self.translationTask?.cancel()
        self.translationTask = nil
        self.nextEpisodePrefetchTask?.cancel()
        self.nextEpisodePrefetchTask = nil
        self.postMoviePrefetchTask?.cancel()
        self.postMoviePrefetchTask = nil
        self.showPostMovieOverlay = false
        self.isLoadingPostMovieRecommendations = false
        self.subtitleFetchTask?.cancel()
        self.subtitleFetchTask = nil
        self.didStartSubtitleFetchForCurrentLoad = false
        self.activeEmbeddedTrackLanguageCode = nil
        self.availableAudioTracks = []
        self.availableSubtitleTracks = []
        self.selectedSubtitleTrackId = -1
        self.rawCurrentTime = resumeFrom
        self.skipIntroDismissed = false
        self.skipCreditsDismissed = false
        self.upNextDismissed = false
        self.didAutoSkipIntro = false
        self.upNextTriggered = false
        self.requestedHUDFocusControl = nil
        self.lastOpenedModalControl = nil
        self.updateDiscreteOverlayStates()
        self.syncClockSnapshot(force: true)
        self.refreshSubtitleHUDShift()

        if mediaType == "series", let seriesPref = SeriesPlaybackPreferencesStore.load(seriesId: tmdbId) {
            self.activeSeriesPlaybackPreference = seriesPref
            if let audioLang = seriesPref.audioLanguage, !audioLang.isEmpty {
                self.preferredAudioLanguage = audioLang
            } else if let globalAudio = SeriesPlaybackPreferencesStore.globalPreferredAudioLanguage, !globalAudio.isEmpty {
                self.preferredAudioLanguage = globalAudio
            }
            self.preferredAudioTrackNameHint = seriesPref.audioTrackNameHint
            if let seriesSubLang = seriesPref.subtitleLanguage, !seriesSubLang.isEmpty, seriesSubLang.lowercased() != "off" {
                self.preferredSubtitleLanguage = seriesSubLang
            }
        } else {
            self.activeSeriesPlaybackPreference = nil
            if let globalAudio = SeriesPlaybackPreferencesStore.globalPreferredAudioLanguage, !globalAudio.isEmpty {
                self.preferredAudioLanguage = globalAudio
            }
        }

        if isPreferencesLoaded {
            didStartSubtitleFetchForCurrentLoad = true
            subtitleFetchTask = Task { @MainActor [weak self] in
                await self?.fetchSubtitles()
            }
        }
    }

    /// Launches directly into `PlayerView`'s blurred backdrop + ClearLogo loading state
    /// while resolving streams in the background and picking via `StreamAutoSelector`.
    @MainActor
    func configureForBackgroundResolution(
        title: String,
        overview: String = "",
        backdropPath: String?,
        posterPath: String?,
        logoPath: String? = nil,
        tmdbId: Int,
        mediaType: String,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        episodeTitle: String? = nil,
        episodeStillPath: String? = nil,
        resumeFrom: Double = 0,
        imdbId: String = "",
        prefetchedStreams: [StremioStream] = [],
        nextEpisode: TMDBEpisode? = nil,
        seasonEpisodes: [TMDBEpisode] = [],
        onPlayNextEpisode: ((TMDBEpisode) -> Void)? = nil,
        onSelectRecommendedMovie: ((TMDBMovie) -> Void)? = nil,
        cast: [TMDBCastMember] = [],
        releaseYear: String? = nil,
        runtimeMinutes: Int? = nil,
        genresSummary: String? = nil
    ) {
        guard let placeholderURL = URL(string: "about:blank") else { return }
        configure(
            url: placeholderURL,
            title: title,
            overview: overview,
            backdropPath: backdropPath,
            posterPath: posterPath,
            logoPath: logoPath,
            tmdbId: tmdbId,
            mediaType: mediaType,
            seasonNumber: seasonNumber,
            episodeNumber: episodeNumber,
            episodeTitle: episodeTitle,
            episodeStillPath: episodeStillPath,
            resumeFrom: resumeFrom,
            imdbId: imdbId,
            availableStreams: prefetchedStreams,
            selectedStream: nil,
            nextEpisode: nextEpisode,
            onPlayNextEpisode: onPlayNextEpisode,
            onSelectRecommendedMovie: onSelectRecommendedMovie,
            seasonEpisodes: seasonEpisodes,
            cast: cast,
            releaseYear: releaseYear,
            runtimeMinutes: runtimeMinutes,
            genresSummary: genresSummary
        )
        self.streamURL = nil
        self.isResolvingStreams = true
        self.isBuffering = true
    }

    @MainActor
    func beginBackgroundStreamResolution(context: ModelContext? = nil) {
        if let context {
            loadSubtitleSettingsFromPreferences(context: context)
        }
        guard streamURL == nil, isResolvingStreams, tmdbId > 0 else { return }

        if !availableStreams.isEmpty,
           let best = pickWinningAutoStream(from: availableStreams),
           let urlString = best.url,
           let url = URL(string: urlString) {
            activateResolvedStream(best, url: url, allStreams: availableStreams)
            return
        }

        let targetId = tmdbId
        let type = mediaType
        let targetSeason = seasonNumber ?? 1
        let targetEpisode = episodeNumber ?? 1
        let quality = preferredQuality

        streamResolutionTask?.cancel()
        streamResolutionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                if self.imdbId.isEmpty {
                    if type == "series" {
                        if let ext = try? await TMDBService.shared.fetchSeriesExternalIds(id: targetId),
                           let imdb = ext.imdbId {
                            self.imdbId = imdb
                        }
                    } else {
                        if let ext = try? await TMDBService.shared.fetchMovieExternalIds(id: targetId),
                           let imdb = ext.imdbId {
                            self.imdbId = imdb
                        }
                    }
                }
                guard !Task.isCancelled else { return }

                let fetched: [StremioStream]
                if type == "series" {
                    let pref = SeriesPlaybackPreferencesStore.load(seriesId: targetId)
                    fetched = try await AIOStreamsService.shared.fetchStreamsForEpisode(
                        tmdbId: targetId,
                        season: targetSeason,
                        episode: targetEpisode,
                        preferredQuality: pref?.preferredResolution ?? quality
                    )
                } else {
                    fetched = try await AIOStreamsService.shared.fetchStreamsForMovie(
                        tmdbId: targetId,
                        preferredQuality: quality
                    )
                }
                guard !Task.isCancelled else { return }

                self.availableStreams = fetched
                let ranked = StreamAutoSelector.rankedCandidates(from: fetched)
                self.rankedFallbackStreams = ranked

                if let winner = self.pickWinningAutoStream(from: fetched),
                   let urlString = winner.url,
                   let resolvedURL = URL(string: urlString) {
                    self.activateResolvedStream(winner, url: resolvedURL, allStreams: fetched)
                } else if !fetched.isEmpty {
                    self.isResolvingStreams = false
                    self.isBuffering = false
                    self.showStreamPicker = true
                } else {
                    self.isResolvingStreams = false
                    self.isBuffering = false
                    self.playbackError = "No playable streams found for this title."
                }
            } catch is CancellationError {
                self.isResolvingStreams = false
            } catch {
                guard !Task.isCancelled else { return }
                self.isResolvingStreams = false
                self.isBuffering = false
                self.playbackError = error.localizedDescription
            }
        }
    }

    @MainActor
    private func pickWinningAutoStream(from streams: [StremioStream]) -> StremioStream? {
        if playAtOnceEnabled && !autoPlayBestStream {
            return streams.first(where: { ($0.url?.isEmpty == false) })
        }
        return StreamAutoSelector.selectBestStream(from: streams)
    }

    @MainActor
    private func activateResolvedStream(_ stream: StremioStream, url: URL, allStreams: [StremioStream]) {
        self.availableStreams = allStreams
        self.rankedFallbackStreams = StreamAutoSelector.rankedCandidates(from: allStreams)
        self.selectedStream = stream
        self.streamResolutionLabel = stream.parsedInfo.resolution.displayName
        self.isResolvingStreams = false
        self.streamURL = url
        self.isBuffering = true
        if !didStartSubtitleFetchForCurrentLoad {
            didStartSubtitleFetchForCurrentLoad = true
            subtitleFetchTask?.cancel()
            subtitleFetchTask = Task { @MainActor [weak self] in
                await self?.fetchSubtitles()
            }
        }
    }

    #if DEBUG
    enum PreviewScreenMode {
        case hud
        case subtitlesMenu
        case subtitleSync
        case loading
    }

    /// Configures realistic Skyfall demo playback state for DEBUG CI previews & remote tests.
    @MainActor
    func configurePreviewHUD(mode: PreviewScreenMode = .hud) {
        let simulateUnavailableSource = ProcessInfo.processInfo.arguments.contains("-playerSourceUnavailable")
        self.isPreviewMode = true
        self.title = "Skyfall"
        self.overview = "When Bond's latest assignment goes gravely wrong and agents around the world are exposed, MI6 itself comes under attack."
        self.tmdbId = 37724
        self.mediaType = "movie"
        self.backdropPath = "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg"
        self.rawCurrentTime = 2348
        self.rawTotalDuration = 8589
        self.rawBufferedTime = 2680
        self.rawIsLiveStream = false
        self.syncClockSnapshot(force: true)
        self.isBuffering = mode == .loading
        self.isPlaying = mode != .loading
        self.isHUDVisible = mode != .loading

        if simulateUnavailableSource {
            self.availableStreams = []
            self.selectedStream = nil
            self.telemetry.reset(activeEngine: self.playerEngineName)
            self.streamEngineLabel = self.playerEngineName
            self.streamResolutionLabel = "—"
            self.streamDynamicRangeLabel = "—"
            self.availableAudioTracks = [
                MediaTrack(id: 1, name: "Default Audio", language: nil, isDefault: true)
            ]
            self.selectedAudioTrackId = 1
        } else {
            self.availableStreams = ScreenshotPreviewStoreFactory.samplePreviewStreams
            self.selectedStream = availableStreams.first
            self.availableAudioTracks = [
                MediaTrack(
                    id: 1,
                    name: "Dolby TrueHD Atmos",
                    language: "en",
                    isDefault: true,
                    codec: "truehd",
                    channels: 8,
                    isAtmos: true,
                    rawName: "English · Dolby TrueHD Atmos 7.1"
                ),
                MediaTrack(
                    id: 2,
                    name: "Dolby Digital Plus",
                    language: "en",
                    isDefault: false,
                    codec: "eac3",
                    channels: 6,
                    rawName: "English · Dolby Digital Plus 5.1"
                ),
                MediaTrack(
                    id: 3,
                    name: "Arabic Stereo",
                    language: "ar",
                    isDefault: false,
                    codec: "aac",
                    channels: 2,
                    rawName: "Arabic · AAC 2.0"
                )
            ]
            self.selectedAudioTrackId = 1

            var previewStats = PlaybackStats()
            previewStats.activeEngine = self.playerEngineName
            previewStats.videoCodec = "HEVC"
            previewStats.resolution = "3840x2160"
            previewStats.dynamicRange = "Dolby Vision"
            previewStats.dolbyVisionStatus = "Profile 8.1"
            previewStats.sourceFrameRate = "23.98 fps"
            previewStats.observedFPS = "23.98 fps"
            previewStats.videoBitrate = "48.4 Mbps"
            previewStats.audioCodec = "TrueHD Atmos"
            previewStats.audioChannels = "7.1"
            previewStats.audioBitrate = "4.62 Mbps"
            previewStats.containerFormat = "MKV"
            previewStats.forwardBuffer = "18.4 s"
            previewStats.throughput = "64.2 Mbps"
            previewStats.avSyncGap = "+0.2 ms"
            self.telemetry.update(previewStats)
            self.streamEngineLabel = previewStats.activeEngine
            self.streamResolutionLabel = previewStats.resolution
            self.streamDynamicRangeLabel = previewStats.dynamicRange
        }

        self.updateMediaChapters([
            AuraMediaChapter(id: 0, title: "Istanbul Pursuit", startSeconds: 0, endSeconds: 1420),
            AuraMediaChapter(id: 1, title: "MI6 Investigation", startSeconds: 1420, endSeconds: 5840),
            AuraMediaChapter(id: 2, title: "Skyfall Estate", startSeconds: 5840, endSeconds: 8589)
        ], duration: 8589)

        let track1 = SubtitleTrackItem(
            id: "preview_ar_1",
            name: "Arabic · RaYY00aN · BluRay 1080p SDR...",
            language: "Arabic",
            languageCode: "ar",
            source: .subdl,
            downloadURL: nil,
            releaseInfo: "RaYY00aN · BluRay 1080p SDR...",
            hearingImpaired: false,
            isEmbedded: false,
            embeddedTrackId: nil
        )
        let track2 = SubtitleTrackItem(
            id: "preview_ar_2",
            name: "Arabic · Bander Alhlbaney · BluRay 720p...",
            language: "Arabic",
            languageCode: "ar",
            source: .subdl,
            downloadURL: nil,
            releaseInfo: "Bander Alhlbaney · BluRay 720p...",
            hearingImpaired: false,
            isEmbedded: false,
            embeddedTrackId: nil
        )
        self.externalSubtitleTracks = [track1, track2]
        self.selectedExternalSubtitle = track2
        self.availableSubtitleTracks = [
            MediaTrack(id: 101, name: "PGS · ENG (pgssub)", language: "English", isDefault: false, codec: "pgs"),
            MediaTrack(id: 102, name: "PGS · SDH", language: "English", isDefault: false, codec: "pgs", isHearingImpaired: true),
            MediaTrack(id: 103, name: "PGS · ARA (pgssub)", language: "Arabic", isDefault: false, codec: "pgs"),
            MediaTrack(id: 104, name: "SRT · Forced", language: "English", isDefault: false, codec: "srt", isForced: true),
            MediaTrack(id: 105, name: "PGS", language: "English", isDefault: false, codec: "pgs")
        ]
        self.subtitleStyle.backgroundOpacity = 0.0
        self.subtitleSyncSettings = SubtitleSyncSettings(
            manualOffset: 0.0,
            autoSyncEnabled: false,
            fixRTL: false,
            fixReversedPunctuation: false
        )
        self.syncStatusKind = .idle
        self.syncStatusMessage = "Matches the video's English subtitle: offset, frame rate and cuts"
        let useMixedCue = ProcessInfo.processInfo.arguments.contains("-previewMixedArabicSubtitle")
        let initialCue = useMixedCue
            ? AuraSubtitleCue(
                id: 2,
                startTime: 2340,
                endTime: 2358,
                text: "يا (007) أنا ضابط الإعاشة في MI6\n!هل هذا حقيقي?",
                processedText: nil,
                isArabic: true
            )
            : AuraSubtitleCue(
                id: 1,
                startTime: 2340,
                endTime: 2358,
                text: "لا أعتقد أن هذا مجرد صدفة.",
                processedText: nil,
                isArabic: true
            )
        self.activeCues = [initialCue]
        self.subtitleState.updateCue(self.prepareCueForDisplay(initialCue))
        self.refreshSubtitleHUDShift()
        self.showSubtitlePicker = (mode == .subtitlesMenu)
        self.showSubtitleSyncSheet = (mode == .subtitleSync)
    }
    #endif

    // MARK: - Playback Controls

    @MainActor
    func play() {
        if !isPlaying {
            isPlaying = true
        }
        AuraSystemMediaCoordinator.shared.refreshNowPlaying(viewModel: self, force: true)
        resetHUDTimer()
    }

    @MainActor
    func pause() {
        if isPlaying {
            isPlaying = false
        }
        AuraSystemMediaCoordinator.shared.refreshNowPlaying(viewModel: self, force: true)
        saveProgress()
        showHUD()
    }

    @MainActor
    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    @MainActor
    func seek(to time: Double) {
        guard !rawIsLiveStream else {
            showHUD()
            return
        }
        let upperBound = rawTotalDuration > 0 ? rawTotalDuration : max(rawCurrentTime, time)
        let target = max(0, min(time, upperBound))
        if rawIsSeekingActive,
           let pendingTarget = rawSeekTargetTime,
           abs(pendingTarget - target) < 0.05 {
            showHUD()
            return
        }
        rawSeekTargetTime = target
        rawIsSeekingActive = true
        rawCurrentTime = target
        ignoreClockUpdatesUntil = Date().addingTimeInterval(0.85)
        syncClockSnapshot(force: true)
        updateDiscreteOverlayStates()
        onASSClockTick?(target)
        AuraSystemMediaCoordinator.shared.refreshNowPlaying(viewModel: self, force: true)
        showHUD()

        seekCommitTask?.cancel()
        seekCommitTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard let self, !Task.isCancelled else { return }
            self.seekTrigger = target
            self.seekCommitTask = nil
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            if self.seekCommitTask == nil {
                self.rawIsSeekingActive = false
                self.rawSeekTargetTime = nil
                self.syncClockSnapshot(force: true)
            }
        }
    }

    @MainActor
    func seekForward(seconds: Double = 15) {
        let base = rawSeekTargetTime ?? rawCurrentTime
        seek(to: base + seconds)
    }

    @MainActor
    func seekBackward(seconds: Double = 15) {
        let base = rawSeekTargetTime ?? rawCurrentTime
        seek(to: base - seconds)
    }

    // MARK: - Smooth Accelerating Free Scrubbing & Preview Thumbnails

    @MainActor
    func beginScrubbing() {
        let anchor = timeline.isScrubbing
            ? timeline.scrubPreviewTime
            : (rawSeekTargetTime ?? rawCurrentTime)
        if preScrubTargetTime == nil {
            preScrubTargetTime = anchor
        }
        seekCommitTask?.cancel()
        seekCommitTask = nil
        rawIsSeekingActive = true
        timeline.isScrubbing = true
        timeline.scrubPreviewTime = anchor
        timeline.scrubChapterTitle = SeekThumbnailService.chapterTitle(at: anchor, in: availableChapters)
        if seekPreviewThumbnailsEnabled {
            requestScrubPreviewThumbnail(at: anchor)
        }
        timeline.isSeekingActive = true
        timeline.seekTargetTime = anchor
        pauseHUDTimer()
        if !isHUDVisible {
            isHUDVisible = true
            refreshSubtitleHUDShift()
        }
    }

    @MainActor
    func stepAcceleratingScrub(direction: Int, holdElapsed: TimeInterval, tickDelta: TimeInterval) {
        guard direction != 0 else { return }
        if !timeline.isScrubbing {
            beginScrubbing()
        }
        let duration = rawTotalDuration > 0 ? rawTotalDuration : max(rawCurrentTime, 60.0)
        let velocity = ScrubAccelerator.holdVelocitySecondsPerSecond(holdElapsed: holdElapsed, totalDuration: duration)
        let delta = Double(direction) * max(ScrubAccelerator.minimumStepSeconds, velocity * max(0.016, tickDelta))
        updateScrubPreview(to: timeline.scrubPreviewTime + delta)
    }

    @MainActor
    func applyScrubPan(deltaSeconds: Double) {
        if !timeline.isScrubbing {
            beginScrubbing()
        }
        updateScrubPreview(to: timeline.scrubPreviewTime + deltaSeconds)
    }

    @MainActor
    func updateScrubPreview(to target: Double) {
        let upperBound = rawTotalDuration > 0 ? rawTotalDuration : max(rawCurrentTime, target)
        let clamped = max(0, min(target, upperBound))
        timeline.scrubPreviewTime = clamped
        timeline.scrubChapterTitle = SeekThumbnailService.chapterTitle(at: clamped, in: availableChapters)
        timeline.seekTargetTime = clamped
        rawSeekTargetTime = clamped
        if seekPreviewThumbnailsEnabled {
            requestScrubPreviewThumbnail(at: clamped)
        }
    }

    @MainActor
    private func requestScrubPreviewThumbnail(at seconds: Double) {
        let duration = rawTotalDuration > 0 ? rawTotalDuration : timeline.totalDuration
        guard duration.isFinite, duration > 0 else { return }
        if let cached = seekThumbnailService.cachedThumbnail(at: seconds, duration: duration) {
            timeline.scrubPreviewImage = cached
            return
        }
        seekThumbnailService.requestThumbnail(at: seconds, duration: duration) { [weak self] image in
            guard let self, self.timeline.isScrubbing else { return }
            self.timeline.scrubPreviewImage = image
        }
    }

    @MainActor
    func commitScrubSeek() {
        guard timeline.isScrubbing else { return }
        let target = timeline.scrubPreviewTime
        preScrubTargetTime = nil
        seekThumbnailService.cancelPendingRequests()
        timeline.isScrubbing = false
        timeline.scrubPreviewImage = nil
        timeline.scrubChapterTitle = nil
        seek(to: target)
        if isPlaying {
            resetHUDTimer()
        }
    }

    @MainActor
    func cancelScrubbing() {
        guard timeline.isScrubbing else { return }
        let restore = preScrubTargetTime ?? rawCurrentTime
        preScrubTargetTime = nil
        seekThumbnailService.cancelPendingRequests()
        timeline.isScrubbing = false
        timeline.scrubPreviewTime = restore
        timeline.scrubPreviewImage = nil
        timeline.scrubChapterTitle = nil
        rawIsSeekingActive = false
        rawSeekTargetTime = nil
        syncClockSnapshot(force: true)
        if isPlaying {
            resetHUDTimer()
        }
    }

    // MARK: - Dialogue Boost & Manual Subtitle Offset

    @MainActor
    func toggleDialogueBoost() {
        dialogueBoostEnabled.toggle()
        onDialogueBoostChanged?(dialogueBoostEnabled)
        saveDialogueBoostPreference()
        resetHUDTimer()
    }

    @MainActor
    func adjustManualSubtitleOffset(by delta: Double) {
        let updated = SubtitleSyncEngine.adjustOffset(current: subtitleSyncSettings.manualOffset, delta: delta)
        subtitleSyncSettings.manualOffset = updated
        syncStatusKind = .idle
        syncStatusMessage = abs(updated) < 0.005
            ? "Subtitles are shown at their original times."
            : "Manual offset \(SubtitleSyncEngine.formatOffset(updated))"
        refreshActiveSubtitleAtCurrentTime()
        onSubtitleOffsetApplied?(updated)
        saveSubtitlePreferences()
    }

    @MainActor
    func resetManualSubtitleOffset() {
        subtitleSyncSettings.manualOffset = SubtitleSyncEngine.resetOffset()
        syncStatusKind = .idle
        syncStatusMessage = "Subtitles are shown at their original times."
        refreshActiveSubtitleAtCurrentTime()
        onSubtitleOffsetApplied?(0.0)
        saveSubtitlePreferences()
    }

    @MainActor
    func cancelActiveSync() {
        syncTask?.cancel()
        syncTask = nil
        activeSyncRunID &+= 1
        isSyncingSubtitles = false
        stopTier2AudioTap?()
        clearTier1SecondaryTrack?()
        if syncStatusKind == .syncing {
            syncStatusKind = .idle
            syncStatusMessage = "Sync cancelled."
        }
    }

    @MainActor
    func setAutoSyncEnabled(_ enabled: Bool) {
        guard subtitleSyncSettings.autoSyncEnabled != enabled else { return }
        subtitleSyncSettings.autoSyncEnabled = enabled
        saveSubtitlePreferences()
        if enabled {
            if !isSyncingSubtitles && (isPreviewMode || !hasSavedOffsetForCurrentSubtitle()) {
                Task { @MainActor [weak self] in
                    await self?.performSyncNow(isAutomatic: true)
                }
            }
        } else {
            cancelActiveSync()
        }
    }

    @MainActor
    func setFixRTL(_ enabled: Bool) {
        guard subtitleSyncSettings.fixRTL != enabled else { return }
        subtitleSyncSettings.fixRTL = enabled
        reprocessDisplayedCueForCurrentSettings()
        saveSubtitlePreferences()
    }

    @MainActor
    func setFixReversedPunctuation(_ enabled: Bool) {
        guard subtitleSyncSettings.fixReversedPunctuation != enabled else { return }
        subtitleSyncSettings.fixReversedPunctuation = enabled
        reprocessDisplayedCueForCurrentSettings()
        saveSubtitlePreferences()
    }

    /// Cancellable entry point for UI track selection — guarantees rapid switching never races or leaves stale downloads running.
    @MainActor
    func requestExternalSubtitleTrack(_ track: SubtitleTrackItem?, userInitiated: Bool = false) {
        externalSubtitleLoadTask?.cancel()
        externalSubtitleLoadTask = Task { @MainActor [weak self] in
            await self?.selectExternalSubtitleTrack(track, userInitiated: userInitiated)
        }
    }

    @MainActor
    func turnSubtitlesOff(userInitiated: Bool = true) {
        externalSubtitleLoadTask?.cancel()
        externalSubtitleLoadTask = nil
        prewarmTier1Task?.cancel()
        prewarmTier1Task = nil
        subtitleSelectionGeneration &+= 1
        cancelActiveSync()
        selectedExternalSubtitle = nil
        externalASSContent = nil
        activeCues = []
        activeEmbeddedTextCue = nil
        lastEmbeddedRawText = nil
        lastEmbeddedCueId = nil
        lastSubtitleEvalTime = -1
        subtitleState.updateCue(nil)
        subtitleState.updateBitmap(nil)
        onSubtitleOffsetApplied?(0.0)
        selectSubtitleTrack(-1, userInitiated: userInitiated)
    }

    // MARK: - Stream Switching & Auto-Fallback

    func switchStream(_ stream: StremioStream, preservePosition: Double? = nil, preserveFailedHistory: Bool = false) {
        guard let urlStr = stream.url, let url = URL(string: urlStr) else { return }
        if !preserveFailedHistory && url == streamURL {
            showStreamPicker = false
            return
        }
        let targetResume = preservePosition ?? rawCurrentTime
        playbackError = nil
        hasPlaybackEverStarted = false
        rawIsSeekingActive = false
        rawSeekTargetTime = nil
        rawBufferedTime = 0
        timeline.isScrubbing = false
        preScrubTargetTime = nil
        CacheMaintenanceService.purgePlaybackSessionCache()
        lastSubtitleEvalTime = -1
        lastTranslationWindowCheckTime = -10
        lastEmbeddedRawText = nil
        lastEmbeddedCueId = nil
        seekCommitTask?.cancel()
        seekCommitTask = nil
        stallWatchdogTask?.cancel()
        stallWatchdogTask = nil
        stallAnchorTime = -1
        if !preserveFailedHistory {
            failedStreamIdentifiers.removeAll()
            autoFallbackAttemptsCount = 0
        }
        syncTask?.cancel()
        syncTask = nil
        externalSubtitleLoadTask?.cancel()
        externalSubtitleLoadTask = nil
        prewarmTier1Task?.cancel()
        prewarmTier1Task = nil
        subtitleSelectionGeneration &+= 1
        activeSyncRunID &+= 1
        isSyncingSubtitles = false
        syncStatusKind = .idle
        stopTier2AudioTap?()
        clearTier1SecondaryTrack?()
        syncToastState.reset()
        ignoreClockUpdatesUntil = nil
        activeEmbeddedTextCue = nil
        subtitleState.reset()
        streamResolutionLabel = stream.parsedInfo.resolution.displayName
        externalASSContent = nil
        isActiveEmbeddedASS = false
        embeddedPlainCuesForSync = []
        referenceEmbeddedCues = []
        syncStatusMessage = nil
        subtitleSyncSettings.manualOffset = 0.0
        translatedCueTexts = [:]
        inFlightTranslationIds = []
        translationTask?.cancel()
        translationTask = nil
        activeEmbeddedTrackLanguageCode = nil
        selectedStream = stream
        resumeFromTime = targetResume
        rawCurrentTime = targetResume
        startupGate.reset(resumeFromTime: targetResume)
        didReportFirstFrameFromEngine = false
        startupTimeoutTask?.cancel()
        startupTimeoutTask = nil
        mediaChapters.removeAll()
        availableChapters.removeAll()
        rawIsLiveStream = false
        activeIntroWindow = nil
        activeCreditsWindow = nil
        streamURL = url
        isBuffering = true
        showStreamPicker = false
        syncClockSnapshot(force: true)
        refreshSubtitleHUDShift()
    }

    @MainActor
    func cancelManualStreamRefresh() {
        streamResolutionTask?.cancel()
        streamResolutionTask = nil
        isResolvingStreams = false
    }

    @MainActor
    func refreshStreamsForManualPicker(force: Bool = false) {
        guard (force || availableStreams.isEmpty), tmdbId > 0, (force || !isResolvingStreams) else { return }
        let targetId = tmdbId
        let type = mediaType
        let targetSeason = seasonNumber ?? 1
        let targetEpisode = episodeNumber ?? 1
        let quality = preferredQuality

        streamResolutionTask?.cancel()
        isResolvingStreams = true
        streamResolutionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled {
                    self.isResolvingStreams = false
                }
            }
            let fetched: [StremioStream]
            if type == "series" {
                fetched = (try? await AIOStreamsService.shared.fetchStreamsForEpisode(
                    tmdbId: targetId,
                    season: targetSeason,
                    episode: targetEpisode,
                    preferredQuality: quality
                )) ?? []
            } else {
                fetched = (try? await AIOStreamsService.shared.fetchStreamsForMovie(
                    tmdbId: targetId,
                    preferredQuality: quality
                )) ?? []
            }
            guard !Task.isCancelled else { return }
            if !fetched.isEmpty {
                self.availableStreams = fetched
                self.rankedFallbackStreams = StreamAutoSelector.rankedCandidates(from: fetched)
            }
        }
    }

    /// Attempts automatic fallback to the next ranked compatible `StreamAutoSelector` candidate
    /// preserving the exact playback timestamp. Opens the manual source picker when all fail.
    @MainActor
    @discardableResult
    func handleStreamFailureOrFatalStall(reason: String) -> Bool {
        guard !isPreviewMode else { return false }
        stallWatchdogTask?.cancel()
        stallWatchdogTask = nil

        if let currentID = selectedStream?.id, !currentID.isEmpty {
            failedStreamIdentifiers.insert(currentID)
        }
        if let currentURL = streamURL?.absoluteString, !currentURL.isEmpty {
            failedStreamIdentifiers.insert(currentURL)
        }

        let candidatePool = rankedFallbackStreams.isEmpty
            ? StreamAutoSelector.rankedCandidates(from: availableStreams)
            : rankedFallbackStreams

        let resumeTimestamp = max(rawCurrentTime, resumeFromTime)
        if autoFallbackAttemptsCount < 6,
           let nextStream = StreamAutoSelector.nextFallbackCandidate(
               from: candidatePool,
               excludingIds: failedStreamIdentifiers,
               currentStream: selectedStream
           ) {
            autoFallbackAttemptsCount += 1
            showSyncToast(
                message: "Source issue — trying next stream...",
                isBusy: true,
                isError: false,
                autoDismissSeconds: 3.0
            )
            switchStream(nextStream, preservePosition: resumeTimestamp, preserveFailedHistory: true)
            return true
        }

        onBufferingEnded()
        isResolvingStreams = false
        if isPlaying { isPlaying = false }
        if !availableStreams.isEmpty {
            playbackError = nil
            showStreamPicker = true
            showSyncToast(
                message: "Auto-streams unavailable — choose a source",
                isBusy: false,
                isError: true,
                autoDismissSeconds: 3.5
            )
        } else {
            playbackError = reason
        }
        return false
    }

    @MainActor
    func startStallWatchdogIfNeeded(timeoutSeconds: TimeInterval = 12.0) {
        guard !isPreviewMode,
              hasPlaybackEverStarted,
              isPlaying,
              !timeline.isScrubbing,
              playbackError == nil,
              stallWatchdogTask == nil else { return }

        let anchor = rawCurrentTime
        stallAnchorTime = anchor
        stallWatchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((timeoutSeconds * 1_000_000_000).rounded()))
            guard !Task.isCancelled, let self else { return }
            self.stallWatchdogTask = nil
            guard self.isBuffering,
                  self.isPlaying,
                  !self.timeline.isScrubbing,
                  self.playbackError == nil,
                  abs(self.rawCurrentTime - anchor) < 0.25 else { return }
            _ = self.handleStreamFailureOrFatalStall(reason: "Playback stalled")
        }
    }

    @MainActor
    func cancelStallWatchdog() {
        stallWatchdogTask?.cancel()
        stallWatchdogTask = nil
    }

    // MARK: - Skip Intro / Up Next

    func skipIntro() {
        skipIntroDismissed = true
        didAutoSkipIntro = true
        let window = activeIntroWindow ?? PlaybackChapterHelper.resolveIntroWindow(
            chapters: mediaChapters,
            mediaType: mediaType,
            totalDuration: rawTotalDuration
        )
        let target: Double
        if let window {
            target = PlaybackChapterHelper.introSkipTarget(
                for: window,
                currentTime: rawCurrentTime,
                totalDuration: rawTotalDuration
            )
        } else {
            target = min(PlaybackChapterHelper.fallbackIntroEndSeconds, max(currentTime, totalDuration - 10))
        }
        updateDiscreteOverlayStates()
        seek(to: target)
    }

    func dismissSkipIntro() {
        skipIntroDismissed = true
        updateDiscreteOverlayStates()
    }

    func skipCredits() {
        skipCreditsDismissed = true
        updateDiscreteOverlayStates()
        if nextEpisode != nil {
            Task { @MainActor in
                playNextEpisodeNow()
            }
        } else if mediaType == "movie" {
            seekCommitTask?.cancel()
            seekCommitTask = nil
            rawIsSeekingActive = false
            rawSeekTargetTime = nil
            if rawTotalDuration > 2 {
                rawCurrentTime = max(rawCurrentTime, rawTotalDuration - 1)
                syncClockSnapshot(force: true)
            }
            saveProgress()
            onMoviePlaybackEnded()
        } else {
            seek(to: max(currentTime, totalDuration - 2))
        }
    }

    func dismissUpNext() {
        upNextDismissed = true
        updateDiscreteOverlayStates()
    }

    @MainActor
    func playNextEpisodeNow() {
        guard let nextEpisode else { return }
        upNextTriggered = true
        upNextDismissed = true
        updateDiscreteOverlayStates()
        saveProgress()

        if let prefetched = prefetchedNextEpisode,
           prefetched.season == nextEpisode.seasonNumber,
           prefetched.episode == nextEpisode.episodeNumber {
            transitionInPlace(to: nextEpisode, prefetched: prefetched)
            return
        }

        if let onPlayNextEpisode {
            onPlayNextEpisode(nextEpisode)
            return
        }

        if !seasonEpisodes.isEmpty || tmdbId > 0 {
            transitionInPlace(to: nextEpisode, prefetched: nil)
        }
    }

    @MainActor
    private func transitionInPlace(to nextEp: TMDBEpisode, prefetched: PrefetchedNextEpisodeResult?) {
        let followingEpisode = seasonEpisodes.first(where: {
            $0.seasonNumber == nextEp.seasonNumber && $0.episodeNumber == nextEp.episodeNumber + 1
        })

        nextEpisodePrefetchTask?.cancel()
        nextEpisodePrefetchTask = nil
        prefetchedNextEpisode = nil
        stallWatchdogTask?.cancel()
        stallWatchdogTask = nil
        streamResolutionTask?.cancel()
        streamResolutionTask = nil

        seasonNumber = nextEp.seasonNumber
        episodeNumber = nextEp.episodeNumber
        episodeTitle = nextEp.name
        episodeStillPath = nextEp.stillPath
        nextEpisode = followingEpisode
        upNextTriggered = false
        upNextDismissed = false
        skipIntroDismissed = false
        skipCreditsDismissed = false
        didAutoSkipIntro = false
        playbackError = nil
        hasPlaybackEverStarted = false
        rawCurrentTime = 0
        rawTotalDuration = 0
        rawBufferedTime = 0
        resumeFromTime = 0
        startupGate.reset(resumeFromTime: 0)
        didReportFirstFrameFromEngine = false
        startupTimeoutTask?.cancel()
        startupTimeoutTask = nil
        mediaChapters.removeAll()
        availableChapters.removeAll()
        rawIsLiveStream = false
        activeIntroWindow = nil
        activeCreditsWindow = nil
        availableAudioTracks = []
        availableSubtitleTracks = []
        selectedSubtitleTrackId = -1
        externalSubtitleTracks = []
        selectedExternalSubtitle = nil
        externalASSContent = nil
        isActiveEmbeddedASS = false
        activeCues = []
        embeddedPlainCuesForSync = []
        referenceEmbeddedCues = []
        subtitleSyncSettings.manualOffset = 0
        syncStatusMessage = nil
        translatedCueTexts = [:]
        inFlightTranslationIds = []
        didStartSubtitleFetchForCurrentLoad = false
        subtitleState.reset()
        timeline.reset()

        if let prefetched {
            availableStreams = prefetched.streams
            rankedFallbackStreams = prefetched.rankedStreams
            selectedStream = prefetched.selectedStream
            streamResolutionLabel = prefetched.selectedStream.parsedInfo.resolution.displayName
            failedStreamIdentifiers.removeAll()
            autoFallbackAttemptsCount = 0
            isResolvingStreams = false
            streamURL = prefetched.streamURL
            isBuffering = true
            subtitleFetchTask?.cancel()
            didStartSubtitleFetchForCurrentLoad = true
            subtitleFetchTask = Task { @MainActor [weak self] in
                await self?.fetchSubtitles()
            }
        } else {
            streamURL = nil
            isResolvingStreams = true
            isBuffering = true
            beginBackgroundStreamResolution()
        }
    }

    static func shouldTriggerNextEpisodePrefetch(
        mediaType: String,
        currentTime: Double,
        totalDuration: Double,
        hasNextEpisode: Bool,
        hasPrefetchedOrInFlight: Bool
    ) -> Bool {
        guard mediaType == "series",
              hasNextEpisode,
              !hasPrefetchedOrInFlight,
              totalDuration.isFinite, totalDuration > 120,
              currentTime.isFinite, currentTime >= 0 else {
            return false
        }
        return (totalDuration - currentTime) <= 120
    }

    @MainActor
    func handlePlaybackEnded() {
        onBufferingEnded()
        if isPlaying { isPlaying = false }
        let endSleepWasActive = (sleepTimerOption == -1)
        if endSleepWasActive {
            sleepTimerOption = 0
        }
        saveProgress()
        if mediaType == "movie" {
            onMoviePlaybackEnded()
        } else if mediaType == "series",
                  !endSleepWasActive,
                  nextEpisodeBehavior != "Off",
                  !upNextDismissed,
                  !upNextTriggered,
                  nextEpisode != nil {
            playNextEpisodeNow()
        }
    }

    // MARK: - Post-Movie Similar Recommendations

    @MainActor
    func schedulePostMovieRecommendationsPrefetch(delayed: Bool = true) {
        guard mediaType == "movie", tmdbId > 0, !isPreviewMode else { return }
        guard postMovieRecommendations.isEmpty, postMoviePrefetchTask == nil else { return }

        let targetMovieId = tmdbId
        if !delayed {
            isLoadingPostMovieRecommendations = true
        }
        postMoviePrefetchTask = Task { @MainActor [weak self] in
            if delayed {
                try? await Task.sleep(for: .seconds(4))
            }
            guard let self, !Task.isCancelled, self.tmdbId == targetMovieId else { return }
            self.isLoadingPostMovieRecommendations = true
            let movies = await AuraBackgroundWork.runNonThrowing(priority: .utility) {
                (try? await TMDBService.shared.fetchSimilarMovies(id: targetMovieId)) ?? []
            }
            guard !Task.isCancelled, self.tmdbId == targetMovieId else { return }
            let topFive = Array(movies.prefix(5))
            self.postMovieRecommendations = topFive
            self.isLoadingPostMovieRecommendations = false
            self.postMoviePrefetchTask = nil
            let previewURLs = topFive.compactMap {
                AuraArtworkURLBuilder.primaryURL(path: $0.backdropPath ?? $0.posterPath, role: .shelfCard)
            }
            AuraImageCache.shared.prefetch(urls: previewURLs, role: .shelfCard, limit: 5)
        }
    }

    @MainActor
    func onMoviePlaybackEnded() {
        guard mediaType == "movie", !isPreviewMode else { return }
        pauseHUDTimer()
        isHUDVisible = false
        showAudioPicker = false
        showSubtitlePicker = false
        showOptionsMenu = false
        showInfoPanel = false
        refreshSubtitleHUDShift()
        if isPlaying { isPlaying = false }
        if isBuffering { isBuffering = false }
        showPostMovieOverlay = true
        if postMovieRecommendations.isEmpty {
            schedulePostMovieRecommendationsPrefetch(delayed: false)
        }
    }

    @MainActor
    func replayMovieFromBeginning() {
        showPostMovieOverlay = false
        rawCurrentTime = 0
        rawSeekTargetTime = 0
        syncClockSnapshot(force: true)
        saveProgress()
        seek(to: 0)
        play()
    }

    // MARK: - Track Selection & Smart Preferences Memory

    func selectAudioTrack(_ trackId: Int) {
        selectedAudioTrackId = trackId
        if let track = availableAudioTracks.first(where: { $0.id == trackId }) {
            SeriesPlaybackPreferencesStore.recordAudioChoice(
                seriesId: tmdbId,
                mediaType: mediaType,
                language: track.language,
                trackName: track.rawName ?? track.name,
                channels: track.channels,
                codec: track.codec,
                isAtmos: track.isAtmos,
                isDTSX: track.isDTSX
            )
            if mediaType == "series" {
                activeSeriesPlaybackPreference = SeriesPlaybackPreferencesStore.load(seriesId: tmdbId)
            }
            if let canonical = SubtitleLanguageMatcher.canonicalCode(from: track.language, fallbackName: track.name) {
                preferredAudioLanguage = canonical
            }
            preferredAudioTrackNameHint = track.rawName ?? track.name
        }
    }

    /// Picks the user's remembered audio language & characteristics (series-specific first, then global preferred).
    func recommendedInitialAudioTrackId(from tracks: [MediaTrack]) -> Int? {
        let candidates = tracks.map {
            AudioTrackCandidate(
                id: $0.id,
                name: $0.name,
                rawName: $0.rawName,
                language: $0.language,
                codec: $0.codec,
                channels: $0.channels,
                isAtmos: $0.isAtmos,
                isDTSX: $0.isDTSX,
                isDefault: $0.isDefault
            )
        }
        return SeriesPlaybackPreferencesStore.bestMatchingAudioTrack(
            in: candidates,
            preference: mediaType == "series" ? activeSeriesPlaybackPreference : nil,
            globalLanguage: preferredAudioLanguage
        )
    }

    /// Picks the best embedded subtitle matching per-series characteristics/language (or global defaults).
    func recommendedEmbeddedSubtitleTrackId(from tracks: [MediaTrack]) -> Int? {
        let candidates = tracks.map {
            SubtitleTrackCandidate(
                id: $0.id,
                name: $0.name,
                rawName: $0.rawName,
                language: $0.language,
                codec: $0.codec,
                isHearingImpaired: $0.isHearingImpaired,
                isForced: $0.isForced,
                isDefault: $0.isDefault
            )
        }
        return SeriesPlaybackPreferencesStore.bestMatchingEmbeddedSubtitleTrack(
            in: candidates,
            preference: mediaType == "series" ? activeSeriesPlaybackPreference : nil,
            globalPrimaryLanguage: preferredSubtitleLanguage,
            autoMode: subtitleAutoMode
        )
    }

    func selectSubtitleTrack(_ trackId: Int, userInitiated: Bool = false) {
        if trackId >= 0 {
            externalSubtitleLoadTask?.cancel()
            externalSubtitleLoadTask = nil
            prewarmTier1Task?.cancel()
            prewarmTier1Task = nil
            subtitleSelectionGeneration &+= 1
            if selectedExternalSubtitle != nil {
                selectedExternalSubtitle = nil
                externalASSContent = nil
                activeCues = []
            }
            cancelActiveSync()
        }
        let didChangeTrack = selectedSubtitleTrackId != trackId
        if didChangeTrack {
            selectedSubtitleTrackId = trackId
        }
        if userInitiated && mediaType == "series" {
            if trackId < 0 {
                if selectedExternalSubtitle == nil {
                    SeriesPlaybackPreferencesStore.recordSubtitleChoice(
                        seriesId: tmdbId,
                        mediaType: mediaType,
                        language: nil,
                        trackName: nil,
                        isOff: true
                    )
                    activeSeriesPlaybackPreference = SeriesPlaybackPreferencesStore.load(seriesId: tmdbId)
                }
            } else if let track = availableSubtitleTracks.first(where: { $0.id == trackId }) {
                SeriesPlaybackPreferencesStore.recordSubtitleChoice(
                    seriesId: tmdbId,
                    mediaType: mediaType,
                    language: track.language,
                    trackName: track.rawName ?? track.name,
                    isOff: false,
                    isHearingImpaired: track.isHearingImpaired,
                    isForced: track.isForced,
                    isEmbedded: true
                )
                activeSeriesPlaybackPreference = SeriesPlaybackPreferencesStore.load(seriesId: tmdbId)
            }
        }
        translatedCueTexts = [:]
        inFlightTranslationIds = []
        translationTask?.cancel()
        translationTask = nil
        lastEmbeddedRawText = nil
        lastEmbeddedCueId = nil
        if trackId < 0 {
            activeEmbeddedTextCue = nil
            subtitleState.updateBitmap(nil)
            if isActiveEmbeddedASS { isActiveEmbeddedASS = false }
            embeddedPlainCuesForSync = []
            activeEmbeddedTrackLanguageCode = nil
            if selectedExternalSubtitle == nil {
                subtitleSyncSettings.manualOffset = 0.0
                syncStatusKind = .idle
                syncStatusMessage = nil
                subtitleState.updateCue(nil)
            }
        } else if selectedExternalSubtitle == nil && didChangeTrack {
            let savedOffset = currentSyncSubtitleKey.flatMap {
                SubtitleSyncOffsetStore.load(fileKey: currentSyncFileKey, subtitleKey: $0)
            }
            if let savedOffset {
                subtitleSyncSettings.manualOffset = savedOffset
                syncStatusKind = .idle
                syncStatusMessage = "Saved offset (\(SubtitleSyncEngine.formatOffset(savedOffset)))"
            } else {
                subtitleSyncSettings.manualOffset = 0.0
                syncStatusKind = .idle
                syncStatusMessage = nil
            }
            #if DEBUG
            if isPreviewMode, let track = availableSubtitleTracks.first(where: { $0.id == trackId }) {
                let isArabicTrack = SubtitleLanguageMatcher.isArabic(code: track.language, name: track.name)
                let previewCue = AuraSubtitleCue(
                    id: 1000 + trackId,
                    startTime: rawCurrentTime - 4,
                    endTime: rawCurrentTime + 12,
                    text: isArabicTrack ? "يا (007) أنا ضابط الإعاشة في MI6\n!هل هذا حقيقي?" : "Welcome to MI6, 007.",
                    processedText: nil,
                    isArabic: isArabicTrack
                )
                activeEmbeddedTextCue = previewCue
                subtitleState.updateCue(prepareCueForDisplay(previewCue))
            }
            #endif
        }
    }

    @MainActor
    func updateEmbeddedSubtitle(
        text: String?,
        bitmap: CGImage?,
        cueId: Int? = nil,
        languageCode: String? = nil
    ) {
        activeEmbeddedTrackLanguageCode = languageCode?.lowercased()
        guard selectedExternalSubtitle == nil, selectedSubtitleTrackId >= 0 else {
            activeEmbeddedTextCue = nil
            lastEmbeddedRawText = nil
            lastEmbeddedCueId = nil
            subtitleState.updateBitmap(nil)
            return
        }

        subtitleState.updateBitmap(bitmap)

        if let text, !text.isEmpty, !isActiveEmbeddedASS {
            let resolvedId = cueId ?? (-selectedSubtitleTrackId - 1)
            if lastEmbeddedRawText == text,
               lastEmbeddedCueId == resolvedId,
               let existing = activeEmbeddedTextCue {
                let translated = applyTranslationIfAvailable(to: existing)
                subtitleState.updateCue(prepareCueForDisplay(translated))
                return
            }

            lastEmbeddedRawText = text
            lastEmbeddedCueId = resolvedId
            let cleanText = ArabicSubtitleSanitizer.stripInlineFormattingTags(text)
            guard !cleanText.isEmpty else {
                activeEmbeddedTextCue = nil
                if activeCues.isEmpty && !isPreviewMode {
                    subtitleState.updateCue(nil)
                }
                return
            }
            let isArabic = SubtitleLanguageMatcher.isArabic(code: languageCode, name: nil) || ArabicSubtitleSanitizer.containsArabic(cleanText)
            let cue = AuraSubtitleCue(
                id: resolvedId,
                startTime: currentTime,
                endTime: currentTime + 1.0,
                text: cleanText,
                processedText: nil,
                isArabic: isArabic
            )
            activeEmbeddedTextCue = cue
            subtitleState.updateCue(prepareCueForDisplay(applyTranslationIfAvailable(to: cue)))
            scheduleUpcomingTranslationIfNeeded(at: currentTime)
        } else {
            activeEmbeddedTextCue = nil
            lastEmbeddedRawText = nil
            lastEmbeddedCueId = nil
            if activeCues.isEmpty && !isPreviewMode {
                subtitleState.updateCue(nil)
            }
        }
    }

    @MainActor
    func refreshActiveSubtitleAtCurrentTime() {
        lastSubtitleEvalTime = -1
        onTimeUpdate(current: currentTime, total: totalDuration)
    }

    @MainActor
    func applySyncToCue(_ cue: AuraSubtitleCue) {
        let computed = currentTime - cue.startTime
        let rounded = (computed * 100.0).rounded() / 100.0
        subtitleSyncSettings.manualOffset = rounded
        syncStatusMessage = "Synced to line (\(SubtitleSyncEngine.formatOffset(rounded)))"
        showSyncToLineSheet = false
        saveSubtitlePreferences()
        refreshActiveSubtitleAtCurrentTime()
    }

    @MainActor
    func appendReferenceEmbeddedCues(_ newCues: [AuraSubtitleCue]) {
        guard !newCues.isEmpty, referenceEmbeddedCues.count < 5000 else { return }
        var seenStarts = Set(referenceEmbeddedCues.map { Int(($0.startTime * 100.0).rounded()) })
        for cue in newCues where !cue.text.isEmpty {
            let bucket = Int((cue.startTime * 100.0).rounded())
            if seenStarts.insert(bucket).inserted {
                referenceEmbeddedCues.append(cue)
            }
        }
    }

    // MARK: - HUD Management (Auto-Hide Timer Safety)

    @MainActor
    func showHUD() {
        cancelExitConfirmation()
        if !isHUDVisible {
            isHUDVisible = true
        }
        refreshSubtitleHUDShift()
        syncClockSnapshot(force: true)
        if hasActiveModalOverlay {
            pauseHUDTimer()
        } else {
            resetHUDTimer()
        }
    }

    @MainActor
    func hideHUD(allowInPreview: Bool = false) {
        guard !hasActiveModalOverlay && (allowInPreview || !isPreviewMode) else { return }
        pauseHUDTimer()
        if isHUDVisible {
            isHUDVisible = false
        }
        if showAudioPicker { showAudioPicker = false }
        if showSubtitlePicker { showSubtitlePicker = false }
        if showOptionsMenu { showOptionsMenu = false }
        if showInfoPanel { showInfoPanel = false }
        refreshSubtitleHUDShift()
    }

    @MainActor
    func pauseHUDTimer() {
        hudHideTimer?.invalidate()
        hudHideTimer = nil
    }

    @MainActor
    func resetHUDTimer() {
        hudHideTimer?.invalidate()
        hudHideTimer = nil
        guard !hasActiveModalOverlay else { return }
        guard !isPreviewMode && isPlaying && isHUDVisible else { return }
        hudHideTimer = Timer.scheduledTimer(withTimeInterval: 6.0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPlaying, self.isHUDVisible, !self.hasActiveModalOverlay else { return }
                self.hideHUD()
            }
        }
    }

    func cycleAspectRatio() {
        let all = AspectRatioMode.allCases
        if let idx = all.firstIndex(of: aspectRatioMode) {
            aspectRatioMode = all[(idx + 1) % all.count]
        } else {
            aspectRatioMode = .fit
        }
        resetHUDTimer()
    }

    func cyclePlaybackSpeed() {
        let speeds = Self.speedOptions
        if let idx = speeds.firstIndex(where: { abs($0 - playbackRate) < 0.01 }) {
            playbackRate = speeds[(idx + 1) % speeds.count]
        } else {
            playbackRate = 1.0
        }
        resetHUDTimer()
    }

    func cycleSleepTimer() {
        let opts = Self.sleepTimerOptions
        let currentIdx = opts.firstIndex(of: sleepTimerOption) ?? 0
        let next = opts[(currentIdx + 1) % opts.count]
        setSleepTimer(option: next)
        resetHUDTimer()
    }

    private func setSleepTimer(option: Int) {
        sleepTimerCountdown?.invalidate()
        sleepTimerCountdown = nil
        sleepTimerOption = option

        guard option > 0 else {
            sleepTimerRemainingSeconds = nil
            return
        }

        sleepTimerRemainingSeconds = option * 60
        sleepTimerCountdown = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let rem = self.sleepTimerRemainingSeconds else { return }
                if rem <= 1 {
                    self.sleepTimerCountdown?.invalidate()
                    self.sleepTimerCountdown = nil
                    self.sleepTimerRemainingSeconds = nil
                    self.sleepTimerOption = 0
                    self.pause()
                } else {
                    self.sleepTimerRemainingSeconds = rem - 1
                }
            }
        }
    }

    @MainActor
    func toggleHUD() {
        if isHUDVisible {
            hideHUD()
        } else {
            showHUD()
        }
    }

    // MARK: - Buffering & Startup Gate

    func onBufferingStarted() {
        if !isBuffering {
            isBuffering = true
        }
        startStallWatchdogIfNeeded()
    }

    func onBufferingEnded() {
        if isBuffering {
            isBuffering = false
        }
        cancelStallWatchdog()
    }

    @MainActor
    func beginStartupTimeoutWatch(fallbackSeconds: TimeInterval = 5.5) {
        guard !isPreviewMode else { return }
        startupTimeoutTask?.cancel()
        startupTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((fallbackSeconds * 1_000_000_000).rounded()))
            guard !Task.isCancelled, let self else { return }
            guard !self.hasPlaybackEverStarted, self.playbackError == nil else { return }
            _ = self.completeStartupIfReady(
                duration: self.rawTotalDuration,
                hasFirstFrame: self.didReportFirstFrameFromEngine,
                isTransportPlaying: true,
                timedOut: true
            )
        }
    }

    @MainActor
    func markStartupSeekCompleted() {
        startupGate.markInitialSeekCompleted()
        _ = completeStartupIfReady(
            duration: rawTotalDuration,
            hasFirstFrame: didReportFirstFrameFromEngine,
            isTransportPlaying: isPlaying
        )
    }

    @MainActor
    func markStartupFirstFrameReady() {
        didReportFirstFrameFromEngine = true
        _ = completeStartupIfReady(
            duration: rawTotalDuration,
            hasFirstFrame: true,
            isTransportPlaying: isPlaying
        )
    }

    @MainActor
    func recordStartupClockSample(_ current: Double, isTransportPlaying: Bool) {
        startupGate.recordClockSample(current, isTransportPlaying: isTransportPlaying)
    }

    var canDismissStartupOverlayForCurrentState: Bool {
        startupGate.canDismissLoadingOverlay(
            hasFirstFrameReady: didReportFirstFrameFromEngine,
            isTransportPlaying: isPlaying,
            timedOut: false
        )
    }

    @MainActor
    func onTransportPlaying(duration: Double, hasFirstFrame: Bool) {
        playbackError = nil
        if duration.isFinite, duration > 0, duration < Double(Int.max) {
            rawTotalDuration = duration
        }
        if !isPlaying {
            isPlaying = true
        }
        if hasFirstFrame {
            didReportFirstFrameFromEngine = true
        }
        if !hasPlaybackEverStarted {
            _ = completeStartupIfReady(
                duration: duration,
                hasFirstFrame: didReportFirstFrameFromEngine,
                isTransportPlaying: true
            )
        } else {
            onBufferingEnded()
        }
        AuraSystemMediaCoordinator.shared.refreshNowPlaying(viewModel: self, force: true)
    }

    @MainActor
    func onTransportPaused(duration: Double) {
        if duration.isFinite, duration > 0, duration < Double(Int.max) {
            rawTotalDuration = duration
        }
        if isPlaying {
            isPlaying = false
        }
        if hasPlaybackEverStarted {
            onBufferingEnded()
        }
        AuraSystemMediaCoordinator.shared.refreshNowPlaying(viewModel: self, force: true)
    }

    @MainActor
    @discardableResult
    private func completeStartupIfReady(
        duration: Double,
        hasFirstFrame: Bool,
        isTransportPlaying: Bool,
        timedOut: Bool = false
    ) -> Bool {
        if duration.isFinite, duration > 0, duration < Double(Int.max) {
            rawTotalDuration = duration
        }
        guard !hasPlaybackEverStarted else {
            if isBuffering { isBuffering = false }
            return true
        }
        guard startupGate.canDismissLoadingOverlay(
            hasFirstFrameReady: hasFirstFrame,
            isTransportPlaying: isTransportPlaying,
            timedOut: timedOut
        ) else {
            return false
        }

        startupTimeoutTask?.cancel()
        startupTimeoutTask = nil
        hasPlaybackEverStarted = true
        if isTransportPlaying && !isPlaying {
            isPlaying = true
        }
        if isBuffering {
            isBuffering = false
        }
        refreshSubtitleHUDShift()
        syncClockSnapshot(force: true)
        updateDiscreteOverlayStates()
        AuraSystemMediaCoordinator.shared.refreshNowPlaying(viewModel: self, force: true)
        if mediaType == "movie" {
            schedulePostMovieRecommendationsPrefetch(delayed: true)
        }
        if !hasActiveModalOverlay && isPlaying {
            resetHUDTimer()
        }
        return true
    }

    @MainActor
    func onPlaybackReady(duration: Double) {
        didReportFirstFrameFromEngine = true
        if duration.isFinite, duration > 0, duration < Double(Int.max) {
            rawTotalDuration = duration
        }
        AuraSystemMediaCoordinator.shared.attach(viewModel: self)

        if resumeFromTime > 0 {
            let target = resumeFromTime
            resumeFromTime = 0
            seek(to: target)
        }

        play()
        _ = completeStartupIfReady(
            duration: duration,
            hasFirstFrame: true,
            isTransportPlaying: isPlaying
        )
    }

    // MARK: - Time Updates (4Hz Throttled Leaf Timeline + Zero Blast Radius)

    @MainActor
    func onTimeUpdate(current: Double, total: Double, bufferedTime: Double = 0) {
        guard current.isFinite, current >= 0, current < Double(Int.max) else { return }
        if total.isFinite, total > 0, total < Double(Int.max) {
            rawTotalDuration = total
            rawIsLiveStream = false
        } else if !total.isFinite, current > 0 {
            rawIsLiveStream = true
        }
        if bufferedTime.isFinite, bufferedTime >= 0, bufferedTime < Double(Int.max) {
            rawBufferedTime = bufferedTime
        }
        if !hasPlaybackEverStarted && !isPreviewMode {
            startupGate.recordClockSample(current, isTransportPlaying: isPlaying)
            _ = completeStartupIfReady(
                duration: rawTotalDuration,
                hasFirstFrame: didReportFirstFrameFromEngine,
                isTransportPlaying: isPlaying
            )
        }

        let effectiveTime: Double
        if let until = ignoreClockUpdatesUntil, Date() < until {
            effectiveTime = rawCurrentTime
        } else {
            rawCurrentTime = current
            effectiveTime = current
            ignoreClockUpdatesUntil = nil
            if rawIsSeekingActive && seekCommitTask == nil {
                rawIsSeekingActive = false
                rawSeekTargetTime = nil
                syncClockSnapshot(force: true)
            }
        }

        // Throttled 4Hz UI timeline updates (paused completely while HUD is hidden OR a modal menu is open)
        syncClockSnapshot(force: false)
        onASSClockTick?(effectiveTime)
        AuraSystemMediaCoordinator.shared.refreshNowPlaying(viewModel: self, force: false)

        let shouldEvaluateSubtitles = lastSubtitleEvalTime < 0
            || rawIsSeekingActive
            || abs(effectiveTime - lastSubtitleEvalTime) >= 0.08

        if shouldEvaluateSubtitles {
            lastSubtitleEvalTime = effectiveTime

            if !activeCues.isEmpty {
                let offset = subtitleSyncSettings.manualOffset
                let resolvedCue: AuraSubtitleCue? = findActiveCue(in: activeCues, at: effectiveTime, offset: offset)
                    .flatMap { externalASSContent == nil ? prepareCueForDisplay(applyTranslationIfAvailable(to: $0)) : nil }
                subtitleState.updateCue(resolvedCue)
                scheduleUpcomingTranslationIfNeeded(at: effectiveTime)
            } else if let embeddedCue = activeEmbeddedTextCue {
                let resolvedCue = isActiveEmbeddedASS ? nil : prepareCueForDisplay(applyTranslationIfAvailable(to: embeddedCue))
                subtitleState.updateCue(resolvedCue)
                scheduleUpcomingTranslationIfNeeded(at: effectiveTime)
            } else if !isPreviewMode {
                subtitleState.updateCue(nil)
                scheduleUpcomingTranslationIfNeeded(at: effectiveTime)
            }
        }

        updateDiscreteOverlayStates()

        // Silently pre-resolve next episode streams via StreamAutoSelector when entering final 2 minutes (<= 120s)
        if let nextEp = nextEpisode,
           Self.shouldTriggerNextEpisodePrefetch(
               mediaType: mediaType,
               currentTime: currentTime,
               totalDuration: totalDuration,
               hasNextEpisode: true,
               hasPrefetchedOrInFlight: isNextEpisodePrefetchStarted
           ) {
            let showId = tmdbId
            let targetSeason = nextEp.seasonNumber
            let targetEpisode = nextEp.episodeNumber
            let quality = preferredQuality
            let provider = SeriesPlaybackPreferencesStore.load(seriesId: showId)?.preferredProvider
            nextEpisodePrefetchTask = Task { @MainActor [weak self] in
                let streams = await AuraBackgroundWork.runNonThrowing(priority: .utility) {
                    await AIOStreamsService.shared.prefetchStreamsForEpisode(
                        tmdbId: showId,
                        season: targetSeason,
                        episode: targetEpisode,
                        preferredQuality: quality,
                        preferredProvider: provider
                    )
                }
                guard !Task.isCancelled, let self,
                      self.seasonNumber != targetSeason || self.episodeNumber != targetEpisode else { return }
                let ranked = StreamAutoSelector.rankedCandidates(from: streams)
                if let best = StreamAutoSelector.selectBestStream(from: ranked) ?? ranked.first,
                   let urlStr = best.url,
                   let resolvedURL = URL(string: urlStr) {
                    self.prefetchedNextEpisode = PrefetchedNextEpisodeResult(
                        season: targetSeason,
                        episode: targetEpisode,
                        streams: streams,
                        rankedStreams: ranked,
                        selectedStream: best,
                        streamURL: resolvedURL
                    )
                }
                self.nextEpisodePrefetchTask = nil
            }
        }
    }

    // MARK: - O(log n) Cue Binary Search

    private func findActiveCue(in cues: [AuraSubtitleCue], at playbackTime: Double, offset: Double) -> AuraSubtitleCue? {
        let adjusted = playbackTime - offset
        var low = 0
        var high = cues.count - 1
        var candidate = -1

        while low <= high {
            let mid = (low + high) / 2
            if cues[mid].startTime <= adjusted {
                candidate = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }

        if candidate >= 0 {
            // Check small window back in case overlapping cues share nearby startTimes
            let floorIdx = max(0, candidate - 3)
            for idx in stride(from: candidate, through: floorIdx, by: -1) {
                let cue = cues[idx]
                if adjusted >= cue.startTime && adjusted <= cue.endTime {
                    return cue
                }
            }
        }
        return nil
    }

    // MARK: - Subtitle Operations

    @MainActor
    func fetchSubtitles() async {
        isFetchingSubtitles = true
        if imdbId.isEmpty && tmdbId > 0 {
            if mediaType == "series" {
                if let ext = try? await TMDBService.shared.fetchSeriesExternalIds(id: tmdbId),
                   let resolved = ext.imdbId, !resolved.isEmpty {
                    imdbId = resolved
                }
            } else {
                if let ext = try? await TMDBService.shared.fetchMovieExternalIds(id: tmdbId),
                   let resolved = ext.imdbId, !resolved.isEmpty {
                    imdbId = resolved
                }
            }
        }
        let queryId = imdbId.isEmpty ? (tmdbId > 0 ? "tmdb:\(tmdbId)" : "") : imdbId
        let primaryLang = preferredSubtitleLanguage.isEmpty ? "ar" : preferredSubtitleLanguage

        let externalTracks = await SubtitleService.shared.fetchSubtitles(
            imdbId: queryId,
            season: seasonNumber,
            episode: episodeNumber,
            preferredLanguage: primaryLang
        )

        externalSubtitleTracks = externalTracks

        if selectedExternalSubtitle == nil {
            let seriesPref = mediaType == "series" ? activeSeriesPlaybackPreference : nil
            if let preferredTrack = SeriesPlaybackPreferencesStore.bestMatchingExternalSubtitleTrack(
                in: externalTracks,
                preference: seriesPref,
                globalPrimaryLanguage: primaryLang,
                autoMode: subtitleAutoMode
            ) {
                await selectExternalSubtitleTrack(preferredTrack, userInitiated: false)
            } else if selectedSubtitleTrackId < 0,
                      let embeddedId = recommendedEmbeddedSubtitleTrackId(from: availableSubtitleTracks) {
                selectSubtitleTrack(embeddedId, userInitiated: false)
            }
        }

        isFetchingSubtitles = false
    }

    @MainActor
    func selectExternalSubtitleTrack(_ track: SubtitleTrackItem?, userInitiated: Bool = false) async {
        syncTask?.cancel()
        syncTask = nil
        prewarmTier1Task?.cancel()
        prewarmTier1Task = nil
        activeSyncRunID &+= 1
        subtitleSelectionGeneration &+= 1
        let selectionGen = subtitleSelectionGeneration
        isSyncingSubtitles = false
        syncStatusKind = .idle
        stopTier2AudioTap?()

        selectedExternalSubtitle = track
        externalASSContent = nil
        translatedCueTexts = [:]
        inFlightTranslationIds = []
        translationTask?.cancel()
        translationTask = nil

        if userInitiated && mediaType == "series", let track {
            SeriesPlaybackPreferencesStore.recordSubtitleChoice(
                seriesId: tmdbId,
                mediaType: mediaType,
                language: track.languageCode,
                trackName: track.name,
                isOff: false,
                isHearingImpaired: track.hearingImpaired,
                isForced: false,
                isEmbedded: false,
                source: track.source.badgeName
            )
            activeSeriesPlaybackPreference = SeriesPlaybackPreferencesStore.load(seriesId: tmdbId)
        }

        guard let track else {
            activeCues = []
            lastSubtitleEvalTime = -1
            subtitleSyncSettings.manualOffset = 0.0
            syncStatusMessage = nil
            clearTier1SecondaryTrack?()
            onSubtitleOffsetApplied?(0.0)
            if activeEmbeddedTextCue == nil {
                subtitleState.updateCue(nil)
            }
            selectedSubtitleTrackId = -1
            return
        }

        selectedSubtitleTrackId = -1
        activeEmbeddedTextCue = nil
        lastEmbeddedRawText = nil
        lastEmbeddedCueId = nil
        lastSubtitleEvalTime = -1
        subtitleState.updateBitmap(nil)
        if isActiveEmbeddedASS { isActiveEmbeddedASS = false }

        #if DEBUG
        if isPreviewMode && externalSubtitleLoader == nil && track.downloadURL == nil {
            let previewCue: AuraSubtitleCue
            if track.id == "preview_ar_1" {
                previewCue = AuraSubtitleCue(
                    id: 2,
                    startTime: rawCurrentTime - 8,
                    endTime: rawCurrentTime + 20,
                    text: "يا (007) أنا ضابط الإعاشة في MI6\n!هل هذا حقيقي?",
                    processedText: nil,
                    isArabic: true
                )
            } else {
                previewCue = AuraSubtitleCue(
                    id: 1,
                    startTime: rawCurrentTime - 8,
                    endTime: rawCurrentTime + 20,
                    text: "لا أعتقد أن هذا مجرد صدفة.",
                    processedText: nil,
                    isArabic: true
                )
            }
            self.activeCues = [previewCue]
            self.subtitleState.updateCue(prepareCueForDisplay(previewCue))
            self.syncStatusKind = .idle
            self.syncStatusMessage = "Matches the video's English subtitle: offset, frame rate and cuts"
            return
        }
        #endif

        do {
            let loader = externalSubtitleLoader ?? { item in
                try await SubtitleService.shared.loadSubtitleTrack(for: item)
            }
            let loaded = try await loader(track)
            guard !Task.isCancelled,
                  subtitleSelectionGeneration == selectionGen,
                  selectedExternalSubtitle?.id == track.id else {
                return
            }

            self.activeCues = loaded.cues
            self.externalASSContent = loaded.rawASSContent

            let savedOffset = currentSyncSubtitleKey.flatMap {
                SubtitleSyncOffsetStore.load(fileKey: currentSyncFileKey, subtitleKey: $0)
            }
            if let savedOffset {
                self.subtitleSyncSettings.manualOffset = savedOffset
            } else {
                self.subtitleSyncSettings.manualOffset = 0.0
            }

            let cueSummary = loaded.rawASSContent != nil
                ? "\(loaded.cues.count) ASS cues loaded (\(track.source.badgeName))"
                : "\(loaded.cues.count) cues loaded (\(track.source.badgeName))"

            if let savedOffset, abs(savedOffset) >= 0.005 {
                self.syncStatusMessage = "\(cueSummary) · Saved \(SubtitleSyncEngine.formatOffset(savedOffset))"
            } else {
                self.syncStatusMessage = cueSummary
            }

            onSubtitleOffsetApplied?(self.subtitleSyncSettings.manualOffset)
            onTimeUpdate(current: currentTime, total: totalDuration)

            if subtitleSyncSettings.autoSyncEnabled && savedOffset == nil {
                await performSyncNow(isAutomatic: true)
            } else if !subtitleSyncSettings.autoSyncEnabled {
                // Pre-warm Tier 1 embedded secondary reference silently if available
                if let prewarm = fetchTier1EmbeddedReference {
                    let anchor = self.currentTime
                    prewarmTier1Task?.cancel()
                    prewarmTier1Task = Task { @MainActor [weak self] in
                        _ = await prewarm(nil, anchor)
                        guard !Task.isCancelled, let self,
                              !self.isSyncingSubtitles,
                              !self.subtitleSyncSettings.autoSyncEnabled else { return }
                        self.clearTier1SecondaryTrack?()
                    }
                }
            }
        } catch {
            guard !Task.isCancelled,
                  subtitleSelectionGeneration == selectionGen,
                  selectedExternalSubtitle?.id == track.id else {
                return
            }
            self.activeCues = []
            self.externalASSContent = nil
            self.syncStatusKind = .failed
            self.syncStatusMessage = "Could not load subtitle track."
        }
    }

    // MARK: - AI Live Subtitle Translation

    private func applyTranslationIfAvailable(to cue: AuraSubtitleCue) -> AuraSubtitleCue {
        guard aiTranslationConfig.isConfigured,
              !isASSTrackActive,
              let translated = translatedCueTexts[cue.id],
              !translated.isEmpty else {
            return cue
        }
        var updated = cue
        updated.text = translated
        updated.isArabic = SubtitleProcessor.containsArabicCharacters(translated)
        return updated
    }

    private func shouldTranslateCurrentTrack(trackLanguageCode: String?) -> Bool {
        guard !isPreviewMode,
              aiTranslationConfig.isConfigured,
              !isASSTrackActive,
              subtitleState.currentBitmap == nil else {
            return false
        }

        let targetCode = aiTranslationConfig.targetLanguageCode.lowercased()
        if let lang = trackLanguageCode?.lowercased(), !lang.isEmpty {
            if lang == targetCode || lang.hasPrefix(targetCode) {
                return false
            }
        }
        return true
    }

    @MainActor
    private func scheduleUpcomingTranslationIfNeeded(at playbackTime: Double) {
        if lastTranslationWindowCheckTime >= 0 && abs(playbackTime - lastTranslationWindowCheckTime) < 1.5 {
            return
        }
        lastTranslationWindowCheckTime = playbackTime

        let trackLang = selectedExternalSubtitle?.languageCode ?? activeEmbeddedTrackLanguageCode
        guard shouldTranslateCurrentTrack(trackLanguageCode: trackLang) else { return }

        let candidates: [AuraSubtitleCue]
        let trackCacheKey: String
        if !activeCues.isEmpty && externalASSContent == nil {
            candidates = activeCues
            trackCacheKey = "ext|\(selectedExternalSubtitle?.id ?? "unknown")"
        } else if !isActiveEmbeddedASS && !embeddedPlainCuesForSync.isEmpty {
            candidates = embeddedPlainCuesForSync
            trackCacheKey = "emb|\(streamURL?.absoluteString ?? "\(tmdbId)")|\(selectedSubtitleTrackId)"
        } else {
            return
        }

        let offset = subtitleSyncSettings.manualOffset
        let adjustedNow = playbackTime - offset
        let windowEnd = adjustedNow + 45.0

        let batch = candidates.filter { cue in
            cue.endTime >= (adjustedNow - 1.5) &&
            cue.startTime <= windowEnd &&
            translatedCueTexts[cue.id] == nil &&
            !inFlightTranslationIds.contains(cue.id) &&
            !(aiTranslationConfig.targetLanguageCode.lowercased() == "ar" && cue.isArabic)
        }
        .prefix(12)

        guard !batch.isEmpty else { return }
        let batchArray = Array(batch)
        for cue in batchArray {
            inFlightTranslationIds.insert(cue.id)
        }

        let config = aiTranslationConfig
        translationTask = Task { @MainActor [weak self] in
            let results = await AITranslationService.shared.translateBatch(
                cues: batchArray,
                trackKey: trackCacheKey,
                config: config
            )
            guard let self else { return }
            for cue in batchArray {
                self.inFlightTranslationIds.remove(cue.id)
            }
            guard !Task.isCancelled, !results.isEmpty else { return }
            for (id, translated) in results {
                self.translatedCueTexts[id] = translated
            }

            // Immediately update visible subtitle if the current cue just got translated.
            if let current = self.subtitleState.currentCue, let freshText = results[current.id] {
                var refreshed = current
                refreshed.text = freshText
                refreshed.isArabic = SubtitleProcessor.containsArabicCharacters(freshText)
                self.subtitleState.updateCue(refreshed)
            } else if !self.activeCues.isEmpty {
                let offset = self.subtitleSyncSettings.manualOffset
                if let match = self.activeCues.first(where: { $0.isActive(at: self.currentTime, offset: offset) }) {
                    self.subtitleState.updateCue(self.applyTranslationIfAvailable(to: match))
                }
            }
        }
    }

    private var currentSyncFileKey: String {
        let mediaBase: String = {
            let idPart = !imdbId.isEmpty ? imdbId : (tmdbId > 0 ? "tmdb_\(tmdbId)" : "media_\(title.lowercased())")
            if mediaType == "series", let s = seasonNumber, let e = episodeNumber {
                return "\(idPart):S\(s)E\(e)"
            }
            return idPart
        }()
        let rawFile = selectedStream?.infoHash
            ?? selectedStream?.title
            ?? selectedStream?.name
            ?? streamURL?.lastPathComponent
            ?? ""
        let cleanFile = rawFile.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return cleanFile.isEmpty ? mediaBase : "\(mediaBase)|\(cleanFile)"
    }

    private var currentSyncSubtitleKey: String? {
        if let ext = selectedExternalSubtitle {
            return "ext|\(ext.syncPersistenceKey)"
        }
        if selectedSubtitleTrackId >= 0 {
            let track = availableSubtitleTracks.first(where: { $0.id == selectedSubtitleTrackId })
            let trackName = track?.name.lowercased() ?? "track"
            let lang = track?.language?.lowercased() ?? ""
            return "emb|\(selectedSubtitleTrackId)|\(lang)|\(trackName)"
        }
        return nil
    }

    @MainActor
    func hasSavedOffsetForCurrentSubtitle() -> Bool {
        guard let subKey = currentSyncSubtitleKey else { return false }
        return SubtitleSyncOffsetStore.load(fileKey: currentSyncFileKey, subtitleKey: subKey) != nil
    }

    @MainActor
    func performAutoSyncIfNeeded() async {
        guard subtitleSyncSettings.autoSyncEnabled,
              !isSyncingSubtitles,
              !hasSavedOffsetForCurrentSubtitle() else {
            return
        }
        await performSyncNow(isAutomatic: true)
    }

    @MainActor
    func performSyncNow(isAutomatic: Bool = false) async {
        // Cancel any in-flight sync run so manual "Sync Now" always restarts cleanly.
        syncTask?.cancel()
        syncTask = nil
        stopTier2AudioTap?()

        activeSyncRunID &+= 1
        let runID = activeSyncRunID

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.runSyncPipeline(runID: runID, isAutomatic: isAutomatic)
        }
        syncTask = task
        await task.value
    }

    @MainActor
    private func showSyncToast(
        message: String,
        isBusy: Bool,
        isError: Bool,
        autoDismissSeconds: TimeInterval?
    ) {
        toastDismissTask?.cancel()
        toastDismissTask = nil
        syncToastState.message = message
        syncToastState.isBusy = isBusy
        syncToastState.isError = isError

        guard let delay = autoDismissSeconds else { return }
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((delay * 1_000_000_000).rounded()))
            guard !Task.isCancelled, let self else { return }
            self.syncToastState.reset()
        }
    }

    @MainActor
    private func applyResolvedSyncOffset(_ offset: Double, sourceLabel: String) {
        subtitleSyncSettings.manualOffset = offset
        let formatted = SubtitleSyncEngine.formatOffset(offset)
        syncStatusKind = .succeeded
        syncStatusMessage = "Synced (\(formatted)) · \(sourceLabel)"
        showSyncToast(
            message: "Auto-synced (\(formatted))",
            isBusy: false,
            isError: false,
            autoDismissSeconds: 3.0
        )
        saveSubtitlePreferences()
        refreshActiveSubtitleAtCurrentTime()
        onSubtitleOffsetApplied?(offset)
    }

    @MainActor
    private func runSyncPipeline(runID: UInt64, isAutomatic: Bool) async {
        let expectedTrackKey = currentSyncSubtitleKey
        let expectedFileKey = currentSyncFileKey

        func isCurrentRunActive() -> Bool {
            !Task.isCancelled
                && self.activeSyncRunID == runID
                && self.currentSyncSubtitleKey == expectedTrackKey
                && self.currentSyncFileKey == expectedFileKey
        }

        isSyncingSubtitles = true
        syncStatusKind = .syncing
        syncStatusMessage = "Analyzing timing offset..."
        showSyncToast(message: "Syncing subtitles...", isBusy: true, isError: false, autoDismissSeconds: nil)

        defer {
            if self.activeSyncRunID == runID {
                self.isSyncingSubtitles = false
                self.stopTier2AudioTap?()
                self.clearTier1SecondaryTrack?()
                if Task.isCancelled && self.syncStatusKind == .syncing {
                    self.syncStatusKind = .idle
                    self.syncStatusMessage = "Sync cancelled."
                }
            }
        }

        #if DEBUG
        if isPreviewMode {
            let simulateUnavailable = ProcessInfo.processInfo.arguments.contains("-previewSyncUnavailable")
            syncStatusMessage = "Matching embedded English subtitle..."
            try? await Task.sleep(for: .milliseconds(1800))
            guard isCurrentRunActive() else { return }
            if simulateUnavailable {
                syncStatusKind = .unavailable
                syncStatusMessage = "No embedded reference available — adjust manually."
                showSyncToast(message: "Auto-sync unavailable — adjust manually", isBusy: false, isError: true, autoDismissSeconds: 3.0)
                return
            }
            // Run real SubtitleSyncEngine cadence alignment on deterministic Skyfall preview timing fixtures (+1.20 s).
            let refDurations: [Double] = [1.4, 2.3, 0.9, 3.1, 1.8, 2.7, 1.1, 2.0, 3.6, 1.5]
            let refGaps: [Double] = [0.6, 2.4, 0.4, 4.2, 1.3, 0.8, 5.5, 1.9, 0.5, 3.3]
            var refIntervals: [SubtitleTimeInterval] = []
            var cursor = 20.0
            for idx in 0..<24 {
                let dur = refDurations[idx % refDurations.count]
                refIntervals.append(SubtitleTimeInterval(startTime: cursor, endTime: cursor + dur))
                cursor += dur + refGaps[(idx * 3 + 1) % refGaps.count]
            }
            let previewTargetCues = refIntervals.enumerated().map { idx, interval in
                AuraSubtitleCue(
                    id: idx + 1,
                    startTime: interval.startTime - 1.20,
                    endTime: interval.endTime - 1.20,
                    text: "Cue \(idx + 1)",
                    processedText: nil,
                    isArabic: true
                )
            }
            if let aligned = SubtitleSyncEngine.calculateAlignmentResult(targetCues: previewTargetCues, referenceIntervals: refIntervals) {
                applyResolvedSyncOffset(aligned.offset, sourceLabel: "Embedded Track")
            } else {
                syncStatusKind = .failed
                syncStatusMessage = "Could not correlate dialogue timing — adjust manually."
            }
            return
        }
        #endif

        // Wait briefly during initial load so AetherEngine finishes probing embedded tracks and opening audio pipeline.
        if !hasPlaybackEverStarted && playbackError == nil {
            syncStatusMessage = "Waiting for stream..."
            for _ in 0..<20 {
                if hasPlaybackEverStarted || playbackError != nil || !isCurrentRunActive() { break }
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }
        guard isCurrentRunActive() else { return }

        var targetCues: [AuraSubtitleCue]
        let targetExternalId = selectedExternalSubtitle?.id
        let targetEmbeddedId: Int? = selectedExternalSubtitle == nil ? (selectedSubtitleTrackId >= 0 ? selectedSubtitleTrackId : nil) : nil

        if !activeCues.isEmpty {
            targetCues = activeCues
        } else if selectedExternalSubtitle == nil && selectedSubtitleTrackId >= 0 {
            let activeEmbedded = availableSubtitleTracks.first(where: { $0.id == selectedSubtitleTrackId })
            if SubtitleLanguageMatcher.isBitmapCodec(activeEmbedded?.codec) {
                syncStatusKind = .unavailable
                syncStatusMessage = "Bitmap subtitles (PGS/VobSub) cannot be auto-aligned."
                showSyncToast(message: "Auto-sync failed — adjust manually", isBusy: false, isError: true, autoDismissSeconds: 3.0)
                return
            }
            if embeddedPlainCuesForSync.count < 6 {
                syncStatusMessage = "Buffering embedded subtitle cues..."
                for _ in 0..<8 {
                    if embeddedPlainCuesForSync.count >= 6 || !isCurrentRunActive() { break }
                    try? await Task.sleep(nanoseconds: 400_000_000)
                }
            }
            guard isCurrentRunActive() else { return }
            guard embeddedPlainCuesForSync.count >= 6 else {
                syncStatusKind = .unavailable
                syncStatusMessage = "Waiting for embedded dialogue cues to buffer..."
                showSyncToast(message: "Auto-sync failed — adjust manually", isBusy: false, isError: true, autoDismissSeconds: 3.0)
                return
            }
            targetCues = embeddedPlainCuesForSync
        } else {
            syncStatusKind = .unavailable
            syncStatusMessage = "Select a subtitle track first."
            showSyncToast(message: "Auto-sync failed — select subtitle", isBusy: false, isError: true, autoDismissSeconds: 3.0)
            return
        }

        // MARK: Tier 1 — True In-File Embedded Reference via Secondary Channel (Text + PGS/VobSub/DVB)
        syncStatusMessage = "Syncing with embedded track..."
        let playbackAnchor = self.currentTime
        var tier1Intervals = await fetchTier1EmbeddedReference?(targetEmbeddedId, playbackAnchor) ?? []

        if tier1Intervals.isEmpty && !referenceEmbeddedCues.isEmpty {
            tier1Intervals = referenceEmbeddedCues.map {
                SubtitleTimeInterval(startTime: $0.startTime, endTime: $0.endTime)
            }
        }
        clearTier1SecondaryTrack?()
        guard isCurrentRunActive() else { return }

        if tier1Intervals.count >= 6 {
            syncStatusMessage = "Aligning timing..."
            let cuesSnapshot = targetCues
            let intervalsSnapshot = tier1Intervals
            let anchor = self.currentTime
            let tier1Result = await AuraBackgroundWork.runNonThrowing(priority: .userInitiated) {
                SubtitleSyncEngine.calculateAlignmentResult(
                    targetCues: cuesSnapshot,
                    referenceIntervals: intervalsSnapshot,
                    anchorPlaybackTime: anchor
                )
            }
            guard isCurrentRunActive() else { return }

            if let tier1Result {
                applyResolvedSyncOffset(tier1Result.offset, sourceLabel: "Embedded Track")
                return
            }
        }

        // MARK: Tier 2 — Live Dialogue Audio VAD via AetherEngine.installAudioTap(channels: .dialogue)
        if canRunTier2AudioTap?() == true, let runTier2 = runTier2AudioDialogueSync {
            syncStatusMessage = "Listening to dialogue..."
            showSyncToast(message: "Listening to dialogue...", isBusy: true, isError: false, autoDismissSeconds: nil)

            let tier2Result = await runTier2(targetCues)
            stopTier2AudioTap?()
            guard isCurrentRunActive() else { return }

            if let tier2Result {
                applyResolvedSyncOffset(tier2Result.offset, sourceLabel: "Dialogue Audio")
                return
            }
        }

        // MARK: Tier 3 — Last-Resort Online External English (.srt / .vtt) Fetch
        syncStatusMessage = "Fetching English reference..."
        showSyncToast(message: "Syncing subtitles...", isBusy: true, isError: false, autoDismissSeconds: nil)

        if imdbId.isEmpty && tmdbId > 0 {
            let resolvedId = await AuraBackgroundWork.runNonThrowing(priority: .userInitiated) { [mediaType = self.mediaType, tmdbId = self.tmdbId] () -> String? in
                if mediaType == "series" {
                    return (try? await TMDBService.shared.fetchSeriesExternalIds(id: tmdbId))?.imdbId
                } else {
                    return (try? await TMDBService.shared.fetchMovieExternalIds(id: tmdbId))?.imdbId
                }
            }
            guard isCurrentRunActive() else { return }
            if let resolvedId, !resolvedId.isEmpty {
                imdbId = resolvedId
            }
        }

        let queryId = !imdbId.isEmpty ? imdbId : (tmdbId > 0 ? "tmdb:\(tmdbId)" : "")
        var candidates: [SubtitleTrackItem] = externalSubtitleTracks.filter { track in
            track.id != targetExternalId
                && SubtitleLanguageMatcher.isEnglish(code: track.languageCode, name: track.language)
                && !SubtitleLanguageMatcher.isBitmapExternalURL(track.downloadURL)
        }

        if !queryId.isEmpty {
            let fetchedEnglish = await SubtitleService.shared.fetchEnglishReferenceTracks(
                imdbId: queryId,
                season: seasonNumber,
                episode: episodeNumber
            )
            guard isCurrentRunActive() else { return }
            var seenKeys = Set(candidates.map(\.syncPersistenceKey))
            for track in fetchedEnglish where track.id != targetExternalId {
                if seenKeys.insert(track.syncPersistenceKey).inserted {
                    candidates.append(track)
                }
            }
        }

        candidates.sort {
            SubtitleLanguageMatcher.textSubtitlePriorityScore(url: $0.downloadURL, hearingImpaired: $0.hearingImpaired, source: $0.source)
            > SubtitleLanguageMatcher.textSubtitlePriorityScore(url: $1.downloadURL, hearingImpaired: $1.hearingImpaired, source: $1.source)
        }

        var externalRefCues: [AuraSubtitleCue] = []
        for candidate in candidates.prefix(5) {
            guard isCurrentRunActive() else { return }
            if let cues = try? await SubtitleService.shared.loadAndParseCues(for: candidate),
               cues.count >= 10 {
                externalRefCues = cues
                break
            }
        }
        guard isCurrentRunActive() else { return }

        guard externalRefCues.count >= 6 else {
            syncStatusKind = .unavailable
            syncStatusMessage = isAutomatic
                ? "Auto-sync unavailable — adjust manually."
                : ((imdbId.isEmpty && tmdbId == 0)
                    ? "No embedded or IMDb reference found — adjust manually."
                    : "No reference track or dialogue match found — adjust manually.")
            showSyncToast(message: "Auto-sync failed — adjust manually", isBusy: false, isError: true, autoDismissSeconds: 3.0)
            return
        }

        syncStatusMessage = "Aligning timing..."
        let cuesSnapshot = targetCues
        let refSnapshot = externalRefCues
        let extAnchor = self.currentTime
        let tier3Result = await AuraBackgroundWork.runNonThrowing(priority: .userInitiated) {
            SubtitleSyncEngine.calculateAlignmentResult(
                targetCues: cuesSnapshot,
                referenceCues: refSnapshot,
                anchorPlaybackTime: extAnchor
            )
        }
        guard isCurrentRunActive() else { return }

        guard let tier3Result else {
            syncStatusKind = .failed
            syncStatusMessage = "Could not correlate dialogue timing — adjust manually."
            showSyncToast(message: "Auto-sync failed — adjust manually", isBusy: false, isError: true, autoDismissSeconds: 3.0)
            return
        }

        applyResolvedSyncOffset(tier3Result.offset, sourceLabel: "English Reference")
    }

    func loadSubtitleSettingsFromPreferences(context: ModelContext) {
        self.saveContext = context
        guard !isPreviewMode else {
            if !isEnginePreferenceResolved { isEnginePreferenceResolved = true }
            return
        }
        let descriptor = FetchDescriptor<AppSettings>()
        if let settings = try? context.fetch(descriptor).first {
            subtitleStyle.fontSize = settings.subtitleFontSize
            subtitleStyle.fontWeight = settings.subtitleFontWeight
            subtitleStyle.fontName = settings.subtitleFontName
            subtitleStyle.textColor = settings.subtitleTextColor
            subtitleStyle.textOpacity = settings.subtitleTextOpacity
            subtitleStyle.backgroundOpacity = settings.subtitleBackgroundOpacity
            subtitleStyle.bottomOffset = settings.subtitleBottomOffset
            subtitleStyle.edgeStyle = SubtitleEdgeStyle.loadPersisted()

            subtitleSyncSettings.fixRTL = settings.fixArabicRTL
            subtitleSyncSettings.fixReversedPunctuation = settings.fixReversedPunctuation
            subtitleSyncSettings.autoSyncEnabled = settings.autoSyncSubtitles

            preferredSubtitleLanguage = {
                if mediaType == "series",
                   let seriesSub = activeSeriesPlaybackPreference?.subtitleLanguage,
                   !seriesSub.isEmpty,
                   seriesSub.lowercased() != "off" {
                    return seriesSub
                }
                return settings.subtitleLanguage.isEmpty ? "ar" : settings.subtitleLanguage
            }()
            subtitleAutoMode = settings.subtitleAutoMode
            preferredQuality = settings.preferredQuality
            let savedSeriesAudio = mediaType == "series" ? activeSeriesPlaybackPreference?.audioLanguage : nil
            if mediaType != "series" || (preferredAudioTrackNameHint == nil && (savedSeriesAudio?.isEmpty ?? true)) {
                preferredAudioLanguage = SeriesPlaybackPreferencesStore.globalPreferredAudioLanguage ?? settings.preferredLanguage
            }
            skipIntroMode = settings.skipIntroMode
            skipRecapMode = settings.skipRecapMode
            skipCreditsMode = settings.skipCreditsMode
            skipDelaySeconds = settings.skipDelaySeconds
            nextEpisodeBehavior = settings.nextEpisodeBehavior
            playAtOnceEnabled = settings.playAtOnce
            autoPlayBestStream = settings.autoPlayBestStream
            dialogueBoostEnabled = settings.dialogueBoostEnabled
            seekPreviewThumbnailsEnabled = settings.seekPreviewThumbnailsEnabled
            playerEngineName = SettingsViewModel.playerEngineOptions.contains(settings.playerEngineName)
                ? settings.playerEngineName
                : "AetherEngine"
            audioOutputMode = settings.audioOutputMode
            dolbyVisionEnabled = settings.dolbyVisionEnabled
            dolbyVisionP7ToHDR10Fallback = settings.dolbyVisionP7ToHDR10Fallback
            hdrEnabled = settings.hdrEnabled
            matchContentFrameRate = settings.matchContentFrameRate
            losslessMultichannelAudio = settings.losslessMultichannelAudio
            objectAudioEnabled = settings.objectAudioEnabled
            seekCacheEnabled = settings.seekCacheEnabled
            sessionCacheLimitGB = SettingsViewModel.sessionCacheLimitOptions.contains(settings.sessionCacheLimitGB) ? settings.sessionCacheLimitGB : 2
            bufferAheadMode = SettingsViewModel.bufferAheadOptions.contains(settings.bufferAheadMode) ? settings.bufferAheadMode : "Standard"
            audioSyncOffsetMs = max(-2000, min(2000, settings.audioSyncOffsetMs))
            telemetry.stats.activeEngine = playerEngineName
            streamEngineLabel = playerEngineName

            let storedCredentials = AuraKeychainStore.loadCredentials(for: settings)
            SubtitleService.shared.subdlApiKey = storedCredentials.subdlApiKey
            SubtitleService.shared.openSubtitlesApiKey = storedCredentials.openSubtitlesApiKey

            let targetCode = settings.aiTranslationTargetLanguage.isEmpty ? "ar" : settings.aiTranslationTargetLanguage
            let targetName = SettingsViewModel.languageOptions.first(where: { $0.code == targetCode })?.name ?? targetCode.uppercased()
            aiTranslationConfig = SubtitleTranslationConfig(
                enabled: settings.aiTranslationEnabled,
                provider: settings.aiTranslationProvider,
                apiKey: storedCredentials.aiTranslationApiKey,
                targetLanguageCode: targetCode,
                targetLanguageName: targetName,
                customEndpoint: settings.aiTranslationCustomEndpoint,
                modelOverride: settings.aiTranslationModel
            )
        }
        isPreferencesLoaded = true
        if !isEnginePreferenceResolved {
            isEnginePreferenceResolved = true
        }
        updateDiscreteOverlayStates()
        if !didStartSubtitleFetchForCurrentLoad, streamURL != nil {
            didStartSubtitleFetchForCurrentLoad = true
            subtitleFetchTask?.cancel()
            subtitleFetchTask = Task { @MainActor [weak self] in
                await self?.fetchSubtitles()
            }
        }
    }

    @MainActor
    func syncEngineSelectedEmbeddedTrack(_ resolvedId: Int) {
        if selectedSubtitleTrackId != resolvedId {
            selectedSubtitleTrackId = resolvedId
        }
        guard selectedExternalSubtitle == nil else { return }
        if resolvedId < 0 {
            subtitleSyncSettings.manualOffset = 0.0
            syncStatusMessage = nil
        } else if let subKey = currentSyncSubtitleKey,
                  let savedOffset = SubtitleSyncOffsetStore.load(fileKey: currentSyncFileKey, subtitleKey: subKey) {
            subtitleSyncSettings.manualOffset = savedOffset
            syncStatusMessage = "Saved offset (\(SubtitleSyncEngine.formatOffset(savedOffset)))"
        }
    }

    @MainActor
    func saveSubtitlePreferences() {
        if !isPreviewMode, let subKey = currentSyncSubtitleKey {
            SubtitleSyncOffsetStore.save(
                offset: subtitleSyncSettings.manualOffset,
                fileKey: currentSyncFileKey,
                subtitleKey: subKey
            )
        }

        guard let context = saveContext else { return }
        let descriptor = FetchDescriptor<AppSettings>()
        let settings: AppSettings
        if let existing = try? context.fetch(descriptor).first {
            settings = existing
        } else {
            settings = AppSettings()
            context.insert(settings)
        }

        settings.subtitleFontSize = subtitleStyle.fontSize
        settings.subtitleFontWeight = subtitleStyle.fontWeight
        settings.subtitleFontName = subtitleStyle.fontName
        settings.subtitleTextColor = subtitleStyle.textColor
        settings.subtitleTextOpacity = subtitleStyle.textOpacity
        settings.subtitleBackgroundOpacity = subtitleStyle.backgroundOpacity
        settings.subtitleBottomOffset = subtitleStyle.bottomOffset
        subtitleStyle.edgeStyle.persist()

        settings.fixArabicRTL = subtitleSyncSettings.fixRTL
        settings.fixReversedPunctuation = subtitleSyncSettings.fixReversedPunctuation
        settings.autoSyncSubtitles = subtitleSyncSettings.autoSyncEnabled
        settings.dialogueBoostEnabled = dialogueBoostEnabled

        do {
            try context.save()
        } catch {
            Logger(subsystem: "com.auratv.AuraTV", category: "PlayerPersistence")
                .error("Failed to save subtitle preferences: \(error.localizedDescription, privacy: .public)")
        }
    }

    @MainActor
    func saveDialogueBoostPreference() {
        guard let context = saveContext, !isPreviewMode else { return }
        let descriptor = FetchDescriptor<AppSettings>()
        if let existing = try? context.fetch(descriptor).first {
            existing.dialogueBoostEnabled = dialogueBoostEnabled
            do {
                try context.save()
            } catch {
                Logger(subsystem: "com.auratv.AuraTV", category: "PlayerPersistence")
                    .error("Failed to save dialogue boost preference: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: - Progress Saving

    func startPeriodicSave(context: ModelContext) {
        self.saveContext = context
        progressSaveTimer?.invalidate()
        guard !isPreviewMode else { return }
        progressSaveTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.saveProgress()
            }
        }
    }

    func stopPeriodicSave() {
        progressSaveTimer?.invalidate()
        progressSaveTimer = nil
    }

    @MainActor
    func saveProgress() {
        guard !isPreviewMode, let context = saveContext, totalDuration > 0 else { return }

        let tmdbIdVal = tmdbId
        let mediaTypeVal = mediaType
        let descriptor = FetchDescriptor<WatchHistory>(
            predicate: #Predicate<WatchHistory> { item in
                item.tmdbId == tmdbIdVal && item.mediaType == mediaTypeVal
            }
        )

        do {
            let existing = try context.fetch(descriptor)
            let history: WatchHistory

            if let found = existing.first {
                history = found
            } else {
                history = WatchHistory(
                    tmdbId: tmdbId,
                    mediaType: mediaType,
                    title: title,
                    posterPath: posterPath,
                    backdropPath: backdropPath
                )
                context.insert(history)
            }

            let ratio = currentTime / totalDuration
            history.lastWatched = Date()

            if mediaType == "series", ratio >= 0.90 {
                if let seasonNumber, let episodeNumber {
                    EpisodeWatchedStore.markWatched(
                        tmdbId: tmdbId,
                        season: seasonNumber,
                        episode: episodeNumber,
                        watched: true
                    )
                }

                if let nextEpisode {
                    history.seasonNumber = nextEpisode.seasonNumber
                    history.episodeNumber = nextEpisode.episodeNumber
                    history.episodeTitle = nextEpisode.name
                    history.episodeStillPath = nextEpisode.stillPath
                    history.currentTime = 0
                    history.totalDuration = Double((nextEpisode.runtime ?? 45) * 60)
                    history.isCompleted = false
                } else {
                    history.currentTime = currentTime
                    history.totalDuration = totalDuration
                    history.seasonNumber = seasonNumber
                    history.episodeNumber = episodeNumber
                    history.episodeTitle = episodeTitle
                    history.episodeStillPath = episodeStillPath
                    history.isCompleted = true
                }
            } else {
                history.currentTime = currentTime
                history.totalDuration = totalDuration
                history.seasonNumber = seasonNumber
                history.episodeNumber = episodeNumber
                history.episodeTitle = episodeTitle
                history.episodeStillPath = episodeStillPath
                history.isCompleted = ratio >= 0.90
            }

            try context.save()
        } catch {
            Logger(subsystem: "com.auratv.AuraTV", category: "PlayerPersistence")
                .error("Failed to save watch progress: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Double-Press Exit Confirmation

    @MainActor
    func evaluateFullscreenExitRequest(now: TimeInterval = Date().timeIntervalSinceReferenceDate) -> Bool {
        let canExitImmediately = playbackError != nil || isPreviewMode || !hasStartedPlayback || !isPlaying
        let decision = exitConfirmationState.evaluateMenuPress(now: now, canExitImmediately: canExitImmediately)
        switch decision {
        case .confirmExit:
            cancelExitConfirmation()
            return true
        case .armedToast:
            showExitConfirmationToast()
            return false
        }
    }

    @MainActor
    func cancelExitConfirmation() {
        exitConfirmationTimeoutTask?.cancel()
        exitConfirmationTimeoutTask = nil
        exitConfirmationState.disarm()
        if exitConfirmationMessage != nil {
            exitConfirmationMessage = nil
        }
    }

    @MainActor
    private func showExitConfirmationToast() {
        exitConfirmationTimeoutTask?.cancel()
        exitConfirmationMessage = "Press Menu again to exit"
        exitConfirmationTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((ExitConfirmationState.confirmationWindowSeconds * 1_000_000_000).rounded()))
            guard !Task.isCancelled, let self else { return }
            self.exitConfirmationState.disarm()
            self.exitConfirmationMessage = nil
        }
    }

    // MARK: - Cleanup (Full Task Cancellation, Buffer Release & Progress Flush)

    @MainActor
    func cleanup() {
        startupTimeoutTask?.cancel()
        startupTimeoutTask = nil
        stallWatchdogTask?.cancel()
        stallWatchdogTask = nil
        streamResolutionTask?.cancel()
        streamResolutionTask = nil
        cancelExitConfirmation()
        subtitleFetchTask?.cancel()
        subtitleFetchTask = nil
        externalSubtitleLoadTask?.cancel()
        externalSubtitleLoadTask = nil
        prewarmTier1Task?.cancel()
        prewarmTier1Task = nil
        subtitleSelectionGeneration &+= 1
        translationTask?.cancel()
        translationTask = nil
        nextEpisodePrefetchTask?.cancel()
        nextEpisodePrefetchTask = nil
        prefetchedNextEpisode = nil
        postMoviePrefetchTask?.cancel()
        postMoviePrefetchTask = nil
        showPostMovieOverlay = false
        onSelectRecommendedMovie = nil
        seekCommitTask?.cancel()
        seekCommitTask = nil
        onDialogueBoostChanged = nil
        preScrubTargetTime = nil
        syncTask?.cancel()
        syncTask = nil
        toastDismissTask?.cancel()
        toastDismissTask = nil
        activeSyncRunID &+= 1
        isSyncingSubtitles = false
        syncToastState.reset()
        hudHideTimer?.invalidate()
        hudHideTimer = nil
        sleepTimerCountdown?.invalidate()
        sleepTimerCountdown = nil
        stopPeriodicSave()
        saveProgress()
        AuraSystemMediaCoordinator.shared.detach(viewModel: self)
        onASSClockTick = nil
        fetchTier1EmbeddedReference = nil
        clearTier1SecondaryTrack = nil
        runTier2AudioDialogueSync = nil
        canRunTier2AudioTap = nil
        stopTier2AudioTap = nil
        onSubtitleOffsetApplied = nil
        onPlayNextEpisode = nil
        isPlaying = false
        isBuffering = false
        activeCues.removeAll()
        embeddedPlainCuesForSync.removeAll()
        referenceEmbeddedCues.removeAll()
        translatedCueTexts.removeAll()
        inFlightTranslationIds.removeAll()
        subtitleState.reset()
        activeEmbeddedTextCue = nil
        lastEmbeddedRawText = nil
        lastEmbeddedCueId = nil
        lastSubtitleEvalTime = -1
        lastTranslationWindowCheckTime = -10
        externalSubtitleTracks.removeAll()
        availableStreams.removeAll()
        rankedFallbackStreams.removeAll()
        failedStreamIdentifiers.removeAll()
        autoFallbackAttemptsCount = 0
        seasonEpisodes.removeAll()
        availableAudioTracks.removeAll()
        availableSubtitleTracks.removeAll()
        streamURL = nil
        seekThumbnailService.reset()
        mediaChapters.removeAll()
        activeIntroWindow = nil
        activeCreditsWindow = nil
        rawTotalDuration = 0
        rawBufferedTime = 0
        timeline.reset()
    }
}
