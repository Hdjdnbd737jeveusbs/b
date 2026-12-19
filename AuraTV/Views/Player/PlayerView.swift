import SwiftUI
import SwiftData
import AVKit
import AVFoundation
import CoreMedia
import Combine
import Observation
#if canImport(AetherEngine)
import AetherEngine
#endif
#if canImport(SwiftAssRenderer)
import SwiftAssRenderer
#endif

// MARK: - Persistent Session Coordinator Holder (@Observable without View Tree Churn)

@MainActor
@Observable
private final class PlayerSessionCoordinators {
    #if canImport(AetherEngine)
    let aetherCoordinator = AetherPlayerCoordinator()
    #endif
    let avCoordinator = AVPlayerCoordinator()
    #if canImport(SwiftAssRenderer)
    let assCoordinator = ASSRenderCoordinator()
    #endif
}

// MARK: - Player View

struct PlayerView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State var viewModel: PlayerViewModel
    @State private var session = PlayerSessionCoordinators()
    @State private var didPerformTeardown: Bool = false
    @State private var entryCurtainOpacity: Double = 1.0
    @State private var pausedByBackground: Bool = false

    // MARK: - Init

    init(viewModel: PlayerViewModel) {
        self._viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()

            if viewModel.isCinematicUpNextActive,
               let nextEp = viewModel.nextEpisode {
                CinematicUpNextBackdropLayer(
                    artworkPath: nextEp.stillPath ?? viewModel.backdropPath
                )
                .transition(.opacity)
            }

            PlayerVideoHostView(
                viewModel: viewModel,
                session: session
            )
            .frame(
                width: viewModel.isCinematicUpNextActive ? 480 : nil,
                height: viewModel.isCinematicUpNextActive ? 270 : nil
            )
            .frame(
                maxWidth: viewModel.isCinematicUpNextActive ? 480 : .infinity,
                maxHeight: viewModel.isCinematicUpNextActive ? 270 : .infinity
            )
            .clipShape(
                RoundedRectangle(
                    cornerRadius: viewModel.isCinematicUpNextActive ? 20 : 0,
                    style: .continuous
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(
                        Color.white.opacity(viewModel.isCinematicUpNextActive ? 0.24 : 0),
                        lineWidth: 1.5
                    )
            )
            .shadow(
                color: viewModel.isCinematicUpNextActive ? .black.opacity(0.65) : .clear,
                radius: 24,
                y: 12
            )
            .padding(.top, viewModel.isCinematicUpNextActive ? 56 : 0)
            .padding(.leading, viewModel.isCinematicUpNextActive ? 72 : 0)
            .animation(AuraFocusStyle.spring, value: viewModel.isCinematicUpNextActive)

            PlayerVideoCommandBridgeView(
                viewModel: viewModel,
                session: session
            )

            if !viewModel.isCinematicUpNextActive {
                #if canImport(SwiftAssRenderer)
                SubtitleLayerHostView(
                    viewModel: viewModel,
                    subtitleState: viewModel.subtitleState,
                    assCoordinator: session.assCoordinator,
                    onRefreshEmbeddedSubtitles: {
                        #if canImport(AetherEngine)
                        session.aetherCoordinator.refreshEmbeddedSubtitleCue()
                        #endif
                    }
                )
                #else
                SubtitleLayerHostView(
                    viewModel: viewModel,
                    subtitleState: viewModel.subtitleState,
                    onRefreshEmbeddedSubtitles: {
                        #if canImport(AetherEngine)
                        session.aetherCoordinator.refreshEmbeddedSubtitleCue()
                        #endif
                    }
                )
                #endif
            }

            PlayerChromeHostView(
                viewModel: viewModel,
                telemetry: viewModel.telemetry,
                session: session,
                performTeardown: { performTeardown() },
                dismiss: { dismiss() }
            )

            // Cinematic fade-to-black curtain for entering and exiting playback
            Color.black
                .ignoresSafeArea()
                .opacity(viewModel.isFadingToBlackForExit ? 1.0 : entryCurtainOpacity)
                .allowsHitTesting(false)
                .animation(.easeInOut(duration: 0.24), value: entryCurtainOpacity)
                .animation(.easeInOut(duration: 0.22), value: viewModel.isFadingToBlackForExit)
        }
        .ignoresSafeArea()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            didPerformTeardown = false
            entryCurtainOpacity = 1.0
            withAnimation(.easeInOut(duration: 0.26)) {
                entryCurtainOpacity = 0.0
            }
            if !viewModel.isPreviewMode {
                AuraAudioSessionCoordinator.configurePlaybackSession()
                AuraSystemMediaCoordinator.shared.attach(viewModel: viewModel)
            }
            viewModel.loadSubtitleSettingsFromPreferences(context: modelContext)
            if viewModel.isResolvingStreams && viewModel.streamURL == nil {
                viewModel.beginBackgroundStreamResolution(context: modelContext)
            }
            viewModel.startPeriodicSave(context: modelContext)
            #if canImport(AetherEngine) && canImport(SwiftAssRenderer)
            session.aetherCoordinator.assCoordinator = session.assCoordinator
            #endif
            #if canImport(SwiftAssRenderer)
            let assRef = session.assCoordinator
            let vmRef = viewModel
            viewModel.onASSClockTick = { [weak assRef, weak vmRef] time in
                guard let assRef, let vmRef, vmRef.externalASSContent != nil else { return }
                assRef.updateExternalTimeOffset(
                    currentTime: time,
                    manualOffset: vmRef.subtitleSyncSettings.manualOffset
                )
            }
            #endif

            let avRef = session.avCoordinator
            #if canImport(AetherEngine)
            let aetherRef = session.aetherCoordinator
            viewModel.onDialogueBoostChanged = { [weak aetherRef, weak avRef] enabled in
                aetherRef?.setDialogueBoostEnabled(enabled)
                avRef?.setDialogueBoostEnabled(enabled)
            }
            let vmSyncRef = viewModel
            #if canImport(SwiftAssRenderer)
            let assSyncRef = session.assCoordinator
            viewModel.onSubtitleOffsetApplied = { [weak aetherRef, weak vmSyncRef, weak assSyncRef] offset in
                guard let vmSyncRef else { return }
                if vmSyncRef.externalASSContent != nil {
                    assSyncRef?.updateExternalTimeOffset(
                        currentTime: vmSyncRef.currentTime,
                        manualOffset: offset
                    )
                }
                aetherRef?.applySubtitleSyncOffset(offset)
            }
            #else
            viewModel.onSubtitleOffsetApplied = { [weak aetherRef] offset in
                aetherRef?.applySubtitleSyncOffset(offset)
            }
            #endif
            viewModel.fetchTier1EmbeddedReference = { [weak aetherRef] excludingTrackId, anchorTime in
                guard let aetherRef else { return [] }
                return await aetherRef.acquireSecondaryReferenceIntervals(
                    excludingTrackId: excludingTrackId,
                    anchorTime: anchorTime
                )
            }
            viewModel.clearTier1SecondaryTrack = { [weak aetherRef] in
                aetherRef?.clearSecondaryReferenceTrack()
            }
            viewModel.canRunTier2AudioTap = { [weak aetherRef, weak vmSyncRef] in
                guard let vmSyncRef, vmSyncRef.playerEngineName == "AetherEngine", let aetherRef else { return false }
                return aetherRef.canAttemptAudioTapSync()
            }
            viewModel.runTier2AudioDialogueSync = { [weak aetherRef] targetCues in
                guard let aetherRef else { return nil }
                return await aetherRef.performAudioTapDialogueSync(targetCues: targetCues)
            }
            viewModel.stopTier2AudioTap = { [weak aetherRef] in
                aetherRef?.removeSyncAudioTap()
            }
            #else
            viewModel.onDialogueBoostChanged = { [weak avRef] enabled in
                avRef?.setDialogueBoostEnabled(enabled)
            }
            #if canImport(SwiftAssRenderer)
            let assSyncRef = session.assCoordinator
            let vmSyncRef = viewModel
            viewModel.onSubtitleOffsetApplied = { [weak assSyncRef, weak vmSyncRef] offset in
                guard let vmSyncRef, vmSyncRef.externalASSContent != nil else { return }
                assSyncRef?.updateExternalTimeOffset(
                    currentTime: vmSyncRef.currentTime,
                    manualOffset: offset
                )
            }
            #endif
            #endif
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard !viewModel.isPreviewMode else { return }
            switch newPhase {
            case .background:
                viewModel.saveProgress()
                if viewModel.isPlaying {
                    pausedByBackground = true
                    viewModel.pause()
                }
            case .active:
                if pausedByBackground {
                    AuraAudioSessionCoordinator.configurePlaybackSession()
                    pausedByBackground = false
                }
            default:
                break
            }
        }
        .onDisappear {
            performTeardown()
        }
    }

    private func performTeardown() {
        guard !didPerformTeardown else { return }
        didPerformTeardown = true
        #if canImport(AetherEngine)
        if !viewModel.isPreviewMode {
            session.aetherCoordinator.stop()
        }
        #endif
        if !viewModel.isPreviewMode {
            session.avCoordinator.stop()
        }
        #if canImport(SwiftAssRenderer)
        session.assCoordinator.clearAll()
        #endif
        viewModel.cleanup()
        AuraSystemMediaCoordinator.shared.detach(viewModel: viewModel)
        AuraDisplayCriteriaManager.shared.resetDisplayCriteria()
        CacheMaintenanceService.purgePlaybackSessionCache()
    }
}

// MARK: - Isolated Persistent Video Host (Immune to Playback Ticks, Subtitles, Stats & Menu Focus)

private struct PlayerVideoHostView: View {
    let viewModel: PlayerViewModel
    let session: PlayerSessionCoordinators

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        if viewModel.isPreviewMode {
            previewBackdropLayer
        } else if viewModel.isEnginePreferenceResolved {
            #if canImport(AetherEngine)
            PersistentAetherOrAVHostView(
                viewModel: viewModel,
                useAetherPreference: viewModel.playerEngineName != "AVPlayer",
                aetherCoordinator: session.aetherCoordinator,
                avCoordinator: session.avCoordinator
            )
            .ignoresSafeArea()
            #else
            PersistentPlayerContainerView(
                viewModel: viewModel,
                useAether: false,
                avCoordinator: session.avCoordinator
            )
            .ignoresSafeArea()
            #endif
        } else {
            Color.black.ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var previewBackdropLayer: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            let previewBackdropURLs = AuraArtworkURLBuilder.candidateURLs(
                paths: [viewModel.backdropPath],
                role: .playerBackdrop
            )
            if let url = previewBackdropURLs.first {
                AuraCachedImage(
                    url: url,
                    role: .playerBackdrop,
                    targetSize: CGSize(width: 1920, height: 1080),
                    fallbackURLs: Array(previewBackdropURLs.dropFirst())
                ) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .ignoresSafeArea()
                } placeholder: {
                    Color.black.ignoresSafeArea()
                }
            }
            Color.black.opacity(0.28).ignoresSafeArea()
        }
    }
}

#if canImport(AetherEngine)
private struct PersistentAetherOrAVHostView: View {
    let viewModel: PlayerViewModel
    let useAetherPreference: Bool
    let aetherCoordinator: AetherPlayerCoordinator
    let avCoordinator: AVPlayerCoordinator

    var body: some View {
        PersistentPlayerContainerView(
            viewModel: viewModel,
            useAether: useAetherPreference && !aetherCoordinator.didFailInitialization,
            aetherCoordinator: aetherCoordinator,
            avCoordinator: avCoordinator
        )
    }
}
#endif

// MARK: - Command Bridge (Invisible Zero-Size View Observing Engine Control Triggers Only)

private struct PlayerVideoCommandBridgeView: View {
    let viewModel: PlayerViewModel
    let session: PlayerSessionCoordinators

    private var useAether: Bool {
        #if canImport(AetherEngine)
        return viewModel.playerEngineName != "AVPlayer" && !session.aetherCoordinator.didFailInitialization
        #else
        return false
        #endif
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                loadActiveEngine()
            }
            .onChange(of: viewModel.isEnginePreferenceResolved) { _, resolved in
                if resolved {
                    loadActiveEngine()
                }
            }
            .onChange(of: viewModel.streamURL) { _, _ in
                loadActiveEngine()
            }
            .onChange(of: viewModel.playerEngineName) { _, _ in
                loadActiveEngine()
            }
            .onChange(of: viewModel.isPlaying) { _, shouldPlay in
                #if canImport(AetherEngine)
                if useAether {
                    session.aetherCoordinator.syncPlayState(shouldPlay: shouldPlay)
                    return
                }
                #endif
                session.avCoordinator.syncPlayState(shouldPlay: shouldPlay, rate: Float(viewModel.playbackRate))
            }
            .onChange(of: viewModel.seekTrigger) { _, targetTime in
                guard let targetTime else { return }
                viewModel.seekTrigger = nil
                #if canImport(AetherEngine)
                if useAether {
                    session.aetherCoordinator.seek(to: targetTime)
                    return
                }
                #endif
                session.avCoordinator.seek(to: targetTime)
            }
            .onChange(of: viewModel.playbackRate) { _, newRate in
                AuraSystemMediaCoordinator.shared.refreshNowPlaying(viewModel: viewModel, force: true)
                #if canImport(AetherEngine)
                if useAether {
                    session.aetherCoordinator.setPlaybackRate(Float(newRate))
                    return
                }
                #endif
                session.avCoordinator.setPlaybackRate(Float(newRate), isPlaying: viewModel.isPlaying)
            }
            .onChange(of: viewModel.aspectRatioMode) { _, mode in
                #if canImport(AetherEngine)
                if useAether {
                    session.aetherCoordinator.setAspectRatio(mode)
                    return
                }
                #endif
                session.avCoordinator.setAspectRatio(mode)
            }
            .onChange(of: viewModel.selectedAudioTrackId) { _, trackId in
                #if canImport(AetherEngine)
                if useAether {
                    session.aetherCoordinator.selectAudioTrack(trackId)
                    return
                }
                #endif
                session.avCoordinator.selectAudioTrack(trackId)
            }
            .onChange(of: viewModel.showInfoPanel) { _, isOpen in
                guard isOpen, !viewModel.isPreviewMode else { return }
                #if canImport(AetherEngine)
                if useAether {
                    session.aetherCoordinator.refreshTelemetrySnapshot()
                    return
                }
                #endif
                session.avCoordinator.refreshTelemetrySnapshot()
            }
            .onChange(of: viewModel.selectedSubtitleTrackId) { _, trackId in
                #if canImport(AetherEngine)
                if useAether {
                    session.aetherCoordinator.selectSubtitleTrack(trackId)
                    return
                }
                #endif
                session.avCoordinator.selectSubtitleTrack(trackId)
            }
            .onChange(of: viewModel.audioSyncOffsetMs) { _, offsetMs in
                #if canImport(AetherEngine)
                if useAether { session.aetherCoordinator.setAudioDelayMs(offsetMs) }
                #endif
            }
    }

    private func loadActiveEngine() {
        guard viewModel.isEnginePreferenceResolved, !viewModel.isPreviewMode else { return }
        if viewModel.isResolvingStreams && viewModel.streamURL == nil {
            viewModel.beginBackgroundStreamResolution()
            return
        }
        guard let url = viewModel.streamURL else { return }
        #if canImport(AetherEngine)
        if useAether {
            session.avCoordinator.stop()
            session.aetherCoordinator.load(url: url, viewModel: viewModel)
            return
        }
        session.aetherCoordinator.stop()
        #endif
        session.avCoordinator.load(url: url, viewModel: viewModel)
    }
}

