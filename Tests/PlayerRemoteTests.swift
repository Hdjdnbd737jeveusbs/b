import XCTest

final class PlayerRemoteTests: XCTestCase {
    func testOpenNavigateAndCloseSubtitles() {
        let app = XCUIApplication()
        app.launchArguments = ["-screenshotTab", "PlayerHUD"]
        app.launch()
        let subtitles = app.buttons["hud-subtitles"]
        let style = app.buttons["hud-subtitleStyle"]
        let remote = XCUIRemote.shared
        waitForFocus(subtitles)
        remote.press(.right)
        waitForFocus(style)
        remote.press(.left)
        waitForFocus(subtitles)
        remote.press(.select)
        waitForFocus(app.buttons["search-subtitles"])
        remote.press(.down)
        let off = app.buttons["Off"]
        waitForFocus(off)
        remote.press(.select)
        XCTAssertTrue(off.exists)
        remote.press(.menu)
        waitForFocus(subtitles)
    }

    func testNativeControlGalleryFocusAndDimensions() {
        let app = XCUIApplication()
        app.launchArguments = ["-screenshotTab", "NativeControlGallery"]
        app.launch()

        let resumeButton = app.buttons["gallery-detail-resume"]
        let rewatchButton = app.buttons["gallery-detail-rewatch"]
        let trailerButton = app.buttons["gallery-detail-trailer"]
        let watchlistButton = app.buttons["gallery-detail-watchlist"]
        let watchedButton = app.buttons["gallery-detail-watched"]

        waitForFocus(resumeButton)

        let resumeFocusedFrame = resumeButton.frame
        let rewatchUnfocusedFrame = rewatchButton.frame
        let watchedUnfocusedFrame = watchedButton.frame

        let remote = XCUIRemote.shared
        remote.press(.right)
        waitForFocus(rewatchButton)
        let rewatchFocusedFrame = rewatchButton.frame

        remote.press(.right)
        waitForFocus(trailerButton)
        remote.press(.right)
        waitForFocus(watchlistButton)
        remote.press(.select)

        remote.press(.right)
        waitForFocus(watchedButton)
        let watchedFocusedFrame = watchedButton.frame

        let glassSampleFrame = app.buttons["gallery-style-glass"].frame
        let glassProminentSampleFrame = app.buttons["gallery-style-glassProminent"].frame
        let summary = "Gallery Frames — Resume(focused): \(resumeFocusedFrame), Rewatch(unfocused/focused): \(rewatchUnfocusedFrame)/\(rewatchFocusedFrame), Watched(unfocused/focused): \(watchedUnfocusedFrame)/\(watchedFocusedFrame), RegularGlass: \(glassSampleFrame), RegularGlassProminent: \(glassProminentSampleFrame)"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }

        XCTAssertGreaterThan(resumeFocusedFrame.width, 100)
        XCTAssertGreaterThanOrEqual(resumeFocusedFrame.height, 44)
        XCTAssertEqual(resumeFocusedFrame.height, rewatchFocusedFrame.height, accuracy: 8)
        XCTAssertEqual(watchedUnfocusedFrame.width, watchedUnfocusedFrame.height, accuracy: 6)
        XCTAssertEqual(watchedFocusedFrame.width, watchedFocusedFrame.height, accuracy: 6)

        let statusReadout = app.staticTexts["gallery-status-readout"]
        XCTAssertTrue(statusReadout.waitForExistence(timeout: 5))
    }

    func testMovieDetailActionBarAndMoreMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["-screenshotTab", "MovieDetail"]
        app.launch()

        let playButton = app.buttons["detail-play-button"]
        let rewatchButton = app.buttons["detail-rewatch-button"]
        let watchedButton = app.buttons["detail-watched-button"]
        let artworkButton = app.buttons["detail-artwork-button"]
        let moreMenu = app.descendants(matching: .any).matching(identifier: "detail-more-menu").firstMatch

        waitForFocus(playButton)
        let playFocusedFrame = playButton.frame
        let rewatchUnfocusedFrame = rewatchButton.frame
        let watchedUnfocusedFrame = watchedButton.frame

        let remote = XCUIRemote.shared
        remote.press(.right)
        waitForFocus(rewatchButton)
        let rewatchFocusedFrame = rewatchButton.frame

        remote.press(.right)
        waitForFocus(watchedButton)
        let watchedFocusedFrame = watchedButton.frame

        remote.press(.right)
        waitForFocus(artworkButton)

        remote.press(.right)
        waitForFocus(moreMenu)

        let summary = "Production MovieDetail Frames — Play(focused): \(playFocusedFrame), Rewatch(unfocused/focused): \(rewatchUnfocusedFrame)/\(rewatchFocusedFrame), Watched(unfocused/focused): \(watchedUnfocusedFrame)/\(watchedFocusedFrame), MoreMenu: \(moreMenu.frame)"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }

        XCTAssertGreaterThan(playFocusedFrame.width, 100)
        XCTAssertEqual(playFocusedFrame.height, rewatchFocusedFrame.height, accuracy: 8)
        XCTAssertEqual(watchedUnfocusedFrame.width, watchedUnfocusedFrame.height, accuracy: 6)
        XCTAssertEqual(watchedFocusedFrame.width, watchedFocusedFrame.height, accuracy: 6)

        // Activate native More Options menu and capture attachment
        remote.press(.select)
        let streamMenuOption = app.buttons["Choose Stream Source..."]
        XCTAssertTrue(streamMenuOption.waitForExistence(timeout: 8))

        let menuAttachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        menuAttachment.name = "MovieDetail_MoreOptionsMenu"
        menuAttachment.lifetime = .keepAlways
        add(menuAttachment)

        remote.press(.menu)
        waitForFocus(moreMenu)
    }

    func testSeriesDetailSeasonSelector() {
        let app = XCUIApplication()
        app.launchArguments = ["-screenshotTab", "SeriesDetail"]
        app.launch()

        let playButton = app.buttons["detail-play-button"]
        waitForFocus(playButton)

        let seasonSelector = app.descendants(matching: .any).matching(identifier: "series-season-selector").firstMatch
        XCTAssertTrue(seasonSelector.waitForExistence(timeout: 12))

        let remote = XCUIRemote.shared
        remote.press(.down)
        waitForFocus(seasonSelector)
        let collapsedFrame = seasonSelector.frame

        remote.press(.select)
        let season2Option = app.buttons["Season 2"]
        XCTAssertTrue(season2Option.waitForExistence(timeout: 8))

        let expandedAttachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        expandedAttachment.name = "SeriesDetail_SeasonSelectorExpanded"
        expandedAttachment.lifetime = .keepAlways
        add(expandedAttachment)

        remote.press(.down)
        remote.press(.select)

        let updatedSeasonPredicate = NSPredicate { _, _ in
            seasonSelector.exists && (seasonSelector.label.contains("Season 2") || (seasonSelector.value as? String)?.contains("Season 2") == true)
        }
        let updatedExp = XCTNSPredicateExpectation(predicate: updatedSeasonPredicate, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [updatedExp], timeout: 10), .completed)

        let summary = "Series Season Selector — collapsed: \(collapsedFrame), selected label: \(seasonSelector.label)"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }
    }

    private func waitForFocus(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let focused = NSPredicate { _, _ in element.exists && element.hasFocus }
        let condition = XCTNSPredicateExpectation(predicate: focused, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [condition], timeout: 12), .completed, file: file, line: line)
    }
}
