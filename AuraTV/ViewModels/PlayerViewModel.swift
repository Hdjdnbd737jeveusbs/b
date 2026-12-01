import Foundation
import SwiftData
import Observation
import CoreGraphics

// MARK: - Aspect Ratio & Live Playback Stats

enum AspectRatioMode: String, CaseIterable {
    case fit = "Fit"
    case fill = "Fill"
    case stretch = "Stretch"
}

struct PlaybackStats: Equatable {
    var videoCodec: String = "—"
    var resolution: String = "—"
    var dynamicRange: String = "SDR"
    var observedFPS: String = "—"
    var droppedFrames: Int = 0
    var audioCodec: String = "—"
    var audioChannels: String = "—"
    var audioBitrate: String = "—"
    var forwardBuffer: String = "—"
    var throughput: String = "—"
    var avSyncGap: String = "—"
    var activeEngine: String = "AetherEngine"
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
    var skipIntroCountdownRemaining: Int? = nil
    var upNextCountdownRemaining: Int = 10

    var displayTime: Double {
        isScrubbing ? scrubPreviewTime : currentTime
    }

    var progress: Double {
        guard totalDuration > 0 else { return 0 }
        return min(max(currentTime / totalDuration, 0), 1)
    }

    var displayProgress: Double {
        guard totalDuration > 0 else { return 0 }
        return min(max(displayTime / totalDuration, 0), 1)
    }

    var bufferedProgress: Double {
        guard totalDuration > 0 else { return 0 }
        return min(max(bufferedTime / totalDuration, 0), 1)
    }

    var currentTimeFormatted: String {
        Self.formatTime(currentTime)
    }

    var displayCurrentTimeFormatted: String {
        Self.formatTime(displayTime)
    }

    var totalTimeFormatted: String {
        Self.formatTime(totalDuration)
    }

    var remainingTimeFormatted: String {
        let remaining = max(totalDuration - currentTime, 0)
        return "-\(Self.formatTime(remaining))"
    }

    var displayRemainingTimeFormatted: String {
        let remaining = max(totalDuration - displayTime, 0)
        return "-\(Self.formatTime(remaining))"
    }