// MARK: - Isolated Subtitle Layer Host (Subscribes ONLY to SubtitleRenderState & ASS State)

private struct SubtitleLayerHostView: View {
    let viewModel: PlayerViewModel
    @Bindable var subtitleState: SubtitleRenderState
    #if canImport(SwiftAssRenderer)
    let assCoordinator: ASSRenderCoordinator
    #endif
    let onRefreshEmbeddedSubtitles: () -> Void

    private var isASSOverlayActive: Bool {
        #if canImport(SwiftAssRenderer)
        return assCoordinator.isRenderingASS && viewModel.isASSTrackActive
        #else
        return false
        #endif
    }

    var body: some View {
        ZStack(alignment: .center) {
            #if canImport(SwiftAssRenderer)
            if assCoordinator.isRenderingASS, let assRenderer = assCoordinator.renderer, viewModel.isASSTrackActive {
                AssSubtitles(renderer: assRenderer)
                    .allowsHitTesting(false)
                    .ignoresSafeArea()
            }
            #endif

            SubtitleOverlayView(
                currentCue: subtitleState.currentCue,
                bitmapCue: subtitleState.currentBitmap,
                style: viewModel.subtitleStyle,
                fixRTL: viewModel.subtitleSyncSettings.fixRTL,
                fixReversedPunctuation: viewModel.subtitleSyncSettings.fixReversedPunctuation,
                isHUDVisible: subtitleState.isHUDShifted,
                suppressPlainText: isASSOverlayActive
            )
            .equatable()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .onChange(of: viewModel.subtitleSyncSettings) { oldSettings, newSettings in
            viewModel.saveSubtitlePreferences()
            if oldSettings.fixRTL != newSettings.fixRTL || oldSettings.fixReversedPunctuation != newSettings.fixReversedPunctuation {
                viewModel.reprocessDisplayedCueForCurrentSettings()
            }
            if abs(oldSettings.manualOffset - newSettings.manualOffset) >= 0.001 {
                viewModel.refreshActiveSubtitleAtCurrentTime()
                onRefreshEmbeddedSubtitles()
                viewModel.onSubtitleOffsetApplied?(newSettings.manualOffset)
            }
            if oldSettings.autoSyncEnabled && !newSettings.autoSyncEnabled {
                viewModel.cancelActiveSync()
            }
        }
        .onChange(of: viewModel.subtitleStyle) { _, _ in
            viewModel.saveSubtitlePreferences()
        }
        #if canImport(SwiftAssRenderer)
        .onChange(of: viewModel.externalASSContent) { _, newContent in
            if let newContent, let key = viewModel.selectedExternalSubtitle?.id {
                assCoordinator.loadExternalASS(
                    content: newContent,
                    trackKey: key,
                    currentTime: viewModel.currentTime,
                    manualOffset: viewModel.subtitleSyncSettings.manualOffset
                )
            } else {
                assCoordinator.clearExternalASS()
                onRefreshEmbeddedSubtitles()
            }
        }
        #endif
    }
}

// MARK: - Isolated Chrome, HUD & Overlays Host

private struct PlayerChromeHostView: View {
    @Bindable var viewModel: PlayerViewModel
    let telemetry: PlaybackTelemetryState
    let session: PlayerSessionCoordinators
    let performTeardown: () -> Void
    let dismiss: () -> Void

    var body: some View {
        ZStack {
            if (viewModel.isResolvingStreams || (viewModel.isBuffering && !viewModel.hasStartedPlayback)) && viewModel.playbackError == nil {
                LoadingOverlayView(
                    title: viewModel.title,
                    tmdbId: viewModel.tmdbId,
                    mediaType: viewModel.mediaType,
                    logoPath: viewModel.logoPath
                )
                .transition(.opacity)
            }

            // Player HUD stays visible underneath anchored popovers (disabled while modal open so focus never conflicts)
            if viewModel.hasStartedPlayback
                && viewModel.isHUDVisible
                && viewModel.playbackError == nil
                && !viewModel.showSyncToLineSheet {
                PlayerHUDView(viewModel: viewModel)
                    .transition(.opacity)
            } else if !viewModel.hasActiveModalOverlay && viewModel.playbackError == nil {
                PlayerRemoteCatcherView(
                    totalDuration: viewModel.totalDuration,
                    onSelectOrPlayPause: {
                        if viewModel.timeline.isScrubbing {
                            viewModel.commitScrubSeek()
                        } else {
                            viewModel.togglePlayPause()
                            viewModel.showHUD()
                        }
                    },
                    onSeekBackward: {
                        viewModel.seekBackward(seconds: 10)
                    },
                    onSeekForward: {
                        viewModel.seekForward(seconds: 10)
                    },
                    onStepScrub: { direction, elapsed, delta in
                        viewModel.stepAcceleratingScrub(direction: direction, holdElapsed: elapsed, tickDelta: delta)
                    },
                    onApplyPanScrub: { deltaSeconds in
                        viewModel.applyScrubPan(deltaSeconds: deltaSeconds)
                    },
                    onCommitScrub: {
                        viewModel.commitScrubSeek()
                    },
                    onShowHUD: {
                        viewModel.showHUD()
                    },
                    onRevealInfoPanel: {
                        viewModel.showHUD()
                        viewModel.showInfoPanel = true
                        viewModel.showSubtitlePicker = false
                        viewModel.showAudioPicker = false
                        viewModel.showOptionsMenu = false
                        viewModel.lastOpenedModalControl = .info
                    }
                )
                .ignoresSafeArea()
                .auraDirectSiriRemoteBridge(
                    isActive: !viewModel.hasActiveModalOverlay && !viewModel.isHUDVisible && viewModel.playbackError == nil,
                    onPlayPause: {
                        if viewModel.timeline.isScrubbing {
                            viewModel.commitScrubSeek()
                        } else {
                            viewModel.togglePlayPause()
                            viewModel.showHUD()
                        }
                    }
                )
            }

            // Apple TV+ Cinematic PiP "Up Next" Screen OR Standalone Floating Action Pills
            if viewModel.isCinematicUpNextActive,
               let nextEp = viewModel.nextEpisode {
                CinematicUpNextOverlayView(
                    viewModel: viewModel,
                    episode: nextEp
                )
                .focusSection()
                .transition(.opacity)
            } else if viewModel.hasStartedPlayback
                && !viewModel.hasActiveModalOverlay
                && viewModel.playbackError == nil
                && !viewModel.isPreviewMode
                && (viewModel.showSkipIntroPill || viewModel.showSkipCreditsPill || (viewModel.showUpNextOverlay && viewModel.nextEpisode != nil)) {
                FloatingPlayerActionOverlayView(
                    viewModel: viewModel,
                    bottomPadding: viewModel.isHUDVisible ? 220 : 72
                )
                .focusSection()
            }

            if viewModel.showSubtitleSyncSheet {
                SubtitleSyncSheet(
                    settings: viewModel.subtitleSyncSettings,
                    isSyncing: viewModel.isSyncingSubtitles,
                    syncStatusKind: viewModel.syncStatusKind,
                    statusMessage: viewModel.syncStatusMessage,
                    onAdjustOffset: { delta in
                        viewModel.adjustManualSubtitleOffset(by: delta)
                    },
                    onResetOffset: {
                        viewModel.resetManualSubtitleOffset()
                    },
                    onToggleAutoSync: { enabled in
                        viewModel.setAutoSyncEnabled(enabled)
                    },
                    onSyncNow: {
                        Task {
                            await viewModel.performSyncNow()
                        }
                    },
                    onToggleFixRTL: { enabled in
                        viewModel.setFixRTL(enabled)
                    },
                    onToggleFixReversedPunctuation: { enabled in
                        viewModel.setFixReversedPunctuation(enabled)
                    },
                    onDismiss: {
                        dismissSubtitleSyncSheet()
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
            }

            if viewModel.showSubtitleStyleSheet {
                SubtitleStyleSheet(
                    style: $viewModel.subtitleStyle,
                    currentOffsetText: SubtitleSyncEngine.formatOffset(viewModel.subtitleSyncSettings.manualOffset),
                    isASSTrackActive: viewModel.isASSTrackActive,
                    onOpenSync: {
                        viewModel.lastOpenedModalControl = .subtitleStyle
                        viewModel.showSubtitleStyleSheet = false
                        viewModel.showSubtitleSyncSheet = true
                        viewModel.refreshSubtitleHUDShift()
                    },
                    onDismiss: {
                        dismissSubtitleStyleSheet()
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
            }

            if viewModel.showSyncToLineSheet {
                SyncToLineSheet(
                    cues: viewModel.syncableCueCandidates,
                    currentTime: viewModel.currentTime,
                    currentOffset: viewModel.subtitleSyncSettings.manualOffset,
                    fixRTL: viewModel.subtitleSyncSettings.fixRTL,
                    fixReversedPunctuation: viewModel.subtitleSyncSettings.fixReversedPunctuation,
                    onSelectCue: { cue in
                        viewModel.applySyncToCue(cue)
                        restoreFocusAfterModalDismiss(defaultControl: .subtitles)
                    },
                    onDismiss: {
                        dismissSyncToLineSheet()
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
            }

            PlaybackStatsHostView(
                showLiveStatsHUD: viewModel.showLiveStatsHUD && !viewModel.isPreviewMode,
                telemetry: telemetry
            )

            SubtitleSyncToastView(toastState: viewModel.syncToastState)
                .allowsHitTesting(false)

            ExitConfirmationToastView(message: viewModel.exitConfirmationMessage)
                .allowsHitTesting(false)

            if viewModel.showPostMovieOverlay && viewModel.mediaType == "movie" && !viewModel.isPreviewMode && viewModel.playbackError == nil {
                PostMovieRecommendationsOverlay(
                    finishedTitle: viewModel.title,
                    recommendations: viewModel.postMovieRecommendations,
                    isLoading: viewModel.isLoadingPostMovieRecommendations,
                    onSelectMovie: { movie in
                        selectPostMovieRecommendation(movie)
                    },
                    onReplay: {
                        viewModel.replayMovieFromBeginning()
                    },
                    onClose: {
                        fadeToBlackAndExit()
                    }
                )
                .transition(.opacity)
            }

            if viewModel.isBuffering && viewModel.hasStartedPlayback && !viewModel.isPreviewMode && viewModel.playbackError == nil {
                ProgressView()
                    .scaleEffect(1.5)
                    .tint(.white)
            }

            if let errorMessage = viewModel.playbackError, !viewModel.isPreviewMode {
                playbackErrorOverlay(message: errorMessage)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: viewModel.isHUDVisible)
        .fullScreenCover(isPresented: $viewModel.showStreamPicker) {
            let episodeBadge = (viewModel.mediaType == "series" && viewModel.seasonNumber != nil && viewModel.episodeNumber != nil)
                ? "S\(viewModel.seasonNumber!) · E\(viewModel.episodeNumber!)"
                : nil
            let subtitleText: String = {
                if viewModel.mediaType == "series",
                   let s = viewModel.seasonNumber,
                   let e = viewModel.episodeNumber {
                    return "\(viewModel.title) · S\(s):E\(e)"
                }
                return viewModel.title
            }()
            let metadataItems = [viewModel.releaseYear, viewModel.genresSummary].compactMap { value -> String? in
                guard let value, !value.isEmpty else { return nil }
                return value
            }
            StreamPickerSheet(
                title: viewModel.title,
                streams: viewModel.availableStreams,
                selectedStream: viewModel.selectedStream,
                isLoadingMore: viewModel.isResolvingStreams,
                subtitle: subtitleText,
                mediaType: viewModel.mediaType,
                tmdbId: viewModel.tmdbId > 0 ? viewModel.tmdbId : nil,
                backdropPath: viewModel.backdropPath ?? viewModel.episodeStillPath,
                posterPath: viewModel.posterPath,
                logoPath: viewModel.logoPath,
                metadataText: metadataItems.isEmpty ? nil : metadataItems.joined(separator: " · "),
                contextBadgeText: episodeBadge,
                onRetry: {
                    viewModel.refreshStreamsForManualPicker(force: true)
                },
                onSelect: { stream in
                    viewModel.cancelManualStreamRefresh()
                    viewModel.switchStream(stream)
                    restoreFocusAfterModalDismiss(defaultControl: .chapters)
                },
                onDismiss: {
                    viewModel.cancelManualStreamRefresh()
                    viewModel.showStreamPicker = false
                    if viewModel.streamURL == nil && !viewModel.isResolvingStreams {
                        fadeToBlackAndExit()
                    } else {
                        restoreFocusAfterModalDismiss(defaultControl: .chapters)
                    }
                }
            )
            .onAppear {
                if viewModel.availableStreams.isEmpty && !viewModel.isResolvingStreams {
                    viewModel.refreshStreamsForManualPicker()
                }
            }
        }
        .onPlayPauseCommand {
            viewModel.togglePlayPause()
            if !viewModel.hasActiveModalOverlay {
                viewModel.showHUD()
            }
        }
        .onExitCommand {
            handleExit()
        }
    }

    private func playbackErrorOverlay(message: String) -> some View {
        ZStack {
            Color.black.opacity(0.68).ignoresSafeArea()

            VStack(spacing: 22) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 42))
                    .foregroundStyle(.white.opacity(0.92))

                Text("Unable to Play Stream")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Color.auraText)

                Text(message)
                    .font(.system(size: 20))
                    .foregroundStyle(Color.auraSecondaryText)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .frame(maxWidth: 720)

                HStack(spacing: 18) {
                    if viewModel.playerEngineName != "AVPlayer" {
                        PlayerErrorActionButton(title: "Try AVPlayer Fallback", isPrimary: true) {
                            #if canImport(AetherEngine)
                            session.aetherCoordinator.stop()
                            #endif
                            viewModel.playbackError = nil
                            viewModel.isBuffering = true
                            viewModel.playerEngineName = "AVPlayer"
                        }
                    }

                    PlayerErrorActionButton(title: "Close", isPrimary: false) {
                        performTeardown()
                        dismiss()
                    }
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 48)
            .padding(.vertical, 36)
            .background(Color.auraPlayerSurface)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color.auraGlassBorder, lineWidth: 1)
            )
        }
    }

    private func restoreFocusAfterModalDismiss(defaultControl: HUDFocusTarget) {
        viewModel.requestedHUDFocusControl = viewModel.lastOpenedModalControl ?? defaultControl
        viewModel.lastOpenedModalControl = nil
        viewModel.focusRestoreNonce &+= 1
        viewModel.showHUD()
    }

    private func dismissSubtitleSyncSheet() {
        viewModel.saveSubtitlePreferences()
        withAnimation(AuraFocusStyle.overlaySpring) {
            viewModel.showSubtitleSyncSheet = false
        }
        restoreFocusAfterModalDismiss(defaultControl: .subtitles)
    }

    private func dismissSubtitleStyleSheet() {
        viewModel.saveSubtitlePreferences()
        withAnimation(AuraFocusStyle.overlaySpring) {
            viewModel.showSubtitleStyleSheet = false
        }
        restoreFocusAfterModalDismiss(defaultControl: .subtitleStyle)
    }

    private func dismissSyncToLineSheet() {
        withAnimation(AuraFocusStyle.overlaySpring) {
            viewModel.showSyncToLineSheet = false
        }
        restoreFocusAfterModalDismiss(defaultControl: .subtitles)
    }

    private func selectPostMovieRecommendation(_ movie: TMDBMovie) {
        let handler = viewModel.onSelectRecommendedMovie
        viewModel.showPostMovieOverlay = false
        performTeardown()
        dismiss()
        if let handler {
            handler(movie)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                AuraNavigationMemory.shared.pendingContextNavigation = AuraContextNavigationTarget(
                    tmdbId: movie.id,
                    mediaType: "movie",
                    autoPlay: false
                )
            }
        }
    }

    private func fadeToBlackAndExit() {
        viewModel.cancelExitConfirmation()
        viewModel.isFadingToBlackForExit = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 210_000_000)
            performTeardown()
            dismiss()
        }
    }

