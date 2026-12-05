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
        let moreMenu = focusableControl(identifier: "detail-more-menu", fallbackLabel: "More Options", in: app)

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
        if !waitForFocusResult(moreMenu, in: app, context: "MovieDetail->MoreMenu") {
            XCTFail("Expected More Options menu to receive focus after moving right from Artwork")
        }

        let summary = "Production MovieDetail Frames — Play(focused): \(playFocusedFrame), Rewatch(unfocused/focused): \(rewatchUnfocusedFrame)/\(rewatchFocusedFrame), Watched(unfocused/focused): \(watchedUnfocusedFrame)/\(watchedFocusedFrame), MoreMenu: \(moreMenu.frame)"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }

        XCTAssertGreaterThan(playFocusedFrame.width, 100)
        XCTAssertEqual(playFocusedFrame.height, rewatchFocusedFrame.height, accuracy: 8)
        XCTAssertEqual(watchedUnfocusedFrame.width, watchedUnfocusedFrame.height, accuracy: 6)
        XCTAssertEqual(watchedFocusedFrame.width, watchedFocusedFrame.height, accuracy: 6)

        // Activate native More Options menu and capture attachment
        remote.press(.select)
        guard let streamMenuOption = waitForMenuOption(titled: "Choose Stream Source", exactMatch: false, in: app, timeout: 8) else {
            logAccessibilitySnapshot(in: app, context: "MovieDetail_MoreMenuOpened")
            XCTFail("Expected native More Options menu item 'Choose Stream Source...' to appear")
            return
        }
        XCTAssertTrue(streamMenuOption.exists)

        let menuAttachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        menuAttachment.name = "MovieDetail_MoreOptionsMenu"
        menuAttachment.lifetime = .keepAlways
        add(menuAttachment)

        remote.press(.menu)
        if !waitForFocusResult(moreMenu, in: app, context: "MovieDetail->DismissMoreMenu") {
            XCTFail("Expected focus to return to More Options menu on dismiss")
        }
    }

    func testSeriesDetailSeasonSelector() {
        let app = XCUIApplication()
        app.launchArguments = ["-screenshotTab", "SeriesDetail"]
        app.launch()

        let playButton = app.buttons["detail-play-button"]
        waitForFocus(playButton)

        let seasonSelector = focusableControl(identifier: "series-season-selector", fallbackLabel: nil, in: app)
        XCTAssertTrue(seasonSelector.waitForExistence(timeout: 12))

        let remote = XCUIRemote.shared
        remote.press(.down)
        if !waitForFocusResult(seasonSelector, in: app, context: "SeriesDetail->SeasonSelector") {
            XCTFail("Expected series-season-selector to receive focus when pressing down from Play")
        }
        let collapsedFrame = seasonSelector.frame

        remote.press(.select)
        guard let season2Option = waitForMenuOption(titled: "Season 2", exactMatch: true, in: app, timeout: 8) else {
            logAccessibilitySnapshot(in: app, context: "SeriesDetail_SeasonMenuOpened")
            XCTFail("Expected native Season 2 menu option to appear")
            return
        }
        XCTAssertTrue(season2Option.exists)

        let expandedAttachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        expandedAttachment.name = "SeriesDetail_SeasonSelectorExpanded"
        expandedAttachment.lifetime = .keepAlways
        add(expandedAttachment)

        remote.press(.down)
        remote.press(.select)

        let updatedSeasonPredicate = NSPredicate { _, _ in
            let current = self.focusableControl(identifier: "series-season-selector", fallbackLabel: nil, in: app)
            return current.exists && (current.label.contains("Season 2") || (current.value as? String)?.contains("Season 2") == true)
        }
        let updatedExp = XCTNSPredicateExpectation(predicate: updatedSeasonPredicate, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [updatedExp], timeout: 10), .completed)

        let summary = "Series Season Selector — collapsed: \(collapsedFrame), selected label: \(seasonSelector.label)"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }
    }

    private func focusableControl(identifier: String, fallbackLabel: String?, in app: XCUIApplication) -> XCUIElement {
        let buttonMatch = app.buttons[identifier]
        if buttonMatch.exists {
            return buttonMatch
        }
        if let fallbackLabel {
            let labelButton = app.buttons[fallbackLabel]
            if labelButton.exists {
                return labelButton
            }
        }
        let idMatches = app.descendants(matching: .any).matching(identifier: identifier)
        if idMatches.count > 1 {
            for idx in 0..<idMatches.count {
                let candidate = idMatches.element(boundBy: idx)
                if candidate.elementType == .button || candidate.elementType == .popUpButton || candidate.elementType == .menuButton {
                    return candidate
                }
            }
        }
        return app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func elementOrDescendantHasFocus(_ element: XCUIElement) -> Bool {
        guard element.exists else { return false }
        if element.hasFocus { return true }
        let focusedDescendant = element.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == true"))
            .firstMatch
        return focusedDescendant.exists
    }

    private func waitForFocus(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let focused = NSPredicate { _, _ in self.elementOrDescendantHasFocus(element) }
        let condition = XCTNSPredicateExpectation(predicate: focused, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [condition], timeout: 12), .completed, file: file, line: line)
    }

    private func waitForFocusResult(_ element: XCUIElement, in app: XCUIApplication, context: String) -> Bool {
        let focused = NSPredicate { _, _ in self.elementOrDescendantHasFocus(element) }
        let condition = XCTNSPredicateExpectation(predicate: focused, object: nil)
        let result = XCTWaiter.wait(for: [condition], timeout: 12)
        if result != .completed {
            logAccessibilitySnapshot(in: app, context: context)
            return false
        }
        return true
    }

    private func waitForMenuOption(titled title: String, exactMatch: Bool, in app: XCUIApplication, timeout: TimeInterval) -> XCUIElement? {
        let predicate = exactMatch
            ? NSPredicate(format: "label == %@ OR title == %@", title, title)
            : NSPredicate(format: "label CONTAINS[c] %@ OR title CONTAINS[c] %@", title, title)
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let button = exactMatch ? app.buttons[title] : app.buttons.matching(predicate).firstMatch
            if button.exists { return button }
            let menuItem = exactMatch ? app.menuItems[title] : app.menuItems.matching(predicate).firstMatch
            if menuItem.exists { return menuItem }
            let directCell = app.cells.matching(predicate).firstMatch
            if directCell.exists { return directCell }
            let containingCell = app.cells.containing(predicate).firstMatch
            if containingCell.exists { return containingCell }
            let staticText = exactMatch ? app.staticTexts[title] : app.staticTexts.matching(predicate).firstMatch
            if staticText.exists { return staticText }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return nil
    }

    private func logAccessibilitySnapshot(in app: XCUIApplication, context: String) {
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).allElementsBoundByIndex
        let focusedSummary = focused.map { "\($0.elementType.rawValue)(\($0.identifier)|\($0.label)|frame=\($0.frame))" }.joined(separator: "; ")
        print("[UI-DEBUG] \(context) focused=[\(focusedSummary)]")
        let buttons = app.buttons.allElementsBoundByIndex.prefix(20).map { "\($0.identifier)|\($0.label)|focus=\($0.hasFocus)|frame=\($0.frame)" }.joined(separator: "; ")
        print("[UI-DEBUG] \(context) buttons=[\(buttons)]")
        let others = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'detail-more-menu' OR identifier == 'series-season-selector'")).allElementsBoundByIndex
            .map { "\($0.elementType.rawValue):\($0.identifier)|\($0.label)|focus=\($0.hasFocus)|children=\($0.descendants(matching: .any).count)" }
            .joined(separator: "; ")
        print("[UI-DEBUG] \(context) targetIds=[\(others)]")
        let cells = app.cells.allElementsBoundByIndex.prefix(10).map { "\($0.identifier)|\($0.label)" }.joined(separator: "; ")
        print("[UI-DEBUG] \(context) cells=[\(cells)]")
    }
}
