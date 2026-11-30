import Foundation
import XCTest
@testable import AuraTV

final class Phase3PlayerControlsTests: XCTestCase {

    // MARK: - 1. Intro & Credits Chapter Detection + Persistent Skip Windows

    func testChapterKeywordMatchingAndNormalizedNextChapterBoundaries() {
        let rawChapters = [
            AuraMediaChapter(id: 0, title: "Previously On", startSeconds: 0, endSeconds: 0),
            AuraMediaChapter(id: 1, title: "Opening Credits", startSeconds: 45, endSeconds: 0),
            AuraMediaChapter(id: 2, title: "Act I - Top Secret", startSeconds: 132, endSeconds: 0),
            AuraMediaChapter(id: 3, title: "Outro / End Credits", startSeconds: 1290, endSeconds: 0)
        ]

        let introWindow = PlaybackChapterHelper.resolveIntroWindow(
            chapters: rawChapters,
            mediaType: "series",
            totalDuration: 1350
        )
        XCTAssertNotNil(introWindow)
        XCTAssertEqual(introWindow?.isChapterBacked, true)
        XCTAssertEqual(introWindow?.startSeconds, 45)
        XCTAssertEqual(introWindow?.endSeconds, 132)
        XCTAssertEqual(introWindow?.targetSeconds, 132)

        // Ensure "Opening Credits" does NOT match as end credits and "Top Secret" does not match OP.
        let creditsWindow = PlaybackChapterHelper.resolveCreditsWindow(
            chapters: rawChapters,
            totalDuration: 1350
        )
        XCTAssertNotNil(creditsWindow)
        XCTAssertEqual(creditsWindow?.isChapterBacked, true)
        XCTAssertEqual(creditsWindow?.startSeconds, 1290)
        XCTAssertEqual(creditsWindow?.endSeconds, 1350)

        XCTAssertTrue(PlaybackChapterHelper.isIntroChapterTitle("OP"))
        XCTAssertTrue(PlaybackChapterHelper.isIntroChapterTitle("OP 01"))
        XCTAssertTrue(PlaybackChapterHelper.isIntroChapterTitle("Title Sequence"))
        XCTAssertFalse(PlaybackChapterHelper.isIntroChapterTitle("Top of the Morning"))
        XCTAssertFalse(PlaybackChapterHelper.isIntroChapterTitle("Cold Open"))

        XCTAssertTrue(PlaybackChapterHelper.isCreditsChapterTitle("ED"))
        XCTAssertTrue(PlaybackChapterHelper.isCreditsChapterTitle("ED 1"))
        XCTAssertTrue(PlaybackChapterHelper.isCreditsChapterTitle("Ending"))
        XCTAssertFalse(PlaybackChapterHelper.isCreditsChapterTitle("Opening Credits"))
        XCTAssertFalse(PlaybackChapterHelper.isCreditsChapterTitle("Extended Cut"))
    }

    func testFallbackIntroWindowRemainsActivePastSixtySecondsWithNoCountdown() {
        let fallbackIntro = PlaybackChapterHelper.resolveIntroWindow(
            chapters: [],
            mediaType: "series",
            totalDuration: 2700
        )
        XCTAssertNotNil(fallbackIntro)
        XCTAssertEqual(fallbackIntro?.isChapterBacked, false)
        XCTAssertEqual(fallbackIntro?.startSeconds, 5)
        XCTAssertEqual(fallbackIntro?.endSeconds, 180)
        XCTAssertTrue(fallbackIntro?.contains(75) == true)
        XCTAssertTrue(fallbackIntro?.contains(165) == true)
        XCTAssertFalse(fallbackIntro?.contains(181) == true)

        let targetAtTwenty = PlaybackChapterHelper.introSkipTarget(
            for: fallbackIntro!,
            currentTime: 20,
            totalDuration: 2700
        )
        XCTAssertEqual(targetAtTwenty, 105)

        let targetAtSeventyFive = PlaybackChapterHelper.introSkipTarget(
            for: fallbackIntro!,
            currentTime: 75,
            totalDuration: 2700
        )
        XCTAssertEqual(targetAtSeventyFive, 160)
    }