    func update(
        currentTime: Double,
        totalDuration: Double,
        bufferedTime: Double,
        isSeekingActive: Bool,
        seekTargetTime: Double?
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

// MARK: - HUD Focus Identifiers & Drawer Tabs (Shared Between PlayerView & PlayerHUDView)

enum PlayerDrawerTab: String, CaseIterable, Sendable {
    case info = "Info"
    case insight = "InSight"
}

enum HUDFocusTarget: Hashable {
    case timeline
    case drawerInfo
    case drawerInsight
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
    @ObservationIgnored private var rawIsSeekingActive: Bool = false
    @ObservationIgnored private var rawSeekTargetTime: Double?
    @ObservationIgnored private var lastClockPublishTime: CFAbsoluteTime = 0
    @ObservationIgnored private var lastSubtitleEvalTime: Double = -1
    @ObservationIgnored private var lastTranslationWindowCheckTime: Double = -10
    @ObservationIgnored private var lastEmbeddedRawText: String?
    @ObservationIgnored private var lastEmbeddedCueId: Int?
    @ObservationIgnored var onASSClockTick: ((Double) -> Void)?

    // MARK: - Playback State

    var streamURL: URL?
    var isPlaying: Bool = false
    var isBuffering: Bool = true
    var playbackRate: Double = 1.0
    var seekTrigger: Double?
    var hasPlaybackEverStarted: Bool = false
    var isPreviewMode: Bool = false
    var isEnginePreferenceResolved: Bool = false
    var isResolvingStreams: Bool = false
    var resolvingStatusLabel: String? = nil
    var isFadingToBlackForExit: Bool = false
    var playerEngineName: String = "AetherEngine"
    var audioOutputMode: String = "Dolby Digital Plus 5.1"
    var dialogueBoostEnabled: Bool = false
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
    var previewBadges: [String]?
    @ObservationIgnored var rankedFallbackStreams: [StremioStream] = []
    @ObservationIgnored private var failedStreamIdentifiers: Set<String> = []
    @ObservationIgnored private var autoFallbackAttemptsCount: Int = 0
    @ObservationIgnored var playAtOnceEnabled: Bool = false

    var activeTechBadges: [String] {
        if let previewBadges, !previewBadges.isEmpty {
            return previewBadges
        }
        if let badges = selectedStream?.parsedInfo.techBadges, !badges.isEmpty {
            return badges
        }
        return ["4K", "HDR10", "5.1"]
    }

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
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var toastDismissTask: Task<Void, Never>?
    @ObservationIgnored private var activeSyncRunID: UInt64 = 0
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
    var showInsightDrawer: Bool = false
    var activeDrawerTab: PlayerDrawerTab = .info
    var selectedPersonFromInsight: TMDBCastMember? = nil
    var requestedHUDFocusControl: HUDFocusTarget?
    var focusRestoreNonce: UInt = 0
    @ObservationIgnored var lastOpenedModalControl: HUDFocusTarget?
    @ObservationIgnored private var wasPlayingBeforePersonOverlay: Bool = false
    @ObservationIgnored private var castLoadTask: Task<Void, Never>?

    var hasActiveModalOverlay: Bool {
        showAudioPicker || showSubtitlePicker || showOptionsMenu || showInfoPanel || showInsightDrawer || selectedPersonFromInsight != nil || showSubtitleSyncSheet || showSubtitleStyleSheet || showSyncToLineSheet || showStreamPicker || showPostMovieOverlay
    }

    @MainActor
    func refreshSubtitleHUDShift() {
        let shifted = hasStartedPlayback
            && isHUDVisible
            && !showSubtitleSyncSheet
            && !showSubtitleStyleSheet
            && !showSyncToLineSheet
        subtitleState.updateHUDShifted(shifted)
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
            && !showInsightDrawer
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
    @ObservationIgnored private var activeIntroWindow: AuraSkipWindow?
    @ObservationIgnored private var activeCreditsWindow: AuraSkipWindow?

    @MainActor
    func updateMediaChapters(_ chapters: [AuraMediaChapter], duration: Double) {
        if duration.isFinite, duration > 0, duration < Double(Int.max), rawTotalDuration <= 0 {
            rawTotalDuration = duration
        }
        let normalized = PlaybackChapterHelper.normalize(chapters, totalDuration: rawTotalDuration)
        guard normalized != mediaChapters else { return }
        mediaChapters = normalized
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
    var isLoadingCastCredits: Bool = false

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
            seekTargetTime: rawSeekTargetTime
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
        self.resolvingStatusLabel = nil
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
        self.isLoadingCastCredits = false
        self.castLoadTask?.cancel()
        self.castLoadTask = nil
        self.showInsightDrawer = false
        self.selectedPersonFromInsight = nil
        self.wasPlayingBeforePersonOverlay = false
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
        self.streamDynamicRangeLabel = "SDR"
        self.streamResolutionLabel = selectedStream?.parsedInfo.resolution.displayName ?? "—"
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
        self.resolvingStatusLabel = "Selecting best HDR10+ / Remux stream..."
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
                    self.resolvingStatusLabel = nil
                    self.isBuffering = false
                    self.showStreamPicker = true
                } else {
                    self.isResolvingStreams = false
                    self.resolvingStatusLabel = nil
                    self.isBuffering = false
                    self.playbackError = "No playable streams found for this title."
                }
            } catch is CancellationError {
                self.isResolvingStreams = false
            } catch {
                guard !Task.isCancelled else { return }
                self.isResolvingStreams = false
                self.resolvingStatusLabel = nil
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
        self.resolvingStatusLabel = nil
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

    enum PreviewScreenMode {
        case hud
        case subtitlesMenu
        case subtitleSync
        case loading
    }

    /// Configures realistic Skyfall demo playback state for CI previews.
    @MainActor
    func configurePreviewHUD(mode: PreviewScreenMode = .hud) {
        self.isPreviewMode = mode != .loading
        self.title = "Skyfall"
        self.overview = "When Bond's latest assignment goes gravely wrong and agents around the world are exposed, MI6 itself comes under attack."
        self.tmdbId = 37724
        self.mediaType = "movie"
        self.backdropPath = "/wkA622CCN2X0uwpgqYEOnUYEDf5.jpg"
        self.rawCurrentTime = 2348
        self.rawTotalDuration = 8589
        self.syncClockSnapshot(force: true)
        self.isBuffering = mode == .loading
        self.isPlaying = mode != .loading
        self.isHUDVisible = mode != .loading
        self.previewBadges = ["4K", "Dolby Vision", "5.1"]
        self.availableStreams = [
            StremioStream(
                name: "Torrentio | RD+",
                title: "Skyfall.2012.2160p.UHD.BluRay.REMUX.DV.HDR10.TrueHD.Atmos.7.1",
                description: "4K DV HDR10 42.6 GB",
                url: "https://example.com/skyfall-4k.mkv"
            )
        ]
        self.selectedStream = availableStreams.first
        self.availableAudioTracks = [
            MediaTrack(id: 1, name: "English · Dolby TrueHD Atmos 7.1", language: "en", isDefault: true),
            MediaTrack(id: 2, name: "English · AC3 5.1", language: "en", isDefault: false)
        ]
        self.selectedAudioTrackId = 1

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
            MediaTrack(id: 101, name: "PGS · ENG (pgssub)", language: "English", isDefault: false),
            MediaTrack(id: 102, name: "PGS · SDH", language: "English", isDefault: false),
            MediaTrack(id: 103, name: "PGS · ARA (pgssub)", language: "Arabic", isDefault: false),
            MediaTrack(id: 104, name: "PGS", language: "English", isDefault: false),
            MediaTrack(id: 105, name: "PGS ", language: "English", isDefault: false)
        ]
        self.subtitleStyle.backgroundOpacity = 0.0
        self.subtitleSyncSettings = SubtitleSyncSettings(
            manualOffset: 0.0,
            autoSyncEnabled: false,
            fixRTL: false,
            fixReversedPunctuation: false
        )
        self.syncStatusMessage = "Matches the video's English subtitle: offset, frame rate and cuts"
        self.subtitleState.updateCue(AuraSubtitleCue(
            id: 1,
            startTime: 2340,
            endTime: 2358,
            text: "يا (007) أنا ضابط الإعاشة\nالجديد المكلف بكَ",
            processedText: nil,
            isArabic: true
        ))
        self.refreshSubtitleHUDShift()
        self.showSubtitlePicker = (mode == .subtitlesMenu)
        self.showSubtitleSyncSheet = (mode == .subtitleSync)
    }

    // MARK: - Playback Controls

    @MainActor
    func play() {
        if !isPlaying {
            isPlaying = true
        }
        resetHUDTimer()
    }

    @MainActor
    func pause() {
        if isPlaying {
            isPlaying = false
        }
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
        let upperBound = rawTotalDuration > 0 ? rawTotalDuration : max(rawCurrentTime, time)
        let target = max(0, min(time, upperBound))
        rawSeekTargetTime = target
        rawIsSeekingActive = true
        rawCurrentTime = target
        ignoreClockUpdatesUntil = Date().addingTimeInterval(0.85)
        syncClockSnapshot(force: true)
        updateDiscreteOverlayStates()
        onASSClockTick?(target)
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
        timeline.seekTargetTime = clamped
        rawSeekTargetTime = clamped
    }

    @MainActor
    func commitScrubSeek() {
        guard timeline.isScrubbing else { return }
        let target = timeline.scrubPreviewTime
        preScrubTargetTime = nil
        timeline.isScrubbing = false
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
        timeline.isScrubbing = false
        timeline.scrubPreviewTime = restore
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
        syncStatusMessage = abs(updated) < 0.005
            ? "Original timing (0.00s)"
            : "Offset \(SubtitleSyncEngine.formatOffset(updated))"
        refreshActiveSubtitleAtCurrentTime()
        onSubtitleOffsetApplied?(updated)
        saveSubtitlePreferences()
    }

    @MainActor
    func resetManualSubtitleOffset() {
        subtitleSyncSettings.manualOffset = SubtitleSyncEngine.resetOffset()
        syncStatusMessage = "Offset reset (0.00s)"
        refreshActiveSubtitleAtCurrentTime()
        onSubtitleOffsetApplied?(0.0)
        saveSubtitlePreferences()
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
        activeSyncRunID &+= 1
        isSyncingSubtitles = false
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
        activeIntroWindow = nil
        activeCreditsWindow = nil
        streamURL = url
        isBuffering = true
        showStreamPicker = false
        syncClockSnapshot(force: true)
        refreshSubtitleHUDShift()
    }

    @MainActor
    func refreshStreamsForManualPicker() {
        guard availableStreams.isEmpty, tmdbId > 0, !isResolvingStreams else { return }
        let targetId = tmdbId
        let type = mediaType
        let targetSeason = seasonNumber ?? 1
        let targetEpisode = episodeNumber ?? 1
        let quality = preferredQuality

        isResolvingStreams = true
        streamResolutionTask?.cancel()
        streamResolutionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isResolvingStreams = false }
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
            resolvingStatusLabel = nil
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
            resolvingStatusLabel = "Loading S\(nextEp.seasonNumber) · E\(nextEp.episodeNumber)..."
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
            let movies = await Task.detached(priority: .utility) {
                (try? await TMDBService.shared.fetchSimilarMovies(id: targetMovieId)) ?? []
            }.value
            guard !Task.isCancelled, self.tmdbId == targetMovieId else { return }
            let topFive = Array(movies.prefix(5))
            self.postMovieRecommendations = topFive
            self.isLoadingPostMovieRecommendations = false
            self.postMoviePrefetchTask = nil
            let previewURLs = topFive.compactMap {
                TMDBService.shared.imageURL(path: $0.backdropPath ?? $0.posterPath, size: "w780")
            }
            AuraImageCache.shared.prefetch(urls: previewURLs, targetSize: CGSize(width: 360, height: 202))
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
                syncStatusMessage = nil
                if !isPreviewMode {
                    subtitleState.updateCue(nil)
                }
            }
        } else if selectedExternalSubtitle == nil && didChangeTrack {
            let savedOffset = currentSyncSubtitleKey.flatMap {
                SubtitleSyncOffsetStore.load(fileKey: currentSyncFileKey, subtitleKey: $0)
            }
            if let savedOffset {
                subtitleSyncSettings.manualOffset = savedOffset
                syncStatusMessage = "Saved offset (\(SubtitleSyncEngine.formatOffset(savedOffset)))"
            } else {
                subtitleSyncSettings.manualOffset = 0.0
                syncStatusMessage = nil
            }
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
                subtitleState.updateCue(translated)
                return
            }

