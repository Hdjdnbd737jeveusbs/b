import Foundation
import AVFoundation
import AVKit
import CoreMedia
import MediaPlayer
import Observation
import UIKit

// MARK: - Pure Testable Now Playing & Display Criteria Helpers

struct AuraNowPlayingSnapshot: Equatable, Sendable {
    let title: String
    let mediaType: String
    let seasonNumber: Int?
    let episodeNumber: Int?
    let episodeTitle: String?
    let duration: Double
    let elapsedTime: Double
    let playbackRate: Double
    let isPlaying: Bool
}

enum NowPlayingMetadataBuilder {
    static func formattedSubtitle(
        mediaType: String,
        seasonNumber: Int?,
        episodeNumber: Int?,
        episodeTitle: String?
    ) -> String? {
        let trimmedEp = episodeTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        if mediaType == "series", seasonNumber != nil || episodeNumber != nil {
            let s = max(0, seasonNumber ?? 1)
            let e = max(0, episodeNumber ?? 1)
            if let trimmedEp, !trimmedEp.isEmpty {
                return "S\(s) • E\(e) · \(trimmedEp)"
            }
            return "S\(s) • E\(e)"
        }
        if let trimmedEp, !trimmedEp.isEmpty {
            return trimmedEp
        }
        return nil
    }

    static func effectivePlaybackRate(isPlaying: Bool, playbackRate: Double) -> Double {
        guard isPlaying else { return 0.0 }
        guard playbackRate.isFinite, playbackRate > 0 else { return 1.0 }
        return playbackRate
    }

    static func buildInfoDictionary(from snapshot: AuraNowPlayingSnapshot) -> [String: Any] {
        let trimmedTitle = snapshot.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = trimmedTitle.isEmpty ? "AuraTV" : trimmedTitle

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: resolvedTitle,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
            MPNowPlayingInfoPropertyPlaybackRate: effectivePlaybackRate(
                isPlaying: snapshot.isPlaying,
                playbackRate: snapshot.playbackRate
            ),
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: snapshot.elapsedTime.isFinite ? max(0, snapshot.elapsedTime) : 0.0
        ]

        if let subtitle = formattedSubtitle(
            mediaType: snapshot.mediaType,
            seasonNumber: snapshot.seasonNumber,
            episodeNumber: snapshot.episodeNumber,
            episodeTitle: snapshot.episodeTitle
        ) {
            info[MPMediaItemPropertyArtist] = subtitle
        }

        if snapshot.duration.isFinite, snapshot.duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = snapshot.duration
        }

        return info
    }
}

enum AuraDynamicRangeKind: Equatable, Sendable {
    case sdr
    case hdr10
    case hlg
    case dolbyVision
}

enum AuraDisplayCriteriaMapper {
    static func normalizedCinemaFrameRate(_ fps: Double) -> Float? {
        guard fps.isFinite, fps >= 12.0, fps <= 240.0 else { return nil }
        let standards: [Double] = [23.976, 24.0, 25.0, 29.97, 30.0, 47.952, 48.0, 50.0, 59.94, 60.0]
        if let closest = standards.min(by: { abs(fps - $0) < abs(fps - $1) }),
           abs(fps - closest) < 0.06 {
            return Float(closest)
        }
        return Float(fps)
    }

    static func dynamicRangeKind(
        badge: String?,
        hdrEnabled: Bool,
        dolbyVisionEnabled: Bool
    ) -> AuraDynamicRangeKind {
        let normalized = (badge ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalized.contains("dolby") || normalized == "dv" {
            if dolbyVisionEnabled { return .dolbyVision }
            return hdrEnabled ? .hdr10 : .sdr
        }
        if normalized.contains("hlg") {
            return hdrEnabled ? .hlg : .sdr
        }
        if normalized.contains("hdr") {
            return hdrEnabled ? .hdr10 : .sdr
        }
        return .sdr
    }
}

// MARK: - Audio Session Coordinator (Multichannel, Spatial Audio & Long-Form Routing on tvOS)

@MainActor
enum AuraAudioSessionCoordinator {
    static func configurePlaybackSession() {
        let session = AVAudioSession.sharedInstance()
        let needsCategoryUpdate = session.category != .playback
            || session.mode != .moviePlayback
            || session.routeSharingPolicy != .longFormVideo
        if needsCategoryUpdate {
            try? session.setCategory(
                .playback,
                mode: .moviePlayback,
                policy: .longFormVideo,
                options: []
            )
        }
        try? session.setSupportsMultichannelContent(true)
        try? session.setActive(true)
    }