    @MainActor
    func testPlayerViewModelSkipIntroPersistentUnlimitedAndCreditsSimultaneousWithUpNext() {
        let vm = PlayerViewModel()
        let nextEp = TMDBEpisode(
            id: 202,
            episodeNumber: 2,
            seasonNumber: 1,
            name: "Second Chapter",
            overview: nil,
            stillPath: nil,
            airDate: nil,
            runtime: 45,
            voteAverage: nil
        )
        vm.configure(
            url: URL(string: "https://example.com/ep1.mkv")!,
            title: "Test Series",
            backdropPath: nil,
            posterPath: nil,
            tmdbId: 999,
            mediaType: "series",
            seasonNumber: 1,
            episodeNumber: 1,
            nextEpisode: nextEp
        )
        vm.skipIntroMode = "Skip After Delay"
        vm.skipCreditsMode = "Show Button"
        vm.nextEpisodeBehavior = "On · 10 s"
        vm.onTransportPlaying(duration: 2700, hasFirstFrame: true)

        // Remains active past 60s and well into 150s with nil countdown label
        vm.onTimeUpdate(current: 68, total: 2700)
        XCTAssertTrue(vm.showSkipIntroPill)
        XCTAssertNil(vm.timeline.skipIntroCountdownRemaining)

        vm.onTimeUpdate(current: 150, total: 2700)
        XCTAssertTrue(vm.showSkipIntroPill)
        XCTAssertNil(vm.timeline.skipIntroCountdownRemaining)

        // Respects Off setting
        vm.skipIntroMode = "Off"
        vm.onTimeUpdate(current: 151, total: 2700)
        XCTAssertFalse(vm.showSkipIntroPill)

        // End of episode: Skip Credits must NOT be suppressed when Up Next is visible
        vm.onTimeUpdate(current: 2645, total: 2700)
        XCTAssertTrue(vm.showUpNextOverlay)
        XCTAssertTrue(vm.showSkipCreditsPill)
    }

    @MainActor
    func testMovieSkipCreditsTriggersPostMovieRecommendationsOverlay() {
        let vm = PlayerViewModel()
        vm.configure(
            url: URL(string: "https://example.com/movie.mkv")!,
            title: "Test Movie",
            backdropPath: nil,
            posterPath: nil,
            tmdbId: 42,
            mediaType: "movie"
        )
        vm.onTransportPlaying(duration: 5400, hasFirstFrame: true)
        vm.onTimeUpdate(current: 5340, total: 5400)
        XCTAssertTrue(vm.showSkipCreditsPill)

        vm.skipCredits()
        XCTAssertTrue(vm.showPostMovieOverlay)
        XCTAssertFalse(vm.isPlaying)
    }

    // MARK: - 2. Double-Press Exit Confirmation State Machine

    func testExitConfirmationStateMachine() {
        var gate = ExitConfirmationState()

        // First press arms without exiting and shows confirmation state
        XCTAssertEqual(gate.evaluateMenuPress(now: 100.0, canExitImmediately: false), .armedToast)
        XCTAssertTrue(gate.isArmed(at: 100.0))

        // Second press within 2.5s confirms exit and disarms
        XCTAssertEqual(gate.evaluateMenuPress(now: 102.0, canExitImmediately: false), .confirmExit)
        XCTAssertFalse(gate.isArmed(at: 102.0))

        // Press after 2.5s elapses re-arms instead of exiting
        XCTAssertEqual(gate.evaluateMenuPress(now: 200.0, canExitImmediately: false), .armedToast)
        XCTAssertFalse(gate.isArmed(at: 202.6))
        XCTAssertEqual(gate.evaluateMenuPress(now: 202.6, canExitImmediately: false), .armedToast)
        XCTAssertTrue(gate.isArmed(at: 202.6))

        // Fatal error / immediate exit bypasses double-press requirement
        XCTAssertEqual(gate.evaluateMenuPress(now: 203.0, canExitImmediately: true), .confirmExit)
        XCTAssertFalse(gate.isArmed(at: 203.0))
    }

