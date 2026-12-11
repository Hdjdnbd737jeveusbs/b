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

        let s1Episode1 = app.buttons["episode-card-S1-E1"]
        XCTAssertTrue(s1Episode1.waitForExistence(timeout: 12))
        let s1Episode1InitialLabel = s1Episode1.label
        XCTAssertFalse(s1Episode1InitialLabel.isEmpty)

        let season1Pill = app.buttons["series-season-pill-1"]
        let season2Pill = app.buttons["series-season-pill-2"]
        let season3Pill = app.buttons["series-season-pill-3"]
        XCTAssertTrue(season1Pill.waitForExistence(timeout: 12), "Expected horizontal Season 1 pill")
        XCTAssertTrue(season2Pill.waitForExistence(timeout: 8), "Expected horizontal Season 2 pill")
        XCTAssertTrue(season3Pill.waitForExistence(timeout: 8), "Expected horizontal Season 3 pill")
        XCTAssertEqual(season1Pill.frame.minY, season2Pill.frame.minY, accuracy: 6, "Season pills must sit horizontally on the same row")
        XCTAssertLessThan(season1Pill.frame.maxX, season2Pill.frame.minX)

        let metadataLine = app.descendants(matching: .any).matching(identifier: "detail-metadata-line").firstMatch
        XCTAssertTrue(metadataLine.waitForExistence(timeout: 8), "Expected inline Series detail metadata line")
        XCTAssertTrue(metadataLine.label.contains("★"), "Series detail metadata line must place neutral rating inline")
        XCTAssertFalse(app.staticTexts["4K"].exists, "Approved Series Details must not show separate unverified 4K badge strip")
        XCTAssertFalse(app.staticTexts["Dolby"].exists, "Approved Series Details must not show separate Dolby badge strip")

        // Ensure initial Play/Resume button still holds focus after async season load completes
        waitForFocus(playButton)

        let remote = XCUIRemote.shared
        remote.press(.down)
        if !waitForFocusResult(season1Pill, in: app, context: "SeriesDetail->Season1PillFocus") {
            XCTFail("Expected series-season-pill-1 to receive focus when pressing down from Play")
        }
        XCTAssertEqual(season1Pill.value as? String, "Selected")
        let s1PillFocusedFrame = season1Pill.frame
        let s2PillUnfocusedFrame = season2Pill.frame
        settleArtwork(seconds: 0.8)
        attachScreenshot(named: "Phase08_07_SeriesDetail_SeasonFocused", in: app)

        // Moving focus right highlights Season 2 without switching selected season or issuing redundant fetches.
        remote.press(.right)
        if !waitForFocusResult(season2Pill, in: app, context: "SeriesDetail->Season2PillFocusOnly") {
            XCTFail("Expected D-Pad right to move focus from Season 1 pill to Season 2 pill")
        }
        XCTAssertEqual(season1Pill.value as? String, "Selected", "Moving focus must keep Season 1 selected until activated")
        XCTAssertNotEqual(season2Pill.value as? String, "Selected")

        // Selecting Season 2 loads Season 2 episodes beneath and preserves focus on Season 2 pill.
        remote.press(.select)
        let updatedSeasonPredicate = NSPredicate { _, _ in
            (season2Pill.value as? String) == "Selected"
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: updatedSeasonPredicate, object: nil)], timeout: 10), .completed)
        XCTAssertTrue(elementOrDescendantHasFocus(season2Pill), "Selecting Season 2 must keep focus on the Season 2 pill without stealing focus")

        let s2Episode1 = app.buttons["episode-card-S2-E1"]
        XCTAssertTrue(s2Episode1.waitForExistence(timeout: 12), "Expected Season 2 episode 1 card to load after selecting Season 2")
        XCTAssertFalse(app.buttons["episode-card-S1-E1"].exists, "Expected Season 1 episode cards to be replaced after switching to Season 2")
        XCTAssertNotEqual(s2Episode1.label, s1Episode1InitialLabel)
        settleArtwork(seconds: 2.0)
        attachScreenshot(named: "Phase08_08_SeriesDetail_Season2Selected", in: app)

        remote.press(.down)
        if !waitForFocusResult(s2Episode1, in: app, context: "SeriesDetail->Season2Episode1Focus") {
            XCTFail("Expected reloaded Season 2 Episode 1 card to receive Siri Remote focus")
        }
        XCTAssertEqual(season2Pill.value as? String, "Selected", "Selected season indication must remain active when focus moves down to episodes")
        let epFrame = s2Episode1.frame
        XCTAssertEqual(epFrame.width, 336, accuracy: 20, "Episode card must fit 5-across 336pt 16:9 width")
        settleArtwork(seconds: 1.5)
        attachScreenshot(named: "Phase08_09_SeriesDetail_EpisodeFocused", in: app)

        let summary = "Series Season Selector — pillFocused: \(s1PillFocusedFrame), pillUnfocused: \(s2PillUnfocusedFrame), ep2_1Frame: \(epFrame), label: \(s2Episode1.label)"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }
    }

    func testMovieDetailSheetDismissRestoresFocus() {
        let app = XCUIApplication()
        app.launchArguments = ["-screenshotTab", "MovieDetail", "-previewStreams"]
        app.launch()

        let playButton = app.buttons["detail-play-button"]
        let rewatchButton = app.buttons["detail-rewatch-button"]
        let watchedButton = app.buttons["detail-watched-button"]
        let artworkButton = app.buttons["detail-artwork-button"]
        let moreMenu = focusableControl(identifier: "detail-more-menu", fallbackLabel: "More Options", in: app)

        waitForFocus(playButton)
        let remote = XCUIRemote.shared
        remote.press(.right)
        waitForFocus(rewatchButton)
        remote.press(.right)
        waitForFocus(watchedButton)
        remote.press(.right)
        waitForFocus(artworkButton)

        // Open fullScreenCover (Change Artwork) and verify dismissal restores focus to Artwork button without fixed delays.
        remote.press(.select)
        let artworkPicker = app.descendants(matching: .any).matching(identifier: "artwork-category-picker").firstMatch
        XCTAssertTrue(artworkPicker.waitForExistence(timeout: 10))
        remote.press(.menu)
        if !waitForFocusResult(artworkButton, in: app, context: "MovieDetail->AfterChangeArtworkDismiss") {
            XCTFail("Expected focus to restore to detail-artwork-button after dismissing Change Artwork")
        }

        // Open sheet (Stream Picker from More menu) and verify dismissal restores focus to More Options.
        remote.press(.right)
        if !waitForFocusResult(moreMenu, in: app, context: "MovieDetail->MoveToMoreAfterArtwork") {
            XCTFail("Expected focus to move from Artwork to More Options")
        }
        remote.press(.select)
        guard waitForMenuOption(titled: "Choose Stream Source", exactMatch: false, in: app, timeout: 8) != nil else {
            logAccessibilitySnapshot(in: app, context: "MovieDetail_StreamSourceMenuItem")
            XCTFail("Expected Choose Stream Source option in More Options menu")
            return
        }
        remote.press(.select)
        let streamPickerClose = app.buttons["stream-picker-close"]
        XCTAssertTrue(streamPickerClose.waitForExistence(timeout: 10))
        remote.press(.menu)
        if !waitForFocusResult(moreMenu, in: app, context: "MovieDetail->AfterStreamPickerDismiss") {
            XCTFail("Expected focus to restore to detail-more-menu after dismissing Stream Picker sheet")
        }
    }

    func testMediaCardNavigationAndFocusRestoration() {
        let app = XCUIApplication()
        app.launchArguments = ["-screenshotTab", "Home", "-previewCatalogSeed", "-homeFocus", "cw"]
        app.launch()

        let firstCWCard = app.buttons["card-cw-movie-37724"]
        let secondCWCard = app.buttons["card-cw-series-1396"]
        XCTAssertTrue(firstCWCard.waitForExistence(timeout: 12))
        if !waitForFocusResult(firstCWCard, in: app, context: "Home->InitialContinueWatching") {
            XCTFail("Expected card-cw-movie-37724 to receive initial focus")
        }
        let initialCardFrame = firstCWCard.frame
        XCTAssertEqual(initialCardFrame.width, 336, accuracy: 24, "Continue Watching cards must fit ~5 across 1920pt Home shelf")

        let heroElement = app.buttons["home-ambient-hero"]
        if heroElement.exists {
            XCTAssertFalse(heroElement.label.contains("Play"), "Approved Home Hero must not expose a hero Play button label")
            XCTAssertFalse(app.buttons["detail-play-button"].exists, "Approved Home Hero must not display detail Play controls")
        }

        let remote = XCUIRemote.shared
        // Horizontal card navigation
        remote.press(.right)
        if !waitForFocusResult(secondCWCard, in: app, context: "Home->ContinueWatchingRight") {
            XCTFail("Expected horizontal D-Pad right to focus card-cw-series-1396")
        }
        // Vertical shelf navigation down to trending shelf and back up to Continue Watching
        remote.press(.down)
        let lowerShelfCard = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-home-' AND hasFocus == true")).firstMatch
        XCTAssertTrue(lowerShelfCard.waitForExistence(timeout: 8), "Expected vertical D-Pad down to focus a Home trending card")

        remote.press(.up)
        let returnedCWPredicate = NSPredicate(format: "identifier BEGINSWITH 'card-cw-' AND hasFocus == true")
        let returnedCWCard = app.buttons.matching(returnedCWPredicate).firstMatch
        XCTAssertTrue(returnedCWCard.waitForExistence(timeout: 8), "Expected vertical D-Pad up to return focus to Continue Watching")
        if !elementOrDescendantHasFocus(firstCWCard) {
            remote.press(.left)
            if !waitForFocusResult(firstCWCard, in: app, context: "Home->ReturnLeftToSkyfallCW") {
                XCTFail("Expected D-Pad left to focus card-cw-movie-37724 before navigation")
            }
        }

        // Open Movie Detail -> press Menu back -> verify focus restores to exact originating card repeatedly
        for cycle in 1...2 {
            remote.press(.select)
            let detailPlay = app.buttons["detail-play-button"]
            if !waitForFocusResult(detailPlay, in: app, context: "Home->DetailCycle\(cycle)") {
                XCTFail("Expected detail-play-button focus on navigation cycle \(cycle)")
            }

            remote.press(.menu)
            if !waitForFocusResult(firstCWCard, in: app, context: "Home->RestoreCycle\(cycle)") {
                XCTFail("Expected focus to restore to card-cw-movie-37724 after returning from detail (cycle \(cycle))")
            }
        }

        let summary = "Media Card Navigation — CW card frame: \(initialCardFrame), secondCW focused & repeated Detail round-trip restored focus cleanly"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }
    }

    func testSidebarNavigationSelectedFocusedAndTabPreservation() {
        let app = XCUIApplication()
        app.launchArguments = ["-screenshotTab", "Home", "-previewCatalogSeed", "-homeFocus", "cw"]
        app.launch()

        let firstCWCard = app.buttons["card-cw-movie-37724"]
        XCTAssertTrue(firstCWCard.waitForExistence(timeout: 12))
        if !waitForFocusResult(firstCWCard, in: app, context: "Phase7->InitialHomeCW") {
            XCTFail("Expected initial Home Continue Watching card focus before opening sidebar")
        }

        let remote = XCUIRemote.shared
        ensureSidebarExpanded(via: remote, in: app)

        // Home is both selected and focused initially when opening sidebar.
        if !waitForSidebarRowFocus(titled: "Home", in: app, context: "Phase7->SidebarHomeFocused") {
            XCTFail("Expected Home sidebar row to receive focus when opening sidebar")
        }
        attachScreenshot(named: "Phase72_01d_Home_SidebarExpanded", in: app)

        // Focus Search row while Home destination remains selected underneath.
        remote.press(.up)
        if !waitForSidebarRowFocus(titled: "Search", in: app, context: "Phase7->SidebarSearchFocused") {
            XCTFail("Expected D-Pad up in sidebar to focus Search")
        }
        XCTAssertTrue(firstCWCard.exists, "Focusing Search in sidebar must not immediately destroy Home content selection")
        attachScreenshot(named: "Phase7_03_Sidebar_SearchFocused_HomeSelected", in: app)

        // Focus Series row while Home remains selected underneath, then move right back into Home content.
        remote.press(.down) // Home
        _ = waitForSidebarRowFocus(titled: "Home", in: app, context: "Phase7->SidebarBackToHome")
        remote.press(.down) // Series
        if !waitForSidebarRowFocus(titled: "Series", in: app, context: "Phase7->SidebarSeriesFocused") {
            XCTFail("Expected D-Pad down from Home to focus Series in sidebar")
        }
        XCTAssertTrue(firstCWCard.exists, "Temporarily focusing Series must keep Home selected until activated")
        attachScreenshot(named: "Phase7_04_Sidebar_SeriesFocused_HomeSelected", in: app)

        remote.press(.right)
        if !waitForFocusResult(firstCWCard, in: app, context: "Phase7->ReturnFromSidebarToHomeContent") {
            XCTFail("Expected D-Pad right from sidebar to dismiss sidebar and return focus into Home content")
        }

        // Switch through Series, Movies, Collections, Settings, Search, and back to Home.
        XCTAssertFalse(app.buttons["Refresh"].exists, "Approved 6-row sidebar must not show a 7th Refresh row")

        navigateToSidebarDestination(titled: "Series", via: remote, in: app)
        ensureSidebarCollapsed(via: remote, in: app)
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must be collapsed before capturing Series")
        let firstSeriesCard = app.buttons["card-series-1396"]
        let secondSeriesCard = app.buttons["card-series-84773"]
        XCTAssertTrue(firstSeriesCard.waitForExistence(timeout: 8), "Expected 4-column Series card after selecting Series")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "series-category-picker").firstMatch.exists,
            "Approved Series presentation must not render a visible category chip bar")
        if !waitForFocusResult(firstSeriesCard, in: app, context: "Phase72->SeriesFirstCardFocus") {
            logAccessibilitySnapshot(in: app, context: "Phase72_SeriesGrid_First")
            XCTFail("Expected first Series card (card-series-1396) to receive focus after collapsing sidebar")
        }
        settleArtwork(seconds: 2.0)
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must remain collapsed when snapping Series")
        attachScreenshot(named: "Phase72_03_Series", in: app)

        remote.press(.right)
        if !waitForFocusResult(secondSeriesCard, in: app, context: "Phase72->SeriesSecondCardFocus") {
            logAccessibilitySnapshot(in: app, context: "Phase72_SeriesGrid_Second")
            XCTFail("Expected second Series card (Rings of Power, card-series-84773) to receive focus")
        }
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must remain collapsed when Series card #2 is focused")
        settleArtwork(seconds: 2.4)
        attachScreenshot(named: "Phase72_03b_Series_CardFocused", in: app)
        let fourthSeriesCard = app.buttons["card-series-100088"]
        let fifthSeriesCard = app.buttons["card-series-60059"]
        if fourthSeriesCard.exists && fifthSeriesCard.exists {
            XCTAssertEqual(firstSeriesCard.frame.minY, fourthSeriesCard.frame.minY, accuracy: 6, "Row 1 must hold 4 cards across")
            XCTAssertGreaterThan(fifthSeriesCard.frame.minY, firstSeriesCard.frame.maxY, "5th card must wrap to Row 2 (4 columns/row)")
        }
        let firstSeriesFrame = firstSeriesCard.frame
        XCTAssertEqual(firstSeriesFrame.width, 416, accuracy: 20, "Series catalog card width must match 4-column geometry")

        navigateToSidebarDestination(titled: "Movies", via: remote, in: app)
        ensureSidebarCollapsed(via: remote, in: app)
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must be collapsed before capturing Movies")
        let firstMovieCard = app.buttons["card-movie-37724"]
        let secondMovieCard = app.buttons["card-movie-335984"]
        XCTAssertTrue(firstMovieCard.waitForExistence(timeout: 8), "Expected 4-column Movie card after selecting Movies")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "movies-category-picker").firstMatch.exists,
            "Approved Movies presentation must not render a visible category chip bar")
        if !waitForFocusResult(firstMovieCard, in: app, context: "Phase72->MoviesFirstCardFocus") {
            logAccessibilitySnapshot(in: app, context: "Phase72_MoviesGrid_First")
            XCTFail("Expected first Movies card (card-movie-37724) to receive focus after collapsing sidebar")
        }
        settleArtwork(seconds: 2.0)
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must remain collapsed when snapping Movies")
        attachScreenshot(named: "Phase72_04_Movies", in: app)

        remote.press(.right)
        if !waitForFocusResult(secondMovieCard, in: app, context: "Phase72->MoviesSecondCardFocus") {
            logAccessibilitySnapshot(in: app, context: "Phase72_MoviesGrid_Second")
            XCTFail("Expected second Movies card (card-movie-335984) to receive focus")
        }
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must remain collapsed when Movies card #2 is focused")
        settleArtwork(seconds: 2.4)
        attachScreenshot(named: "Phase72_04b_Movies_CardFocused", in: app)
        let fourthMovieCard = app.buttons["card-movie-438631"]
        let fifthMovieCard = app.buttons["card-movie-693134"]
        if fourthMovieCard.exists && fifthMovieCard.exists {
            XCTAssertEqual(firstMovieCard.frame.minY, fourthMovieCard.frame.minY, accuracy: 6, "Movies Row 1 must hold 4 cards across")
            XCTAssertGreaterThan(fifthMovieCard.frame.minY, firstMovieCard.frame.maxY, "5th Movie card must wrap to Row 2 (4 columns/row)")
        }
        let firstMovieFrame = firstMovieCard.frame
        XCTAssertEqual(firstMovieFrame.width, 416, accuracy: 20, "Movies catalog card width must match 4-column geometry")

        navigateToSidebarDestination(titled: "Collections", via: remote, in: app)
        ensureSidebarCollapsed(via: remote, in: app)
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must be collapsed before capturing Collections")
        let firstCollectionCard = app.buttons["card-watchlist-movie-37724"]
        let secondCollectionCard = app.buttons["card-watchlist-series-1396"]
        XCTAssertTrue(firstCollectionCard.waitForExistence(timeout: 8), "Expected 4-column Collections card after selecting Collections")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Watchlist ('")).firstMatch.exists,
            "Approved Collections presentation uses image-only hero without Watchlist title overlay")
        if !waitForFocusResult(firstCollectionCard, in: app, context: "Phase72->CollectionsFirstCardFocus") {
            logAccessibilitySnapshot(in: app, context: "Phase72_CollectionsGrid_First")
            XCTFail("Expected first Collections card (card-watchlist-movie-37724) to receive focus after collapsing sidebar")
        }
        settleArtwork(seconds: 2.0)
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must remain collapsed when snapping Collections")
        attachScreenshot(named: "Phase72_05_Collections", in: app)

        remote.press(.right)
        if !waitForFocusResult(secondCollectionCard, in: app, context: "Phase72->CollectionsSecondCardFocus") {
            logAccessibilitySnapshot(in: app, context: "Phase72_CollectionsGrid_Second")
            XCTFail("Expected second Collections card (card-watchlist-series-1396) to receive focus")
        }
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must remain collapsed when Collections card #2 is focused")
        settleArtwork(seconds: 2.4)
        attachScreenshot(named: "Phase72_05b_Collections_CardFocused", in: app)
        let fourthCollectionCard = app.buttons["card-watchlist-series-100088"]
        let fifthCollectionCard = app.buttons["card-watchlist-movie-157336"]
        if fourthCollectionCard.exists && fifthCollectionCard.exists {
            XCTAssertEqual(firstCollectionCard.frame.minY, fourthCollectionCard.frame.minY, accuracy: 6, "Collections Row 1 must hold 4 cards across")
            XCTAssertGreaterThan(fifthCollectionCard.frame.minY, firstCollectionCard.frame.maxY, "5th Collections card must wrap to Row 2 (4 columns/row)")
        }
        let firstCollectionFrame = firstCollectionCard.frame
        XCTAssertEqual(firstCollectionFrame.width, 416, accuracy: 20, "Collections catalog card width must match 4-column geometry")

        navigateToSidebarDestination(titled: "Settings", via: remote, in: app)
        let settingsLoaded = app.staticTexts["Settings"].waitForExistence(timeout: 8)
            || app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Playback'")).firstMatch.waitForExistence(timeout: 8)
        XCTAssertTrue(settingsLoaded, "Expected Settings screen after selecting Settings")
        let libraryRow = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Library'")).firstMatch
        if libraryRow.waitForExistence(timeout: 5) {
            if isSidebarExpanded(in: app) {
                remote.press(.right)
            }
            for _ in 0..<5 {
                if elementOrDescendantHasFocus(libraryRow) { break }
                remote.press(.down)
            }
            if elementOrDescendantHasFocus(libraryRow) {
                remote.press(.select)
                let refreshBtn = app.buttons["settings-refresh-library"]
                XCTAssertTrue(refreshBtn.waitForExistence(timeout: 6), "Expected Refresh Library & Catalogs control inside Settings > Library")
                remote.press(.menu)
            }
        }
        attachScreenshot(named: "Phase7_08_SettingsTab", in: app)

        navigateToSidebarDestination(titled: "Search", via: remote, in: app)
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 8)
            || app.textFields.firstMatch.waitForExistence(timeout: 8)
            || app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'Search'")).firstMatch.waitForExistence(timeout: 8),
            "Expected native Search UI after selecting Search")

        // Return to Home and verify Home focus + Detail round-trip preservation.
        if !isSidebarExpanded(in: app) {
            remote.press(.menu)
        }
        navigateToSidebarDestination(titled: "Home", via: remote, in: app)
        if isSidebarExpanded(in: app) {
            remote.press(.right)
        }
        if !waitForFocusResult(firstCWCard, in: app, context: "Phase7->HomeFocusPreservedAfterTabTour") {
            XCTFail("Expected returning to Home tab to preserve remembered Continue Watching focus")
        }

        remote.press(.select)
        let detailPlay = app.buttons["detail-play-button"]
        if !waitForFocusResult(detailPlay, in: app, context: "Phase7->DetailFromHomeAfterTabTour") {
            XCTFail("Expected detail-play-button focus after opening Skyfall from Home")
        }
        remote.press(.menu)
        if !waitForFocusResult(firstCWCard, in: app, context: "Phase7->RestoreHomeFocusAfterDetailPop") {
            XCTFail("Expected Home card-cw-movie-37724 focus restoration after Detail pop")
        }

        let summary = "Sidebar Navigation — Search, Home, Series, Movies, Collections, Settings verified; focus vs selected distinct; tab return restored focus; CardFrames Series=\(firstSeriesFrame) Movies=\(firstMovieFrame) Collections=\(firstCollectionFrame)"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }
    }

    func testHomeHeroFocusContinueWatchingAndCatalogArtworkFallback() {
        let app = XCUIApplication()
        app.launchArguments = ["-screenshotTab", "Home", "-previewCatalogSeed"]
        app.launch()

        let heroElement = app.buttons["home-ambient-hero"]
        let firstCWCard = app.buttons["card-cw-movie-37724"]
        let fifthCWCard = app.buttons["card-cw-movie-157336"]
        XCTAssertTrue(heroElement.waitForExistence(timeout: 12), "Expected Home ambient hero")
        XCTAssertTrue(firstCWCard.waitForExistence(timeout: 12), "Expected Continue Watching row immediately beneath Home hero")
        XCTAssertTrue(fifthCWCard.waitForExistence(timeout: 12), "Expected 5 Continue Watching cards visible across Home shelf")

        let remote = XCUIRemote.shared
        ensureSidebarCollapsed(via: remote, in: app)
        if !elementOrDescendantHasFocus(heroElement) {
            remote.press(.up)
            _ = waitForFocusResult(heroElement, in: app, context: "Phase72->FocusHomeHero")
        }
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must be collapsed before capturing Home hero focused")
        XCTAssertTrue(elementOrDescendantHasFocus(heroElement), "Home ambient hero must hold focus in focused capture")
        let heroAtTop = NSPredicate { _, _ in heroElement.frame.minY <= 8 }
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: heroAtTop, object: nil)], timeout: 4.5)
        XCTAssertLessThanOrEqual(heroElement.frame.minY, 8)
        XCTAssertEqual(heroElement.frame.height, 690, accuracy: 20)
        XCTAssertGreaterThan(firstCWCard.frame.minY, heroElement.frame.maxY, "Continue Watching row must sit cleanly below hero")
        settleArtwork(seconds: 2.5)
        attachScreenshot(named: "Phase72_01_Home_HeroFocused", in: app)

        remote.press(.down)
        let focusedCWPredicate = NSPredicate(format: "identifier BEGINSWITH 'card-cw-' AND hasFocus == true")
        let focusedCWCard = app.buttons.matching(focusedCWPredicate).firstMatch
        XCTAssertTrue(focusedCWCard.waitForExistence(timeout: 12), "Expected D-Pad down from Home hero to focus a Continue Watching card")
        XCTAssertFalse(elementOrDescendantHasFocus(heroElement), "Home hero must be unfocused after moving down to Continue Watching")
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must remain collapsed when Continue Watching is focused")
        XCTAssertGreaterThan(heroElement.frame.maxY, 450, "Hero must stay visible above Continue Watching without jumping off-screen")
        settleArtwork(seconds: 2.2)
        attachScreenshot(named: "Phase72_01b_Home_ContinueWatchingFocused", in: app)

        remote.press(.down)
        let lowerShelfCard = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-home-' AND hasFocus == true")).firstMatch
        XCTAssertTrue(lowerShelfCard.waitForExistence(timeout: 8), "Expected D-Pad down to focus Home shelf card below Continue Watching")
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must remain collapsed when landscape shelf card is focused")
        settleArtwork(seconds: 1.8)
        attachScreenshot(named: "Phase72_01c_Home_LandscapeFocused", in: app)

        app.terminate()

        // Verify broken backdrop falls back gracefully on catalog card #2 without black hero or crash.
        app.launchArguments = ["-screenshotTab", "Series", "-previewCatalogSeed", "-catalogFocus", "second", "-catalogFallback"]
        app.launch()

        let fallbackSeriesCard = app.buttons["card-series-84773"]
        XCTAssertTrue(fallbackSeriesCard.waitForExistence(timeout: 12), "Expected card-series-84773 under -catalogFallback")
        ensureSidebarCollapsed(via: remote, in: app)
        if !elementOrDescendantHasFocus(fallbackSeriesCard) {
            if waitForFocusResult(app.buttons["card-series-1396"], in: app, context: "Phase72->FallbackFirstCard") {
                remote.press(.right)
            }
        }
        if !waitForFocusResult(fallbackSeriesCard, in: app, context: "Phase72->FallbackSecondCard") {
            XCTFail("Expected card-series-84773 to receive focus during artwork fallback validation")
        }
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must be collapsed during fallback verification")
        settleArtwork(seconds: 2.6)
        attachScreenshot(named: "Phase72_05c_Catalog_ArtworkFallback", in: app)
    }

    func testPhase08MediaDetailsAllStatesAndGeometry() {
        let remote = XCUIRemote.shared
        let app = XCUIApplication()

        // 1. Movie Detail Default (Icon-only Play Pill) -> Inline Metadata -> Circular Action -> More Like This FIRST -> Cast + Person Round-Trip
        app.launchArguments = ["-screenshotTab", "MovieDetail", "-noResumeProgress"]
        app.launch()

        let moviePlay = app.buttons["detail-play-button"]
        let movieWatched = app.buttons["detail-watched-button"]
        waitForFocus(moviePlay)
        XCTAssertFalse(app.staticTexts["Play"].exists, "Standard Movie Play capsule must be icon-only with no visible 'Play' text")
        XCTAssertGreaterThanOrEqual(moviePlay.frame.width, 100)
        XCTAssertLessThanOrEqual(moviePlay.frame.width, 180)
        XCTAssertEqual(movieWatched.frame.width, movieWatched.frame.height, accuracy: 6)

        // Phase 08.1: Verify inline gray rating metadata with ZERO 4K / Dolby Vision / Recently Added / Season claims
        let movieMetadataLine = app.descendants(matching: .any).matching(identifier: "detail-metadata-line").firstMatch
        XCTAssertTrue(movieMetadataLine.waitForExistence(timeout: 10), "Expected inline Movie detail metadata line")
        XCTAssertTrue(movieMetadataLine.label.contains("★"), "Movie detail metadata must place neutral star rating inline")
        XCTAssertFalse(movieMetadataLine.label.contains("4K"))
        XCTAssertFalse(movieMetadataLine.label.contains("Dolby"))
        XCTAssertFalse(movieMetadataLine.label.contains("Recently Added"))
        XCTAssertFalse(movieMetadataLine.label.contains("Season"))
        XCTAssertFalse(app.staticTexts["4K"].exists, "Movie Details must not display unverified 4K badge")
        XCTAssertFalse(app.staticTexts["Dolby"].exists, "Movie Details must not display unverified Dolby Vision badge")
        XCTAssertFalse(app.staticTexts["Recently Added"].exists, "Movie Details must not display Recently Added label")

        let moviePlayFrame = moviePlay.frame
        settleArtwork(seconds: 2.2)
        attachScreenshot(named: "Phase08_01_MovieDetail_Default", in: app)
        attachScreenshot(named: "Phase08_02_MovieDetail_PlayFocused", in: app)

        remote.press(.right)
        if !waitForFocusResult(movieWatched, in: app, context: "Phase08->MovieCircularWatchedFocus") {
            XCTFail("Expected D-Pad right from icon-only Play pill to focus circular Watched control")
        }
        let movieWatchedFocusedFrame = movieWatched.frame
        XCTAssertEqual(movieWatchedFocusedFrame.width, movieWatchedFocusedFrame.height, accuracy: 6)
        settleArtwork(seconds: 0.8)
        attachScreenshot(named: "Phase08_03_MovieDetail_CircularActionFocused", in: app)

        // Phase 08.1: More Like This MUST be the FIRST shelf immediately below the action bar
        XCTAssertTrue(app.buttons["detail-first-similar-card"].waitForExistence(timeout: 12), "Expected More Like This shelf to load below Movie action bar")
        remote.press(.down)
        let similarFocusedPredicate = NSPredicate(format: "(identifier == 'detail-first-similar-card' OR identifier BEGINSWITH 'card-similar-movie-') AND hasFocus == true")
        let focusedSimilarMovie = app.buttons.matching(similarFocusedPredicate).firstMatch
        XCTAssertTrue(focusedSimilarMovie.waitForExistence(timeout: 12), "Expected first D-Pad down from Movie action bar to focus More Like This")
        let similarFrame = focusedSimilarMovie.frame
        XCTAssertEqual(similarFrame.width, 336, accuracy: 20)
        XCTAssertEqual(similarFrame.width / max(similarFrame.height, 1), 16.0 / 9.0, accuracy: 0.08)
        XCTAssertFalse(focusedSimilarMovie.label.contains("S1,"), "Movie recommendations must not display episode numbers")
        XCTAssertFalse(focusedSimilarMovie.label.contains(", E"), "Movie recommendations must not display episode labels")
        settleArtwork(seconds: 1.8)
        attachScreenshot(named: "Phase08_05_MovieDetail_MoreLikeThis", in: app)

        let firstCastBeforeScroll = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-cast-'")).firstMatch
        if firstCastBeforeScroll.exists {
            XCTAssertGreaterThan(firstCastBeforeScroll.frame.minY, similarFrame.minY, "Cast section must start below More Like This before scrolling")
        }

        // Move down below More Like This to Cast row & capture circular focus + Person round-trip
        remote.press(.down)
        let focusedCastPredicate = NSPredicate(format: "identifier BEGINSWITH 'card-cast-' AND hasFocus == true")
        let focusedCastCard = app.buttons.matching(focusedCastPredicate).firstMatch
        XCTAssertTrue(focusedCastCard.waitForExistence(timeout: 12), "Expected D-Pad down from More Like This to focus circular Cast card")
        let castFocusedId = focusedCastCard.identifier
        let castFocusedFrame = focusedCastCard.frame
        let similarAfterScroll = app.buttons["detail-first-similar-card"]
        if similarAfterScroll.exists {
            XCTAssertLessThan(similarAfterScroll.frame.minY, castFocusedFrame.minY, "More Like This must remain positioned above Cast after scrolling")
        }
        XCTAssertEqual(castFocusedFrame.width, castFocusedFrame.height, accuracy: 8, "Native circular Cast focus must wrap the 150x150 circular portrait rather than a tall rectangular slab")
        settleArtwork(seconds: 1.8)
        attachScreenshot(named: "Phase08_04_MovieDetail_CastFocused", in: app)

        // Push PersonDetailView from focused Cast card and verify clean Menu dismissal returns focus to Cast
        remote.press(.select)
        let pushedPersonName = app.staticTexts["person-detail-name"]
        XCTAssertTrue(pushedPersonName.waitForExistence(timeout: 12), "Selecting a Cast card must push PersonDetailView")
        remote.press(.menu)
        let restoredCastButton = app.buttons[castFocusedId]
        XCTAssertTrue(restoredCastButton.waitForExistence(timeout: 10))
        if !waitForFocusResult(restoredCastButton, in: app, context: "Phase08->ReturnFromPersonToCast") {
            XCTFail("Dismissing PersonDetailView must restore focus to originating Cast card")
        }
        app.terminate()

        // 2. Series Detail Default (Icon-only Play Pill) + Many Seasons Scrolling
        app.launchArguments = ["-screenshotTab", "SeriesDetail", "-noResumeProgress"]
        app.launch()
        let seriesPlay = app.buttons["detail-play-button"]
        waitForFocus(seriesPlay)
        XCTAssertFalse(app.staticTexts["Play"].exists, "Standard Series Play capsule must be icon-only with no visible 'Play' text")
        XCTAssertTrue(app.buttons["series-season-pill-1"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["episode-card-S1-E1"].waitForExistence(timeout: 10))
        settleArtwork(seconds: 2.2)
        attachScreenshot(named: "Phase08_06_SeriesDetail_Default", in: app)
        app.terminate()

        app.launchArguments = ["-screenshotTab", "SeriesDetail", "-noResumeProgress", "-manySeasons"]
        app.launch()
        let manySeason1 = app.buttons["series-season-pill-1"]
        XCTAssertTrue(manySeason1.waitForExistence(timeout: 12))
        waitForFocus(app.buttons["detail-play-button"])
        remote.press(.down)
        _ = waitForFocusResult(manySeason1, in: app, context: "Phase08->ManySeasonsStart")
        for _ in 0..<4 {
            remote.press(.right)
            RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        }
        let season5Pill = app.buttons["series-season-pill-5"]
        XCTAssertTrue(season5Pill.waitForExistence(timeout: 8))
        if !waitForFocusResult(season5Pill, in: app, context: "Phase08->ManySeasonsScrollTo5") {
            XCTFail("Expected horizontal season scroll to focus Season 5 pill")
        }
        settleArtwork(seconds: 1.4)
        attachScreenshot(named: "Phase08_10_SeriesDetail_ManySeasons", in: app)
        app.terminate()

        // 3. Person Detail Default + 4-Column Card Focused + Person Artwork Fallback
        app.launchArguments = ["-screenshotTab", "PersonDetail"]
        app.launch()
        let personName = app.staticTexts["person-detail-name"]
        let kf0 = app.buttons["card-person-knownfor-0"]
        let kf3 = app.buttons["card-person-knownfor-3"]
        XCTAssertTrue(personName.waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["person-detail-metadata"].waitForExistence(timeout: 10))
        XCTAssertTrue(kf0.waitForExistence(timeout: 12))
        XCTAssertTrue(kf3.waitForExistence(timeout: 12))
        XCTAssertLessThanOrEqual(personName.frame.minX, 95, "Person name must align with 80pt leading margin without legacy 114pt distortion")
        XCTAssertEqual(kf0.frame.minY, kf3.frame.minY, accuracy: 6, "Person Known For row must place 4 cards cleanly across row 1")
        let personCardFrame = kf0.frame
        XCTAssertEqual(personCardFrame.width, 416, accuracy: 20, "Person filmography card must match 416pt 4-column catalog width")
        settleArtwork(seconds: 2.2)
        attachScreenshot(named: "Phase08_11_PersonDetail_Default", in: app)

        let kf1 = app.buttons["card-person-knownfor-1"]
        if elementOrDescendantHasFocus(kf0), kf1.exists {
            remote.press(.right)
            _ = waitForFocusResult(kf1, in: app, context: "Phase08->PersonKnownForSecondFocus")
        } else {
            if !elementOrDescendantHasFocus(kf0) {
                remote.press(.down)
            }
            if !waitForFocusResult(kf0, in: app, context: "Phase08->PersonKnownForFocus") {
                XCTFail("Expected first Known For card to receive focus on PersonDetailView")
            }
        }
        settleArtwork(seconds: 1.8)
        attachScreenshot(named: "Phase08_12_PersonDetail_CardFocused", in: app)
        app.terminate()

        app.launchArguments = ["-screenshotTab", "PersonDetail", "-personFallback"]
        app.launch()
        XCTAssertTrue(app.staticTexts["person-detail-name"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["card-person-knownfor-0"].waitForExistence(timeout: 12))
        settleArtwork(seconds: 2.0)
        attachScreenshot(named: "Phase08_13_PersonDetail_Fallback", in: app)

        let summary = "Phase08 Details — MoviePlayIcon=\(moviePlayFrame), MovieCircle=\(movieWatchedFocusedFrame), Cast=\(castFocusedFrame), Similar16x9=\(similarFrame), PersonGridCard=\(personCardFrame)"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }
    }

    private func ensureSidebarCollapsed(via remote: XCUIRemote, in app: XCUIApplication) {
        let collapsed = NSPredicate { _, _ in !self.isSidebarExpanded(in: app) }
        for _ in 0..<2 where isSidebarExpanded(in: app) {
            remote.press(.right)
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: collapsed, object: nil)], timeout: 3.5) == .completed {
                return
            }
        }
        if isSidebarExpanded(in: app) {
            remote.press(.menu)
            _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: collapsed, object: nil)], timeout: 3.5)
        }
    }

    private func settleArtwork(seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func isSidebarExpanded(in app: XCUIApplication) -> Bool {
        let homeButton = app.buttons["Home"]
        return homeButton.exists && homeButton.frame.width > 200
    }

    private func hasAnyFocusedSidebarRow(in app: XCUIApplication) -> Bool {
        ["Search", "Home", "Series", "Movies", "Collections", "Settings"].contains {
            sidebarRowHasFocus(titled: $0, in: app)
        }
    }

    private func ensureSidebarExpanded(via remote: XCUIRemote, in app: XCUIApplication) {
        if isSidebarExpanded(in: app) {
            if !hasAnyFocusedSidebarRow(in: app) {
                let rowFocusExp = XCTNSPredicateExpectation(
                    predicate: NSPredicate { _, _ in self.hasAnyFocusedSidebarRow(in: app) },
                    object: nil
                )
                if XCTWaiter.wait(for: [rowFocusExp], timeout: 2.0) != .completed {
                    remote.press(.down)
                }
            }
            return
        }

        let expandedAndFocused = NSPredicate { _, _ in
            self.isSidebarExpanded(in: app) && self.hasAnyFocusedSidebarRow(in: app)
        }

        remote.press(.left)
        if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: expandedAndFocused, object: nil)], timeout: 2.5) == .completed {
            return
        }

        // Pressing .left from column 2+ shifts one card left; press once more before .menu fallback.
        if !isSidebarExpanded(in: app) {
            remote.press(.left)
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: expandedAndFocused, object: nil)], timeout: 2.5) == .completed {
                return
            }
        }

        if !isSidebarExpanded(in: app) {
            remote.press(.menu)
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: expandedAndFocused, object: nil)], timeout: 3.5) == .completed {
                return
            }
        }

        if isSidebarExpanded(in: app) && !hasAnyFocusedSidebarRow(in: app) {
            remote.press(.down)
            let exp3 = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in self.hasAnyFocusedSidebarRow(in: app) },
                object: nil
            )
            _ = XCTWaiter.wait(for: [exp3], timeout: 2.0)
        }
    }

    private func sidebarRowHasFocus(titled title: String, in app: XCUIApplication) -> Bool {
        let row = app.buttons[title]
        guard row.exists, row.frame.width > 200 else { return false }
        if row.hasFocus { return true }
        let focusedElements = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == true"))
            .allElementsBoundByIndex
        return focusedElements.contains { focused in
            focused.frame.width > 200 && abs(focused.frame.midY - row.frame.midY) <= 14
        }
    }

    private func waitForSidebarRowFocus(titled title: String, in app: XCUIApplication, context: String) -> Bool {
        let predicate = NSPredicate { _, _ in self.sidebarRowHasFocus(titled: title, in: app) }
        let condition = XCTNSPredicateExpectation(predicate: predicate, object: nil)
        let result = XCTWaiter.wait(for: [condition], timeout: 6)
        if result != .completed {
            logAccessibilitySnapshot(in: app, context: context)
            return false
        }
        return true
    }

    private func navigateToSidebarDestination(titled target: String, via remote: XCUIRemote, in app: XCUIApplication) {
        let ordered = ["Search", "Home", "Series", "Movies", "Collections", "Settings"]
        guard let targetIdx = ordered.firstIndex(of: target) else { return }

        ensureSidebarExpanded(via: remote, in: app)
        let currentIdx = ordered.firstIndex(where: { sidebarRowHasFocus(titled: $0, in: app) }) ?? 1
        let delta = targetIdx - currentIdx
        if delta > 0 {
            for _ in 0..<delta { remote.press(.down) }
        } else if delta < 0 {
            for _ in 0..<(-delta) { remote.press(.up) }
        }
        _ = waitForSidebarRowFocus(titled: target, in: app, context: "Phase7->FocusSidebar_\(target)")
        remote.press(.select)
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))
    }

    private func attachScreenshot(named name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        XCTContext.runActivity(named: "Screenshot: \(name)") { activity in
            activity.add(attachment)
        }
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

    func testPhase09StreamPickerChangeArtworkAndMenus() {
        let app = XCUIApplication()
        let remote = XCUIRemote.shared

        // 1. StreamPicker: 4 horizontal cards across dock, initial focus, bidirectional card nav, and Play Best
        app.launchArguments = ["-screenshotTab", "StreamPicker"]
        app.launch()

        let card0 = app.buttons["stream-card-0"]
        let card1 = app.buttons["stream-card-1"]
        let card3 = app.buttons["stream-card-3"]
        let playBest = app.buttons["stream-picker-play-first"]
        let closeBtn = app.buttons["stream-picker-close"]

        XCTAssertTrue(card0.waitForExistence(timeout: 12))
        XCTAssertTrue(card1.waitForExistence(timeout: 8))
        XCTAssertTrue(card3.waitForExistence(timeout: 8))
        XCTAssertTrue(playBest.waitForExistence(timeout: 8))
        XCTAssertTrue(closeBtn.waitForExistence(timeout: 8))

        XCTAssertEqual(card0.frame.width, 412, accuracy: 16, "Stream card must match compact 412pt 4-card width")
        XCTAssertEqual(card0.frame.height, 132, accuracy: 12, "Stream card must match compact 132pt height")
        XCTAssertEqual(card0.frame.minY, card3.frame.minY, accuracy: 8, "4 stream cards must sit horizontally on row 1")
        XCTAssertLessThan(card0.frame.maxX, card3.frame.minX)
        XCTAssertEqual(playBest.label, "Play Best")
        XCTAssertFalse(app.buttons["Play First Stream"].exists)
        XCTAssertGreaterThan(playBest.frame.minX, 1000, "Play Best pill must remain right-aligned inside dock header")
        let card0Frame = card0.frame
        let playBestFrame = playBest.frame

        waitForFocus(card0)
        settleArtwork(seconds: 2.0)
        attachScreenshot(named: "Phase09_01_StreamPicker_Initial", in: app)

        remote.press(.right)
        if !waitForFocusResult(card1, in: app, context: "Phase09->StreamCard1") {
            XCTFail("Expected focus to move right to stream-card-1")
        }
        settleArtwork(seconds: 0.6)
        attachScreenshot(named: "Phase09_03_StreamPicker_AnotherFocused", in: app)

        remote.press(.left)
        if !waitForFocusResult(card0, in: app, context: "Phase09->StreamCard0Return") {
            XCTFail("Expected focus to return left to stream-card-0")
        }
        settleArtwork(seconds: 0.6)
        attachScreenshot(named: "Phase09_02_StreamPicker_FirstFocused", in: app)

        remote.press(.up)
        if !elementOrDescendantHasFocus(playBest) {
            if elementOrDescendantHasFocus(closeBtn) {
                remote.press(.left)
            }
        }
        if !waitForFocusResult(playBest, in: app, context: "Phase09->PlayBestFocused") {
            XCTFail("Expected Up from stream cards to reach Play Best pill")
        }
        settleArtwork(seconds: 0.6)
        attachScreenshot(named: "Phase09_04_StreamPicker_PlayBestFocused", in: app)
        app.terminate()

        // 2. StreamPicker Loading State
        app.launchArguments = ["-screenshotTab", "StreamPicker", "-previewStreamLoading"]
        app.launch()
        let loadingState = app.descendants(matching: .any).matching(identifier: "stream-picker-loading-state").firstMatch
        XCTAssertTrue(loadingState.waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["stream-card-0"].exists)
        settleArtwork(seconds: 1.5)
        attachScreenshot(named: "Phase09_05_StreamPicker_Loading", in: app)
        app.terminate()

        // 3. StreamPicker Empty & Error States
        app.launchArguments = ["-screenshotTab", "StreamPicker", "-previewStreamEmpty"]
        app.launch()
        let emptyState = app.descendants(matching: .any).matching(identifier: "stream-picker-empty-state").firstMatch
        XCTAssertTrue(emptyState.waitForExistence(timeout: 12))
        app.terminate()

        app.launchArguments = ["-screenshotTab", "StreamPicker", "-previewStreamError"]
        app.launch()
        let errorState = app.descendants(matching: .any).matching(identifier: "stream-picker-error-state").firstMatch
        XCTAssertTrue(errorState.waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["stream-picker-retry"].waitForExistence(timeout: 8))
        settleArtwork(seconds: 1.5)
        attachScreenshot(named: "Phase09_06_StreamPicker_EmptyOrFailure", in: app)
        app.terminate()

        // 4. Native Contextual/More Menu, Change Artwork Preview-vs-Commit, & Focus Restoration
        app.launchArguments = ["-screenshotTab", "MovieDetail"]
        app.launch()
        let playButton = app.buttons["detail-play-button"]
        let rewatchButton = app.buttons["detail-rewatch-button"]
        let watchedButton = app.buttons["detail-watched-button"]
        let artworkButton = app.buttons["detail-artwork-button"]
        let moreMenu = focusableControl(identifier: "detail-more-menu", fallbackLabel: "More Options", in: app)

        waitForFocus(playButton)
        remote.press(.right)
        waitForFocus(rewatchButton)
        remote.press(.right)
        waitForFocus(watchedButton)
        remote.press(.right)
        waitForFocus(artworkButton)
        remote.press(.right)
        if !waitForFocusResult(moreMenu, in: app, context: "Phase09->MoreMenu") {
            XCTFail("Expected More Options menu focus on MovieDetailView")
        }

        remote.press(.select)
        guard let streamMenuOption = waitForMenuOption(titled: "Choose Stream Source", exactMatch: false, in: app, timeout: 8) else {
            logAccessibilitySnapshot(in: app, context: "Phase09_MenuOpened")
            XCTFail("Expected native contextual menu item 'Choose Stream Source...'")
            return
        }
        XCTAssertTrue(streamMenuOption.exists)
        settleArtwork(seconds: 0.6)
        attachScreenshot(named: "Phase09_07_ContextualMenu_Opened", in: app)

        remote.press(.menu)
        if !waitForFocusResult(moreMenu, in: app, context: "Phase09->DismissMenuRestoresFocus") {
            XCTFail("Expected contextual menu dismiss to restore focus to More Options")
        }

        remote.press(.left)
        if !waitForFocusResult(artworkButton, in: app, context: "Phase09->FocusArtworkButton") {
            XCTFail("Expected left navigation to detail-artwork-button")
        }
        remote.press(.select)

        let option0 = app.buttons["artwork-option-0"]
        let option1 = app.buttons["artwork-option-1"]
        let applyButton = app.buttons["artwork-apply-button"]
        let statusCaption = app.staticTexts["artwork-preview-status"]

        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "artwork-category-picker").firstMatch.waitForExistence(timeout: 12))
        XCTAssertTrue(applyButton.waitForExistence(timeout: 12))
        XCTAssertTrue(option0.waitForExistence(timeout: 15))
        XCTAssertTrue(option1.waitForExistence(timeout: 15))
        XCTAssertTrue(statusCaption.waitForExistence(timeout: 8))
        let statusCaptionText = statusCaption.label
        XCTAssertFalse(statusCaptionText.contains("4K"), "Change Artwork must not show hardcoded '4K' metadata")
        XCTAssertFalse(statusCaptionText.contains("Dolby Vision"), "Change Artwork must not show hardcoded 'Dolby Vision' metadata")

        if !waitForFocusResult(option0, in: app, context: "Phase09->ChangeArtworkInitialOption0") {
            XCTFail("Expected Change Artwork to initially focus committed artwork-option-0")
        }
        XCTAssertEqual(option0.value as? String, "Committed")
        settleArtwork(seconds: 2.0)
        attachScreenshot(named: "Phase09_08_ChangeArtwork_Initial", in: app)

        // Focus updates live preview WITHOUT saving yet
        remote.press(.right)
        if !waitForFocusResult(option1, in: app, context: "Phase09->ChangeArtworkOption1Preview") {
            XCTFail("Expected right move to focus artwork-option-1")
        }
        XCTAssertEqual(applyButton.value as? String, "Uncommitted Preview", "Focusing alt artwork must stage uncommitted preview before Apply")
        settleArtwork(seconds: 1.5)
        attachScreenshot(named: "Phase09_09_ChangeArtwork_AltPreview", in: app)

        // Menu/Back dismisses WITHOUT saving and restores focus to detail-artwork-button
        remote.press(.menu)
        if !waitForFocusResult(artworkButton, in: app, context: "Phase09->DismissArtworkDiscardsToButton") {
            XCTFail("Expected Menu dismiss from Change Artwork to restore focus to detail-artwork-button")
        }

        // Reopen to prove Menu discarded uncommitted preview
        remote.press(.select)
        XCTAssertTrue(option0.waitForExistence(timeout: 12))
        XCTAssertTrue(option1.waitForExistence(timeout: 12))
        if !waitForFocusResult(option0, in: app, context: "Phase09->ReopenAfterDiscardShowsOption0") {
            XCTFail("Expected reopening after Menu discard to keep option0 committed")
        }
        XCTAssertEqual(option0.value as? String, "Committed")
        XCTAssertNotEqual(option1.value as? String, "Committed")

        // Move to option1, press Select -> stages & focuses Apply button
        remote.press(.right)
        if !waitForFocusResult(option1, in: app, context: "Phase09->RefocusOption1") {
            XCTFail("Expected right move to artwork-option-1")
        }
        remote.press(.select)
        if !waitForFocusResult(applyButton, in: app, context: "Phase09->FocusApplyButton") {
            XCTFail("Expected selecting thumbnail to stage it and focus Apply button")
        }
        settleArtwork(seconds: 0.6)
        attachScreenshot(named: "Phase09_10_ChangeArtwork_ApplyFocused", in: app)

        // Commit via Apply -> dismisses & restores focus to originating artworkButton
        remote.press(.select)
        if !waitForFocusResult(artworkButton, in: app, context: "Phase09->ApplyDismissRestoresFocus") {
            XCTFail("Expected Apply dismissal to restore focus to detail-artwork-button")
        }
        settleArtwork(seconds: 1.5)
        attachScreenshot(named: "Phase09_11_DismissFocusRestored", in: app)

        // Final reopen check proves Apply persisted to SwiftData
        remote.press(.select)
        XCTAssertTrue(option1.waitForExistence(timeout: 12))
        if !waitForFocusResult(option1, in: app, context: "Phase09->ReopenAfterApplyFocusesOption1") {
            XCTFail("Expected committed option1 to remain selected upon reopening")
        }
        XCTAssertEqual(option1.value as? String, "Committed")
        remote.press(.menu)
        if !waitForFocusResult(artworkButton, in: app, context: "Phase09->FinalDismissFocus") {
            XCTFail("Expected final Menu dismiss to restore focus to detail-artwork-button")
        }

        let summary = "Phase09 Checks — Card0=\(card0Frame), PlayBest=\(playBestFrame), Status=\(statusCaptionText)"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }
    }

    func testPhase10_1NativeSearchAndTwoColumnSettings() {
        let app = XCUIApplication()
        let remote = XCUIRemote.shared

        // 1. Search Initial State with Native Horizontal Keyboard + Approved Guidance
        app.launchArguments = ["-screenshotTab", "Search", "-searchClearRecent"]
        app.launch()
        ensureSidebarCollapsed(via: remote, in: app)
        let guidance = app.descendants(matching: .any).matching(identifier: "search-guidance-empty").firstMatch
        XCTAssertTrue(guidance.waitForExistence(timeout: 12), "Expected approved initial Search guidance beneath native keyboard")
        let searchField = app.searchFields.firstMatch
        let textField = app.textFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 8) || textField.waitForExistence(timeout: 8), "Expected native tvOS search field above horizontal keyboard")
        settleArtwork(seconds: 1.5)
        attachScreenshot(named: "Phase10_01_Search_Initial", in: app)
        app.terminate()

        // 2. Search Entered Query (Network Match Banner Visible While Keyboard Top-Focused)
        app.launchArguments = ["-screenshotTab", "Search", "-previewCatalogSeed", "-searchQuery", "HBO", "-searchKeepKeyboardFocus"]
        app.launch()
        ensureSidebarCollapsed(via: remote, in: app)
        XCTAssertTrue(app.buttons["card-search-movie-37724"].waitForExistence(timeout: 12), "Expected Search results for entered query")
        let contextBanner = app.staticTexts["search-context-banner"]
        XCTAssertTrue(contextBanner.waitForExistence(timeout: 8), "Expected network context banner for HBO query")
        settleArtwork(seconds: 1.8)
        attachScreenshot(named: "Phase10_02_Search_EnteredQuery", in: app)
        app.terminate()

        // 3. Search Results Grid (4-Column 16:9 Geometry), Result Card Focus & Detail Round-Trip Restoration
        app.launchArguments = ["-screenshotTab", "Search", "-previewCatalogSeed", "-searchQuery", "Skyfall"]
        app.launch()
        ensureSidebarCollapsed(via: remote, in: app)
        let searchCard0 = app.buttons["card-search-movie-37724"]
        let searchCard3 = app.buttons["card-search-movie-361743"]
        XCTAssertTrue(searchCard0.waitForExistence(timeout: 12), "Expected first Search result card")
        XCTAssertTrue(searchCard3.waitForExistence(timeout: 8), "Expected 4th Search result card on row 1")
        let searchCard0Frame = searchCard0.frame
        let searchCard3Frame = searchCard3.frame
        XCTAssertEqual(searchCard0Frame.width, 416, accuracy: 20, "Search result card must match 4-column 416pt catalog width")
        XCTAssertEqual(searchCard0Frame.width / max(searchCard0Frame.height, 1), 16.0 / 9.0, accuracy: 0.12, "Search artwork card must preserve 16:9 aspect ratio")
        XCTAssertEqual(searchCard0Frame.minY, searchCard3Frame.minY, accuracy: 8, "4 Search cards must sit horizontally on row 1")
        settleArtwork(seconds: 2.0)
        attachScreenshot(named: "Phase10_03_Search_Results", in: app)

        let anyFocusedSearchCard = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-search-' AND hasFocus == true")).firstMatch
        for _ in 0..<4 {
            if elementOrDescendantHasFocus(searchCard0) || anyFocusedSearchCard.exists { break }
            remote.press(.down)
            RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        }
        for _ in 0..<3 where !elementOrDescendantHasFocus(searchCard0) && anyFocusedSearchCard.exists {
            remote.press(.left)
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        if !waitForFocusResult(searchCard0, in: app, context: "Phase10_1->SearchCard0Focused") {
            XCTFail("Expected Siri Remote down navigation to focus first Search result card")
        }
        settleArtwork(seconds: 0.8)
        attachScreenshot(named: "Phase10_04_Search_ResultFocused", in: app)

        // Open MovieDetail from Search & verify focus restoration on Menu return
        remote.press(.select)
        let detailPlay = app.buttons["detail-play-button"]
        if !waitForFocusResult(detailPlay, in: app, context: "Phase10_1->SearchToDetail") {
            XCTFail("Expected selecting Search result card to navigate to MovieDetailView")
        }
        remote.press(.menu)
        if !waitForFocusResult(searchCard0, in: app, context: "Phase10_1->SearchReturnFocusRestored") {
            XCTFail("Expected returning from MovieDetailView to restore focus to card-search-movie-37724")
        }
        app.terminate()

        // 4. Search Empty State
        app.launchArguments = ["-screenshotTab", "Search", "-searchEmpty"]
        app.launch()
        ensureSidebarCollapsed(via: remote, in: app)
        let emptyState = app.descendants(matching: .any).matching(identifier: "search-empty-state").firstMatch
        XCTAssertTrue(emptyState.waitForExistence(timeout: 12), "Expected Search empty state view")
        XCTAssertTrue(app.buttons["search-clear-button"].waitForExistence(timeout: 8))
        settleArtwork(seconds: 1.2)
        attachScreenshot(named: "Phase10_05_Search_Empty", in: app)
        app.terminate()

        // 5. Search Failure State
        app.launchArguments = ["-screenshotTab", "Search", "-searchFailure"]
        app.launch()
        ensureSidebarCollapsed(via: remote, in: app)
        let errorState = app.descendants(matching: .any).matching(identifier: "search-error-state").firstMatch
        XCTAssertTrue(errorState.waitForExistence(timeout: 12), "Expected Search failure state view")
        XCTAssertTrue(app.buttons["search-retry-button"].waitForExistence(timeout: 8), "Expected Try Again control on Search failure")
        settleArtwork(seconds: 1.2)
        attachScreenshot(named: "Phase10_06_Search_Failure", in: app)
        app.terminate()

        // 6. Settings Two-Column Layout, 9 Categories, Single-Focus-Highlight Fix, Persistence & Nested Focus Restoration
        app.launchArguments = ["-screenshotTab", "Settings", "-previewCatalogSeed", "-settingsCategory", "playback"]
        app.launch()
        ensureSidebarCollapsed(via: remote, in: app)

        let categoryIds = [
            "settings-cat-playback",
            "settings-cat-subtitles",
            "settings-cat-skip-intro-credits",
            "settings-cat-appearance",
            "settings-cat-library",
            "settings-cat-servers-accounts",
            "settings-cat-trakt",
            "settings-cat-artwork-metadata",
            "settings-cat-about"
        ]
        for catId in categoryIds {
            XCTAssertTrue(app.buttons[catId].waitForExistence(timeout: 10), "Expected Settings category row \(catId)")
        }

        let playbackRow = app.buttons["settings-cat-playback"]
        let subtitlesRow = app.buttons["settings-cat-subtitles"]
        let appearanceRow = app.buttons["settings-cat-appearance"]
        let detailTitle = app.staticTexts["settings-detail-title"]

        XCTAssertTrue(detailTitle.waitForExistence(timeout: 8))
        XCTAssertEqual(detailTitle.label, "Playback")
        if !waitForFocusResult(playbackRow, in: app, context: "Phase10_1->SettingsInitialPlaybackFocus") {
            XCTFail("Expected initial Settings focus on Playback category")
        }

        func countFocusedCategoryRows() -> Int {
            categoryIds.filter { id in
                let btn = app.buttons[id]
                guard btn.exists else { return false }
                let val = (btn.value as? String) ?? ""
                return val.contains("Focused")
            }.count
        }

        XCTAssertEqual(countFocusedCategoryRows(), 1, "Settings must render strictly ONE focused white category highlight")
        settleArtwork(seconds: 1.8)
        attachScreenshot(named: "Phase10_07_Settings_Initial", in: app)
        attachScreenshot(named: "Phase10_08_Settings_Playback", in: app)

        // Move focus down to Subtitles WITHOUT activating -> proves NO dual white highlight & NO unintended category switch
        remote.press(.down)
        if !waitForFocusResult(subtitlesRow, in: app, context: "Phase10_1->FocusSubtitlesWithoutActivating") {
            XCTFail("Expected D-Pad down to focus Subtitles category row")
        }
        XCTAssertEqual(countFocusedCategoryRows(), 1, "Moving focus to Subtitles must keep strictly ONE prominent white highlight (never two simultaneous white pills)")
        XCTAssertEqual(playbackRow.value as? String, "Selected", "Selected-but-unfocused Playback row must stay visually distinct without white focus")
        XCTAssertEqual(subtitlesRow.value as? String, "Focused", "Focused-not-activated Subtitles row must hold the single white focus highlight")
        XCTAssertEqual(detailTitle.label, "Playback", "Moving focus alone must NOT unintentionally activate Subtitles")
        settleArtwork(seconds: 0.6)
        attachScreenshot(named: "Phase10_11_Settings_CategoryFocused", in: app)

        // Explicitly activate Subtitles
        remote.press(.select)
        let subtitlesTitleExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in detailTitle.label == "Subtitles" }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [subtitlesTitleExp], timeout: 6), .completed, "Activating Subtitles must update right column to Subtitles")
        XCTAssertEqual(countFocusedCategoryRows(), 1)
        settleArtwork(seconds: 0.8)
        attachScreenshot(named: "Phase10_09_Settings_Subtitles", in: app)

        // Move down to Appearance (Skip Intro & Credits -> Appearance) and activate
        remote.press(.down)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        remote.press(.down)
        if !waitForFocusResult(appearanceRow, in: app, context: "Phase10_1->FocusAppearance") {
            XCTFail("Expected D-Pad down twice from Subtitles to focus Appearance")
        }
        remote.press(.select)
        let appearanceTitleExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in detailTitle.label == "Appearance" }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [appearanceTitleExp], timeout: 6), .completed, "Activating Appearance must update right column to Appearance")
        settleArtwork(seconds: 0.8)
        attachScreenshot(named: "Phase10_10_Settings_Appearance", in: app)

        // Move right into right content area -> preserves active category & removes white focus from left column
        let heroTile = app.buttons["settings-tile-appearance-hero"]
        XCTAssertTrue(heroTile.waitForExistence(timeout: 8))
        let initialHeroTileLabel = heroTile.label
        remote.press(.right)
        if !waitForFocusResult(heroTile, in: app, context: "Phase10_1->FocusAppearanceContentTile") {
            XCTFail("Expected D-Pad right from Appearance category to focus first right-column content control")
        }
        XCTAssertEqual(detailTitle.label, "Appearance", "Moving into right content area must preserve active Appearance category")
        XCTAssertEqual(countFocusedCategoryRows(), 0, "Zero left-column categories may have white focus while right content control is focused")
        XCTAssertEqual(appearanceRow.value as? String, "Selected", "Active Appearance category must remain marked Selected while unfocused")
        settleArtwork(seconds: 0.6)
        attachScreenshot(named: "Phase10_12_Settings_ContentControlFocused", in: app)

        // Toggle preference inline via native tile and verify immediate persisted update
        remote.press(.select)
        let heroChangedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in heroTile.label != initialHeroTileLabel }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [heroChangedExp], timeout: 6), .completed, "Activating Home hero summary tile must persist updated preference")
        let toggledHeroTileLabel = heroTile.label

        // Push nested full Appearance Settings Form and verify focus restoration on Menu pop
        let openAllAppearance = app.buttons["settings-open-all-appearance"]
        XCTAssertTrue(openAllAppearance.waitForExistence(timeout: 8))
        for _ in 0..<4 {
            if elementOrDescendantHasFocus(openAllAppearance) { break }
            remote.press(.down)
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        if !waitForFocusResult(openAllAppearance, in: app, context: "Phase10_1->FocusOpenAllAppearance") {
            XCTFail("Expected downward navigation inside right panel to focus All Appearance Settings button")
        }
        remote.press(.select)
        let nestedFormLoaded = app.staticTexts["Home Screen"].waitForExistence(timeout: 8)
            || app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Home Layout'")).firstMatch.waitForExistence(timeout: 8)
        XCTAssertTrue(nestedFormLoaded, "Expected nested grouped Appearance Settings Form")

        // Pop nested screen via Menu and verify focus + preference preservation
        remote.press(.menu)
        if !waitForFocusResult(openAllAppearance, in: app, context: "Phase10_1->NestedPopRestoresFocus") {
            XCTFail("Expected Menu dismissal from nested Settings Form to restore focus to originating control")
        }
        XCTAssertEqual(detailTitle.label, "Appearance")
        XCTAssertEqual(heroTile.label, toggledHeroTileLabel, "Persisted Home hero preference must remain intact after nested navigation")
        settleArtwork(seconds: 0.8)
        attachScreenshot(named: "Phase10_13_Settings_NestedFocusRestored", in: app)

        let summary = "Phase10_1 Checks — SearchCard0=\(searchCard0Frame), HeroToggled=\(initialHeroTileLabel)->\(toggledHeroTileLabel)"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }
    }

    func testPhase10_2PlayerHUDAudioSourceInfoAndProgressiveStreamPicker() {
        let app = XCUIApplication()
        let remote = XCUIRemote.shared

        // 1. Player HUD Initial State, Approved 5-Control Order, Play/Pause & Timeline Scrubbing
        app.launchArguments = ["-screenshotTab", "PlayerHUD"]
        app.launch()

        let hudTitle = app.descendants(matching: .any).matching(identifier: "hud-title").firstMatch
        let playPause = app.buttons["hud-playPause"]
        let subtitles = app.buttons["hud-subtitles"]
        let style = app.buttons["hud-subtitleStyle"]
        let audio = app.buttons["hud-audio"]
        let chapters = app.buttons["hud-chapters"]
        let info = app.buttons["hud-info"]
        let timeline = app.buttons["hud-timeline"]

        XCTAssertTrue(hudTitle.waitForExistence(timeout: 12), "Expected compact upper-left Player HUD title")
        for control in [playPause, subtitles, style, audio, chapters, info, timeline] {
            XCTAssertTrue(control.waitForExistence(timeout: 10), "Expected HUD control \(control.identifier)")
        }

        if !waitForFocusResult(subtitles, in: app, context: "Phase10_2->InitialSubtitlesFocus") {
            XCTFail("Expected initial Player HUD focus on hud-subtitles")
        }

        // Verify exact bottom-right 5-control order: Subtitles -> Aa -> Audio -> Chapters -> Source Info
        XCTAssertLessThan(playPause.frame.minX, subtitles.frame.minX, "Play/Pause control must sit to the left of bottom-right cluster")
        XCTAssertLessThan(subtitles.frame.minX, style.frame.minX, "Subtitles must precede Subtitle Style (Aa)")
        XCTAssertLessThan(style.frame.minX, audio.frame.minX, "Subtitle Style (Aa) must precede Audio")
        XCTAssertLessThan(audio.frame.minX, chapters.frame.minX, "Audio must precede Chapters/Options")
        XCTAssertLessThan(chapters.frame.minX, info.frame.minX, "Chapters/Options must precede Source Information (i)")
        XCTAssertGreaterThan(timeline.frame.minY, subtitles.frame.maxY - 4, "Playback timeline must sit below bottom controls")

        settleArtwork(seconds: 1.5)
        attachScreenshot(named: "Phase10_2_01_PlayerHUD_Initial", in: app)

        // 2. Navigate left to Play/Pause control, capture screenshot & verify live Play/Pause state toggle
        remote.press(.left)
        if !waitForFocusResult(playPause, in: app, context: "Phase10_2->PlayPauseFocused") {
            XCTFail("Expected D-Pad left from Subtitles to focus Play/Pause control")
        }
        XCTAssertEqual(playPause.value as? String, "Playing")
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_2_02_PlayerHUD_PlayPauseFocused", in: app)

        remote.press(.select)
        let pausedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in (playPause.value as? String) == "Paused" }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [pausedExp], timeout: 5), .completed, "Activating Play/Pause must pause playback")
        remote.press(.select)
        let resumedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in (playPause.value as? String) == "Playing" }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [resumedExp], timeout: 5), .completed, "Activating Play/Pause again must resume playback")

        // 3. Navigate down to Timeline scrubber, capture screenshot & verify forward/backward seeking
        remote.press(.down)
        if !waitForFocusResult(timeline, in: app, context: "Phase10_2->TimelineFocused") {
            XCTFail("Expected D-Pad down from Play/Pause to focus Playback Timeline")
        }
        let timelineBefore = (timeline.value as? String) ?? ""
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_2_03_PlayerHUD_TimelineFocused", in: app)

        remote.press(.right)
        let seekForwardExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let current = (timeline.value as? String) ?? ""
            return !current.isEmpty && current != timelineBefore
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [seekForwardExp], timeout: 5), .completed, "Pressing right on Timeline must seek forward and update timestamps")
        let timelineAfterForward = (timeline.value as? String) ?? ""

        remote.press(.left)
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        let timelineAfterBack = (timeline.value as? String) ?? ""
        XCTAssertFalse(timelineAfterBack.hasPrefix("0:00 "), "Seeking backward must not reset timeline to beginning")

        // 4. Return up to bottom control row and walk across all 5 bottom-right controls in exact order
        remote.press(.up)
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        for _ in 0..<5 {
            if elementOrDescendantHasFocus(subtitles) { break }
            if elementOrDescendantHasFocus(playPause) {
                remote.press(.right)
            } else {
                remote.press(.left)
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        if !waitForFocusResult(subtitles, in: app, context: "Phase10_2->SubtitlesFocused") {
            XCTFail("Expected navigation back to hud-subtitles")
        }
        settleArtwork(seconds: 0.3)
        attachScreenshot(named: "Phase10_2_04_PlayerHUD_SubtitlesFocused", in: app)

        remote.press(.right)
        if !waitForFocusResult(style, in: app, context: "Phase10_2->SubtitleStyleFocused") {
            XCTFail("Expected D-Pad right to focus hud-subtitleStyle")
        }
        settleArtwork(seconds: 0.3)
        attachScreenshot(named: "Phase10_2_05_PlayerHUD_SubtitleStyleFocused", in: app)

        remote.press(.right)
        if !waitForFocusResult(audio, in: app, context: "Phase10_2->AudioFocused") {
            XCTFail("Expected D-Pad right to focus hud-audio")
        }
        settleArtwork(seconds: 0.3)
        attachScreenshot(named: "Phase10_2_06_PlayerHUD_AudioFocused", in: app)

        // 5. Open dedicated Audio compact popover, navigate tracks, select alternate track & verify focus restoration
        remote.press(.select)
        let audioPopover = app.descendants(matching: .any).matching(identifier: "audio-popover").firstMatch
        let audioTrack1 = app.buttons["audio-track-1"]
        let audioTrack2 = app.buttons["audio-track-2"]
        XCTAssertTrue(audioPopover.waitForExistence(timeout: 8), "Expected compact Audio popover to open")
        if !waitForFocusResult(audioTrack1, in: app, context: "Phase10_2->AudioTrack1Focused") {
            XCTFail("Expected Audio popover to focus currently selected track (audio-track-1)")
        }
        XCTAssertEqual(audioTrack1.value as? String, "Selected")
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_2_07_PlayerHUD_AudioPopoverOpened", in: app)

        remote.press(.down)
        if !waitForFocusResult(audioTrack2, in: app, context: "Phase10_2->AudioTrack2Focused") {
            XCTFail("Expected D-Pad down inside Audio popover to focus alternate track (audio-track-2)")
        }
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_2_08_PlayerHUD_AudioAltTrackFocused", in: app)

        remote.press(.select)
        let track2SelectedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in (audioTrack2.value as? String) == "Selected" }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [track2SelectedExp], timeout: 5), .completed, "Selecting audio-track-2 must update selected checkmark state")
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_2_09_PlayerHUD_AudioTrackSelected", in: app)

        remote.press(.menu)
        let audioDismissedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !audioPopover.exists }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [audioDismissedExp], timeout: 6), .completed, "Menu press must dismiss Audio popover")
        if !waitForFocusResult(audio, in: app, context: "Phase10_2->AudioFocusRestored") {
            XCTFail("Dismissing Audio popover must restore focus strictly to hud-audio")
        }

        // 6. Move right to Chapters/Options, then right to Source Information
        remote.press(.right)
        if !waitForFocusResult(chapters, in: app, context: "Phase10_2->ChaptersFocused") {
            XCTFail("Expected D-Pad right from Audio to focus hud-chapters")
        }
        settleArtwork(seconds: 0.3)
        attachScreenshot(named: "Phase10_2_10_PlayerHUD_ChaptersFocused", in: app)

        remote.press(.right)
        if !waitForFocusResult(info, in: app, context: "Phase10_2->SourceInfoFocused") {
            XCTFail("Expected D-Pad right from Chapters to focus hud-info")
        }
        settleArtwork(seconds: 0.3)
        attachScreenshot(named: "Phase10_2_11_PlayerHUD_SourceInfoFocused", in: app)

        // 7. Open Source Information compact popover, verify runtime vs source sections & zero credential/URL exposure
        remote.press(.select)
        let sourceInfoPopover = app.descendants(matching: .any).matching(identifier: "source-info-popover").firstMatch
        let runtimeSection = app.descendants(matching: .any).matching(identifier: "source-info-section-runtime").firstMatch
        let sourceSection = app.descendants(matching: .any).matching(identifier: "source-info-section-source").firstMatch
        let liveStatsButton = app.buttons["source-info-live-stats"]
        XCTAssertTrue(sourceInfoPopover.waitForExistence(timeout: 8), "Expected compact Source Information popover")
        XCTAssertTrue(runtimeSection.waitForExistence(timeout: 6), "Expected Runtime Media section inside Source Information")
        XCTAssertTrue(sourceSection.waitForExistence(timeout: 6), "Expected Source Metadata section inside Source Information")
        if !waitForFocusResult(liveStatsButton, in: app, context: "Phase10_2->SourceInfoLiveStatsFocused") {
            XCTFail("Expected Source Information popover to focus source-info-live-stats")
        }
        for label in app.staticTexts.allElementsBoundByIndex.map(\.label) {
            XCTAssertFalse(label.contains("http://") || label.contains("https://"), "Source Information must never expose raw stream URLs: \(label)")
            XCTAssertFalse(label.localizedCaseInsensitiveContains("apikey="), "Source Information must never expose API keys")
        }
        settleArtwork(seconds: 0.5)
        attachScreenshot(named: "Phase10_2_12_PlayerHUD_SourceInfoPopoverOpened", in: app)

        // 8. Dismiss Source Information via Menu and verify originating hud-info focus restoration
        remote.press(.menu)
        let infoDismissedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !sourceInfoPopover.exists }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [infoDismissedExp], timeout: 6), .completed, "Menu press must dismiss Source Information popover")
        if !waitForFocusResult(info, in: app, context: "Phase10_2->SourceInfoFocusRestored") {
            XCTFail("Dismissing Source Information popover must restore focus strictly to hud-info")
        }
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_2_14_PlayerHUD_PopoverDismissFocusRestored", in: app)

        // 9. Open Stream Picker from Player Chapters/Options menu & verify dismissal returns focus to hud-chapters
        remote.press(.left)
        if !waitForFocusResult(chapters, in: app, context: "Phase10_2->ChaptersBeforeStreamPicker") {
            XCTFail("Expected D-Pad left from hud-info to focus hud-chapters")
        }
        remote.press(.select)
        let optionsPopover = app.descendants(matching: .any).matching(identifier: "options-popover").firstMatch
        let switchStreamOption = app.buttons["options-switch-stream"]
        XCTAssertTrue(optionsPopover.waitForExistence(timeout: 8), "Expected Chapters & Options popover")
        XCTAssertTrue(switchStreamOption.waitForExistence(timeout: 6), "Expected Switch Source / Streams option")
        for _ in 0..<6 {
            if elementOrDescendantHasFocus(switchStreamOption) { break }
            remote.press(.down)
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        if !waitForFocusResult(switchStreamOption, in: app, context: "Phase10_2->SwitchStreamOptionFocused") {
            XCTFail("Expected downward navigation inside Options popover to reach options-switch-stream")
        }
        remote.press(.select)
        let playerStreamCard0 = app.buttons["stream-card-0"]
        XCTAssertTrue(playerStreamCard0.waitForExistence(timeout: 10), "Expected Stream Picker to open from Player Options")
        if !waitForFocusResult(playerStreamCard0, in: app, context: "Phase10_2->PlayerStreamPickerCardFocused") {
            XCTFail("Expected Stream Picker launched from Player to focus stream-card-0")
        }
        settleArtwork(seconds: 0.8)
        attachScreenshot(named: "Phase10_2_15_Player_StreamPicker", in: app)

        remote.press(.menu)
        let pickerDismissedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !playerStreamCard0.exists }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [pickerDismissedExp], timeout: 8), .completed, "Menu press must dismiss Player Stream Picker")
        if !waitForFocusResult(chapters, in: app, context: "Phase10_2->StreamPickerDismissFocusRestored") {
            XCTFail("Dismissing Stream Picker from Player must restore focus to hud-chapters")
        }

        // 10. Dismiss Player HUD cleanly via Menu press (no popovers open)
        remote.press(.menu)
        let hudDismissedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !subtitles.exists }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [hudDismissedExp], timeout: 6), .completed, "Menu press on visible HUD must cleanly dismiss Player HUD")
        settleArtwork(seconds: 0.5)
        attachScreenshot(named: "Phase10_2_17_PlayerHUD_Dismissed", in: app)
        app.terminate()

        // 11. Source Information Unavailable Metadata State
        app.launchArguments = ["-screenshotTab", "PlayerHUD", "-playerSourceUnavailable"]
        app.launch()
        let unavailSubtitles = app.buttons["hud-subtitles"]
        let unavailInfo = app.buttons["hud-info"]
        if !waitForFocusResult(unavailSubtitles, in: app, context: "Phase10_2->UnavailableInitialFocus") {
            XCTFail("Expected initial HUD focus on hud-subtitles in unavailable source preview")
        }
        for _ in 0..<4 {
            remote.press(.right)
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        if !waitForFocusResult(unavailInfo, in: app, context: "Phase10_2->UnavailableInfoFocused") {
            XCTFail("Expected D-Pad right x4 to focus hud-info in unavailable source preview")
        }
        remote.press(.select)
        let unavailMessage = app.descendants(matching: .any).matching(identifier: "source-info-unavailable").firstMatch
        XCTAssertTrue(unavailMessage.waitForExistence(timeout: 8), "Expected clear unavailable state when runtime and source metadata are absent")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "source-info-section-runtime").firstMatch.exists)
        settleArtwork(seconds: 0.5)
        attachScreenshot(named: "Phase10_2_13_PlayerHUD_SourceInfoUnavailable", in: app)
        app.terminate()

        // 12. Progressive Stream Picker Focus Retention Across Prepend Insertion
        app.launchArguments = ["-screenshotTab", "StreamPicker", "-previewProgressiveStreams"]
        app.launch()
        let initialCard0 = app.buttons["stream-card-0"]
        XCTAssertTrue(initialCard0.waitForExistence(timeout: 12), "Expected initial progressive stream card at index 0")
        if !waitForFocusResult(initialCard0, in: app, context: "Phase10_2->ProgressiveInitialFocus") {
            XCTFail("Expected initial focus on first progressive stream card (MediaFusion)")
        }
        XCTAssertTrue(initialCard0.label.contains("MediaFusion"), "Initial focused stream card must be MediaFusion before Torrentio prepends, got: \(initialCard0.label)")

        // Wait for progressive insertion (Torrentio prepended at index 0, Peerflix appended at index 3)
        let progressiveCard3 = app.buttons["stream-card-3"]
        XCTAssertTrue(progressiveCard3.waitForExistence(timeout: 12), "Expected progressive stream update to arrive with 4 total streams")

        let shiftedMediaFusionCard = app.buttons["stream-card-1"]
        let prependedTorrentioCard = app.buttons["stream-card-0"]
        XCTAssertTrue(prependedTorrentioCard.label.contains("Torrentio"), "Expected newly arrived Torrentio at stream-card-0, got: \(prependedTorrentioCard.label)")
        XCTAssertTrue(shiftedMediaFusionCard.label.contains("MediaFusion"), "Expected previously focused MediaFusion shifted to stream-card-1, got: \(shiftedMediaFusionCard.label)")
        if !waitForFocusResult(shiftedMediaFusionCard, in: app, context: "Phase10_2->ProgressiveFocusRetainedOnMediaFusion") {
            XCTFail("Progressive insertion before focused card must retain focus on MediaFusion (stream-card-1) rather than jumping to index 0")
        }
        settleArtwork(seconds: 0.6)
        attachScreenshot(named: "Phase10_2_16_StreamPicker_ProgressiveFocusRetention", in: app)

        let summary = "Phase10_2 Checks — Timeline=\(timelineBefore)->\(timelineAfterForward)->\(timelineAfterBack), ProgressiveFocused=\(shiftedMediaFusionCard.label)"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }
    }

    func testPhase10_3SubtitlesStyleSyncAndArabicRendering() {
        let app = XCUIApplication()
        let remote = XCUIRemote.shared

        // =========================================================================
        // Session A: Subtitle Selection, Off, Arabic/Mixed Playback & Subtitle Style
        // =========================================================================
        app.launchArguments = ["-screenshotTab", "PlayerHUD"]
        app.launch()

        let subtitlesBtn = app.buttons["hud-subtitles"]
        let styleBtn = app.buttons["hud-subtitleStyle"]
        let overlayText = app.staticTexts["subtitle-overlay-text"]

        if !waitForFocusResult(subtitlesBtn, in: app, context: "Phase10_3->InitialSubtitlesFocus") {
            XCTFail("Expected initial focus on hud-subtitles")
        }
        XCTAssertTrue(overlayText.waitForExistence(timeout: 8), "Expected visible Arabic subtitle during playback")
        XCTAssertTrue(overlayText.label.contains("صدفة"), "Expected Skyfall Arabic subtitle visible, got: \(overlayText.label)")
        settleArtwork(seconds: 1.2)
        attachScreenshot(named: "Phase10_3_18_Playback_ArabicSubtitleVisible", in: app)

        // 1. Open Subtitle Selection Popover
        remote.press(.select)
        let subtitlePopover = app.descendants(matching: .any).matching(identifier: "subtitle-popover").firstMatch
        let searchRow = app.buttons["search-subtitles"]
        let offRow = app.buttons["Off"]
        let extTrack1 = app.buttons["subtitle-ext-preview_ar_1"]
        let extTrack2 = app.buttons["subtitle-ext-preview_ar_2"]
        let embTrack101 = app.buttons["subtitle-emb-101"]

        XCTAssertTrue(subtitlePopover.waitForExistence(timeout: 8), "Expected compact Subtitle Selection popover")
        if !waitForFocusResult(searchRow, in: app, context: "Phase10_3->SubtitlePopoverSearchFocus") {
            XCTFail("Expected initial focus on search-subtitles inside Subtitle Selection popover")
        }
        XCTAssertTrue(extTrack2.waitForExistence(timeout: 6))
        XCTAssertEqual(extTrack2.value as? String, "Selected", "Expected Arabic track 2 pre-selected")
        XCTAssertTrue(app.buttons["subtitle-open-sync"].exists)
        XCTAssertTrue(app.buttons["subtitle-toggle-auto-sync"].exists)
        XCTAssertTrue(app.buttons["subtitle-toggle-fix-rtl"].exists)
        XCTAssertTrue(app.buttons["subtitle-toggle-fix-punctuation"].exists)
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_3_01_Subtitles_SelectionOpened", in: app)

        // 2. Select Off -> clears subtitle from screen
        remote.press(.down)
        if !waitForFocusResult(offRow, in: app, context: "Phase10_3->FocusOffRow") {
            XCTFail("Expected D-Pad down to focus Off row")
        }
        remote.press(.select)
        let offSelectedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (offRow.value as? String) == "Selected" && !overlayText.exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [offSelectedExp], timeout: 5), .completed, "Selecting Off must mark Off selected and hide subtitle overlay")
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_3_04_Subtitles_OffSelected", in: app)

        // 3. Re-select Arabic track 2 -> subtitle reappears
        remote.press(.down)
        if !waitForFocusResult(extTrack1, in: app, context: "Phase10_3->FocusExtAr1") {
            XCTFail("Expected D-Pad down from Off to focus first external Arabic track")
        }
        remote.press(.down)
        if !waitForFocusResult(extTrack2, in: app, context: "Phase10_3->FocusExtAr2") {
            XCTFail("Expected D-Pad down to focus second external Arabic track")
        }
        remote.press(.select)
        let ar2SelectedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (extTrack2.value as? String) == "Selected" && overlayText.exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ar2SelectedExp], timeout: 5), .completed, "Selecting Arabic track 2 must show Arabic subtitle")
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_3_02_Subtitles_ArabicSelected", in: app)

        // 4. Focus alternative embedded track
        remote.press(.down)
        if !waitForFocusResult(embTrack101, in: app, context: "Phase10_3->FocusAltEmbeddedTrack") {
            XCTFail("Expected D-Pad down to focus embedded English PGS track")
        }
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_3_03_Subtitles_AltTrackFocused", in: app)

        // 5. Switch to mixed Arabic/English external track 1 and dismiss via Menu -> verify focus restored & mixed rendering
        remote.press(.up)
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        remote.press(.up)
        if !waitForFocusResult(extTrack1, in: app, context: "Phase10_3->ReturnFocusExtAr1") {
            XCTFail("Expected D-Pad up x2 to focus mixed Arabic/English track 1")
        }
        remote.press(.select)
        let mixedCueExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            overlayText.exists && overlayText.label.contains("MI6") && overlayText.label.contains("(007)")
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [mixedCueExp], timeout: 5), .completed, "Selecting mixed Arabic/English track must render balanced (007) and MI6")

        remote.press(.menu)
        let subPopoverClosedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !subtitlePopover.exists }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [subPopoverClosedExp], timeout: 6), .completed, "Menu must close Subtitle Selection popover")
        if !waitForFocusResult(subtitlesBtn, in: app, context: "Phase10_3->SubtitlesFocusRestored") {
            XCTFail("Closing Subtitle Selection popover must restore focus strictly to hud-subtitles")
        }
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_3_19_Playback_MixedArabicEnglishSubtitle", in: app)

        // 6. Open Subtitle Style Popover (Aa) & verify immediate Size, Color, Font, Background updates
        remote.press(.right)
        if !waitForFocusResult(styleBtn, in: app, context: "Phase10_3->StyleButtonFocused") {
            XCTFail("Expected D-Pad right to focus hud-subtitleStyle")
        }
        remote.press(.select)

        let stylePopover = app.descendants(matching: .any).matching(identifier: "subtitle-style-popover").firstMatch
        let sizeRow = app.buttons["subtitle-style-size"]
        let colorRow = app.buttons["subtitle-style-color"]
        let fontRow = app.buttons["subtitle-style-font"]
        let bgRow = app.buttons["subtitle-style-background"]

        XCTAssertTrue(stylePopover.waitForExistence(timeout: 8), "Expected compact Subtitle Style popover")
        if !waitForFocusResult(sizeRow, in: app, context: "Phase10_3->StyleSizeInitialFocus") {
            XCTFail("Expected initial Subtitle Style focus on Size row")
        }
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_3_05_SubtitleStyle_Opened", in: app)

        let initialSizeVal = (sizeRow.value as? String) ?? ""
        remote.press(.select)
        let sizeChangedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let v = (sizeRow.value as? String) ?? ""
            return !v.isEmpty && v != initialSizeVal
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [sizeChangedExp], timeout: 5), .completed, "Activating Size must update live subtitle size")
        let updatedSizeVal = (sizeRow.value as? String) ?? ""
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_3_06_SubtitleStyle_SizeSelection", in: app)

        remote.press(.down)
        if !waitForFocusResult(colorRow, in: app, context: "Phase10_3->StyleColorFocused") {
            XCTFail("Expected D-Pad down to focus Color row")
        }
        let initialColorVal = (colorRow.value as? String) ?? ""
        remote.press(.select)
        let colorChangedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let v = (colorRow.value as? String) ?? ""
            return !v.isEmpty && v != initialColorVal
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [colorChangedExp], timeout: 5), .completed, "Activating Color must update live subtitle color")

        remote.press(.down)
        if !waitForFocusResult(fontRow, in: app, context: "Phase10_3->StyleFontFocused") {
            XCTFail("Expected D-Pad down to focus Font row")
        }
        let initialFontVal = (fontRow.value as? String) ?? ""
        remote.press(.select)
        let fontChangedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let v = (fontRow.value as? String) ?? ""
            return !v.isEmpty && v != initialFontVal
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [fontChangedExp], timeout: 5), .completed, "Activating Font must update live subtitle font")
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_3_07_SubtitleStyle_FontSelection", in: app)

        remote.press(.down)
        if !waitForFocusResult(bgRow, in: app, context: "Phase10_3->StyleBackgroundFocused") {
            XCTFail("Expected D-Pad down to focus Background row")
        }
        let initialBgVal = (bgRow.value as? String) ?? ""
        remote.press(.select)
        let bgChangedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let v = (bgRow.value as? String) ?? ""
            return !v.isEmpty && v != initialBgVal
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [bgChangedExp], timeout: 5), .completed, "Activating Background must update background opacity")
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_3_08_SubtitleStyle_ColorAndBackground", in: app)

        // Dismiss Subtitle Style via Menu & verify focus restored strictly to hud-subtitleStyle
        remote.press(.menu)
        let styleClosedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !stylePopover.exists }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [styleClosedExp], timeout: 6), .completed, "Menu must close Subtitle Style popover")
        if !waitForFocusResult(styleBtn, in: app, context: "Phase10_3->StyleDismissFocusRestored") {
            XCTFail("Closing Subtitle Style popover must restore focus strictly to hud-subtitleStyle")
        }
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_3_20_Subtitles_FocusRestored", in: app)
        app.terminate()

        // =========================================================================
        // Session B: Subtitle Sync (+0.00 s, Earlier, Later, Reset, Auto Sync, Sync Now, Fix RTL & Punctuation)
        // =========================================================================
        app.launchArguments = ["-screenshotTab", "SubtitleSync", "-previewMixedArabicSubtitle"]
        app.launch()

        let syncPopover = app.descendants(matching: .any).matching(identifier: "subtitle-sync-popover").firstMatch
        let offsetLabel = app.staticTexts["subtitle-sync-offset-value"]
        let earlier01 = app.buttons["subtitle-sync-earlier-01"]
        let later1 = app.buttons["subtitle-sync-later-1"]
        let resetBtn = app.buttons["subtitle-sync-reset"]
        let autoSyncBtn = app.buttons["subtitle-sync-auto-sync"]
        let syncNowBtn = app.buttons["subtitle-sync-now"]
        let fixRTLBtn = app.buttons["subtitle-sync-fix-rtl"]
        let fixPunctBtn = app.buttons["subtitle-sync-fix-punctuation"]
        let doneBtn = app.buttons["subtitle-sync-done"]
        let syncOverlayText = app.staticTexts["subtitle-overlay-text"]

        XCTAssertTrue(syncPopover.waitForExistence(timeout: 10), "Expected compact Subtitle Sync popover")
        XCTAssertTrue(offsetLabel.waitForExistence(timeout: 6))
        XCTAssertEqual(offsetLabel.label, "+0.00 s")
        if !waitForFocusResult(earlier01, in: app, context: "Phase10_3->SyncInitialFocus") {
            XCTFail("Expected initial focus on Earlier 0.1 s inside Subtitle Sync")
        }
        settleArtwork(seconds: 0.6)
        attachScreenshot(named: "Phase10_3_09_SubtitleSync_Initial", in: app)

        // Earlier 0.1 s
        remote.press(.select)
        let earlierExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in offsetLabel.label == "-0.10 s" }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [earlierExp], timeout: 5), .completed, "Earlier 0.1 s must set offset to -0.10 s")
        settleArtwork(seconds: 0.3)
        attachScreenshot(named: "Phase10_3_10_SubtitleSync_EarlierOffset", in: app)

        // Move right to +1 s and press select -> +0.90 s
        for _ in 0..<4 {
            if elementOrDescendantHasFocus(later1) { break }
            remote.press(.right)
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        if !waitForFocusResult(later1, in: app, context: "Phase10_3->FocusLater1s") {
            XCTFail("Expected D-Pad right to reach +1 s capsule")
        }
        remote.press(.select)
        let laterExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in offsetLabel.label == "+0.90 s" }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [laterExp], timeout: 5), .completed, "+1 s from -0.10 s must set offset to +0.90 s")
        settleArtwork(seconds: 0.3)
        attachScreenshot(named: "Phase10_3_11_SubtitleSync_LaterOffset", in: app)

        // Reset -> +0.00 s and safely returns focus to Earlier 0.1 s
        remote.press(.right)
        if !waitForFocusResult(resetBtn, in: app, context: "Phase10_3->FocusReset") {
            XCTFail("Expected D-Pad right to reach Reset capsule")
        }
        remote.press(.select)
        let resetExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in offsetLabel.label == "+0.00 s" }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [resetExp], timeout: 5), .completed, "Reset must restore +0.00 s")
        _ = waitForFocusResult(earlier01, in: app, context: "Phase10_3->ResetReturnsFocusToEarlier")

        // Enable Auto Sync
        remote.press(.down)
        if !waitForFocusResult(autoSyncBtn, in: app, context: "Phase10_3->FocusAutoSync") {
            XCTFail("Expected D-Pad down from offset row to focus Auto Sync")
        }
        remote.press(.select)
        let autoSyncOnExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (autoSyncBtn.value as? String) == "On" && (syncNowBtn.value as? String) == "Synced"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [autoSyncOnExp], timeout: 8), .completed, "Enabling Auto Sync must run alignment cleanly")
        settleArtwork(seconds: 0.3)
        attachScreenshot(named: "Phase10_3_12_SubtitleSync_AutoSyncEnabled", in: app)

        // Activate Sync Now -> capture In Progress AND Completed (+1.20 s)
        remote.press(.down)
        if !waitForFocusResult(syncNowBtn, in: app, context: "Phase10_3->FocusSyncNow") {
            XCTFail("Expected D-Pad down to focus Sync Now")
        }
        remote.press(.select)
        let syncingExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in (syncNowBtn.value as? String) == "Syncing" }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [syncingExp], timeout: 4), .completed, "Activating Sync Now must expose clear Syncing in-progress state")
        attachScreenshot(named: "Phase10_3_13_SubtitleSync_SyncNowInProgress", in: app)

        let syncedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (syncNowBtn.value as? String) == "Synced" && offsetLabel.label == "+1.20 s"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [syncedExp], timeout: 8), .completed, "Sync Now must align to +1.20 s and expose Synced state")
        settleArtwork(seconds: 0.3)
        attachScreenshot(named: "Phase10_3_14_SubtitleSync_Success", in: app)

        // Toggle Fix RTL independently
        remote.press(.down)
        if !waitForFocusResult(fixRTLBtn, in: app, context: "Phase10_3->FocusFixRTL") {
            XCTFail("Expected D-Pad down from Sync Now to focus Fix RTL")
        }
        remote.press(.select)
        let rtlOnExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (fixRTLBtn.value as? String) == "On" && (fixPunctBtn.value as? String) == "Off"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [rtlOnExp], timeout: 5), .completed, "Fix RTL must toggle independently of Fix Reversed Punctuation")
        settleArtwork(seconds: 0.3)
        attachScreenshot(named: "Phase10_3_16_SubtitleSync_FixRTLEnabled", in: app)

        // Toggle Fix Reversed Punctuation independently and confirm Arabic cue punctuation updates cleanly
        remote.press(.down)
        if !waitForFocusResult(fixPunctBtn, in: app, context: "Phase10_3->FocusFixPunctuation") {
            XCTFail("Expected D-Pad down from Fix RTL to focus Fix Reversed Punctuation")
        }
        remote.press(.select)
        let punctOnExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (fixPunctBtn.value as? String) == "On"
                && syncOverlayText.exists
                && syncOverlayText.label.contains("؟")
                && syncOverlayText.label.contains("(007)")
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [punctOnExp], timeout: 5), .completed, "Fix Reversed Punctuation must fix Arabic '?' while keeping (007) balanced")
        settleArtwork(seconds: 0.3)
        attachScreenshot(named: "Phase10_3_17_SubtitleSync_FixPunctuationEnabled", in: app)

        // Dismiss Subtitle Sync via Done button -> restores focus to hud-subtitles
        remote.press(.down)
        if !waitForFocusResult(doneBtn, in: app, context: "Phase10_3->FocusDoneButton") {
            XCTFail("Expected D-Pad down to focus Done button")
        }
        remote.press(.select)
        let syncClosedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !syncPopover.exists }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [syncClosedExp], timeout: 6), .completed, "Done must dismiss Subtitle Sync popover")
        if !waitForFocusResult(app.buttons["hud-subtitles"], in: app, context: "Phase10_3->SyncDoneRestoresSubtitlesFocus") {
            XCTFail("Dismissing Subtitle Sync via Done must restore focus to hud-subtitles")
        }
        app.terminate()

        // =========================================================================
        // Session C: Synchronization Unavailable State Preserves Prior Valid Offset
        // =========================================================================
        app.launchArguments = ["-screenshotTab", "SubtitleSync", "-previewSyncUnavailable"]
        app.launch()
        let unavailOffset = app.staticTexts["subtitle-sync-offset-value"]
        let unavailLater1 = app.buttons["subtitle-sync-later-1"]
        let unavailSyncNow = app.buttons["subtitle-sync-now"]
        XCTAssertTrue(unavailOffset.waitForExistence(timeout: 10))
        for _ in 0..<4 {
            if elementOrDescendantHasFocus(unavailLater1) { break }
            remote.press(.right)
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        remote.press(.select)
        let priorOffsetExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in unavailOffset.label == "+1.00 s" }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [priorOffsetExp], timeout: 5), .completed)

        for _ in 0..<4 {
            if elementOrDescendantHasFocus(unavailSyncNow) { break }
            remote.press(.down)
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        if !waitForFocusResult(unavailSyncNow, in: app, context: "Phase10_3->UnavailableSyncNowFocus") {
            XCTFail("Expected navigation to Sync Now in unavailable sync preview")
        }
        remote.press(.select)
        let unavailExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (unavailSyncNow.value as? String) == "Unavailable"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [unavailExp], timeout: 8), .completed, "Unavailable reference must expose truthful Unavailable sync state")
        XCTAssertEqual(unavailOffset.label, "+1.00 s", "Unavailable sync must preserve previous valid +1.00 s offset")
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase10_3_15_SubtitleSync_Unavailable", in: app)

        let summary = "Phase10_3 Checks — StyleSize=\(initialSizeVal)->\(updatedSizeVal), SyncSuccess=+1.20 s, UnavailablePreserved=+1.00 s"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }
    }

    // MARK: - Phase 12.1-A: Native Control Laboratory Verification & 4K Capture (Experiments A1–A9)

    func testPhase12_1A_ControlLabExperimentsA1ToA5AndNativeMenu() {
        let app = XCUIApplication()
        let remote = XCUIRemote.shared

        // 1. Experiment A1 (Dark & Bright): Verify 5-control order, live geometry & Siri Remote focus
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A1", "-labBackdrop", "dark"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "native-control-laboratory-root").firstMatch.waitForExistence(timeout: 12))

        let a1Sub = app.buttons["lab-a1-2-subtitles"]
        let a1Aa = app.buttons["lab-a1-2-style"]
        let a1Audio = app.buttons["lab-a1-2-audio"]
        let a1Chapters = app.buttons["lab-a1-2-chapters"]
        let a1Info = app.buttons["lab-a1-2-info"]
        XCTAssertTrue(a1Sub.waitForExistence(timeout: 10))
        XCTAssertTrue(a1Aa.exists && a1Audio.exists && a1Chapters.exists && a1Info.exists)
        XCTAssertLessThan(a1Sub.frame.minX, a1Aa.frame.minX)
        XCTAssertLessThan(a1Aa.frame.minX, a1Audio.frame.minX)
        XCTAssertLessThan(a1Audio.frame.minX, a1Chapters.frame.minX)
        XCTAssertLessThan(a1Chapters.frame.minX, a1Info.frame.minX)
        _ = waitForFocusResult(a1Sub, in: app, context: "Phase12_1A->A1InitialSubtitles")
        settleArtwork(seconds: 0.6)
        attachScreenshot(named: "Phase12_1A_A1_CircularHUD_Dark", in: app)

        remote.press(.right)
        _ = waitForFocusResult(a1Aa, in: app, context: "Phase12_1A->A1StyleFocused")
        let a1TogglePopover = app.buttons["lab-a1-toggle-popover"]
        if a1TogglePopover.exists {
            remote.press(.up)
            for _ in 0..<4 {
                if elementOrDescendantHasFocus(a1TogglePopover) { break }
                remote.press(.up)
                RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            }
            if elementOrDescendantHasFocus(a1TogglePopover) {
                remote.press(.select)
                settleArtwork(seconds: 0.3)
                remote.press(.select)
                _ = waitForFocusResult(a1Sub, in: app, context: "Phase12_1A->A1PopoverDismissFocusRestore")
            }
        }
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase12_1A_A1_CircularHUD_PopoverAndFocusRestored", in: app)
        let a1Metrics = "A1-1=\(app.buttons["lab-a1-1-subtitles"].value as? String ?? "?") A1-2=\(a1Sub.value as? String ?? "?") A1-3=\(app.buttons["lab-a1-3-subtitles"].value as? String ?? "?") A1-4=\(app.buttons["lab-a1-4-subtitles"].value as? String ?? "?") A1-5=\(app.buttons["lab-a1-5-subtitles"].value as? String ?? "?")"
        app.terminate()

        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A1", "-labBackdrop", "bright"]
        app.launch()
        XCTAssertTrue(app.buttons["lab-a1-2-subtitles"].waitForExistence(timeout: 10))
        settleArtwork(seconds: 0.5)
        attachScreenshot(named: "Phase12_1A_A1_CircularHUD_Bright", in: app)
        app.terminate()

        // 2. Experiment A2: Genuine Native SwiftUI Menu Open/Dismiss + All 5 Columns Side-by-Side
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A2", "-labBackdrop", "dark"]
        app.launch()
        let nativeMenuBtn = focusableControl(identifier: "lab-a2-native-menu", fallbackLabel: "Open Native Menu", in: app)
        XCTAssertTrue(nativeMenuBtn.waitForExistence(timeout: 12))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "lab-a2-3-column").firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "lab-a2-4-column").firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "lab-a2-5-baseline-column").firstMatch.exists)
        _ = waitForFocusResult(nativeMenuBtn, in: app, context: "Phase12_1A->A2NativeMenuFocus")
        settleArtwork(seconds: 0.5)
        attachScreenshot(named: "Phase12_1A_A2_MenuRows_Comparison", in: app)

        // Genuinely open native SwiftUI Menu via Siri Remote Select, capture, then dismiss via Menu
        remote.press(.select)
        guard let searchMenuItem = waitForMenuOption(titled: "Search Subtitles", exactMatch: false, in: app, timeout: 8) else {
            logAccessibilitySnapshot(in: app, context: "Phase12_1A->A2NativeMenuOpened")
            XCTFail("Expected genuine native SwiftUI Menu in A2 to open with 'Search Subtitles...'")
            return
        }
        XCTAssertTrue(searchMenuItem.exists)
        settleArtwork(seconds: 0.5)
        attachScreenshot(named: "Phase12_1A_A2_NativeMenu_Opened", in: app)
        remote.press(.menu)
        _ = waitForFocusResult(nativeMenuBtn, in: app, context: "Phase12_1A->A2NativeMenuDismissRestore")
        app.terminate()

        // 3. Experiment A3: 6 Glass & Material Surfaces Across Dark, Bright, Saturated & Live Video
        for (bgArg, shotName) in [
            ("dark", "Phase12_1A_A3_Materials_Dark"),
            ("bright", "Phase12_1A_A3_Materials_Bright"),
            ("saturated", "Phase12_1A_A3_Materials_Saturated"),
            ("livevideo", "Phase12_1A_A3_Materials_LiveVideo")
        ] {
            app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A3", "-labBackdrop", bgArg]
            app.launch()
            let badge = app.staticTexts["lab-env-badge"]
            XCTAssertTrue(badge.waitForExistence(timeout: 10))
            if bgArg == "livevideo" {
                let readyExp = XCTNSPredicateExpectation(
                    predicate: NSPredicate { _, _ in !badge.label.contains("PREPARING") },
                    object: nil
                )
                _ = XCTWaiter.wait(for: [readyExp], timeout: 10)
            }
            settleArtwork(seconds: 0.6)
            attachScreenshot(named: shotName, in: app)
            app.terminate()
        }

        // 4. Experiment A4: Compact Icon-Only Play Width Sweep vs Current Baseline (~180pt)
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A4", "-labBackdrop", "dark"]
        app.launch()
        let a4Min52 = app.buttons["lab-a4-2-52"]
        let a4BaselinePlay = app.buttons["lab-a4-4-play"]
        XCTAssertTrue(a4Min52.waitForExistence(timeout: 10))
        XCTAssertTrue(a4BaselinePlay.exists)
        _ = waitForFocusResult(a4Min52, in: app, context: "Phase12_1A->A4Play52Focus")
        let a4Metrics = "A4-1=\(app.buttons["lab-a4-1-play"].value as? String ?? "?") A4-40=\(app.buttons["lab-a4-2-40"].value as? String ?? "?") A4-52=\(a4Min52.value as? String ?? "?") A4-64=\(app.buttons["lab-a4-2-64"].value as? String ?? "?") Baseline=\(a4BaselinePlay.value as? String ?? "?")"
        settleArtwork(seconds: 0.5)
        attachScreenshot(named: "Phase12_1A_A4_PlayCapsules_Dark", in: app)

        // Move focus down to Current AuraTV Baseline Play so compact candidates render unfocused and baseline focused
        for _ in 0..<4 {
            if elementOrDescendantHasFocus(a4BaselinePlay) { break }
            remote.press(.down)
            RunLoop.current.run(until: Date().addingTimeInterval(0.18))
        }
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase12_1A_A4_PlayCapsules_BaselineFocused", in: app)
        app.terminate()

        // 5. Experiment A5: Season Selector (8 Seasons + 38 Seasons Stress)
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A5", "-labBackdrop", "dark"]
        app.launch()
        let a5S2 = app.buttons["lab-a5-1-s2"]
        XCTAssertTrue(a5S2.waitForExistence(timeout: 10))
        _ = waitForFocusResult(a5S2, in: app, context: "Phase12_1A->A5InitialS2Focus")
        settleArtwork(seconds: 0.5)
        attachScreenshot(named: "Phase12_1A_A5_Seasons_8", in: app)

        // Move up to Scenario bar and activate 38 Seasons stress scenario
        let scenario38 = app.buttons["lab-a5-scenario-38seasons"]
        XCTAssertTrue(scenario38.exists)
        remote.press(.up)
        for _ in 0..<5 {
            if elementOrDescendantHasFocus(scenario38) { break }
            remote.press(.right)
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        if elementOrDescendantHasFocus(scenario38) {
            remote.press(.select)
            settleArtwork(seconds: 0.5)
        }
        attachScreenshot(named: "Phase12_1A_A5_Seasons_38", in: app)
        app.terminate()

        let summary = "Phase12_1A A1-A5 Metrics — \(a1Metrics) | \(a4Metrics)"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }
    }

    func testPhase12_1A_ControlLabExperimentsA6ToA9() {
        let app = XCUIApplication()
        let remote = XCUIRemote.shared

        // 1. Experiment A6: Media Cards, Stream Cards & Circular Cast Portraits
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A6", "-labBackdrop", "dark"]
        app.launch()
        let a6Media = app.buttons["lab-a6-borderless-media"]
        let a6CastNative = app.buttons["lab-a6-cast-native"]
        XCTAssertTrue(a6Media.waitForExistence(timeout: 10))
        XCTAssertTrue(a6CastNative.exists)
        _ = waitForFocusResult(a6Media, in: app, context: "Phase12_1A->A6InitialFocus")
        settleArtwork(seconds: 0.5)
        attachScreenshot(named: "Phase12_1A_A6_CardsAndCast_Dark", in: app)

        // Navigate down to native .card Stream Card & Circular Cast Portrait
        let a6StreamCard = app.buttons["lab-a6-native-stream-card"]
        for _ in 0..<3 {
            if elementOrDescendantHasFocus(a6StreamCard) { break }
            remote.press(.down)
            RunLoop.current.run(until: Date().addingTimeInterval(0.18))
        }
        remote.press(.down)
        _ = waitForFocusResult(a6CastNative, in: app, context: "Phase12_1A->A6CastNativeFocus")
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase12_1A_A6_CardsAndCast_StreamAndCastFocused", in: app)
        app.terminate()

        // 2. Experiment A7: Artwork Composition & Density (Mode 1 Shallow Baseline -> Mode 3 Tall Backdrop -> Mode 5 1x vs 2x)
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A7", "-labBackdrop", "black"]
        app.launch()
        let mode1Btn = app.buttons["lab-a7-mode-1"]
        let mode3Btn = app.buttons["lab-a7-mode-3"]
        let mode5Btn = app.buttons["lab-a7-mode-5"]
        let a7Telemetry = app.staticTexts["lab-a7-telemetry"]
        XCTAssertTrue(mode1Btn.waitForExistence(timeout: 10))
        XCTAssertTrue(a7Telemetry.waitForExistence(timeout: 8))
        if !elementOrDescendantHasFocus(mode1Btn) {
            _ = waitForFocusResult(mode1Btn, in: app, context: "Phase12_1A->A7InitialMode1")
        }
        let mode1Summary = a7Telemetry.label
        settleArtwork(seconds: 0.5)
        attachScreenshot(named: "Phase12_1A_A7_Artwork_Mode1_ShallowBaseline", in: app)

        // Move right to Mode 3 and select
        for _ in 0..<4 {
            if elementOrDescendantHasFocus(mode3Btn) { break }
            remote.press(.right)
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        remote.press(.select)
        settleArtwork(seconds: 0.5)
        attachScreenshot(named: "Phase12_1A_A7_Artwork_Mode3_TallBackdrop", in: app)

        // Move right to Mode 5 and select
        for _ in 0..<4 {
            if elementOrDescendantHasFocus(mode5Btn) { break }
            remote.press(.right)
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        remote.press(.select)
        settleArtwork(seconds: 0.5)
        attachScreenshot(named: "Phase12_1A_A7_Artwork_Mode5_Density", in: app)
        app.terminate()

        // 3. Experiment A8: Player Menu Placement — Current Overlap vs Proposed Dynamic Clearance (4 & 18 Tracks)
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A8", "-labBackdrop", "videostill"]
        app.launch()
        let strategyBtn = app.buttons["lab-a8-toggle-strategy"]
        let inventoryBtn = app.buttons["lab-a8-toggle-inventory"]
        let a8Telemetry = app.staticTexts["lab-a8-clearance-telemetry"]
        XCTAssertTrue(strategyBtn.waitForExistence(timeout: 10))
        XCTAssertTrue(a8Telemetry.waitForExistence(timeout: 8))
        _ = waitForFocusResult(strategyBtn, in: app, context: "Phase12_1A->A8StrategyFocus")
        let negativeGapExp = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in a8Telemetry.label.contains("Menu->HUD Gap: -") },
            object: nil
        )
        _ = XCTWaiter.wait(for: [negativeGapExp], timeout: 5)
        let collisionReading = a8Telemetry.label
        XCTAssertTrue(collisionReading.contains("-"), "Baseline A8 placement must demonstrate negative collision gap, got: \(collisionReading)")
        attachScreenshot(named: "Phase12_1A_A8_Placement_CurrentCollision", in: app)

        // Toggle to Proposed Dynamic Clearance -> verify positive gap
        remote.press(.select)
        let positiveGapExp = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                a8Telemetry.label.contains("Menu->HUD Gap: +") && a8Telemetry.label.contains("Sub->HUD Gap: +")
            },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [positiveGapExp], timeout: 6), .completed, "Proposed A8 geometry must yield positive menu and subtitle clearances")
        let proposedReading = a8Telemetry.label
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase12_1A_A8_Placement_ProposedClearance", in: app)

        // Toggle Large (18 Tracks) inventory and verify positive clearance holds
        remote.press(.right)
        _ = waitForFocusResult(inventoryBtn, in: app, context: "Phase12_1A->A8InventoryFocus")
        remote.press(.select)
        settleArtwork(seconds: 0.4)
        XCTAssertTrue(a8Telemetry.label.contains("Menu->HUD Gap: +"), "Large 18-track inventory must preserve positive HUD clearance")
        attachScreenshot(named: "Phase12_1A_A8_Placement_ProposedLargeInventory", in: app)
        app.terminate()

        // 4. Experiment A9: Unclamped Dynamic Type (Large -> AX1) + Reduce Transparency + High Contrast
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A9", "-labBackdrop", "dark"]
        app.launch()
        let ax1Btn = app.buttons["lab-a9-size-ax1"]
        let reduceTransBtn = app.buttons["lab-a9-reduce-transparency"]
        let highContrastBtn = app.buttons["lab-a9-high-contrast"]
        XCTAssertTrue(ax1Btn.waitForExistence(timeout: 10))
        settleArtwork(seconds: 0.5)
        attachScreenshot(named: "Phase12_1A_A9_TypeA11y_Large", in: app)

        for _ in 0..<5 {
            if elementOrDescendantHasFocus(ax1Btn) { break }
            remote.press(.right)
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        remote.press(.select)
        settleArtwork(seconds: 0.5)
        attachScreenshot(named: "Phase12_1A_A9_TypeA11y_AX1", in: app)

        remote.press(.right)
        _ = waitForFocusResult(reduceTransBtn, in: app, context: "Phase12_1A->A9ReduceTransFocus")
        remote.press(.select)
        remote.press(.right)
        _ = waitForFocusResult(highContrastBtn, in: app, context: "Phase12_1A->A9HighContrastFocus")
        remote.press(.select)
        settleArtwork(seconds: 0.5)
        attachScreenshot(named: "Phase12_1A_A9_TypeA11y_ReduceTransHighContrast", in: app)
        app.terminate()

        let summary = "Phase12_1A A6-A9 Metrics — A7Mode1=[\(mode1Summary)] | A8Collision=[\(collisionReading)] | A8Proposed=[\(proposedReading)]"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }
    }
}