    private func handleExit() {
        if viewModel.timeline.isScrubbing {
            viewModel.cancelScrubbing()
        } else if viewModel.playbackError != nil {
            fadeToBlackAndExit()
        } else if viewModel.showPostMovieOverlay {
            fadeToBlackAndExit()
        } else if viewModel.showSubtitleSyncSheet {
            dismissSubtitleSyncSheet()
        } else if viewModel.showSubtitleStyleSheet {
            dismissSubtitleStyleSheet()
        } else if viewModel.showSyncToLineSheet {
            dismissSyncToLineSheet()
        } else if viewModel.showStreamPicker {
            viewModel.showStreamPicker = false
            restoreFocusAfterModalDismiss(defaultControl: .chapters)
        } else if viewModel.showAudioPicker {
            withAnimation(AuraFocusStyle.overlaySpring) { viewModel.dismissHUDPopover(defaultControl: .audio) }
        } else if viewModel.showSubtitlePicker {
            withAnimation(AuraFocusStyle.overlaySpring) { viewModel.dismissHUDPopover(defaultControl: .subtitles) }
        } else if viewModel.showOptionsMenu {
            withAnimation(AuraFocusStyle.overlaySpring) { viewModel.dismissHUDPopover(defaultControl: .chapters) }
        } else if viewModel.showInfoPanel {
            withAnimation(AuraFocusStyle.overlaySpring) { viewModel.dismissHUDPopover(defaultControl: .info) }
        } else if viewModel.showUpNextOverlay && !viewModel.isHUDVisible {
            viewModel.dismissUpNext()
        } else if viewModel.isHUDVisible {
            viewModel.hideHUD(allowInPreview: true)
        } else if viewModel.evaluateFullscreenExitRequest() {
            fadeToBlackAndExit()
        }
    }
}

private struct PlaybackStatsHostView: View {
    let showLiveStatsHUD: Bool
    @Bindable var telemetry: PlaybackTelemetryState

    var body: some View {
        if showLiveStatsHUD {
            VStack {
                HStack {
                    Spacer()
                    PlaybackStatsOverlay(stats: telemetry.stats)
                }
                Spacer()
            }
            .padding(.top, 52)
            .padding(.trailing, 70)
        }
    }
}

private struct SubtitleSyncToastView: View {
    @Bindable var toastState: SubtitleSyncToastState