    /// Configures native `AVPlayer` automatic audio media selection criteria aligned with
    /// the user's preferred language and Spatial/multichannel preferences.
    static func configureAVPlayerMediaSelection(
        player: AVPlayer,
        preferredLanguage: String,
        preferMultichannel: Bool
    ) {
        player.appliesMediaSelectionCriteriaAutomatically = true
        var preferredLanguages = Locale.preferredLanguages
        let trimmed = preferredLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            preferredLanguages.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
            preferredLanguages.insert(trimmed, at: 0)
        }
        let criteria = AVMediaSelectionCriteria(
            preferredLanguages: preferredLanguages,
            preferredMediaCharacteristics: preferMultichannel ? [.audible] : nil
        )
        player.setMediaSelectionCriteria(criteria, forMediaCharacteristic: .audible)
    }
}

// MARK: - Shared Picture-in-Picture Session Manager (Browse AuraTV While Video Minimizes to PiP)

struct AuraRestoredPiPSession: Identifiable {
    let id = UUID()
    let viewModel: PlayerViewModel
    let coordinator: AnyObject
}

@MainActor
@Observable
final class AuraPiPSessionManager {
    static let shared = AuraPiPSessionManager()

    private(set) var isPiPActive: Bool = false
    private(set) var activeViewModel: PlayerViewModel?
    @ObservationIgnored private(set) var surfaceAnchorView: UIView?
    var restoredSession: AuraRestoredPiPSession?

    @ObservationIgnored private var retainedCoordinator: AnyObject?
    @ObservationIgnored private var teardownClosure: (@MainActor () -> Void)?
    @ObservationIgnored private var dismissPlayerClosure: (@MainActor () -> Void)?
    @ObservationIgnored private var isRestoringToFullScreen: Bool = false

    private init() {}

    func beginPiP(
        viewModel: PlayerViewModel,
        coordinator: AnyObject,
        surfaceView: UIView,
        onTeardown: @escaping @MainActor () -> Void,
        onDismissPlayer: @escaping @MainActor () -> Void
    ) {
        if let existingVM = activeViewModel, existingVM !== viewModel {
            stopActivePiP()
        }
        activeViewModel = viewModel
        retainedCoordinator = coordinator
        surfaceAnchorView = surfaceView
        teardownClosure = onTeardown
        dismissPlayerClosure = onDismissPlayer
        isRestoringToFullScreen = false
        viewModel.isSuspendedForPiP = true
        viewModel.isPictureInPictureActive = true
        isPiPActive = true

        // Allow ContentView's 1x1 hidden anchor host to adopt surfaceAnchorView first so window stays valid.
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, self.isPiPActive, !self.isRestoringToFullScreen else { return }
            self.dismissPlayerClosure?()
            self.dismissPlayerClosure = nil
        }
    }

    func requestRestoreFromPiP(completionHandler: @escaping (Bool) -> Void) {
        guard let vm = activeViewModel, let coord = retainedCoordinator else {
            isPiPActive = false
            completionHandler(false)
            return
        }
        isRestoringToFullScreen = true
        isPiPActive = false
        vm.isSuspendedForPiP = false
        vm.isPictureInPictureActive = false
        restoredSession = AuraRestoredPiPSession(viewModel: vm, coordinator: coord)
        completionHandler(true)
    }

    func finishRestoredPresentation() {
        isRestoringToFullScreen = false
        if restoredSession != nil {
            restoredSession = nil
        }
        if !isPiPActive {
            activeViewModel = nil
            retainedCoordinator = nil
            surfaceAnchorView = nil
            teardownClosure = nil
            dismissPlayerClosure = nil
        }
    }

    func handlePiPDidStop() {
        if isRestoringToFullScreen {
            isRestoringToFullScreen = false
            return
        }
        cleanupStoppedPiPSession()
    }

    func handlePiPFailedToStart() {
        activeViewModel?.isSuspendedForPiP = false
        activeViewModel?.isPictureInPictureActive = false
        isPiPActive = false
        isRestoringToFullScreen = false
        activeViewModel = nil
        retainedCoordinator = nil
        surfaceAnchorView = nil
        teardownClosure = nil
        dismissPlayerClosure = nil
    }

    func stopActivePiPIfNeeded(excluding viewModel: PlayerViewModel) {
        guard let activeViewModel, activeViewModel !== viewModel else { return }
        stopActivePiP()
    }

    func stopActivePiP() {
        guard isPiPActive || activeViewModel != nil else { return }
        isRestoringToFullScreen = false
        cleanupStoppedPiPSession()
    }

    private func cleanupStoppedPiPSession() {
        let vm = activeViewModel
        let teardown = teardownClosure
        isPiPActive = false
        activeViewModel = nil
        retainedCoordinator = nil
        surfaceAnchorView = nil
        teardownClosure = nil
        dismissPlayerClosure = nil
        if let vm {
            vm.isSuspendedForPiP = false
            vm.isPictureInPictureActive = false
        }
        teardown?()
        if let vm {
            vm.cleanup()
            AuraSystemMediaCoordinator.shared.detach(viewModel: vm)
            AuraDisplayCriteriaManager.shared.resetDisplayCriteria()
            CacheMaintenanceService.purgePlaybackSessionCache()
        }
    }
}