            lastEmbeddedRawText = text
            lastEmbeddedCueId = resolvedId
            let cleanText = ArabicSubtitleSanitizer.sanitize(
                text,
                isArabicHint: SubtitleLanguageMatcher.isArabic(code: languageCode, name: nil)
            )
            guard !cleanText.isEmpty else {
                activeEmbeddedTextCue = nil
                if activeCues.isEmpty && !isPreviewMode {
                    subtitleState.updateCue(nil)
                }
                return
            }
            let isArabic = ArabicSubtitleSanitizer.containsArabic(cleanText)
            let cue = AuraSubtitleCue(
                id: resolvedId,
                startTime: currentTime,
                endTime: currentTime + 1.0,
                text: cleanText,
                processedText: nil,
                isArabic: isArabic
            )
            activeEmbeddedTextCue = cue
            subtitleState.updateCue(applyTranslationIfAvailable(to: cue))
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
    func hideHUD() {
        guard !hasActiveModalOverlay && !isPreviewMode else { return }
        pauseHUDTimer()
        if isHUDVisible {
            isHUDVisible = false
        }
        if showAudioPicker { showAudioPicker = false }
        if showSubtitlePicker { showSubtitlePicker = false }
        if showOptionsMenu { showOptionsMenu = false }
        if showInfoPanel { showInfoPanel = false }
        if showInsightDrawer { showInsightDrawer = false }
        refreshSubtitleHUDShift()
    }