    var body: some View {
        if let message = toastState.message, !message.isEmpty {
            VStack {
                HStack(spacing: 12) {
                    if toastState.isBusy {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(0.9)
                    } else {
                        Image(systemName: toastState.isError ? "exclamationmark.circle" : "checkmark.circle.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                    }

                    Text(message)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 12)
                .background(Color.auraPopoverSurface, in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(Color.white.opacity(0.10), lineWidth: 1)
                )

                Spacer()
            }
            .padding(.top, 44)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }
}

// MARK: - AetherEngine Player Coordinator

#if canImport(AetherEngine)
@MainActor
@Observable
final class AetherPlayerCoordinator {
    private(set) var engine: AetherEngine?
    private(set) var didFailInitialization: Bool = false

    private var cancellables = Set<AnyCancellable>()
    private weak var boundViewModel: PlayerViewModel?
    #if canImport(SwiftAssRenderer)
    weak var assCoordinator: ASSRenderCoordinator?
    #endif
    private var loadTask: Task<Void, Never>?
    private var seekTask: Task<Void, Never>?
    private var currentLoadedURL: URL?
    private var lastCues: [SubtitleCue] = []
    private var currentSourceTime: Double = 0
    private var didNotifyReadyForCurrentLoad: Bool = false
    private var didAutoSelectAudioForCurrentLoad: Bool = false
    private var didAutoSelectEmbeddedSubtitleForCurrentLoad: Bool = false
    private var lastStatsRefreshTime: CFAbsoluteTime = 0
    private var lastEmbeddedSubRefreshTime: CFAbsoluteTime = 0
    private var lastPlainCuesSignature: String?
    private var secondaryReferenceIntervals: [SubtitleTimeInterval] = []
    private var secondaryReferenceSeenBuckets: Set<Int64> = []
    private var activeSecondaryReferenceTrackId: Int? = nil
    private var secondaryPrewarmClearTask: Task<Void, Never>?
    private var embeddedAutoSyncTriggeredTrackIds: Set<Int> = []

    func load(url: URL, viewModel: PlayerViewModel) {
        boundViewModel = viewModel

        if url == currentLoadedURL && engine != nil {
            return
        }

        if currentLoadedURL != nil && currentLoadedURL != url {
            CacheMaintenanceService.purgePlaybackSessionCache()
        }

        guard let engine = ensureEngine() else {
            return
        }

        loadTask?.cancel()
        currentLoadedURL = url
        didNotifyReadyForCurrentLoad = false
        didAutoSelectAudioForCurrentLoad = false
        didAutoSelectEmbeddedSubtitleForCurrentLoad = false
        lastPlainCuesSignature = nil
        lastCues = []
        embeddedAutoSyncTriggeredTrackIds.removeAll()
        resetSecondaryReferenceState(clearEngineSecondary: true)

        let offsetReach = max(90.0, abs(viewModel.subtitleSyncSettings.manualOffset) + 30.0)
        engine.maximumSubtitleDelaySeconds = offsetReach
        engine.maximumSubtitleAdvanceSeconds = offsetReach
        engine.setSoftwareSubtitleDelay(viewModel.subtitleSyncSettings.manualOffset)
        viewModel.playbackError = nil
        viewModel.onBufferingStarted()
        viewModel.beginStartupTimeoutWatch()

        let startPos: Double? = viewModel.resumeFromTime > 0 ? viewModel.resumeFromTime : nil
        if startPos != nil {
            viewModel.resumeFromTime = 0
        }

        let loadSpec = AuraPlaybackLoadSpec.resolve(
            seekCacheEnabled: viewModel.seekCacheEnabled,
            sessionCacheLimitGB: viewModel.sessionCacheLimitGB,
            bufferAheadMode: viewModel.bufferAheadMode,
            matchContentFrameRate: viewModel.matchContentFrameRate,
            hdrEnabled: viewModel.hdrEnabled,
            dolbyVisionEnabled: viewModel.dolbyVisionEnabled,
            dolbyVisionP7ToHDR10Fallback: viewModel.dolbyVisionP7ToHDR10Fallback,
            audioSyncOffsetMs: viewModel.audioSyncOffsetMs,
            dialogueBoostEnabled: viewModel.dialogueBoostEnabled
        )
        let options = loadSpec.makeAetherLoadOptions(
            preserveASSMarkup: true,
            losslessMultichannelAudio: viewModel.losslessMultichannelAudio,
            objectAudioEnabled: viewModel.objectAudioEnabled
        )

        engine.videoGravity = Self.videoGravity(for: viewModel.aspectRatioMode)
        AuraAudioSessionCoordinator.configurePlaybackSession()
        viewModel.telemetry.stats.activeEngine = "AetherEngine"
        if viewModel.streamEngineLabel != "AetherEngine" {
            viewModel.streamEngineLabel = "AetherEngine"
        }

        loadTask = Task { @MainActor [weak self, weak viewModel] in
            guard let self else { return }
            do {
                let probe = try await engine.load(
                    url: url,
                    startPosition: startPos,
                    options: options
                )
                guard !Task.isCancelled else { return }
                if let viewModel {
                    if let probe, !self.didNotifyReadyForCurrentLoad, probe.durationSeconds > 0 {
                        viewModel.updateTotalDuration(probe.durationSeconds)
                    }
                    viewModel.markStartupSeekCompleted()
                    self.finalizeInitialPlaybackNotificationIfStarted(engine: engine, vm: viewModel)
                }
            } catch is CancellationError {
                // Superseded by a newer load or teardown; not a playback error.
            } catch {
                guard !Task.isCancelled, let viewModel else { return }
                _ = viewModel.handleStreamFailureOrFatalStall(reason: error.localizedDescription)
            }
        }
    }

    func syncPlayState(shouldPlay: Bool) {
        guard let engine else { return }
        if shouldPlay {
            if engine.state == .paused {
                engine.play()
            }
        } else {
            if engine.state == .playing || engine.state == .seeking {
                engine.pause()
            }
        }
    }

    func seek(to seconds: Double) {
        guard let engine else { return }
        seekTask?.cancel()
        seekTask = Task { @MainActor [weak self] in
            await engine.seek(to: seconds)
            guard !Task.isCancelled else { return }
            self?.boundViewModel?.onBufferingEnded()
            if self?.boundViewModel?.isPlaying == true, engine.state != .playing {
                engine.play()
            }
        }
    }

    func setPlaybackRate(_ rate: Float) {
        engine?.setRate(rate)
    }

    func setAspectRatio(_ mode: AspectRatioMode) {
        engine?.videoGravity = Self.videoGravity(for: mode)
    }

    func setAudioDelayMs(_ offsetMs: Int) {
        engine?.setAudioDelay(Double(offsetMs) / 1000.0)
    }

    func setDialogueBoostEnabled(_ enabled: Bool) {
        engine?.setAudioShaping(DialogueBoostConfiguration.aetherShaping(enabled: enabled))
    }

    private static func videoGravity(for mode: AspectRatioMode) -> AVLayerVideoGravity {
        switch mode {
        case .fit: return .resizeAspect
        case .fill: return .resizeAspectFill
        case .stretch: return .resize
        }
    }

    func selectAudioTrack(_ trackId: Int) {
        guard let engine,
              engine.activeAudioTrackIndex != trackId,
              engine.audioTracks.contains(where: { $0.id == trackId }) else { return }
        engine.selectAudioTrack(index: trackId)
    }

    func selectSubtitleTrack(_ trackId: Int) {
        guard let engine else { return }
        if trackId < 0 {
            engine.clearSubtitle()
            boundViewModel?.updateEmbeddedSubtitle(text: nil, bitmap: nil)
        } else if engine.subtitleTracks.contains(where: { $0.id == trackId && !$0.isExternal }) {
            engine.selectSubtitleTrack(index: trackId)
        }
    }

    func refreshEmbeddedSubtitleCue() {
        guard let vm = boundViewModel else { return }
        guard vm.selectedExternalSubtitle == nil, vm.selectedSubtitleTrackId >= 0 else {
            if vm.isActiveEmbeddedASS { vm.isActiveEmbeddedASS = false }
            if !vm.embeddedPlainCuesForSync.isEmpty { vm.embeddedPlainCuesForSync = [] }
            lastPlainCuesSignature = nil
            #if canImport(SwiftAssRenderer)
            assCoordinator?.clearEmbeddedASS()
            #endif
            vm.updateEmbeddedSubtitle(text: nil, bitmap: nil)
            return
        }

        let activeTrack = engine?.subtitleTracks.first(where: { $0.id == vm.selectedSubtitleTrackId && !$0.isExternal })
        let codecLower = activeTrack?.codec.lowercased() ?? ""
        let isASSTrack = (codecLower == "ass" || codecLower == "ssa") && (activeTrack?.assHeader?.isEmpty == false)
        let isBitmapTrack = SubtitleLanguageMatcher.isBitmapCodec(activeTrack?.codec)

        let cueSig = "\(vm.selectedSubtitleTrackId)_\(lastCues.count)_\(isASSTrack)"
        if lastPlainCuesSignature != cueSig {
            lastPlainCuesSignature = cueSig
            let plainCues = buildPlainEmbeddedCues(from: lastCues, stripASSFields: isASSTrack)
            vm.embeddedPlainCuesForSync = plainCues
            if !isBitmapTrack,
               SubtitleLanguageMatcher.isEnglish(code: activeTrack?.language, name: activeTrack?.name) {
                vm.appendReferenceEmbeddedCues(plainCues)
            }
            if !isBitmapTrack,
               vm.subtitleSyncSettings.autoSyncEnabled,
               plainCues.count >= 6,
               !embeddedAutoSyncTriggeredTrackIds.contains(vm.selectedSubtitleTrackId),
               !vm.hasSavedOffsetForCurrentSubtitle() {
                embeddedAutoSyncTriggeredTrackIds.insert(vm.selectedSubtitleTrackId)
                Task { @MainActor [weak vm] in
                    await vm?.performAutoSyncIfNeeded()
                }
            }
        }

        let effectiveSourceTime = currentSourceTime > 0 ? currentSourceTime : vm.currentTime

        #if canImport(SwiftAssRenderer)
        if isASSTrack,
           let assCoordinator,
           assCoordinator.syncEmbeddedASS(
               track: activeTrack,
               cues: lastCues,
               sourceTime: effectiveSourceTime,
               manualOffset: vm.subtitleSyncSettings.manualOffset
           ) {
            vm.isActiveEmbeddedASS = true
            vm.updateEmbeddedSubtitle(text: nil, bitmap: nil, languageCode: activeTrack?.language)
            return
        }
        assCoordinator?.clearEmbeddedASS()
        #endif

        vm.isActiveEmbeddedASS = false
        let adjustedTime = effectiveSourceTime - vm.subtitleSyncSettings.manualOffset
        let matching = lastCues.filter { adjustedTime >= $0.startTime && adjustedTime <= $0.endTime }

        let textParts = matching
            .compactMap { $0.text.map { Self.cleanEmbeddedDialogueText($0, stripASSFields: false) } }
            .filter { !$0.isEmpty }
        let bitmap = matching.compactMap { cue -> CGImage? in
            if case .image(let img) = cue.body { return img.cgImage }
            return nil
        }.last
        let matchingCueId = matching.first.map { Self.stableEmbeddedCueID(start: $0.startTime, end: $0.endTime) }

        vm.updateEmbeddedSubtitle(
            text: textParts.isEmpty ? nil : textParts.joined(separator: "\n"),
            bitmap: bitmap,
            cueId: matchingCueId,
            languageCode: activeTrack?.language
        )
    }

    private func buildPlainEmbeddedCues(from cues: [SubtitleCue], stripASSFields: Bool) -> [AuraSubtitleCue] {
        var result: [AuraSubtitleCue] = []
        var seenBuckets: Set<Int> = []
        result.reserveCapacity(cues.count)
        for cue in cues {
            guard let raw = cue.text else { continue }
            let cleaned = Self.cleanEmbeddedDialogueText(raw, stripASSFields: stripASSFields)
            guard !cleaned.isEmpty else { continue }
            let bucket = Self.stableEmbeddedCueID(start: cue.startTime, end: cue.endTime)
            guard seenBuckets.insert(bucket).inserted else { continue }
            result.append(AuraSubtitleCue(
                id: bucket,
                startTime: cue.startTime,
                endTime: cue.endTime,
                text: cleaned,
                processedText: nil,
                isArabic: SubtitleProcessor.containsArabicCharacters(cleaned)
            ))
        }
        return result.sorted { $0.startTime < $1.startTime }
    }

    private static func stableEmbeddedCueID(start: Double, end: Double) -> Int {
        let startCs = Int((start * 100.0).rounded())
        let endCs = Int((end * 100.0).rounded())
        return (startCs &* 31) ^ endCs
    }

    private static func cleanEmbeddedDialogueText(_ raw: String, stripASSFields: Bool) -> String {
        var text = raw
        if stripASSFields {
            var extracted: [String] = []
            for line in raw.split(separator: "\n", omittingEmptySubsequences: true) {
                let fields = line.split(separator: ",", maxSplits: 8, omittingEmptySubsequences: false)
                if fields.count == 9, Int(fields[0]) != nil {
                    extracted.append(String(fields[8]))
                } else {
                    extracted.append(String(line))
                }
            }
            text = extracted.joined(separator: "\n")
        }
        text = text
            .replacingOccurrences(of: "\\N", with: "\n")
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\h", with: " ")
            .replacingOccurrences(of: "\\{[^\\}]+\\}", with: "", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return ArabicSubtitleSanitizer.stripInlineFormattingTags(text)
    }

    func stop() {
        loadTask?.cancel()
        loadTask = nil
        seekTask?.cancel()
        seekTask = nil
        currentLoadedURL = nil
        didNotifyReadyForCurrentLoad = false
        didAutoSelectAudioForCurrentLoad = false
        didAutoSelectEmbeddedSubtitleForCurrentLoad = false
        lastCues.removeAll()
        embeddedAutoSyncTriggeredTrackIds.removeAll()
        resetSecondaryReferenceState(clearEngineSecondary: true)
        cancellables.removeAll()
        #if canImport(SwiftAssRenderer)
        assCoordinator?.clearAll()
        #endif
        engine?.removeAudioTap()
        engine?.pause()
        engine?.clearSubtitle()
        engine?.clearSecondarySubtitle()
        engine?.stop()
        engine = nil
        boundViewModel = nil
        CacheMaintenanceService.purgePlaybackSessionCache()
    }

    // MARK: - Sync Coordinator Bridges (Tier 1 Secondary Track & Tier 2 Audio Tap)

    func applySubtitleSyncOffset(_ offset: Double) {
        if let engine {
            engine.setSoftwareSubtitleDelay(offset)
            let reach = max(90.0, abs(offset) + 30.0)
            engine.maximumSubtitleDelaySeconds = reach
            engine.maximumSubtitleAdvanceSeconds = reach
        }
        refreshEmbeddedSubtitleCue()
    }

    func canAttemptAudioTapSync() -> Bool {
        guard let engine else { return false }
        if case .ended = engine.playbackPhase { return false }
        return true
    }

    func removeSyncAudioTap() {
        engine?.removeAudioTap()
    }

    func performAudioTapDialogueSync(targetCues: [AuraSubtitleCue]) async -> AudioDialogueSyncAnalyzer.AlignmentResult? {
        guard let engine else { return nil }
        let stream = engine.installAudioTap(channels: .dialogue)
        guard engine.audioTapHasDeliverySource else {
            engine.removeAudioTap()
            return nil
        }

        return await AudioDialogueSyncAnalyzer.collectAndAlign(
            stream: stream,
            targetCues: targetCues,
            stopTap: { @MainActor [weak self] in
                self?.engine?.removeAudioTap()
            }
        )
    }

    func clearSecondaryReferenceTrack() {
        secondaryPrewarmClearTask?.cancel()
        secondaryPrewarmClearTask = nil
        activeSecondaryReferenceTrackId = nil
        engine?.clearSecondarySubtitle()
    }

    private func resetSecondaryReferenceState(clearEngineSecondary: Bool) {
        secondaryPrewarmClearTask?.cancel()
        secondaryPrewarmClearTask = nil
        secondaryReferenceIntervals.removeAll()
        secondaryReferenceSeenBuckets.removeAll()
        activeSecondaryReferenceTrackId = nil
        if clearEngineSecondary {
            engine?.clearSecondarySubtitle()
        }
    }

    private func bestEmbeddedReferenceTrack(excludingTrackId: Int?) -> TrackInfo? {
        guard let engine else { return nil }
        let embedded = engine.subtitleTracks.filter { track in
            !track.isExternal
                && track.id >= 0
                && track.id < AetherEngine.externalSubtitleTrackIDBase
                && track.id != excludingTrackId
                && !track.isForced
                && !track.isCommentary
                && !track.isVisualImpaired
                && !SubtitleLanguageMatcher.isClosedCaptionOrUnsupportedCodec(track.codec)
        }
        guard !embedded.isEmpty else { return nil }

        let activeAudioId = engine.activeAudioTrackIndex
        let activeAudioTrack = engine.audioTracks.first(where: { $0.id == activeAudioId })
        let activeAudioLang = SubtitleLanguageMatcher.canonicalCode(
            from: activeAudioTrack?.language ?? boundViewModel?.preferredAudioLanguage,
            fallbackName: activeAudioTrack?.name
        )

        return embedded.max { lhs, rhs in
            referenceScore(for: lhs, activeAudioLang: activeAudioLang)
                < referenceScore(for: rhs, activeAudioLang: activeAudioLang)
        }
    }

    private func referenceScore(for track: TrackInfo, activeAudioLang: String?) -> Int {
        let isText = !SubtitleLanguageMatcher.isBitmapCodec(track.codec)
        let isEnglish = SubtitleLanguageMatcher.isEnglish(code: track.language, name: track.name)
        let trackLang = SubtitleLanguageMatcher.canonicalCode(from: track.language, fallbackName: track.name)
        let matchesAudio = (activeAudioLang != nil && trackLang == activeAudioLang)

        var score = 0
        if isEnglish && isText {
            score = 4000
        } else if isEnglish && !isText {
            score = 3000
        } else if matchesAudio {
            score = 2000 + (isText ? 200 : 0)
        } else {
            score = 1000 + (isText ? 200 : 0)
        }

        if !track.isHearingImpaired { score += 50 }
        if track.isDefault { score += 10 }
        return score
    }

    private func ingestSecondaryReferenceCues(_ cues: [SubtitleCue]) {
        guard !cues.isEmpty, secondaryReferenceIntervals.count < 8000 else { return }
        for cue in cues {
            // Do NOT filter out cue.text == nil: PGS / VobSub / DVB bitmap cues expose valid startTime/endTime!
            let start = cue.startTime
            let end = cue.endTime
            let dur = end - start
            guard start.isFinite, end.isFinite, start >= 0, dur >= 0.20, dur <= 14.0 else { continue }

            let startCs = Int64((start * 100.0).rounded())
            let endCs = Int64((end * 100.0).rounded())
            let bucket = (startCs << 32) ^ (endCs & 0xFFFF_FFFF)
            if secondaryReferenceSeenBuckets.insert(bucket).inserted {
                secondaryReferenceIntervals.append(SubtitleTimeInterval(startTime: start, endTime: end))
            }
        }
    }

    private func prewarmSecondaryReferenceIfNeeded() {
        guard let vm = boundViewModel, let engine else { return }
        guard vm.selectedExternalSubtitle != nil || vm.subtitleSyncSettings.autoSyncEnabled else {
            if activeSecondaryReferenceTrackId != nil && !vm.isSyncingSubtitles {
                clearSecondaryReferenceTrack()
            }
            return
        }

        let excludeId = vm.selectedExternalSubtitle == nil ? (vm.selectedSubtitleTrackId >= 0 ? vm.selectedSubtitleTrackId : nil) : nil
        guard let refTrack = bestEmbeddedReferenceTrack(excludingTrackId: excludeId) else {
            if activeSecondaryReferenceTrackId != nil && !vm.isSyncingSubtitles {
                clearSecondaryReferenceTrack()
            }
            return
        }

        let anchor = currentSourceTime > 0 ? currentSourceTime : vm.currentTime
        let localCount = secondaryReferenceIntervals.filter { abs($0.startTime - anchor) <= 180.0 }.count
        if localCount >= 16 {
            if !vm.isSyncingSubtitles {
                clearSecondaryReferenceTrack()
            }
            return
        }

        if activeSecondaryReferenceTrackId != refTrack.id {
            if activeSecondaryReferenceTrackId != nil {
                secondaryReferenceIntervals.removeAll()
                secondaryReferenceSeenBuckets.removeAll()
            }
            activeSecondaryReferenceTrackId = refTrack.id
            let reach = max(90.0, abs(vm.subtitleSyncSettings.manualOffset) + 30.0)
            engine.maximumSubtitleDelaySeconds = reach
            engine.maximumSubtitleAdvanceSeconds = reach
            engine.selectSecondarySubtitleTrack(index: refTrack.id)
        }

        guard !vm.subtitleSyncSettings.autoSyncEnabled, secondaryPrewarmClearTask == nil else { return }
        secondaryPrewarmClearTask = Task { @MainActor [weak self] in
            for _ in 0..<25 {
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard !Task.isCancelled, let self, let vm = self.boundViewModel else { return }
                let nowAnchor = self.currentSourceTime > 0 ? self.currentSourceTime : vm.currentTime
                let buffered = self.secondaryReferenceIntervals.filter { abs($0.startTime - nowAnchor) <= 180.0 }.count
                if buffered >= 16 && !vm.isSyncingSubtitles {
                    self.clearSecondaryReferenceTrack()
                    return
                }
            }
            guard !Task.isCancelled, let self, let vm = self.boundViewModel, !vm.isSyncingSubtitles else { return }
            self.clearSecondaryReferenceTrack()
        }
    }

    func acquireSecondaryReferenceIntervals(excludingTrackId: Int?, anchorTime: Double) async -> [SubtitleTimeInterval] {
        guard let engine else { return [] }
        guard let refTrack = bestEmbeddedReferenceTrack(excludingTrackId: excludingTrackId) else {
            return []
        }

        secondaryPrewarmClearTask?.cancel()
        secondaryPrewarmClearTask = nil

        let curOffset = boundViewModel?.subtitleSyncSettings.manualOffset ?? 0
        let reach = max(90.0, abs(curOffset) + 30.0)
        engine.maximumSubtitleDelaySeconds = reach
        engine.maximumSubtitleAdvanceSeconds = reach

        if activeSecondaryReferenceTrackId != refTrack.id {
            if activeSecondaryReferenceTrackId != nil && secondaryReferenceIntervals.isEmpty == false {
                // Only wipe cached intervals if switching to a different reference track
                secondaryReferenceIntervals.removeAll()
                secondaryReferenceSeenBuckets.removeAll()
            }
            activeSecondaryReferenceTrackId = refTrack.id
            engine.selectSecondarySubtitleTrack(index: refTrack.id)
        }

        let effectiveAnchor = currentSourceTime > 0 ? currentSourceTime : anchorTime
        func localCount() -> Int {
            secondaryReferenceIntervals.filter { abs($0.startTime - effectiveAnchor) <= 180.0 }.count
        }

        if secondaryReferenceIntervals.count < 8 || localCount() < 8 {
            // Poll up to 8s (20 x 400ms), cancellable
            for _ in 0..<20 {
                if Task.isCancelled || self.engine == nil {
                    clearSecondaryReferenceTrack()
                    return []
                }
                if secondaryReferenceIntervals.count >= 8 && localCount() >= 8 {
                    // Brief settle to absorb trailing burst cues on the initial drain
                    if localCount() < 14 {
                        try? await Task.sleep(nanoseconds: 400_000_000)
                    }
                    break
                }
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }

        return secondaryReferenceIntervals
    }

    private func ensureEngine() -> AetherEngine? {
        if let engine { return engine }
        do {
            let instance = try AetherEngine()
            self.engine = instance
            bindPublishers(for: instance)
            return instance
        } catch {
            didFailInitialization = true
            boundViewModel?.playbackError = error.localizedDescription
            return nil
        }
    }

    private func bindPublishers(for engine: AetherEngine) {
        cancellables.removeAll()

        engine.clock.$currentTime
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak engine] time in
                MainActor.assumeIsolated {
                    guard let self, let vm = self.boundViewModel, let engine else { return }
                    vm.onTimeUpdate(current: time, total: engine.duration, bufferedTime: engine.clock.bufferedPosition)
                    self.finalizeInitialPlaybackNotificationIfStarted(engine: engine, vm: vm)
                }
            }
            .store(in: &cancellables)

        engine.$hasFirstFrameReadyForDisplay
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak engine] ready in
                MainActor.assumeIsolated {
                    guard ready, let self, let vm = self.boundViewModel, let engine else { return }
                    vm.markStartupFirstFrameReady()
                    self.finalizeInitialPlaybackNotificationIfStarted(engine: engine, vm: vm)
                }
            }
            .store(in: &cancellables)

        engine.$mediaChapters
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak engine] chapters in
                MainActor.assumeIsolated {
                    guard let vm = self?.boundViewModel else { return }
                    let mapped = chapters.map { chapter in
                        AuraMediaChapter(
                            id: chapter.id,
                            title: chapter.name,
                            startSeconds: chapter.startSeconds,
                            endSeconds: chapter.durationSeconds > 0
                                ? (chapter.startSeconds + chapter.durationSeconds)
                                : 0
                        )
                    }
                    vm.updateMediaChapters(mapped, duration: engine?.duration ?? vm.totalDuration)
                }
            }
            .store(in: &cancellables)

        engine.clock.$sourceTime
            .receive(on: DispatchQueue.main)
            .sink { [weak self] sourceTime in
                MainActor.assumeIsolated {
                    guard let self, let vm = self.boundViewModel else { return }
                    self.currentSourceTime = sourceTime
                    guard vm.selectedExternalSubtitle == nil && vm.selectedSubtitleTrackId >= 0 else { return }
                    let now = CFAbsoluteTimeGetCurrent()
                    if !vm.isActiveEmbeddedASS && (now - self.lastEmbeddedSubRefreshTime) < 0.25 {
                        return
                    }
                    self.lastEmbeddedSubRefreshTime = now
                    self.refreshEmbeddedSubtitleCue()
                }
            }
            .store(in: &cancellables)

        engine.$duration
            .receive(on: DispatchQueue.main)
            .sink { [weak self] duration in
                MainActor.assumeIsolated {
                    guard let vm = self?.boundViewModel, duration > 0 else { return }
                    vm.updateTotalDuration(duration)
                }
            }
            .store(in: &cancellables)