// MARK: - Display Criteria Manager (Frame Rate & Dynamic Range Handshake for AVPlayer)

@MainActor
final class AuraDisplayCriteriaManager {
    static let shared = AuraDisplayCriteriaManager()

    private var loadTask: Task<Void, Never>?
    private(set) var didApplyCriteria: Bool = false
    private(set) var resetCallCount: Int = 0

    private init() {}

    func applyForAVAsset(_ asset: AVAsset, matchContentFrameRate: Bool) {
        loadTask?.cancel()
        loadTask = nil

        guard matchContentFrameRate else {
            resetDisplayCriteria()
            return
        }

        loadTask = Task { @MainActor [weak self] in
            var resolvedCriteria: AVDisplayCriteria?
            if let assetCriteria = try? await asset.load(.preferredDisplayCriteria) {
                resolvedCriteria = assetCriteria
            }

            if resolvedCriteria == nil,
               !Task.isCancelled,
               let videoTrack = try? await asset.loadTracks(withMediaType: .video).first {
                let nominalRate = try? await videoTrack.load(.nominalFrameRate)
                let formats = try? await videoTrack.load(.formatDescriptions)
                if let rate = nominalRate,
                   let normalized = AuraDisplayCriteriaMapper.normalizedCinemaFrameRate(Double(rate)),
                   let formatDesc = formats?.first {
                    resolvedCriteria = AVDisplayCriteria(refreshRate: normalized, formatDescription: formatDesc)
                }
            }

            guard !Task.isCancelled, let self else { return }
            if let resolvedCriteria, let displayManager = Self.keyWindow()?.avDisplayManager {
                displayManager.preferredDisplayCriteria = resolvedCriteria
                self.didApplyCriteria = true
            }
        }
    }

    func resetDisplayCriteria() {
        resetDisplayCriteria(on: nil)
    }

    /// Unconditionally resets window display criteria on playback teardown (including when AetherEngine owned criteria).
    func resetDisplayCriteria(on explicitWindow: UIWindow?) {
        loadTask?.cancel()
        loadTask = nil
        didApplyCriteria = false
        resetCallCount += 1

        if let explicitWindow {
            explicitWindow.avDisplayManager.preferredDisplayCriteria = nil
        } else {
            let windows = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
            for window in windows {
                window.avDisplayManager.preferredDisplayCriteria = nil
            }
        }
    }

    private static func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
            ?? UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first
    }
}