    // MARK: - Apple TV+ Info & InSight Drawer Actions

    @MainActor
    func openPlayerDrawer(tab: PlayerDrawerTab) {
        pauseHUDTimer()
        showAudioPicker = false
        showSubtitlePicker = false
        showOptionsMenu = false
        showInfoPanel = false
        activeDrawerTab = tab
        showInsightDrawer = true
        ensureCastAndMetadataLoaded()
        refreshSubtitleHUDShift()
    }

    @MainActor
    func dismissPlayerDrawer() {
        showInsightDrawer = false
        isHUDVisible = true
        requestedHUDFocusControl = .timeline
        focusRestoreNonce &+= 1
        resetHUDTimer()
        syncClockSnapshot(force: true)
        refreshSubtitleHUDShift()
    }

    @MainActor
    func ensureCastAndMetadataLoaded() {
        guard tmdbId > 0, !isLoadingCastCredits else { return }
        guard cast.isEmpty || releaseYear == nil || runtimeMinutes == nil || genresSummary == nil else {
            return
        }
        let targetId = tmdbId
        let type = mediaType
        isLoadingCastCredits = true
        castLoadTask?.cancel()
        castLoadTask = Task { @MainActor [weak self] in
            do {
                if type == "series" {
                    let detail = try await Task.detached(priority: .userInitiated) {
                        try await TMDBService.shared.fetchSeriesDetails(id: targetId)
                    }.value
                    guard let self, !Task.isCancelled, self.tmdbId == targetId else { return }
                    if self.cast.isEmpty {
                        self.cast = Array((detail.credits?.cast ?? []).prefix(20))
                    }
                    if self.releaseYear == nil, let firstAir = detail.firstAirDate, firstAir.count >= 4 {
                        self.releaseYear = String(firstAir.prefix(4))
                    }
                    if self.runtimeMinutes == nil {
                        self.runtimeMinutes = detail.episodeRunTime?.first
                    }
                    if self.genresSummary == nil {
                        let joined = (detail.genres ?? []).prefix(2).map(\.name).joined(separator: ", ")
                        if !joined.isEmpty { self.genresSummary = joined }
                    }
                    if self.overview.isEmpty, let fetchedOverview = detail.overview, !fetchedOverview.isEmpty {
                        self.overview = fetchedOverview
                    }
                } else {
                    let detail = try await Task.detached(priority: .userInitiated) {
                        try await TMDBService.shared.fetchMovieDetails(id: targetId)
                    }.value
                    guard let self, !Task.isCancelled, self.tmdbId == targetId else { return }
                    if self.cast.isEmpty {
                        self.cast = Array((detail.credits?.cast ?? []).prefix(20))
                    }
                    if self.releaseYear == nil, let date = detail.releaseDate, date.count >= 4 {
                        self.releaseYear = String(date.prefix(4))
                    }
                    if self.runtimeMinutes == nil {
                        self.runtimeMinutes = detail.runtime
                    }
                    if self.genresSummary == nil {
                        let joined = (detail.genres ?? []).prefix(2).map(\.name).joined(separator: ", ")
                        if !joined.isEmpty { self.genresSummary = joined }
                    }
                    if self.overview.isEmpty, let fetchedOverview = detail.overview, !fetchedOverview.isEmpty {
                        self.overview = fetchedOverview
                    }
                }
                self.isLoadingCastCredits = false
            } catch {
                await MainActor.run { [weak self] in
                    self?.isLoadingCastCredits = false
                }
            }
        }
    }