        engine.$playbackPhase
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak engine] phase in
                MainActor.assumeIsolated {
                    guard let self, let vm = self.boundViewModel, let engine else { return }
                    switch phase {
                    case .idle:
                        break
                    case .loading, .rebuffering, .stalled, .seeking:
                        vm.onBufferingStarted()
                    case .playing:
                        vm.onTransportPlaying(
                            duration: engine.duration,
                            hasFirstFrame: engine.hasFirstFrameReadyForDisplay
                        )
                        self.finalizeInitialPlaybackNotificationIfStarted(engine: engine, vm: vm)
                    case .paused:
                        vm.onTransportPaused(duration: engine.duration)
                    case .ended:
                        vm.handlePlaybackEnded()
                    case .error(let message):
                        _ = vm.handleStreamFailureOrFatalStall(reason: message)
                    }
                }
            }
            .store(in: &cancellables)

        engine.$videoFormat
            .receive(on: DispatchQueue.main)
            .sink { [weak self] format in
                MainActor.assumeIsolated {
                    guard let vm = self?.boundViewModel else { return }
                    let newBadge: String?
                    let rangeLabel: String
                    switch format {
                    case .dolbyVision:
                        newBadge = "Dolby Vision"
                        rangeLabel = "Dolby Vision"
                    case .hdr10Plus:
                        newBadge = "HDR10+"
                        rangeLabel = "HDR10+"
                    case .hdr10:
                        newBadge = "HDR10"
                        rangeLabel = "HDR10"
                    case .hlg:
                        newBadge = "HLG"
                        rangeLabel = "HLG"
                    case .sdr:
                        newBadge = nil
                        rangeLabel = "SDR"
                    }
                    if vm.videoDynamicRangeBadge != newBadge {
                        vm.videoDynamicRangeBadge = newBadge
                    }
                    if vm.streamDynamicRangeLabel != rangeLabel {
                        vm.streamDynamicRangeLabel = rangeLabel
                    }
                }
            }
            .store(in: &cancellables)

        engine.$audioTracks
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak engine] tracks in
                MainActor.assumeIsolated {
                    guard let self, let vm = self.boundViewModel else { return }
                    vm.availableAudioTracks = tracks.map { track in
                        var details: [String] = []
                        if !track.name.isEmpty {
                            details.append(track.name)
                        } else if let profile = track.profile, !profile.isEmpty {
                            details.append(profile)
                        } else if !track.codec.isEmpty {
                            details.append(track.codec.uppercased())
                        }
                        if track.isAtmos && !details.joined().localizedCaseInsensitiveContains("Atmos") {
                            details.append("Atmos")
                        } else if track.isDTSX && !details.joined().localizedCaseInsensitiveContains("DTS:X") {
                            details.append("DTS:X")
                        } else if track.channels > 0 && !details.joined().contains("5.1") && !details.joined().contains("7.1") {
                            let layout = track.channels == 8 ? "7.1" : (track.channels == 6 ? "5.1" : "\(track.channels)ch")
                            details.append(layout)
                        }
                        return MediaTrack(
                            id: track.id,
                            name: details.isEmpty ? "Track \(track.id)" : details.joined(separator: " · "),
                            language: track.language?.uppercased(),
                            isDefault: track.isDefault,
                            codec: track.codec.isEmpty ? nil : track.codec,
                            channels: track.channels,
                            isAtmos: track.isAtmos,
                            isDTSX: track.isDTSX,
                            rawName: track.name.isEmpty ? nil : track.name
                        )
                    }
                    if let activeId = engine?.activeAudioTrackIndex {
                        vm.selectedAudioTrackId = activeId
                    } else if let firstDefault = tracks.first(where: { $0.isDefault }) {
                        vm.selectedAudioTrackId = firstDefault.id
                    }

                    if !self.didAutoSelectAudioForCurrentLoad && !vm.availableAudioTracks.isEmpty {
                        self.didAutoSelectAudioForCurrentLoad = true
                        if let preferredAudioId = vm.recommendedInitialAudioTrackId(from: vm.availableAudioTracks),
                           preferredAudioId != engine?.activeAudioTrackIndex {
                            vm.selectedAudioTrackId = preferredAudioId
                            engine?.selectAudioTrack(index: preferredAudioId)
                        }
                    }
                }
            }
            .store(in: &cancellables)

        engine.$activeAudioTrackIndex
            .receive(on: DispatchQueue.main)
            .sink { [weak self] activeId in
                MainActor.assumeIsolated {
                    guard let vm = self?.boundViewModel, let activeId else { return }
                    if vm.selectedAudioTrackId != activeId {
                        vm.selectedAudioTrackId = activeId
                    }
                }
            }
            .store(in: &cancellables)

        engine.$subtitleTracks
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak engine] tracks in
                MainActor.assumeIsolated {
                    guard let self, let vm = self.boundViewModel else { return }
                    vm.availableSubtitleTracks = tracks
                        .filter { !$0.isExternal }
                        .map { track in
                            var nameParts: [String] = []
                            if !track.name.isEmpty {
                                nameParts.append(track.name)
                            } else if !track.codec.isEmpty {
                                nameParts.append(track.codec.uppercased())
                            }
                            if track.isHearingImpaired { nameParts.append("SDH") }
                            if track.isForced { nameParts.append("Forced") }
                            return MediaTrack(
                                id: track.id,
                                name: nameParts.isEmpty ? "Subtitle \(track.id)" : nameParts.joined(separator: " · "),
                                language: track.language?.uppercased(),
                                isDefault: track.isDefault,
                                codec: track.codec.isEmpty ? nil : track.codec,
                                isHearingImpaired: track.isHearingImpaired,
                                isForced: track.isForced,
                                rawName: track.name.isEmpty ? nil : track.name
                            )
                        }

                    if !self.didAutoSelectEmbeddedSubtitleForCurrentLoad && !vm.availableSubtitleTracks.isEmpty {
                        self.didAutoSelectEmbeddedSubtitleForCurrentLoad = true
                        if vm.selectedExternalSubtitle == nil && vm.selectedSubtitleTrackId < 0,
                           let preferredSubId = vm.recommendedEmbeddedSubtitleTrackId(from: vm.availableSubtitleTracks) {
                            vm.selectSubtitleTrack(preferredSubId)
                            engine?.selectSubtitleTrack(index: preferredSubId)
                        }
                    }

                    self.prewarmSecondaryReferenceIfNeeded()
                }
            }
            .store(in: &cancellables)

        engine.$secondarySubtitleCues
            .receive(on: DispatchQueue.main)
            .sink { [weak self] cues in
                MainActor.assumeIsolated {
                    self?.ingestSecondaryReferenceCues(cues)
                }
            }
            .store(in: &cancellables)

        engine.$activeSubtitleTrackIndex
            .receive(on: DispatchQueue.main)
            .sink { [weak self] activeId in
                MainActor.assumeIsolated {
                    guard let self, let vm = self.boundViewModel, vm.selectedExternalSubtitle == nil else { return }
                    let resolved = activeId ?? -1
                    vm.syncEngineSelectedEmbeddedTrack(resolved)
                    self.refreshEmbeddedSubtitleCue()
                }
            }
            .store(in: &cancellables)

        engine.$subtitleCues
            .receive(on: DispatchQueue.main)
            .sink { [weak self] cues in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.lastCues = cues
                    self.refreshEmbeddedSubtitleCue()
                }
            }
            .store(in: &cancellables)

        #if canImport(SwiftAssRenderer)
        engine.$fontAttachments
            .receive(on: DispatchQueue.main)
            .sink { [weak self] attachments in
                MainActor.assumeIsolated {
                    guard let self, !attachments.isEmpty else { return }
                    self.assCoordinator?.installFontAttachments(attachments)
                    self.refreshEmbeddedSubtitleCue()
                }
            }
            .store(in: &cancellables)
        #endif

        engine.diagnostics.$liveTelemetry
            .receive(on: DispatchQueue.main)
            .sink { [weak self] telemetry in
                MainActor.assumeIsolated {
                    guard let self, let vm = self.boundViewModel, (vm.showLiveStatsHUD || vm.showInfoPanel) else { return }
                    let now = CFAbsoluteTimeGetCurrent()
                    guard (now - self.lastStatsRefreshTime) >= 1.0 else { return }
                    self.lastStatsRefreshTime = now
                    self.refreshStats(telemetry: telemetry)
                }
            }
            .store(in: &cancellables)
    }

    func refreshTelemetrySnapshot() {
        refreshStats(telemetry: engine?.liveTelemetry)
    }

    private func finalizeInitialPlaybackNotificationIfStarted(engine: AetherEngine, vm: PlayerViewModel) {
        guard !didNotifyReadyForCurrentLoad, vm.hasStartedPlayback else { return }
        didNotifyReadyForCurrentLoad = true
        AuraSystemMediaCoordinator.shared.attach(viewModel: vm)
        if abs(vm.playbackRate - 1.0) > 0.01 {
            engine.setRate(Float(vm.playbackRate))
        }
        refreshStats(telemetry: engine.liveTelemetry)
    }

    private func refreshStats(telemetry: LiveTelemetry?) {
        guard let engine, let vm = boundViewModel else { return }

        var stats = PlaybackStats()
        stats.activeEngine = "AetherEngine"

        if let codec = engine.sourceVideoCodecName, !codec.isEmpty {
            stats.videoCodec = codec.uppercased()
        } else if let decoder = engine.activeVideoDecoder, !decoder.isEmpty {
            stats.videoCodec = decoder
        }

        if engine.sourceVideoWidth > 0 && engine.sourceVideoHeight > 0 {
            stats.resolution = "\(engine.sourceVideoWidth)x\(engine.sourceVideoHeight)"
        }

        if engine.videoFormat == .dolbyVision || engine.sourceDVProfile != nil {
            if engine.dolbyVisionConversion == .profile7ToProfile81 {
                stats.dynamicRange = "Dolby Vision"
                stats.dolbyVisionStatus = "Profile 7 -> 8.1"
            } else if let profile = engine.sourceDVProfile {
                stats.dynamicRange = engine.videoFormat == .hdr10 ? "HDR10" : "Dolby Vision"
                stats.dolbyVisionStatus = engine.videoFormat == .hdr10
                    ? "Profile \(profile) (HDR10 Fallback)"
                    : "Profile \(profile)"
            } else {
                stats.dynamicRange = "Dolby Vision"
                stats.dolbyVisionStatus = "Active"
            }
        } else {
            switch engine.videoFormat {
            case .hdr10Plus: stats.dynamicRange = "HDR10+"
            case .hdr10:     stats.dynamicRange = "HDR10"
            case .hlg:       stats.dynamicRange = "HLG"
            case .sdr:       stats.dynamicRange = "SDR"
            case .dolbyVision:
                stats.dynamicRange = "Dolby Vision"
                stats.dolbyVisionStatus = "Active"
            }
        }

        // Strictly source media frame rate (never Apple TV display refresh rate)
        if let sourceFps = engine.sourceVideoFrameRate, sourceFps > 0 {
            stats.sourceFrameRate = String(format: "%.2f fps", sourceFps)
        }
        if let fps = telemetry?.observedFps ?? engine.sourceVideoFrameRate, fps > 0 {
            stats.observedFPS = String(format: "%.2f fps", fps)
        }
        stats.droppedFrames = telemetry?.droppedFrameCount ?? 0

        if let instant = telemetry?.instantBitrateMbps, instant > 0 {
            stats.videoBitrate = String(format: "%.1f Mbps", instant)
        }

        if let container = AuraSourceInfoBuilder.safeContainerFormat(from: currentLoadedURL?.path)
            ?? AuraSourceInfoBuilder.safeContainerFormat(from: vm.selectedStream?.behaviorHints?.filename) {
            stats.containerFormat = container
        }

        let activeAudioTrack = engine.audioTracks.first(where: { $0.id == engine.activeAudioTrackIndex })
        if let activeAudioDecoder = engine.activeAudioDecoder, !activeAudioDecoder.isEmpty {
            stats.audioCodec = activeAudioDecoder
        } else if let trackCodec = activeAudioTrack?.codec, !trackCodec.isEmpty {
            stats.audioCodec = trackCodec.uppercased()
        }

        if let obj = telemetry?.objectAudio {
            stats.audioChannels = "\(obj.layout.rawValue) (\(obj.activeObjects) obj)"
        } else if let ch = activeAudioTrack?.channels, ch > 0 {
            stats.audioChannels = ch == 8 ? "7.1" : (ch == 6 ? "5.1" : "\(ch)ch")
        }

        if let bridgeMbps = telemetry?.audioBridgeBitrateMbps, bridgeMbps > 0 {
            stats.audioBitrate = String(format: "%.2f Mbps", bridgeMbps)
        } else if let bps = activeAudioTrack?.bitrate, bps > 0 {
            stats.audioBitrate = bps >= 1_000_000
                ? String(format: "%.2f Mbps", Double(bps) / 1_000_000.0)
                : "\(bps / 1000) kbps"
        }

        let clockBuffer = max(0, engine.clock.bufferedPosition - engine.clock.currentTime)
        if let fwd = telemetry?.forwardBufferSeconds {
            stats.forwardBuffer = String(format: "%.1f s", fwd)
        } else if clockBuffer > 0 {
            stats.forwardBuffer = String(format: "%.1f s", clockBuffer)
        }

        if let throughput = telemetry?.networkThroughputMbps, throughput > 0 {
            stats.throughput = String(format: "%.1f Mbps", throughput)
        } else if let instant = telemetry?.instantBitrateMbps, instant > 0 {
            stats.throughput = String(format: "%.1f Mbps (media)", instant)
        }

        if let gapMs = telemetry?.avSyncGapMs {
            stats.avSyncGap = String(format: "%+.1f ms", gapMs)
        } else if vm.audioSyncOffsetMs != 0 {
            stats.avSyncGap = String(format: "%+d ms (offset)", vm.audioSyncOffsetMs)
        } else {
            stats.avSyncGap = "0.0 ms"
        }

        if vm.streamEngineLabel != stats.activeEngine {
            vm.streamEngineLabel = stats.activeEngine
        }
        if vm.streamResolutionLabel != stats.resolution && stats.resolution != "—" {
            vm.streamResolutionLabel = stats.resolution
        }
        if vm.streamDynamicRangeLabel != stats.dynamicRange {
            vm.streamDynamicRangeLabel = stats.dynamicRange
        }
        vm.telemetry.update(stats)
    }
}
#endif

// MARK: - Isolated Persistent Player Surface (Immune to Timer, Subtitles, Stats & Menu Focus)

private struct PersistentPlayerContainerView: View {
    let viewModel: PlayerViewModel
    let useAether: Bool
    #if canImport(AetherEngine)
    let aetherCoordinator: AetherPlayerCoordinator
    #endif
    let avCoordinator: AVPlayerCoordinator