// MARK: - System Media Integration (MPNowPlayingInfoCenter & MPRemoteCommandCenter)

@MainActor
final class AuraSystemMediaCoordinator {
    static let shared = AuraSystemMediaCoordinator()

    private weak var activeViewModel: PlayerViewModel?
    private var activeSessionID: ObjectIdentifier?
    private var lastPeriodicSyncTime: CFAbsoluteTime = 0
    private var cachedArtworkURLString: String?
    private var cachedArtwork: MPMediaItemArtwork?
    private var artworkLoadTask: Task<Void, Never>?
    private var commandsRegistered: Bool = false
    private var deactivationObserver: NSObjectProtocol?
    private var resumptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var pausedByInterruption: Bool = false
    private(set) var lastPublishedSnapshot: AuraNowPlayingSnapshot?
    private(set) var nowPlayingRefreshCount: Int = 0

    private init() {}

    func attach(viewModel: PlayerViewModel) {
        guard !viewModel.isPreviewMode else { return }
        let id = ObjectIdentifier(viewModel)
        activeViewModel = viewModel
        activeSessionID = id
        lastPeriodicSyncTime = 0
        pausedByInterruption = false

        // Synchronously activate the playback audio session BEFORE binding remote commands or Now Playing info.
        AuraAudioSessionCoordinator.configurePlaybackSession()
        UIApplication.shared.beginReceivingRemoteControlEvents()
        registerRemoteCommandsIfNeeded()
        registerInterruptionObserverIfNeeded()
        registerRouteChangeObserverIfNeeded()
        loadArtworkIfNeeded(for: viewModel)
        refreshNowPlaying(viewModel: viewModel, force: true)
    }

    func refreshNowPlaying(viewModel: PlayerViewModel, force: Bool) {
        guard !viewModel.isPreviewMode,
              activeSessionID == ObjectIdentifier(viewModel) else {
            return
        }

        let now = CFAbsoluteTimeGetCurrent()
        if !force && (now - lastPeriodicSyncTime) < 5.0 {
            return
        }
        lastPeriodicSyncTime = now

        let snapshot = AuraNowPlayingSnapshot(
            title: viewModel.title,
            mediaType: viewModel.mediaType,
            seasonNumber: viewModel.seasonNumber,
            episodeNumber: viewModel.episodeNumber,
            episodeTitle: viewModel.episodeTitle,
            duration: viewModel.totalDuration,
            elapsedTime: viewModel.currentTime,
            playbackRate: viewModel.playbackRate,
            isPlaying: viewModel.isPlaying
        )

        var info = NowPlayingMetadataBuilder.buildInfoDictionary(from: snapshot)
        if let artwork = cachedArtwork {
            info[MPMediaItemPropertyArtwork] = artwork
        }

        lastPublishedSnapshot = snapshot
        nowPlayingRefreshCount += 1

        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = info
        center.playbackState = viewModel.isPlaying ? .playing : .paused
    }

    func detach(viewModel: PlayerViewModel) {
        guard activeSessionID == ObjectIdentifier(viewModel) else { return }
        activeSessionID = nil
        activeViewModel = nil
        pausedByInterruption = false
        lastPublishedSnapshot = nil
        artworkLoadTask?.cancel()
        artworkLoadTask = nil
        cachedArtwork = nil
        cachedArtworkURLString = nil

        let center = MPNowPlayingInfoCenter.default()
        center.nowPlayingInfo = nil
        center.playbackState = .stopped
        setRemoteCommandsEnabled(false)
        UIApplication.shared.endReceivingRemoteControlEvents()
    }