    @MainActor
    func openPersonFromInsight(_ member: TMDBCastMember) {
        wasPlayingBeforePersonOverlay = isPlaying
        if isPlaying {
            isPlaying = false
            saveProgress()
        }
        pauseHUDTimer()
        selectedPersonFromInsight = member
    }

    @MainActor
    func dismissPersonFromInsight() {
        selectedPersonFromInsight = nil
        if wasPlayingBeforePersonOverlay && !isPlaying {
            isPlaying = true
        }
        wasPlayingBeforePersonOverlay = false
        pauseHUDTimer()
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
        if isBuffering {
            isBuffering = false
        }
        refreshSubtitleHUDShift()
        syncClockSnapshot(force: true)
        updateDiscreteOverlayStates()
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

        let shouldEvaluateSubtitles = lastSubtitleEvalTime < 0
            || rawIsSeekingActive
            || abs(effectiveTime - lastSubtitleEvalTime) >= 0.08

        if shouldEvaluateSubtitles {
            lastSubtitleEvalTime = effectiveTime

            if !activeCues.isEmpty {
                let offset = subtitleSyncSettings.manualOffset
                let resolvedCue: AuraSubtitleCue? = findActiveCue(in: activeCues, at: effectiveTime, offset: offset)
                    .flatMap { externalASSContent == nil ? applyTranslationIfAvailable(to: $0) : nil }
                subtitleState.updateCue(resolvedCue)
                scheduleUpcomingTranslationIfNeeded(at: effectiveTime)
            } else if let embeddedCue = activeEmbeddedTextCue {
                let resolvedCue = isActiveEmbeddedASS ? nil : applyTranslationIfAvailable(to: embeddedCue)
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
                let streams = await Task.detached(priority: .utility) {
                    await AIOStreamsService.shared.prefetchStreamsForEpisode(
                        tmdbId: showId,
                        season: targetSeason,
                        episode: targetEpisode,
                        preferredQuality: quality,
                        preferredProvider: provider
                    )
                }.value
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
        activeSyncRunID &+= 1
        isSyncingSubtitles = false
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
            if !isPreviewMode && activeEmbeddedTextCue == nil {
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

        do {
            let loaded = try await SubtitleService.shared.loadSubtitleTrack(for: track)
            guard selectedExternalSubtitle?.id == track.id else { return }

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
                    Task { @MainActor [weak self] in
                        _ = await prewarm(nil, anchor)
                        guard let self, !self.isSyncingSubtitles, !self.subtitleSyncSettings.autoSyncEnabled else { return }
                        self.clearTier1SecondaryTrack?()
                    }
                }
            }
        } catch {
            self.activeCues = []
            self.externalASSContent = nil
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
        func isCurrentRunActive() -> Bool {
            !Task.isCancelled && self.activeSyncRunID == runID
        }

        isSyncingSubtitles = true
        syncStatusMessage = "Analyzing timing offset..."
        showSyncToast(message: "Syncing subtitles...", isBusy: true, isError: false, autoDismissSeconds: nil)

        defer {
            if self.activeSyncRunID == runID {
                self.isSyncingSubtitles = false
                self.stopTier2AudioTap?()
                self.clearTier1SecondaryTrack?()
                if self.syncTask != nil && Task.isCancelled {
                    self.syncStatusMessage = "Sync cancelled."
                }
            }
        }

        if isPreviewMode {
            applyResolvedSyncOffset(subtitleSyncSettings.manualOffset, sourceLabel: "Preview")
            return
        }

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
                syncStatusMessage = "Waiting for embedded dialogue cues to buffer..."
                showSyncToast(message: "Auto-sync failed — adjust manually", isBusy: false, isError: true, autoDismissSeconds: 3.0)
                return
            }
            targetCues = embeddedPlainCuesForSync
        } else {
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
            let tier1Result = await Task.detached(priority: .userInitiated) {
                SubtitleSyncEngine.calculateAlignmentResult(
                    targetCues: cuesSnapshot,
                    referenceIntervals: intervalsSnapshot,
                    anchorPlaybackTime: anchor
                )
            }.value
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
            let resolvedId = await Task.detached(priority: .userInitiated) { [mediaType = self.mediaType, tmdbId = self.tmdbId] () -> String? in
                if mediaType == "series" {
                    return (try? await TMDBService.shared.fetchSeriesExternalIds(id: tmdbId))?.imdbId
                } else {
                    return (try? await TMDBService.shared.fetchMovieExternalIds(id: tmdbId))?.imdbId
                }
            }.value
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
        let tier3Result = await Task.detached(priority: .userInitiated) {
            SubtitleSyncEngine.calculateAlignmentResult(
                targetCues: cuesSnapshot,
                referenceCues: refSnapshot,
                anchorPlaybackTime: extAnchor
            )
        }.value
        guard isCurrentRunActive() else { return }

        guard let tier3Result else {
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

            SubtitleService.shared.subdlApiKey = settings.subdlApiKey
            SubtitleService.shared.openSubtitlesApiKey = settings.openSubtitlesApiKey

            let targetCode = settings.aiTranslationTargetLanguage.isEmpty ? "ar" : settings.aiTranslationTargetLanguage
            let targetName = SettingsViewModel.languageOptions.first(where: { $0.code == targetCode })?.name ?? targetCode.uppercased()
            aiTranslationConfig = SubtitleTranslationConfig(
                enabled: settings.aiTranslationEnabled,
                provider: settings.aiTranslationProvider,
                apiKey: settings.aiTranslationApiKey,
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

        settings.fixArabicRTL = subtitleSyncSettings.fixRTL
        settings.fixReversedPunctuation = subtitleSyncSettings.fixReversedPunctuation
        settings.autoSyncSubtitles = subtitleSyncSettings.autoSyncEnabled
        settings.dialogueBoostEnabled = dialogueBoostEnabled

        try? context.save()
    }

    @MainActor
    func saveDialogueBoostPreference() {
        guard let context = saveContext, !isPreviewMode else { return }
        let descriptor = FetchDescriptor<AppSettings>()
        if let existing = try? context.fetch(descriptor).first {
            existing.dialogueBoostEnabled = dialogueBoostEnabled
            try? context.save()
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
            // Silent fail for periodic saves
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
        translationTask?.cancel()
        translationTask = nil
        nextEpisodePrefetchTask?.cancel()
        nextEpisodePrefetchTask = nil
        prefetchedNextEpisode = nil
        castLoadTask?.cancel()
        castLoadTask = nil
        showInsightDrawer = false
        selectedPersonFromInsight = nil
        wasPlayingBeforePersonOverlay = false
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
        mediaChapters.removeAll()
        activeIntroWindow = nil
        activeCreditsWindow = nil
        rawTotalDuration = 0
        rawBufferedTime = 0
        timeline.reset()
    }
}