    var body: some View {
        #if DEBUG
        let _ = Self._printChanges()
        #endif

        ZStack {
            // Permanent opaque black UIViewController backing so UIKit transitions never flash white.
            BlackBackdropControllerView()
                .ignoresSafeArea()

            #if canImport(AetherEngine)
            if useAether {
                if let engine = aetherCoordinator.engine {
                    AetherPlayerSurface(engine: engine)
                        .allowsHitTesting(false)
                        .background(Color.black)
                        .ignoresSafeArea()
                }
            } else {
                AVPlayerViewWrapper(avCoordinator: avCoordinator)
                    .allowsHitTesting(false)
                    .background(Color.black)
                    .ignoresSafeArea()
            }
            #else
            AVPlayerViewWrapper(avCoordinator: avCoordinator)
                .allowsHitTesting(false)
                .background(Color.black)
                .ignoresSafeArea()
            #endif
        }
        .background(Color.black.ignoresSafeArea())
    }
}

private struct BlackBackdropControllerView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        let vc = UIViewController()
        vc.view.backgroundColor = .black
        vc.view.isOpaque = true
        vc.view.isUserInteractionEnabled = false
        return vc
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        if uiViewController.view.backgroundColor != .black {
            uiViewController.view.backgroundColor = .black
        }
    }
}

// MARK: - Native tvOS Remote Responder (Active When Player HUD Is Hidden)

private struct PlayerRemoteCatcherView: UIViewRepresentable {
    let totalDuration: Double
    let onSelectOrPlayPause: () -> Void
    let onSeekBackward: () -> Void
    let onSeekForward: () -> Void
    let onStepScrub: (_ direction: Int, _ holdElapsed: TimeInterval, _ tickDelta: TimeInterval) -> Void
    let onApplyPanScrub: (_ deltaSeconds: Double) -> Void
    let onCommitScrub: () -> Void
    let onShowHUD: () -> Void
    let onRevealInfoPanel: () -> Void

    func makeUIView(context: Context) -> RemoteCatcherUIView {
        let view = RemoteCatcherUIView()
        view.backgroundColor = .clear
        view.coordinator = context.coordinator

        let selectTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSelect))
        selectTap.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        view.addGestureRecognizer(selectTap)

        let playPauseTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSelect))
        playPauseTap.allowedPressTypes = [NSNumber(value: UIPress.PressType.playPause.rawValue)]
        view.addGestureRecognizer(playPauseTap)

        let leftPress = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLeft))
        leftPress.allowedPressTypes = [NSNumber(value: UIPress.PressType.leftArrow.rawValue)]
        view.addGestureRecognizer(leftPress)

        let rightPress = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleRight))
        rightPress.allowedPressTypes = [NSNumber(value: UIPress.PressType.rightArrow.rawValue)]
        view.addGestureRecognizer(rightPress)

        let leftHold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLeftHold(_:)))
        leftHold.allowedPressTypes = [NSNumber(value: UIPress.PressType.leftArrow.rawValue)]
        leftHold.minimumPressDuration = 0.24
        leftHold.cancelsTouchesInView = false
        view.addGestureRecognizer(leftHold)

        let rightHold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleRightHold(_:)))
        rightHold.allowedPressTypes = [NSNumber(value: UIPress.PressType.rightArrow.rawValue)]
        rightHold.minimumPressDuration = 0.24
        rightHold.cancelsTouchesInView = false
        view.addGestureRecognizer(rightHold)

        let horizontalPan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        horizontalPan.cancelsTouchesInView = false
        horizontalPan.delegate = context.coordinator
        view.addGestureRecognizer(horizontalPan)

        let upPress = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleUpDown))
        upPress.allowedPressTypes = [NSNumber(value: UIPress.PressType.upArrow.rawValue)]
        view.addGestureRecognizer(upPress)

        let downPress = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleUpDown))
        downPress.allowedPressTypes = [NSNumber(value: UIPress.PressType.downArrow.rawValue)]
        view.addGestureRecognizer(downPress)

        let swipeUp = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleUpDown))
        swipeUp.direction = .up
        view.addGestureRecognizer(swipeUp)

        let swipeDown = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSwipeDown))
        swipeDown.direction = .down
        view.addGestureRecognizer(swipeDown)

        return view
    }

    func updateUIView(_ uiView: RemoteCatcherUIView, context: Context) {
        context.coordinator.totalDuration = totalDuration
        context.coordinator.onSelectOrPlayPause = onSelectOrPlayPause
        context.coordinator.onSeekBackward = onSeekBackward
        context.coordinator.onSeekForward = onSeekForward
        context.coordinator.onStepScrub = onStepScrub
        context.coordinator.onApplyPanScrub = onApplyPanScrub
        context.coordinator.onCommitScrub = onCommitScrub
        context.coordinator.onShowHUD = onShowHUD
        context.coordinator.onRevealInfoPanel = onRevealInfoPanel
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            totalDuration: totalDuration,
            onSelectOrPlayPause: onSelectOrPlayPause,
            onSeekBackward: onSeekBackward,
            onSeekForward: onSeekForward,
            onStepScrub: onStepScrub,
            onApplyPanScrub: onApplyPanScrub,
            onCommitScrub: onCommitScrub,
            onShowHUD: onShowHUD,
            onRevealInfoPanel: onRevealInfoPanel
        )
    }

    final class RemoteCatcherUIView: UIView {
        weak var coordinator: Coordinator?
        private var didClaimFocus = false

        override var canBecomeFocused: Bool { true }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                coordinator?.cancelActiveHold()
                return
            }
            guard !didClaimFocus else { return }
            didClaimFocus = true
            DispatchQueue.main.async { [weak self] in
                self?.setNeedsFocusUpdate()
                self?.updateFocusIfNeeded()
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var totalDuration: Double
        var onSelectOrPlayPause: () -> Void
        var onSeekBackward: () -> Void
        var onSeekForward: () -> Void
        var onStepScrub: (_ direction: Int, _ holdElapsed: TimeInterval, _ tickDelta: TimeInterval) -> Void
        var onApplyPanScrub: (_ deltaSeconds: Double) -> Void
        var onCommitScrub: () -> Void
        var onShowHUD: () -> Void
        var onRevealInfoPanel: () -> Void
        private var lastDirectionTimestamp: CFAbsoluteTime = 0
        private var holdTask: Task<Void, Never>?
        private var lastPanTranslationX: CGFloat = 0

        init(
            totalDuration: Double,
            onSelectOrPlayPause: @escaping () -> Void,
            onSeekBackward: @escaping () -> Void,
            onSeekForward: @escaping () -> Void,
            onStepScrub: @escaping (_ direction: Int, _ holdElapsed: TimeInterval, _ tickDelta: TimeInterval) -> Void,
            onApplyPanScrub: @escaping (_ deltaSeconds: Double) -> Void,
            onCommitScrub: @escaping () -> Void,
            onShowHUD: @escaping () -> Void,
            onRevealInfoPanel: @escaping () -> Void
        ) {
            self.totalDuration = totalDuration
            self.onSelectOrPlayPause = onSelectOrPlayPause
            self.onSeekBackward = onSeekBackward
            self.onSeekForward = onSeekForward
            self.onStepScrub = onStepScrub
            self.onApplyPanScrub = onApplyPanScrub
            self.onCommitScrub = onCommitScrub
            self.onShowHUD = onShowHUD
            self.onRevealInfoPanel = onRevealInfoPanel
        }

        func cancelActiveHold() {
            holdTask?.cancel()
            holdTask = nil
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        private func consumeDirectionDebounce() -> Bool {
            let now = CFAbsoluteTimeGetCurrent()
            if (now - lastDirectionTimestamp) < 0.12 {
                return false
            }
            lastDirectionTimestamp = now
            return true
        }

        @objc func handleSelect() { onSelectOrPlayPause() }
        @objc func handleLeft() { guard consumeDirectionDebounce() else { return }; onSeekBackward() }
        @objc func handleRight() { guard consumeDirectionDebounce() else { return }; onSeekForward() }
        @objc func handleUpDown() { guard consumeDirectionDebounce() else { return }; onShowHUD() }
        @objc func handleSwipeDown() { guard consumeDirectionDebounce() else { return }; onRevealInfoPanel() }

        @objc func handleLeftHold(_ recognizer: UILongPressGestureRecognizer) {
            handleHold(direction: -1, state: recognizer.state)
        }

        @objc func handleRightHold(_ recognizer: UILongPressGestureRecognizer) {
            handleHold(direction: 1, state: recognizer.state)
        }

        private func handleHold(direction: Int, state: UIGestureRecognizer.State) {
            switch state {
            case .began:
                holdTask?.cancel()
                let start = CFAbsoluteTimeGetCurrent()
                holdTask = Task { @MainActor [weak self] in
                    var lastTick = start
                    while !Task.isCancelled {
                        guard let self else { return }
                        let now = CFAbsoluteTimeGetCurrent()
                        self.onStepScrub(direction, now - start, now - lastTick)
                        lastTick = now
                        try? await Task.sleep(nanoseconds: 33_000_000)
                    }
                }
            case .ended, .cancelled, .failed:
                holdTask?.cancel()
                holdTask = nil
                onCommitScrub()
            default:
                break
            }
        }

        @objc func handlePan(_ recognizer: UIPanGestureRecognizer) {
            let translation = recognizer.translation(in: recognizer.view)
            let velocity = recognizer.velocity(in: recognizer.view)
            switch recognizer.state {
            case .began:
                guard abs(velocity.x) > abs(velocity.y) * 1.15 else { return }
                lastPanTranslationX = translation.x
            case .changed:
                guard abs(translation.x) > abs(translation.y) else { return }
                let dx = translation.x - lastPanTranslationX
                lastPanTranslationX = translation.x
                guard abs(dx) >= 2.0 else { return }
                let width = max(recognizer.view?.bounds.width ?? 1200, 320)
                let deltaSeconds = ScrubAccelerator.panSeekDeltaSeconds(
                    translationDeltaX: dx,
                    velocityX: velocity.x,
                    surfaceWidth: width,
                    totalDuration: totalDuration
                )
                onApplyPanScrub(deltaSeconds)
            case .ended, .cancelled, .failed:
                onCommitScrub()
            default:
                break
            }
        }
    }
}

// MARK: - Actor-Isolated AVPlayer Chapter Extractor (Swift 6 Safe)

private actor AVChapterLoader {
    private let asset: AVURLAsset

    init(url: URL) {
        self.asset = AVURLAsset(url: url)
    }

    func loadChapters() async -> [(id: Int, title: String, startSeconds: Double, endSeconds: Double)] {
        guard let groups = try? await asset.loadChapterMetadataGroups(
            bestMatchingPreferredLanguages: Locale.preferredLanguages
        ), !groups.isEmpty else {
            return []
        }
        var results: [(id: Int, title: String, startSeconds: Double, endSeconds: Double)] = []
        results.reserveCapacity(groups.count)
        for (idx, group) in groups.enumerated() {
            let start = CMTimeGetSeconds(group.timeRange.start)
            guard start.isFinite, start >= 0 else { continue }
            let dur = CMTimeGetSeconds(group.timeRange.duration)
            let end = (dur.isFinite && dur > 0) ? (start + dur) : 0
            let titleItem = AVMetadataItem.metadataItems(
                from: group.items,
                filteredByIdentifier: .commonIdentifierTitle
            ).first
            let rawTitle = (try? await titleItem?.load(.stringValue))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title = rawTitle.isEmpty ? "Chapter \(idx + 1)" : rawTitle
            results.append((id: idx, title: title, startSeconds: start, endSeconds: end))
        }
        return results
    }
}

// MARK: - Persistent AVPlayer Coordinator & Wrapper

@MainActor
@Observable
final class AVPlayerCoordinator {
    let controller: AVPlayerViewController
    private var player: AVPlayer
    private var timeObserver: Any?
    private var cancellables = Set<AnyCancellable>()
    private var trackSelectionTask: Task<Void, Never>?
    private var chapterLoadTask: Task<Void, Never>?
    private var dialogueBoostTask: Task<Void, Never>?
    private var accessLogTask: Task<Void, Never>?
    private var mediaStatsTask: Task<Void, Never>?
    private var avAudioGroup: AVMediaSelectionGroup?
    private var avAudioOptions: [AVMediaSelectionOption] = []
    private var avSubtitleGroup: AVMediaSelectionGroup?
    private var avSubtitleOptions: [AVMediaSelectionOption] = []
    private var chapterLoader: AVChapterLoader?
    private var loadedURL: URL?
    private weak var boundViewModel: PlayerViewModel?

    init() {
        let vc = AVPlayerViewController()
        vc.showsPlaybackControls = false
        vc.view.backgroundColor = .black
        vc.view.isOpaque = true

        let player = AVPlayer()
        vc.player = player

        self.controller = vc
        self.player = player
    }

    func load(url: URL, viewModel: PlayerViewModel) {
        boundViewModel = viewModel
        controller.view.backgroundColor = .black
        controller.videoGravity = Self.avVideoGravity(for: viewModel.aspectRatioMode)

        if loadedURL == url && player.currentItem != nil {
            return
        }

        clearObservers()
        loadedURL = url
        chapterLoader = AVChapterLoader(url: url)
        viewModel.playbackError = nil
        viewModel.onBufferingStarted()
        viewModel.beginStartupTimeoutWatch()

        AuraAudioSessionCoordinator.configurePlaybackSession()
        var initialStats = PlaybackStats()
        initialStats.activeEngine = "AVPlayer"
        if let container = AuraSourceInfoBuilder.safeContainerFormat(from: url.path)
            ?? AuraSourceInfoBuilder.safeContainerFormat(from: viewModel.selectedStream?.behaviorHints?.filename) {
            initialStats.containerFormat = container
        }
        viewModel.telemetry.update(initialStats)
        if viewModel.streamEngineLabel != "AVPlayer" {
            viewModel.streamEngineLabel = "AVPlayer"
        }
        let playerItem = AVPlayerItem(url: url)
        AuraDisplayCriteriaManager.shared.applyForAVAsset(
            playerItem.asset,
            matchContentFrameRate: viewModel.matchContentFrameRate
        )
        switch viewModel.bufferAheadMode {
        case "Extended":
            playerItem.preferredForwardBufferDuration = 180
        case "Unlimited":
            playerItem.preferredForwardBufferDuration = 0
        default:
            playerItem.preferredForwardBufferDuration = 40
        }

        player.replaceCurrentItem(with: playerItem)

        let interval = CMTime(seconds: 0.25, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, let vm = self.boundViewModel else { return }
                let current = CMTimeGetSeconds(time)
                let total = CMTimeGetSeconds(self.player.currentItem?.duration ?? .zero)
                guard current.isFinite else { return }

                let loadedRanges = self.player.currentItem?.loadedTimeRanges.compactMap { $0.timeRangeValue } ?? []
                let bufferedAhead = loadedRanges
                    .filter { current >= CMTimeGetSeconds($0.start) && current <= CMTimeGetSeconds($0.end) }
                    .map { CMTimeGetSeconds($0.end) - current }
                    .max() ?? 0

                vm.onTimeUpdate(current: current, total: total, bufferedTime: current + max(0, bufferedAhead))

                if vm.showLiveStatsHUD || vm.showInfoPanel {
                    var stats = vm.telemetry.stats
                    stats.activeEngine = "AVPlayer"
                    stats.forwardBuffer = bufferedAhead > 0 ? String(format: "%.1f s", bufferedAhead) : "—"
                    vm.telemetry.update(stats)

                    if self.accessLogTask == nil, let currentItem = self.player.currentItem {
                        self.accessLogTask = Task { @MainActor [weak self, weak vm, weak currentItem] in
                            defer { self?.accessLogTask = nil }
                            guard let currentItem else { return }
                            let metrics = await Self.fetchAccessLogMetrics(for: currentItem)
                            guard !Task.isCancelled,
                                  let self,
                                  let vm,
                                  self.player.currentItem === currentItem,
                                  (vm.showLiveStatsHUD || vm.showInfoPanel) else {
                                return
                            }
                            let updated = Self.applyingAccessLogMetrics(
                                droppedFrames: metrics.droppedFrames,
                                observedBitrate: metrics.observedBitrate,
                                to: vm.telemetry.stats
                            )
                            vm.telemetry.update(updated)
                        }
                    }
                }
            }
        }