    @MainActor
    func testPlayerViewModelDoublePressExitAndFatalErrorBypass() {
        let vm = PlayerViewModel()
        vm.configure(
            url: URL(string: "https://example.com/video.mkv")!,
            title: "Test Feature",
            backdropPath: nil,
            posterPath: nil,
            tmdbId: 101,
            mediaType: "movie"
        )
        vm.onTransportPlaying(duration: 3600, hasFirstFrame: true)
        XCTAssertTrue(vm.hasStartedPlayback)
        XCTAssertTrue(vm.isPlaying)

        // First Menu press arms toast
        XCTAssertFalse(vm.evaluateFullscreenExitRequest(now: 500.0))
        XCTAssertEqual(vm.exitConfirmationMessage, "Press Menu again to exit")

        // Second Menu press within 2.5s exits and clears toast
        XCTAssertTrue(vm.evaluateFullscreenExitRequest(now: 501.4))
        XCTAssertNil(vm.exitConfirmationMessage)

        // Error state always exits in one press
        vm.playbackError = "Stream unavailable"
        XCTAssertTrue(vm.evaluateFullscreenExitRequest(now: 600.0))
    }

    // MARK: - 3. Startup Loading Overlay Gate Across Initial Resume Seek

    func testStartupLoadingGateWaitsForResumeSeekAndPlaybackAdvance() {
        var gate = StartupPlaybackGate()
        gate.reset(resumeFromTime: 1200)

        // Paused or transient playing before seek cannot dismiss overlay
        XCTAssertFalse(gate.canDismissLoadingOverlay(hasFirstFrameReady: true, isTransportPlaying: false))
        XCTAssertFalse(gate.canDismissLoadingOverlay(hasFirstFrameReady: true, isTransportPlaying: true))

        // Stale pre-seek 0s clock samples are ignored even after initial seek finishes
        gate.markInitialSeekCompleted()
        gate.recordClockSample(0.0, isTransportPlaying: true)
        gate.recordClockSample(0.4, isTransportPlaying: true)
        XCTAssertFalse(gate.canDismissLoadingOverlay(hasFirstFrameReady: true, isTransportPlaying: true))

        // Once clock lands at resumed position and advances >= 0.05s, overlay releases cleanly
        gate.recordClockSample(1200.0, isTransportPlaying: true)
        gate.recordClockSample(1200.12, isTransportPlaying: true)
        XCTAssertTrue(gate.canDismissLoadingOverlay(hasFirstFrameReady: false, isTransportPlaying: true))
    }

    @MainActor
    func testPlayerViewModelStartupOverlayStaysVisibleDuringInitialSeekAndReleasesOnAdvance() {
        let vm = PlayerViewModel()
        vm.configure(
            url: URL(string: "https://example.com/resume.mkv")!,
            title: "Resumed Movie",
            backdropPath: nil,
            posterPath: nil,
            logoPath: "/logo.png",
            tmdbId: 555,
            mediaType: "movie",
            resumeFrom: 1200
        )

        XCTAssertEqual(vm.logoPath, "/logo.png")
        XCTAssertTrue(vm.isBuffering)
        XCTAssertFalse(vm.hasStartedPlayback)

        // Transient paused event must NOT drop LoadingOverlayView
        vm.onTransportPaused(duration: 5400)
        XCTAssertFalse(vm.hasStartedPlayback)
        XCTAssertTrue(vm.isBuffering)

        // Transient playing before seek completion must NOT drop LoadingOverlayView
        vm.onTransportPlaying(duration: 5400, hasFirstFrame: false)
        vm.onTimeUpdate(current: 0.3, total: 5400)
        XCTAssertFalse(vm.hasStartedPlayback)
        XCTAssertTrue(vm.isBuffering)

        // Complete initial seek and advance frames at resumed timestamp
        vm.markStartupSeekCompleted()
        vm.onTimeUpdate(current: 1200.0, total: 5400)
        vm.onTimeUpdate(current: 1200.15, total: 5400)
        XCTAssertTrue(vm.hasStartedPlayback)
        XCTAssertFalse(vm.isBuffering)
    }
}