    private func loadArtworkIfNeeded(for viewModel: PlayerViewModel) {
        guard let artworkPath = viewModel.posterPath ?? viewModel.backdropPath,
              let url = TMDBService.shared.imageURL(path: artworkPath, size: "w500") else {
            return
        }
        let urlString = url.absoluteString
        if cachedArtworkURLString == urlString, cachedArtwork != nil {
            return
        }
        cachedArtworkURLString = urlString
        cachedArtwork = nil
        artworkLoadTask?.cancel()

        artworkLoadTask = Task { @MainActor [weak self, weak viewModel] in
            guard let image = await AuraImageCache.shared.loadUIImage(
                for: url,
                targetSize: CGSize(width: 500, height: 750),
                cropToFill: true
            ), !Task.isCancelled else {
                return
            }
            guard let self, let viewModel, self.activeSessionID == ObjectIdentifier(viewModel) else { return }
            self.cachedArtwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            self.refreshNowPlaying(viewModel: viewModel, force: true)
        }
    }

    private func registerRemoteCommandsIfNeeded() {
        setRemoteCommandsEnabled(true)
        guard !commandsRegistered else { return }
        commandsRegistered = true

        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let vm = self?.activeViewModel, !vm.isPreviewMode else { return }
                vm.play()
            }
            return .success
        }

        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let vm = self?.activeViewModel, !vm.isPreviewMode else { return }
                vm.pause()
            }
            return .success
        }

        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let vm = self?.activeViewModel, !vm.isPreviewMode else { return }
                vm.togglePlayPause()
            }
            return .success
        }

        center.skipForwardCommand.preferredIntervals = [10]
        center.skipForwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 10
            Task { @MainActor [weak self] in
                guard let vm = self?.activeViewModel, !vm.isPreviewMode else { return }
                vm.seekForward(seconds: interval)
            }
            return .success
        }

        center.skipBackwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 10
            Task { @MainActor [weak self] in
                guard let vm = self?.activeViewModel, !vm.isPreviewMode else { return }
                vm.seekBackward(seconds: interval)
            }
            return .success
        }

        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let target = positionEvent.positionTime
            Task { @MainActor [weak self] in
                guard let vm = self?.activeViewModel, !vm.isPreviewMode else { return }
                vm.seek(to: target)
            }
            return .success
        }
    }

    private func setRemoteCommandsEnabled(_ enabled: Bool) {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = enabled
        center.pauseCommand.isEnabled = enabled
        center.togglePlayPauseCommand.isEnabled = enabled
        center.skipForwardCommand.isEnabled = enabled
        center.skipBackwardCommand.isEnabled = enabled
        center.changePlaybackPositionCommand.isEnabled = enabled
    }

    private func registerInterruptionObserverIfNeeded() {
        let session = AVAudioSession.sharedInstance()

        if deactivationObserver == nil {
            deactivationObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.didBecomeInactiveNotification,
                object: session,
                queue: .main
            ) { [weak self] notification in
                let context = notification.userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext
                let isSystemDeactivation = (context?.source == .system) || (context?.interruptionContext != nil)
                Task { @MainActor [weak self] in
                    guard let self,
                          isSystemDeactivation,
                          let vm = self.activeViewModel,
                          !vm.isPreviewMode else {
                        return
                    }
                    if vm.isPlaying {
                        self.pausedByInterruption = true
                        vm.pause()
                    }
                }
            }
        }

        if resumptionObserver == nil {
            resumptionObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.resumptionRecommendationNotification,
                object: session,
                queue: .main
            ) { [weak self] notification in
                let context = notification.userInfo?[AVAudioSession.resumptionContextKey] as? AVAudioSession.ResumptionContext
                let shouldResume = (context?.recommendation == .shouldResume)
                Task { @MainActor [weak self] in
                    guard let self,
                          let vm = self.activeViewModel,
                          !vm.isPreviewMode else {
                        return
                    }
                    if self.pausedByInterruption && shouldResume {
                        AuraAudioSessionCoordinator.configurePlaybackSession()
                        self.pausedByInterruption = false
                        vm.play()
                    } else {
                        self.pausedByInterruption = false
                    }
                }
            }
        }
    }

    private func registerRouteChangeObserverIfNeeded() {
        guard routeChangeObserver == nil else { return }
        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self,
                      let vm = self.activeViewModel,
                      !vm.isPreviewMode else {
                    return
                }
                AuraAudioSessionCoordinator.configurePlaybackSession()
                self.refreshNowPlaying(viewModel: vm, force: true)
            }
        }
    }
}