        playerItem.publisher(for: \.isPlaybackBufferEmpty)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] empty in
                MainActor.assumeIsolated {
                    guard let self, self.player.currentItem === playerItem else { return }
                    if empty { self.boundViewModel?.onBufferingStarted() }
                }
            }
            .store(in: &cancellables)

        playerItem.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                MainActor.assumeIsolated {
                    guard let self, self.player.currentItem === playerItem, let vm = self.boundViewModel else { return }
                    switch status {
                    case .readyToPlay:
                        self.applyPreferredAVTracks(to: playerItem, viewModel: vm)
                        self.applyDialogueBoost(to: playerItem, enabled: vm.dialogueBoostEnabled)
                        self.inspectAVMediaStats(for: playerItem, viewModel: vm)
                        let durationSeconds = CMTimeGetSeconds(playerItem.duration)
                        vm.onTransportPlaying(duration: durationSeconds, hasFirstFrame: true)
                        self.loadChaptersIfAvailable(durationSeconds: durationSeconds, viewModel: vm)
                    case .failed:
                        let msg = playerItem.error?.localizedDescription ?? "Unable to load this stream."
                        _ = vm.handleStreamFailureOrFatalStall(reason: msg)
                    default: break
                    }
                }
            }
            .store(in: &cancellables)

        playerItem.publisher(for: \.isPlaybackLikelyToKeepUp)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] ready in
                MainActor.assumeIsolated {
                    guard let self, self.player.currentItem === playerItem, ready, let vm = self.boundViewModel else { return }
                    if vm.hasStartedPlayback {
                        vm.onBufferingEnded()
                    }
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: playerItem)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.player.currentItem === playerItem, let vm = self.boundViewModel else { return }
                    vm.handlePlaybackEnded()
                }
            }
            .store(in: &cancellables)

        let resume = viewModel.resumeFromTime
        if resume > 0 {
            viewModel.resumeFromTime = 0
            player.seek(to: CMTime(seconds: resume, preferredTimescale: 1)) { [weak self] finished in
                Task { @MainActor in
                    guard let self, self.player.currentItem === playerItem else { return }
                    if finished {
                        self.boundViewModel?.markStartupSeekCompleted()
                    }
                }
            }
        } else {
            viewModel.markStartupSeekCompleted()
        }

        player.play()
    }

    func syncPlayState(shouldPlay: Bool, rate: Float) {
        if shouldPlay {
            player.rate = rate
        } else if loadedURL != nil {
            player.pause()
        }
    }

    func seek(to seconds: Double) {
        let target = CMTime(seconds: seconds, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            Task { @MainActor in
                guard finished, let self else { return }
                self.boundViewModel?.onBufferingEnded()
                if self.boundViewModel?.isPlaying == true, self.player.rate == 0 {
                    self.player.play()
                }
            }
        }
    }

    func setPlaybackRate(_ rate: Float, isPlaying: Bool) {
        if isPlaying {
            player.rate = rate
        }
    }

    func setAspectRatio(_ mode: AspectRatioMode) {
        controller.videoGravity = Self.avVideoGravity(for: mode)
    }

    func setDialogueBoostEnabled(_ enabled: Bool) {
        guard let item = player.currentItem else { return }
        applyDialogueBoost(to: item, enabled: enabled)
    }

    /// Selects an AVPlayer audio track in place without recreating AVPlayer or resetting playback position.
    func selectAudioTrack(_ trackId: Int) {
        guard let item = player.currentItem,
              let group = avAudioGroup,
              avAudioOptions.indices.contains(trackId) else { return }
        let option = avAudioOptions[trackId]
        let current = item.currentMediaSelection.selectedMediaOption(in: group)
        if current != option {
            item.select(option, in: group)
        }
        if let vm = boundViewModel {
            inspectAVMediaStats(for: item, viewModel: vm)
        }
    }

    /// Selects an AVPlayer embedded subtitle track (or turns subtitles off for trackId < 0)
    /// in place without recreating AVPlayer or resetting playback position.
    func selectSubtitleTrack(_ trackId: Int) {
        guard let item = player.currentItem,
              let group = avSubtitleGroup else { return }
        if trackId < 0 {
            if item.currentMediaSelection.selectedMediaOption(in: group) != nil {
                item.select(nil, in: group)
            }
            return
        }
        guard avSubtitleOptions.indices.contains(trackId) else { return }
        let option = avSubtitleOptions[trackId]
        if item.currentMediaSelection.selectedMediaOption(in: group) != option {
            item.select(option, in: group)
        }
    }

    func refreshTelemetrySnapshot() {
        guard let item = player.currentItem, let vm = boundViewModel else { return }
        inspectAVMediaStats(for: item, viewModel: vm)
    }

    private func inspectAVMediaStats(for item: AVPlayerItem, viewModel: PlayerViewModel) {
        mediaStatsTask?.cancel()
        let asset = item.asset
        let fallbackPath = loadedURL?.path
        mediaStatsTask = Task { @MainActor [weak self, weak item, weak viewModel] in
            var stats = viewModel?.telemetry.stats ?? PlaybackStats()
            stats.activeEngine = "AVPlayer"

            if let container = AuraSourceInfoBuilder.safeContainerFormat(from: fallbackPath)
                ?? AuraSourceInfoBuilder.safeContainerFormat(from: viewModel?.selectedStream?.behaviorHints?.filename) {
                stats.containerFormat = container
            }

            if let videoTrack = try? await asset.loadTracks(withMediaType: .video).first {
                guard !Task.isCancelled else { return }
                if let size = try? await videoTrack.load(.naturalSize), size.width > 0, size.height > 0 {
                    stats.resolution = "\(Int(abs(size.width).rounded()))x\(Int(abs(size.height).rounded()))"
                }
                if let nominalRate = try? await videoTrack.load(.nominalFrameRate), nominalRate > 0 {
                    let fpsString = String(format: "%.2f fps", Double(nominalRate))
                    stats.sourceFrameRate = fpsString
                    stats.observedFPS = fpsString
                }
                if let dataRate = try? await videoTrack.load(.estimatedDataRate), dataRate > 0 {
                    stats.videoBitrate = String(format: "%.1f Mbps", Double(dataRate) / 1_000_000.0)
                }
                if let formats = try? await videoTrack.load(.formatDescriptions), let desc = formats.first {
                    let fourCC = Self.fourCCString(CMFormatDescriptionGetMediaSubType(desc))
                    let mappedVideo = Self.videoCodecDisplayName(for: fourCC)
                    if let mappedVideo {
                        stats.videoCodec = mappedVideo.codec
                        if let dvStatus = mappedVideo.dolbyVisionStatus {
                            stats.dynamicRange = "Dolby Vision"
                            stats.dolbyVisionStatus = dvStatus
                        }
                    }
                    if stats.dynamicRange == "—",
                       let transfer = CMFormatDescriptionGetExtension(
                        desc,
                        extensionKey: kCMFormatDescriptionExtension_TransferFunction
                       ) as? String {
                        if transfer == (kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String) {
                            stats.dynamicRange = "HDR10"
                        } else if transfer == (kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String) {
                            stats.dynamicRange = "HLG"
                        } else {
                            stats.dynamicRange = "SDR"
                        }
                    }
                }
            }

            if let audioTrack = try? await asset.loadTracks(withMediaType: .audio).first {
                guard !Task.isCancelled else { return }
                if let audioRate = try? await audioTrack.load(.estimatedDataRate), audioRate > 0 {
                    stats.audioBitrate = audioRate >= 1_000_000
                        ? String(format: "%.2f Mbps", Double(audioRate) / 1_000_000.0)
                        : "\(Int((Double(audioRate) / 1000.0).rounded())) kbps"
                }
                if let formats = try? await audioTrack.load(.formatDescriptions), let desc = formats.first {
                    let fourCC = Self.fourCCString(CMFormatDescriptionGetMediaSubType(desc))
                    if let mappedAudio = Self.audioCodecDisplayName(for: fourCC) {
                        stats.audioCodec = mappedAudio
                    }
                    if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee,
                       asbd.mChannelsPerFrame > 0,
                       let layout = AuraAudioTrackFormatter.channelLayoutLabel(for: Int(asbd.mChannelsPerFrame)) {
                        stats.audioChannels = layout
                    }
                }
            }

            guard !Task.isCancelled, let self, let item, let viewModel, self.player.currentItem === item else { return }
            if viewModel.streamEngineLabel != "AVPlayer" {
                viewModel.streamEngineLabel = "AVPlayer"
            }
            if stats.resolution != "—" && viewModel.streamResolutionLabel != stats.resolution {
                viewModel.streamResolutionLabel = stats.resolution
            }
            if stats.dynamicRange != "—" && viewModel.streamDynamicRangeLabel != stats.dynamicRange {
                viewModel.streamDynamicRangeLabel = stats.dynamicRange
            }
            viewModel.telemetry.update(stats)
        }
    }

    private static func fourCCString(_ code: FourCharCode) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF),
            UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF),
            UInt8(code & 0xFF)
        ]
        return String(bytes: bytes, encoding: .ascii)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private static func videoCodecDisplayName(for fourCC: String) -> (codec: String, dolbyVisionStatus: String?)? {
        switch fourCC.lowercased() {
        case "hvc1", "hev1": return ("HEVC", nil)
        case "dvh1", "dvhe": return ("HEVC", "Active")
        case "dva1", "dvav": return ("H.264", "Active")
        case "avc1", "avc3": return ("H.264", nil)
        case "av01": return ("AV1", nil)
        case "vp09": return ("VP9", nil)
        default: return fourCC.isEmpty ? nil : (fourCC.uppercased(), nil)
        }
    }

    private static func audioCodecDisplayName(for fourCC: String) -> String? {
        switch fourCC.lowercased() {
        case "ec-3": return "Dolby Digital Plus"
        case "ac-3": return "Dolby Digital"
        case "aac", "mp4a": return "AAC"
        case "flac": return "FLAC"
        case "opus": return "Opus"
        case "lpcm": return "PCM"
        case "mlpa": return "TrueHD"
        case "dtsc", "dtsh", "dtsl", "dtse": return "DTS"
        default: return fourCC.isEmpty ? nil : fourCC.uppercased()
        }
    }

    private func applyDialogueBoost(to item: AVPlayerItem, enabled: Bool) {
        dialogueBoostTask?.cancel()
        guard enabled else {
            item.audioMix = nil
            return
        }
        let asset = item.asset
        dialogueBoostTask = Task { @MainActor [weak self, weak item] in
            let mix = await DialogueBoostConfiguration.makeAVPlayerAudioMix(for: asset, enabled: true)
            guard !Task.isCancelled, let self, let item, self.player.currentItem === item else { return }
            item.audioMix = mix
        }
    }

    private func applyPreferredAVTracks(to item: AVPlayerItem, viewModel: PlayerViewModel) {
        let seriesPref = viewModel.mediaType == "series" ? viewModel.activeSeriesPlaybackPreference : nil
        let targetAudio = viewModel.preferredAudioLanguage
        let explicitSubOff = seriesPref?.subtitleLanguage?.lowercased() == "off"
        let targetSubtitle = (seriesPref?.subtitleLanguage?.isEmpty == false && !explicitSubOff)
            ? seriesPref!.subtitleLanguage!
            : (viewModel.preferredSubtitleLanguage.isEmpty ? "ar" : viewModel.preferredSubtitleLanguage)
        let allowAutoSub = !explicitSubOff && viewModel.subtitleAutoMode != "Off" && viewModel.selectedExternalSubtitle == nil

        trackSelectionTask?.cancel()
        trackSelectionTask = Task { @MainActor [weak self, weak item, weak viewModel] in
            guard let self, let item, let viewModel else { return }
            if let audioGroup = try? await item.asset.loadMediaSelectionGroup(for: .audible) {
                guard !Task.isCancelled, self.player.currentItem === item else { return }
                self.avAudioGroup = audioGroup
                self.avAudioOptions = audioGroup.options

                let mappedTracks: [MediaTrack] = audioGroup.options.enumerated().map { idx, opt in
                    let langCode = opt.locale?.language.languageCode?.identifier ?? opt.extendedLanguageTag
                    return MediaTrack(
                        id: idx,
                        name: opt.displayName,
                        language: langCode,
                        isDefault: idx == 0,
                        rawName: opt.displayName
                    )
                }
                viewModel.availableAudioTracks = mappedTracks

                let audioHint = seriesPref?.audioTrackNameHint?.trimmingCharacters(in: .whitespacesAndNewlines)
                let chosen = audioGroup.options.first(where: { opt in
                    guard let audioHint, !audioHint.isEmpty else { return false }
                    let code = opt.locale?.language.languageCode?.identifier ?? opt.extendedLanguageTag
                    return opt.displayName.localizedCaseInsensitiveCompare(audioHint) == .orderedSame
                        && SubtitleLanguageMatcher.matches(code: code, name: opt.displayName, preferred: targetAudio)
                }) ?? audioGroup.options.first(where: { opt in
                    let code = opt.locale?.language.languageCode?.identifier ?? opt.extendedLanguageTag
                    return SubtitleLanguageMatcher.matches(code: code, name: opt.displayName, preferred: targetAudio)
                })
                if let chosen {
                    item.select(chosen, in: audioGroup)
                    if let chosenIdx = audioGroup.options.firstIndex(of: chosen) {
                        viewModel.selectedAudioTrackId = chosenIdx
                    }
                } else if let currentSelected = item.currentMediaSelection.selectedMediaOption(in: audioGroup),
                          let currentIdx = audioGroup.options.firstIndex(of: currentSelected) {
                    viewModel.selectedAudioTrackId = currentIdx
                } else if let firstTrack = mappedTracks.first {
                    viewModel.selectedAudioTrackId = firstTrack.id
                }
            }
            if !Task.isCancelled, let legGroup = try? await item.asset.loadMediaSelectionGroup(for: .legible) {
                guard !Task.isCancelled, self.player.currentItem === item else { return }
                self.avSubtitleGroup = legGroup
                self.avSubtitleOptions = legGroup.options

                let mappedSubs: [MediaTrack] = legGroup.options.enumerated().map { idx, opt in
                    let langCode = opt.locale?.language.languageCode?.identifier ?? opt.extendedLanguageTag
                    let isSDH = opt.hasMediaCharacteristic(.describesMusicAndSoundForAccessibility)
                        || opt.hasMediaCharacteristic(.transcribesSpokenDialogForAccessibility)
                    let isForced = opt.hasMediaCharacteristic(.containsOnlyForcedSubtitles)
                    return MediaTrack(
                        id: idx,
                        name: opt.displayName,
                        language: langCode,
                        isDefault: false,
                        isHearingImpaired: isSDH,
                        isForced: isForced,
                        rawName: opt.displayName
                    )
                }
                viewModel.availableSubtitleTracks = mappedSubs

                if allowAutoSub {
                    let subHint = seriesPref?.subtitleTrackNameHint?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let chosenSub = legGroup.options.first(where: { opt in
                        guard let subHint, !subHint.isEmpty else { return false }
                        let code = opt.locale?.language.languageCode?.identifier ?? opt.extendedLanguageTag
                        return opt.displayName.localizedCaseInsensitiveCompare(subHint) == .orderedSame
                            && SubtitleLanguageMatcher.matches(code: code, name: opt.displayName, preferred: targetSubtitle)
                    }) ?? legGroup.options.first(where: { opt in
                        let code = opt.locale?.language.languageCode?.identifier ?? opt.extendedLanguageTag
                        return SubtitleLanguageMatcher.matches(code: code, name: opt.displayName, preferred: targetSubtitle)
                    }) ?? ((seriesPref?.subtitleLanguage?.isEmpty ?? true)
                        ? legGroup.options.first(where: { opt in
                            let code = opt.locale?.language.languageCode?.identifier ?? opt.extendedLanguageTag
                            return SubtitleLanguageMatcher.isArabic(code: code, name: opt.displayName)
                        })
                        : nil)
                    if let chosenSub {
                        item.select(chosenSub, in: legGroup)
                        if let chosenIdx = legGroup.options.firstIndex(of: chosenSub) {
                            viewModel.syncEngineSelectedEmbeddedTrack(chosenIdx)
                        }
                    }
                } else if explicitSubOff || viewModel.selectedExternalSubtitle != nil {
                    item.select(nil, in: legGroup)
                }
            }
        }
    }

    private func loadChaptersIfAvailable(durationSeconds: Double, viewModel: PlayerViewModel) {
        guard let loader = chapterLoader else { return }
        chapterLoadTask?.cancel()
        chapterLoadTask = Task { @MainActor [weak self, weak viewModel] in
            let rawChapters = await loader.loadChapters()
            guard let self, let viewModel, !Task.isCancelled, self.chapterLoader != nil else { return }
            let mapped = rawChapters.map {
                AuraMediaChapter(
                    id: $0.id,
                    title: $0.title,
                    startSeconds: $0.startSeconds,
                    endSeconds: $0.endSeconds
                )
            }
            if !mapped.isEmpty {
                viewModel.updateMediaChapters(mapped, duration: durationSeconds)
            }
        }
    }

    func stop() {
        chapterLoader = nil
        dialogueBoostTask?.cancel()
        dialogueBoostTask = nil
        trackSelectionTask?.cancel()
        trackSelectionTask = nil
        chapterLoadTask?.cancel()
        chapterLoadTask = nil
        clearObservers()
        loadedURL = nil
        player.rate = 0
        player.pause()
        player.replaceCurrentItem(with: nil)
        AuraDisplayCriteriaManager.shared.resetDisplayCriteria()
        boundViewModel = nil
    }

    private func clearObservers() {
        dialogueBoostTask?.cancel()
        dialogueBoostTask = nil
        trackSelectionTask?.cancel()
        trackSelectionTask = nil
        chapterLoadTask?.cancel()
        chapterLoadTask = nil
        accessLogTask?.cancel()
        accessLogTask = nil
        mediaStatsTask?.cancel()
        mediaStatsTask = nil
        avAudioGroup = nil
        avAudioOptions = []
        avSubtitleGroup = nil
        avSubtitleOptions = []
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        cancellables.removeAll()
    }

    @MainActor
    private static func fetchAccessLogMetrics(for item: AVPlayerItem) async -> (droppedFrames: Int?, observedBitrate: Double?) {
        await withCheckedContinuation { continuation in
            item.fetchAccessLog { accessLog in
                let lastEvent = accessLog?.events.last
                continuation.resume(returning: (lastEvent?.numberOfDroppedVideoFrames, lastEvent?.observedBitrate))
            }
        }
    }

    nonisolated static func applyingAccessLogMetrics(
        droppedFrames: Int?,
        observedBitrate: Double?,
        to stats: PlaybackStats
    ) -> PlaybackStats {
        var updated = stats
        if let droppedFrames {
            updated.droppedFrames = droppedFrames
        }
        if let observedBitrate, observedBitrate > 0 {
            updated.throughput = String(format: "%.1f Mbps", observedBitrate / 1_000_000.0)
        }
        return updated
    }

    private static func avVideoGravity(for mode: AspectRatioMode) -> AVLayerVideoGravity {
        switch mode {
        case .fit: return .resizeAspect
        case .fill: return .resizeAspectFill
        case .stretch: return .resize
        }
    }
}

struct AVPlayerViewWrapper: UIViewControllerRepresentable {
    let avCoordinator: AVPlayerCoordinator

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        avCoordinator.controller.showsPlaybackControls = false
        avCoordinator.controller.view.backgroundColor = .black
        avCoordinator.controller.view.isOpaque = true
        avCoordinator.controller.view.isUserInteractionEnabled = false
        return avCoordinator.controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.showsPlaybackControls {
            controller.showsPlaybackControls = false
        }
        if controller.view.backgroundColor != .black {
            controller.view.backgroundColor = .black
        }
        if controller.view.isUserInteractionEnabled {
            controller.view.isUserInteractionEnabled = false
        }
    }
}

private struct PlayerErrorActionButton: View {
    let title: String
    let isPrimary: Bool
    let action: () -> Void

    var body: some View {
        AuraNativeCapsuleButton(title: title, prominent: isPrimary, action: action)
            .controlSize(.small)
    }
}

private struct FloatingPlayerActionOverlayView: View {
    let viewModel: PlayerViewModel
    let bottomPadding: CGFloat

    var body: some View {
        VStack {
            Spacer()
            AuraNativeGlassActionGroup(spacing: 20) {
                if viewModel.showSkipIntroPill {
                    FloatingSkipPillButton(
                        title: "Skip Intro",
                        icon: "forward.fill",
                        shouldAutoFocus: !viewModel.isHUDVisible
                    ) {
                        viewModel.skipIntro()
                    }
                    .focusSection()
                }

                Spacer()

                if viewModel.mediaType == "series",
                   viewModel.showUpNextOverlay,
                   let nextEp = viewModel.nextEpisode {
                    FloatingEndOfEpisodeCard(
                        episode: nextEp,
                        fallbackBackdropPath: viewModel.backdropPath,
                        isSleepAtEndOfEpisode: viewModel.sleepTimerOption == -1,
                        shouldAutoFocus: !viewModel.isHUDVisible && !viewModel.showSkipIntroPill,
                        onPrimaryAction: {
                            viewModel.playNextEpisodeNow()
                        },
                        onDismiss: { viewModel.dismissUpNext() }
                    )
                    .focusSection()
                } else if viewModel.showSkipCreditsPill {
                    FloatingSkipPillButton(
                        title: "Skip Credits",
                        icon: "forward.end.fill",
                        shouldAutoFocus: !viewModel.isHUDVisible && !viewModel.showSkipIntroPill
                    ) {
                        viewModel.skipCredits()
                    }
                    .focusSection()
                }
            }
            .padding(.horizontal, 70)
            .padding(.bottom, bottomPadding)
            .animation(.easeOut(duration: 0.18), value: bottomPadding)
        }
    }
}

private struct FloatingSkipPillButton: View {
    let title: String
    let icon: String
    let shouldAutoFocus: Bool
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        AuraNativeCapsuleButton(title: title, systemImage: icon, action: action)
            .focused($isFocused)
            .task(id: shouldAutoFocus) {
                guard shouldAutoFocus else { return }
                await Task.yield()
                if !Task.isCancelled && shouldAutoFocus {
                    isFocused = true
                }
            }
    }
}

private struct FloatingEndOfEpisodeCard: View {
    let episode: TMDBEpisode
    var fallbackBackdropPath: String? = nil
    let isSleepAtEndOfEpisode: Bool
    let shouldAutoFocus: Bool
    let onPrimaryAction: () -> Void
    let onDismiss: () -> Void

    @FocusState private var focusedButton: EndCardFocus?

    private enum EndCardFocus: Hashable {
        case primary
        case dismiss
    }

    var body: some View {
        HStack(spacing: 16) {
            // Sleek Apple TV+ style Up Next card (tapping card launches pre-fetched episode immediately; NO countdown)
            Button(action: onPrimaryAction) {
                HStack(spacing: 16) {
                    ZStack(alignment: .center) {
                        let candidateURLs = AuraArtworkURLBuilder.candidateURLs(
                            paths: [episode.stillPath, fallbackBackdropPath],
                            role: .upNextThumbnail
                        )
                        if let url = candidateURLs.first {
                            AuraCachedImage(
                                url: url,
                                role: .upNextThumbnail,
                                targetSize: CGSize(width: 176, height: 99),
                                crossfadeDuration: 0.22,
                                fallbackURLs: Array(candidateURLs.dropFirst())
                            ) { image in
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 176, height: 99)
                                    .clipped()
                            } placeholder: {
                                thumbnailPlaceholder
                            }
                        } else {
                            thumbnailPlaceholder
                        }

                        Image(systemName: "play.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Color.black.opacity(0.62), in: Circle())
                    }
                    .frame(width: 176, height: 99)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 6) {
                        Text("UP NEXT · S\(episode.seasonNumber) • E\(episode.episodeNumber)")
                            .font(.system(size: 14, weight: .bold))
                            .tracking(1.4)
                            .foregroundStyle(.secondary)

                        Text(episode.name)
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)

                        if isSleepAtEndOfEpisode {
                            Text("Sleep After Episode")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 240, alignment: .leading)
                }
                .padding(8)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.roundedRectangle)
            .focused($focusedButton, equals: .primary)

            AuraNativeCircleButton(
                systemImage: AuraSymbols.dismiss,
                accessibilityTitle: "Dismiss",
                action: onDismiss
            )
            .controlSize(.small)
            .focused($focusedButton, equals: .dismiss)
        }
        .task(id: shouldAutoFocus) {
            guard shouldAutoFocus else { return }
            await Task.yield()
            if !Task.isCancelled && shouldAutoFocus {
                focusedButton = .primary
            }
        }
    }

    private var thumbnailPlaceholder: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.auraCardSurface)
            .frame(width: 176, height: 99)
    }
}

// MARK: - Apple TV+ Cinematic "Up Next" PiP Backdrop & Interactive Outro Screen

private struct CinematicUpNextBackdropLayer: View {
    let artworkPath: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let artworkPath,
               let url = AuraArtworkURLBuilder.primaryURL(path: artworkPath, role: .ambientThemeBackdrop) {
                AuraCachedImage(
                    url: url,
                    role: .ambientThemeBackdrop,
                    targetSize: CGSize(width: 480, height: 270),
                    keepPreviousWhileLoading: true,
                    crossfadeDuration: 0.35
                ) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .blur(radius: 40)
                        .scaleEffect(1.08)
                        .ignoresSafeArea()
                } placeholder: {
                    Color.black.ignoresSafeArea()
                }
            }

            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.62), location: 0.0),
                    .init(color: Color.black.opacity(0.84), location: 0.55),
                    .init(color: Color.black.opacity(0.96), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        }
    }
}

private struct CinematicUpNextOverlayView: View {
    let viewModel: PlayerViewModel
    let episode: TMDBEpisode

    @State private var elapsedCountdown: Double = 0
    @FocusState private var focusedButton: UpNextFocusTarget?

    private enum UpNextFocusTarget: Hashable {
        case playNext
        case watchCredits
    }

    private var totalCountdown: Double {
        viewModel.upNextAutoPlayDurationSeconds
    }

    private var progressFraction: Double {
        guard totalCountdown > 0 else { return 0 }
        return min(max(elapsedCountdown / totalCountdown, 0), 1)
    }

    private var remainingSeconds: Int {
        guard totalCountdown > 0 else { return 0 }
        return max(0, Int(ceil(totalCountdown - elapsedCountdown)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Leave clear space for top-left 480x270 live PiP tile (y: 56..326)
            Spacer().frame(height: 374)

            VStack(alignment: .leading, spacing: 14) {
                Text("UP NEXT")
                    .font(.system(size: 16, weight: .bold))
                    .tracking(2.4)
                    .foregroundStyle(.white.opacity(0.72))

                Text("S\(episode.seasonNumber) • E\(episode.episodeNumber) — \(episode.name)")
                    .font(.system(size: 42, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                if let overview = episode.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.system(size: 22))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineSpacing(4)
                        .lineLimit(3)
                        .frame(maxWidth: 880, alignment: .leading)
                }

                AuraNativeGlassActionGroup(spacing: 20) {
                    Button {
                        viewModel.playNextEpisodeNow()
                    } label: {
                        HStack(spacing: 14) {
                            ZStack {
                                Circle()
                                    .stroke(.secondary.opacity(0.35), lineWidth: 3)
                                    .frame(width: 30, height: 30)

                                if totalCountdown > 0 {
                                    Circle()
                                        .trim(from: 0, to: progressFraction)
                                        .stroke(.primary, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                        .frame(width: 30, height: 30)
                                        .rotationEffect(.degrees(-90))
                                }

                                Image(systemName: AuraSymbols.play)
                                    .font(.system(size: 12, weight: .bold))
                            }

                            Text(
                                totalCountdown > 0
                                    ? "Play Next Episode · \(remainingSeconds)s"
                                    : "Play Next Episode"
                            )
                            .font(AuraTypography.actionLabel)
                            .lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .focused($focusedButton, equals: .playNext)

                    AuraNativeCapsuleButton(title: "Watch Credits", systemImage: AuraSymbols.trailer) {
                        viewModel.dismissUpNext()
                    }
                    .focused($focusedButton, equals: .watchCredits)
                }
                .padding(.top, 10)
            }
            .padding(.horizontal, 72)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .defaultFocus($focusedButton, .playNext)
        .onAppear {
            elapsedCountdown = 0
            focusedButton = .playNext
        }
        .task(id: episode.id) {
            elapsedCountdown = 0
            guard totalCountdown > 0 else { return }
            let step: Double = 0.1
            while !Task.isCancelled && viewModel.isCinematicUpNextActive {
                try? await Task.sleep(nanoseconds: 100_000_000)
                if Task.isCancelled || !viewModel.isCinematicUpNextActive { break }
                if viewModel.isPlaying {
                    elapsedCountdown += step
                    if elapsedCountdown >= totalCountdown {
                        viewModel.playNextEpisodeNow()
                        break
                    }
                }
            }
        }
    }
}

private struct ExitConfirmationToastView: View {
    let message: String?

    var body: some View {
        if let message, !message.isEmpty {
            VStack {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.uturn.backward.circle.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))

                    Text(message)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(Color.auraPopoverSurface, in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(Color.white.opacity(0.14), lineWidth: 1)
                )

                Spacer()
            }
            .padding(.top, 44)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }
}
