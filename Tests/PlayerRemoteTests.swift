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
        waitForFocus(app.buttons["subtitle-ext-preview_ar_1"])
        XCTAssertFalse(app.buttons["subtitle-native-track-picker"].exists,
                       "Track buttons must be visible immediately, without a second menu")
        guard focusInlineSubtitleControl("subtitle-track-off", in: app) else { return }
        remote.press(.select)
        XCTAssertTrue(waitForInlineSubtitleValue("Off", id: "subtitle-track-off", in: app))
        waitForFocus(app.buttons["subtitle-track-off"])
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
        let watchedButton = app.buttons["detail-watched-button"]
        let moreMenu = focusableControl(identifier: "detail-more-menu", fallbackLabel: "More Options", in: app)

        waitForFocus(playButton)
        let playFocusedFrame = playButton.frame
        let watchedUnfocusedFrame = watchedButton.frame
        XCTAssertFalse(app.buttons["detail-rewatch-button"].exists)
        XCTAssertFalse(app.buttons["detail-artwork-button"].exists)

        let remote = XCUIRemote.shared
        remote.press(.right)
        waitForFocus(watchedButton)
        let watchedFocusedFrame = watchedButton.frame
        remote.press(.right)
        waitForFocus(moreMenu)

        XCTAssertGreaterThan(playFocusedFrame.width, 100)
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
        XCTAssertNotNil(waitForMenuOption(titled: "Rewatch", exactMatch: true, in: app, timeout: 6))
        XCTAssertNotNil(waitForMenuOption(titled: "Change Artwork", exactMatch: false, in: app, timeout: 6))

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
        // Phase 12.1-C1 (A5-3): compact intrinsic .plain capsule pills with ~22pt spacing (replacing 164pt bloat & 64pt gap).
        XCTAssertLessThanOrEqual(season1Pill.frame.width, 150, "A5-3 Season 1 pill must use compact intrinsic width without legacy 164pt bloat")
        XCTAssertLessThanOrEqual(season2Pill.frame.minX - season1Pill.frame.maxX, 40, "A5-3 inter-season spacing must stay compact (~22pt) without legacy 64pt gap")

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
        let watchedButton = app.buttons["detail-watched-button"]
        let moreMenu = focusableControl(identifier: "detail-more-menu", fallbackLabel: "More Options", in: app)
        waitForFocus(playButton)
        let remote = XCUIRemote.shared
        remote.press(.right)
        waitForFocus(watchedButton)
        remote.press(.right)
        guard openDetailArtworkFromMore(moreMenu, in: app) else { return }
        let artworkPicker = focusableControl(identifier: "artwork-more-menu", fallbackLabel: "Artwork Options", in: app)
        XCTAssertTrue(artworkPicker.waitForExistence(timeout: 10))
        let committedArtwork = app.buttons["artwork-option-0"]
        XCTAssertTrue(committedArtwork.waitForExistence(timeout: 8))
        waitForFocus(committedArtwork)
        remote.press(.menu)
        waitForFocus(moreMenu)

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
        let expectedSidebarLabels = ["Search", "Home", "Series", "Movies", "Collections", "Settings"]
        let actualSidebarRows = app.buttons
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "aura-sidebar-row-"))
            .allElementsBoundByIndex.sorted { $0.frame.midY < $1.frame.midY }
        XCTAssertEqual(actualSidebarRows.map(\.label), expectedSidebarLabels, "Six accessible sidebar rows must remain in the approved order")
        if let focusedHomeRow = actualSidebarRows.first(where: { $0.label == "Home" }) {
            XCTAssertGreaterThanOrEqual(focusedHomeRow.frame.height, 56, "Keep a comfortable TV focus target")
            XCTAssertLessThanOrEqual(focusedHomeRow.frame.width, 330, "Expanded navigation should stay visually slim")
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
        waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-series",
            expectedAssetSubstring: "tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg",
            in: app,
            context: "Phase72_03_Series"
        )
        settleArtwork(seconds: 0.4)
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must remain collapsed when snapping Series")
        attachScreenshot(named: "Phase72_03_Series", in: app)

        remote.press(.right)
        if !waitForFocusResult(secondSeriesCard, in: app, context: "Phase72->SeriesSecondCardFocus") {
            logAccessibilitySnapshot(in: app, context: "Phase72_SeriesGrid_Second")
            XCTFail("Expected second Series card (Rings of Power, card-series-84773) to receive focus")
        }
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must remain collapsed when Series card #2 is focused")
        waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-series",
            expectedAssetSubstring: "uVOcz7JBOuZxsx9IYpx6Ah174LX.jpg",
            forbiddenAssetSubstrings: ["tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg"],
            in: app,
            context: "Phase72_03b_Series_CardFocused"
        )
        settleArtwork(seconds: 0.4)
        XCTAssertGreaterThan(secondSeriesCard.frame.minX, firstSeriesCard.frame.maxX,
                             "Focused landscape artwork must clear the preceding card")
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
        waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-movies",
            expectedAssetSubstring: "wkA622CCN2X0uwpgqYEOnUYEDf5.jpg",
            in: app,
            context: "Phase72_04_Movies"
        )
        settleArtwork(seconds: 0.4)
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must remain collapsed when snapping Movies")
        attachScreenshot(named: "Phase72_04_Movies", in: app)

        remote.press(.right)
        if !waitForFocusResult(secondMovieCard, in: app, context: "Phase72->MoviesSecondCardFocus") {
            logAccessibilitySnapshot(in: app, context: "Phase72_MoviesGrid_Second")
            XCTFail("Expected second Movies card (card-movie-335984) to receive focus")
        }
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must remain collapsed when Movies card #2 is focused")
        waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-movies",
            expectedAssetSubstring: "gNdLJU9TxrpGx4dkZidjys3fyy0.jpg",
            forbiddenAssetSubstrings: ["wkA622CCN2X0uwpgqYEOnUYEDf5.jpg"],
            in: app,
            context: "Phase72_04b_Movies_CardFocused"
        )
        settleArtwork(seconds: 0.4)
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
        waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-collections",
            expectedAssetSubstring: "wkA622CCN2X0uwpgqYEOnUYEDf5.jpg",
            in: app,
            context: "Phase72_05_Collections"
        )
        settleArtwork(seconds: 0.4)
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must remain collapsed when snapping Collections")
        attachScreenshot(named: "Phase72_05_Collections", in: app)

        remote.press(.right)
        if !waitForFocusResult(secondCollectionCard, in: app, context: "Phase72->CollectionsSecondCardFocus") {
            logAccessibilitySnapshot(in: app, context: "Phase72_CollectionsGrid_Second")
            XCTFail("Expected second Collections card (card-watchlist-series-1396) to receive focus")
        }
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must remain collapsed when Collections card #2 is focused")
        waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-collections",
            expectedAssetSubstring: "tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg",
            forbiddenAssetSubstrings: ["wkA622CCN2X0uwpgqYEOnUYEDf5.jpg"],
            in: app,
            context: "Phase72_05b_Collections_CardFocused"
        )
        settleArtwork(seconds: 0.4)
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

    private func assertOpeningShelfFitsUnscrolledWindow(in app: XCUIApplication, hero: XCUIElement) {
        let expected = [
            "cw_movie_37724", "cw_series_1396", "cw_movie_335984",
            "cw_series_95396", "cw_movie_157336"
        ]
        let probe = app.descendants(matching: .any).matching(identifier: "home-opening-shelf-bounds").firstMatch
        func readLayout() -> [String: CGRect] {
            guard probe.exists else { return [:] }
            let raw = (probe.value as? String) ?? probe.label
            var frames: [String: CGRect] = [:]
            for entry in raw.split(separator: "|") {
                let parts = entry.split(separator: ":")
                guard parts.count == 5,
                      let x = Double(parts[1]), let y = Double(parts[2]),
                      let width = Double(parts[3]), let height = Double(parts[4]) else { continue }
                frames[String(parts[0])] = CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(width), height: CGFloat(height))
            }
            return frames
        }
        let ready = NSPredicate { _, _ in
            let frames = readLayout()
            return hero.frame.minY <= 8 && expected.allSatisfy { frames[$0] != nil }
        }
        let result = XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 8
        )
        XCTAssertEqual(result, .completed, "Expected five complete shelf bounds with the hero still at the opening scroll position")
        let rectangles = readLayout()
        let windowFrame = app.windows.firstMatch.frame
        let viewport = windowFrame.insetBy(dx: -1, dy: -1)
        for id in expected {
            guard let frame = rectangles[id] else {
                XCTFail("Missing initial artwork-and-label frame for \(id)")
                continue
            }
            XCTAssertEqual(frame.width, 336, accuracy: 1, "Keep the approved wide card dimensions")
            XCTAssertGreaterThan(frame.height, 210, "The measured frame must include the caption, not only the artwork")
            XCTAssertGreaterThan(frame.minY, hero.frame.maxY, "Only the static shelf heading can overlap the hero fade")
            XCTAssertTrue(viewport.contains(frame), "\(id) artwork and both caption lines must fit the untouched opening viewport; frame=\(frame), viewport=\(viewport)")
            XCTAssertLessThanOrEqual(frame.maxY, windowFrame.maxY - 4, "Leave visible breathing room under the caption")
        }
    }

    func testHomeHeroFocusContinueWatchingAndCatalogArtworkFallback() {
        let app = XCUIApplication()
        app.launchArguments = ["-screenshotTab", "Home", "-previewCatalogSeed", "-validateHomeOpeningShelfBounds"]
        app.launch()

        let heroElement = app.buttons["home-ambient-hero"]
        let firstCWCard = app.buttons["card-cw-movie-37724"]
        let fifthCWCard = app.buttons["card-cw-movie-157336"]
        XCTAssertTrue(heroElement.waitForExistence(timeout: 12), "Expected Home ambient hero")
        XCTAssertTrue(firstCWCard.waitForExistence(timeout: 12), "Expected Continue Watching row immediately beneath Home hero")
        XCTAssertTrue(fifthCWCard.waitForExistence(timeout: 12), "Expected 5 Continue Watching cards visible across Home shelf")
        assertOpeningShelfFitsUnscrolledWindow(in: app, hero: heroElement)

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
        XCTAssertEqual(heroElement.frame.height, 800, accuracy: 20)
        XCTAssertGreaterThan(firstCWCard.frame.minY, heroElement.frame.maxY, "Continue Watching row must sit cleanly below hero")
        waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-home",
            expectedAssetSubstring: "wkA622CCN2X0uwpgqYEOnUYEDf5.jpg",
            in: app,
            context: "Phase72_01_Home_HeroFocused"
        )
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase72_01_Home_HeroFocused", in: app)

        remote.press(.down)
        let focusedCWPredicate = NSPredicate(format: "identifier BEGINSWITH 'card-cw-' AND hasFocus == true")
        let focusedCWCard = app.buttons.matching(focusedCWPredicate).firstMatch
        XCTAssertTrue(focusedCWCard.waitForExistence(timeout: 12), "Expected D-Pad down from Home hero to focus a Continue Watching card")
        XCTAssertFalse(elementOrDescendantHasFocus(heroElement), "Home hero must be unfocused after moving down to Continue Watching")
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must remain collapsed when Continue Watching is focused")
        XCTAssertGreaterThan(heroElement.frame.maxY, 450, "Hero must stay visible above Continue Watching without jumping off-screen")
        let openingAsset = "wkA622CCN2X0uwpgqYEOnUYEDf5.jpg"
        let originID = focusedCWCard.identifier
        waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-home",
            expectedAssetSubstring: openingAsset,
            in: app, context: "Phase72_Home_OpeningArtworkOnFirstHistoryFocus"
        )
        attachScreenshot(named: "Phase72_01b_Home_ContinueWatchingFocused", in: app)

        remote.press(originID == fifthCWCard.identifier ? .left : .right)
        let nextHistoryCard = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'card-cw-' AND identifier != %@ AND hasFocus == true", originID
        )).firstMatch
        XCTAssertTrue(nextHistoryCard.waitForExistence(timeout: 8), "Remote must still move between distinct history cards")
        waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-home",
            expectedAssetSubstring: openingAsset,
            forbiddenAssetSubstrings: ["tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg", "gNdLJU9TxrpGx4dkZidjys3fyy0.jpg", "ixgFmf1X59PUZam2qbAfskx2gQr.jpg", "8sNiAPPYU14PUepFNeSNGUTiHW.jpg"],
            in: app, context: "Phase72_Home_OpeningArtworkOnNextHistoryFocus"
        )
        attachScreenshot(named: "Home_OpeningArtworkOnNextHistoryFocus", in: app)

        remote.press(.down)
        let lowerShelfCard = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-home-' AND hasFocus == true")).firstMatch
        XCTAssertTrue(lowerShelfCard.waitForExistence(timeout: 8), "Expected D-Pad down to focus Home shelf card below Continue Watching")
        XCTAssertFalse(isSidebarExpanded(in: app), "Sidebar must remain collapsed when landscape shelf card is focused")
        settleArtwork(seconds: 1.8)
        attachScreenshot(named: "Phase72_01c_Home_LandscapeFocused", in: app)

        app.terminate()

        // Verify broken backdrop falls back gracefully on catalog card #2 to its OWN same-title poster without leaking neighbor title.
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
        waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-series",
            expectedAssetSubstring: "bMXWXKM9ydUmMTNvDnYo9QtCBRt.jpg",
            forbiddenAssetSubstrings: ["tsRy63Mu5cu8etL1X7ZLyf7UP1M.jpg", "nonexistent_broken_backdrop_phase072.jpg"],
            in: app,
            context: "Phase72_05c_Catalog_ArtworkFallback"
        )
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase72_05c_Catalog_ArtworkFallback", in: app)
    }

    func testPhase08MediaDetailsAllStatesAndGeometry() {
        let remote = XCUIRemote.shared
        let app = XCUIApplication()

        // 1. Movie Detail Default (Icon-only Play Pill) -> Inline Metadata -> Circular Action -> More Like This FIRST -> Cast + Person Round-Trip
        app.launchArguments = ["-screenshotTab", "MovieDetail", "-noResumeProgress", "-verifyFiveDetailCards"]
        app.launch()

        let moviePlay = app.buttons["detail-play-button"]
        let movieWatched = app.buttons["detail-watched-button"]
        waitForFocus(moviePlay)
        XCTAssertFalse(app.staticTexts["Play"].exists, "Standard Movie Play capsule must be icon-only with no visible 'Play' text")
        XCTAssertGreaterThan(moviePlay.frame.width, 150)
        XCTAssertGreaterThan(moviePlay.frame.height, 52)
        XCTAssertEqual(moviePlay.frame.width / max(moviePlay.frame.height, 1), 3, accuracy: 0.6)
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

        // The five-card data is preview-only; exercise the real shelf layout.
        let firstRecommendation = app.buttons["detail-first-similar-card"]
        let fifthRecommendation = app.buttons["card-similar-movie-438631"]
        XCTAssertTrue(firstRecommendation.waitForExistence(timeout: 12), "Expected More Like This shelf to load below Movie action bar")
        XCTAssertTrue(fifthRecommendation.waitForExistence(timeout: 10), "A fifth recommendation must fit without horizontal scrolling")
        XCTAssertGreaterThanOrEqual(firstRecommendation.frame.minX, app.frame.minX + 60)
        XCTAssertLessThanOrEqual(fifthRecommendation.frame.maxX, app.frame.maxX - 60)
        XCTAssertEqual(fifthRecommendation.frame.width, firstRecommendation.frame.width, accuracy: 2)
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
        let castName = app.staticTexts[castFocusedId.replacingOccurrences(of: "card-cast-", with: "cast-name-")]
        XCTAssertTrue(castName.waitForExistence(timeout: 4))
        XCTAssertGreaterThan(castName.frame.minY, focusedCastCard.frame.maxY,
                             "The actor name must remain outside the focused portrait")
        if similarAfterScroll.exists {
            XCTAssertGreaterThan(focusedCastCard.frame.minY, similarAfterScroll.frame.maxY)
        }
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
        XCTAssertGreaterThan(seriesPlay.frame.width, 150)
        XCTAssertGreaterThan(seriesPlay.frame.height, 52)
        XCTAssertEqual(seriesPlay.frame.width / max(seriesPlay.frame.height, 1), 3, accuracy: 0.6)
        XCTAssertFalse(app.buttons["detail-rewatch-button"].exists)
        XCTAssertFalse(app.buttons["detail-artwork-button"].exists)
        XCTAssertTrue(app.buttons["series-season-pill-1"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["episode-card-S1-E1"].waitForExistence(timeout: 10))
        let fifthEpisode = app.buttons["episode-card-S1-E5"]
        XCTAssertTrue(fifthEpisode.waitForExistence(timeout: 10), "Five episodes must fit in the initial shelf")
        XCTAssertLessThanOrEqual(fifthEpisode.frame.maxX, app.frame.maxX - 60)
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

        // 3. Person works: identity, poster shelves, real focus, and profile fallback.
        app.launchArguments = ["-screenshotTab", "PersonDetail"]
        app.launch()
        let personName = app.staticTexts["person-detail-name"]
        let personAvatar = app.descendants(matching: .any).matching(identifier: "person-detail-avatar").firstMatch
        let personBack = app.buttons["person-detail-back"]
        let biography = app.buttons["person-detail-biography"]
        let moviesShelf = app.staticTexts["person-shelf-movies"]
        let showsShelf = app.staticTexts["person-shelf-shows"]
        let movie0 = app.buttons["card-person-movies-0"]
        let movie1 = app.buttons["card-person-movies-1"]
        let show0 = app.buttons["card-person-shows-0"]
        XCTAssertTrue(personName.waitForExistence(timeout: 12))
        XCTAssertTrue(personBack.waitForExistence(timeout: 8))
        XCTAssertTrue(personAvatar.waitForExistence(timeout: 8))
        XCTAssertTrue(biography.waitForExistence(timeout: 12))
        XCTAssertEqual(personAvatar.frame.width, personAvatar.frame.height, accuracy: 3)
        XCTAssertLessThan(personAvatar.frame.maxX, personName.frame.minX, "Place the circular photo beside the identity")
        XCTAssertLessThan(personBack.frame.maxY, personName.frame.minY, "Back must sit above person identity")

        XCTAssertTrue(moviesShelf.waitForExistence(timeout: 8))
        XCTAssertTrue(movie0.waitForExistence(timeout: 10))
        XCTAssertTrue(movie1.waitForExistence(timeout: 10))
        XCTAssertTrue(showsShelf.waitForExistence(timeout: 8))
        XCTAssertTrue(show0.waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Known For"].exists, "No duplicate works shelf above Movies")
        XCTAssertLessThan(moviesShelf.frame.minY, showsShelf.frame.minY, "Movies must precede Shows")
        let personCardFrame = movie1.frame
        XCTAssertGreaterThan(personCardFrame.height, personCardFrame.width)
        XCTAssertEqual(personCardFrame.width / personCardFrame.height, 2.0 / 3.0, accuracy: 0.05)
        XCTAssertEqual(movie0.frame.midY, movie1.frame.midY, accuracy: 15, "Movies must be one horizontal shelf")
        XCTAssertTrue((movie0.value as? String)?.hasPrefix("Movie") == true)
        XCTAssertTrue((show0.value as? String)?.hasPrefix("Show") == true)
        XCTAssertTrue(waitForFocusResult(movie0, in: app, context: "Phase08->PersonMoviesInitialFocus"))
        settleArtwork(seconds: 1.8)
        attachScreenshot(named: "Phase08_11_PersonDetail_Default", in: app)

        remote.press(.right)
        XCTAssertTrue(waitForFocusResult(movie1, in: app, context: "Phase08->PersonMoviesSecondFocus"))
        settleArtwork(seconds: 1.5)
        attachScreenshot(named: "Phase08_12_PersonDetail_CardFocused", in: app)
        remote.press(.select)
        let creditPlay = app.buttons["detail-play-button"]
        XCTAssertTrue(creditPlay.waitForExistence(timeout: 12), "Selecting a real poster opens its Details")
        remote.press(.menu)
        XCTAssertTrue(waitForFocusResult(movie1, in: app, context: "Phase08->PersonMoviesFocusAfterCreditBack"))
        app.terminate()

        app.launchArguments = ["-screenshotTab", "PersonDetail", "-personFallback"]
        app.launch()
        XCTAssertTrue(app.staticTexts["person-detail-name"].waitForExistence(timeout: 12))
        let fallbackAvatar = app.descendants(matching: .any).matching(identifier: "person-detail-avatar").firstMatch
        XCTAssertTrue(fallbackAvatar.waitForExistence(timeout: 8))
        XCTAssertEqual(fallbackAvatar.label, "Profile image unavailable")
        XCTAssertTrue(app.buttons["card-person-movies-0"].waitForExistence(timeout: 12))
        settleArtwork(seconds: 1.5)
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
        app.buttons["aura-sidebar-row-home"].exists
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
        let row = app.buttons["aura-sidebar-row-\(title.lowercased())"]
        return row.exists && elementOrDescendantHasFocus(row)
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
        guard isSidebarExpanded(in: app),
              let currentIdx = ordered.firstIndex(where: { sidebarRowHasFocus(titled: $0, in: app) }) else {
            logAccessibilitySnapshot(in: app, context: "Phase7->SidebarUnavailable_\(target)")
            XCTFail("Expected the open Aura sidebar to receive focus before selecting \(target)")
            return
        }
        let delta = targetIdx - currentIdx
        if delta > 0 {
            for _ in 0..<delta { remote.press(.down) }
        } else if delta < 0 {
            for _ in 0..<(-delta) { remote.press(.up) }
        }
        guard waitForSidebarRowFocus(titled: target, in: app, context: "Phase7->FocusSidebar_\(target)") else {
            XCTFail("Expected actual focus on the \(target) sidebar row before selecting it")
            return
        }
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

    private func openDetailArtworkFromMore(_ more: XCUIElement, in app: XCUIApplication) -> Bool {
        guard waitForFocusResult(more, in: app, context: "DetailArtwork->FocusMore") else {
            XCTFail("Expected focus on native More Options")
            return false
        }
        let remote = XCUIRemote.shared
        remote.press(.select)
        guard let item = waitForMenuOption(titled: "Change Artwork", exactMatch: false, in: app, timeout: 8) else {
            XCTFail("Expected Change Artwork in native More Options")
            return false
        }
        for _ in 0..<8 {
            if elementOrDescendantHasFocus(item) { break }
            remote.press(.down)
        }
        guard elementOrDescendantHasFocus(item) else {
            logAccessibilitySnapshot(in: app, context: "DetailArtwork->FocusMenuItem")
            XCTFail("Expected actual focus on Change Artwork")
            return false
        }
        remote.press(.select)
        return true
    }

    private func focusInlineSubtitleControl(_ identifier: String, in app: XCUIApplication) -> Bool {
        let order = ["search-subtitles", "subtitle-ext-preview_ar_1", "subtitle-ext-preview_ar_2",
                     "subtitle-emb-101", "subtitle-emb-102", "subtitle-emb-103", "subtitle-emb-104",
                     "subtitle-emb-105", "subtitle-open-sync", "subtitle-toggle-auto-sync",
                     "subtitle-toggle-fix-rtl", "subtitle-toggle-fix-punctuation", "subtitle-open-style",
                     "subtitle-open-sync-to-line", "subtitle-track-off"]
        guard let targetIndex = order.firstIndex(of: identifier) else {
            XCTFail("Unknown inline subtitle control \(identifier)")
            return false
        }
        // The scroll view can unmount offscreen controls mid-navigation. Query
        // the focused, mounted button instead of reading hasFocus on those IDs.
        let focusedButtons = app.buttons.matching(NSPredicate(format: "hasFocus == true AND identifier IN %@", argumentArray: [order]))
        let focusedTarget = focusedButtons.matching(identifier: identifier).firstMatch
        for _ in 0...order.count {
            if focusedTarget.exists { return true }
            let focused = focusedButtons.firstMatch
            guard focused.waitForExistence(timeout: 1.5),
                  let currentIndex = order.firstIndex(of: focused.identifier) else { break }
            if currentIndex == targetIndex { return true }
            XCUIRemote.shared.press(currentIndex > targetIndex ? .up : .down)
        }
        if focusedTarget.exists { return true }
        logAccessibilitySnapshot(in: app, context: "InlineSubtitleTracks_\(identifier)")
        XCTFail("Could not move native focus to inline subtitle control \(identifier)")
        return false
    }

    private func waitForInlineSubtitleValue(_ value: String, id: String, in app: XCUIApplication) -> Bool {
        let control = app.buttons[id]
        let predicate = NSPredicate { _, _ in
            control.exists && ((control.value as? String)?.localizedCaseInsensitiveCompare(value) == .orderedSame)
        }
        return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: 8) == .completed
    }

    private func heroProbeSummary(identifier: String, in app: XCUIApplication) -> String? {
        let staticMatch = app.staticTexts[identifier]
        if staticMatch.exists {
            if let val = staticMatch.value as? String, !val.isEmpty { return val }
            if !staticMatch.label.isEmpty { return staticMatch.label }
        }
        let anyMatch = app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        if anyMatch.exists {
            if let val = anyMatch.value as? String, !val.isEmpty { return val }
            if !anyMatch.label.isEmpty { return anyMatch.label }
        }
        return nil
    }

    private func extractProbeField(_ field: String, from summary: String) -> String? {
        for part in summary.split(separator: "|") {
            let prefix = "\(field)="
            if part.hasPrefix(prefix) {
                return String(part.dropFirst(prefix.count))
            }
        }
        return nil
    }

    @discardableResult
    private func waitForHeroArtworkProbe(
        identifier: String,
        expectedAssetSubstring: String? = nil,
        forbiddenAssetSubstrings: [String] = [],
        requireFinal: Bool = true,
        in app: XCUIApplication,
        timeout: TimeInterval = 14,
        context: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> String {
        var latestSummary = "<missing>"
        let predicate = NSPredicate { _, _ in
            guard let summary = self.heroProbeSummary(identifier: identifier, in: app) else {
                return false
            }
            latestSummary = summary
            if requireFinal && !summary.contains("final=1") {
                return false
            }
            guard let asset = self.extractProbeField("asset", from: summary),
                  !asset.isEmpty,
                  asset != "loading",
                  asset != "exhausted" else {
                return false
            }
            if let expected = expectedAssetSubstring, !asset.contains(expected) {
                return false
            }
            for forbidden in forbiddenAssetSubstrings where !forbidden.isEmpty {
                if asset.contains(forbidden) {
                    return false
                }
            }
            return true
        }
        let condition = XCTNSPredicateExpectation(predicate: predicate, object: nil)
        let result = XCTWaiter.wait(for: [condition], timeout: timeout)
        XCTAssertEqual(
            result,
            .completed,
            "[\(context)] Hero probe '\(identifier)' failed (expected=\(expectedAssetSubstring ?? "<any>"), forbidden=\(forbiddenAssetSubstrings)). Last: \(latestSummary)",
            file: file,
            line: line
        )
        print("[HeroProbe] \(context): \(latestSummary)")
        return latestSummary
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

        let card2 = app.buttons["stream-card-2"]
        XCTAssertTrue(card2.waitForExistence(timeout: 8))
        XCTAssertEqual(playBest.label, "Play Best")
        XCTAssertFalse(app.buttons["Play First Stream"].exists)
        XCTAssertGreaterThan(playBest.frame.minX, 1000, "Play Best pill must remain right-aligned inside dock header")
        let playBestFrame = playBest.frame

        waitForFocus(card0)
        XCTAssertEqual(card0.value as? String, "Current", "The seeded source must identify itself as current")
        // tvOS reports the lifted native .card frame when focused. The
        // 412×172 contract still applies to the resting card, not its lift.
        let card0Frame = card0.frame
        let restingFrames = [card1.frame, card2.frame, card3.frame]
        for frame in restingFrames {
            XCTAssertEqual(frame.width, 412, accuracy: 16, "Resting cards must retain their four-across width")
            XCTAssertEqual(frame.height, 172, accuracy: 12, "Resting cards must retain the approved taller height")
            XCTAssertEqual(frame.midY, card0Frame.midY, accuracy: 8, "All four cards must remain on one row")
        }
        XCTAssertGreaterThan(card0Frame.width, restingFrames[0].width, "The native focused card should lift")
        XCTAssertEqual(card0Frame.width / restingFrames[0].width, 1.10, accuracy: 0.03)
        XCTAssertEqual(card0Frame.height / restingFrames[0].height, 1.10, accuracy: 0.03)
        let rowFrames = [card0Frame] + restingFrames
        for (left, right) in zip(rowFrames, rowFrames.dropFirst()) {
            XCTAssertLessThan(left.maxX, right.minX, "The native lift must not overlap the next card")
        }
        XCTAssertGreaterThanOrEqual(card0Frame.minX, app.frame.minX)
        XCTAssertLessThanOrEqual(restingFrames[2].maxX, app.frame.maxX, "All four cards must fit on-screen")
        settleArtwork(seconds: 2.0)
        attachScreenshot(named: "Phase09_01_StreamPicker_Initial", in: app)

        remote.press(.right)
        if !waitForFocusResult(card1, in: app, context: "Phase09->StreamCard1") {
            XCTFail("Expected focus to move right to stream-card-1")
        }
        XCTAssertEqual(card0.value as? String, "Current", "Moving focus must not change the current source")
        XCTAssertNotEqual(card1.value as? String, "Current", "The focused alternate is not current until activated")
        XCTAssertEqual(card0.frame.width, 412, accuracy: 16, "Card 1 must return to its resting width after focus leaves")
        XCTAssertEqual(card0.frame.height, 172, accuracy: 12, "Card 1 must return to its resting height after focus leaves")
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
        let watchedButton = app.buttons["detail-watched-button"]
        let moreMenu = focusableControl(identifier: "detail-more-menu", fallbackLabel: "More Options", in: app)

        waitForFocus(playButton)
        let initialDetailSummary = waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-detail",
            in: app,
            context: "Phase09_Detail_Initial"
        )
        let initialDetailAsset = extractProbeField("asset", from: initialDetailSummary) ?? ""
        XCTAssertFalse(initialDetailAsset.isEmpty, "Detail hero probe must report resolved initial backdrop asset")
        remote.press(.right)
        waitForFocus(watchedButton)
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

        guard openDetailArtworkFromMore(moreMenu, in: app) else { return }

        let option0 = app.buttons["artwork-option-0"]
        let option1 = app.buttons["artwork-option-1"]
        let applyButton = app.buttons["artwork-apply-button"]
        let statusCaption = app.staticTexts["artwork-preview-status"]
        let artworkMoreMenu = focusableControl(identifier: "artwork-more-menu", fallbackLabel: "Artwork Options", in: app)

        XCTAssertTrue(artworkMoreMenu.waitForExistence(timeout: 12))
        XCTAssertTrue(applyButton.waitForExistence(timeout: 12))
        XCTAssertTrue(option0.waitForExistence(timeout: 15))
        XCTAssertTrue(option1.waitForExistence(timeout: 15))

        if !waitForFocusResult(option0, in: app, context: "Phase09->ChangeArtworkInitialOption0") {
            XCTFail("Expected Change Artwork to initially focus committed artwork-option-0")
        }
        XCTAssertEqual(option0.value as? String, "Committed")
        let fourthThumbnail = app.buttons["artwork-option-3"]
        XCTAssertTrue(fourthThumbnail.waitForExistence(timeout: 8))
        let viewport = app.frame
        XCTAssertGreaterThanOrEqual(option0.frame.minX, viewport.minX + 60)
        XCTAssertLessThanOrEqual(fourthThumbnail.frame.maxX, viewport.maxX - 60)
        XCTAssertGreaterThanOrEqual(option0.frame.width / max(option0.frame.height, 1), 2.0)
        XCTAssertGreaterThanOrEqual(fourthThumbnail.frame.minY, viewport.minY + viewport.height * 0.73)
        XCTAssertLessThan(applyButton.frame.maxY, viewport.minY + viewport.height * 0.20)
        let option0Summary = waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-changeartwork",
            in: app,
            context: "Phase09_ChangeArtwork_Option0"
        )
        let option0Asset = extractProbeField("asset", from: option0Summary) ?? ""
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase09_08_ChangeArtwork_Initial", in: app)

        // Focus updates live preview WITHOUT saving yet
        remote.press(.right)
        if !waitForFocusResult(option1, in: app, context: "Phase09->ChangeArtworkOption1Preview") {
            XCTFail("Expected right move to focus artwork-option-1")
        }
        XCTAssertEqual(applyButton.value as? String, "Uncommitted Preview", "Focusing alt artwork must stage uncommitted preview before Apply")
        XCTAssertTrue(statusCaption.waitForExistence(timeout: 8))
        let statusCaptionText = statusCaption.label
        XCTAssertFalse(statusCaptionText.contains("4K"), "Change Artwork must not show hardcoded '4K' metadata")
        XCTAssertFalse(statusCaptionText.contains("Dolby Vision"), "Change Artwork must not show hardcoded 'Dolby Vision' metadata")
        let option1Summary = waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-changeartwork",
            forbiddenAssetSubstrings: option0Asset.isEmpty ? [] : [option0Asset],
            in: app,
            context: "Phase09_ChangeArtwork_Option1Preview"
        )
        let option1Asset = extractProbeField("asset", from: option1Summary) ?? ""
        XCTAssertFalse(option1Asset.isEmpty)
        XCTAssertNotEqual(option1Asset, option0Asset, "Previewing option1 must load a distinct artwork asset")
        settleArtwork(seconds: 0.4)
        XCTAssertGreaterThan(option1.frame.minX, option0.frame.maxX)
        attachScreenshot(named: "Phase09_09_ChangeArtwork_AltPreview", in: app)

        // The new header keeps the categories inside the native Artwork Options menu.
        remote.press(.select)
        guard waitForFocusResult(applyButton, in: app, context: "Phase09->FocusApplyBeforeCategoryMenu") else {
            XCTFail("Expected Apply to be reachable from the artwork dock")
            return
        }
        remote.press(.left)
        guard waitForFocusResult(artworkMoreMenu, in: app, context: "Phase09->ArtworkCategoryMenu") else {
            XCTFail("Expected Artwork Options to be reachable next to Apply")
            return
        }
        remote.press(.select)
        guard let posterCategory = waitForMenuOption(titled: "Posters", exactMatch: true, in: app, timeout: 8) else {
            XCTFail("Expected Posters inside the native Artwork Options menu")
            return
        }
        for _ in 0..<4 {
            if elementOrDescendantHasFocus(posterCategory) { break }
            remote.press(.down)
        }
        guard elementOrDescendantHasFocus(posterCategory) else {
            logAccessibilitySnapshot(in: app, context: "Phase09->PostersMenuItem")
            XCTFail("Expected real focus on the Posters menu item")
            return
        }
        remote.press(.select)
        let posterOptions = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'artwork-option-' AND label BEGINSWITH 'Posters option'"
        ))
        guard posterOptions.firstMatch.waitForExistence(timeout: 8) else {
            logAccessibilitySnapshot(in: app, context: "Phase09->PostersInventoryAfterMenu")
            XCTFail("Selecting Posters must replace the visible backdrop inventory")
            return
        }
        guard waitForFocusResult(artworkMoreMenu, in: app, context: "Phase09->CategoryMenuDismissRestoresFocus") else {
            XCTFail("The native menu must restore focus to Artwork Options on dismissal")
            return
        }
        remote.press(.down)
        let poster = posterOptions.matching(NSPredicate(format: "hasFocus == true")).firstMatch
        guard poster.waitForExistence(timeout: 8) else {
            logAccessibilitySnapshot(in: app, context: "Phase09->DownFromCategoryMenuToPoster")
            XCTFail("Expected down from Artwork Options to reach a poster")
            return
        }
        settleArtwork(seconds: 0.6)
        XCTAssertEqual(poster.frame.width / max(poster.frame.height, 1), 135.0 / 202.0, accuracy: 0.06)
        attachScreenshot(named: "Phase12_C2_PortraitFocused", in: app)

        // Menu/Back dismisses WITHOUT saving and restores focus to detail-more-menu
        remote.press(.menu)
        if !waitForFocusResult(moreMenu, in: app, context: "Phase09->DismissArtworkDiscardsToButton") {
            XCTFail("Expected Menu dismiss from Change Artwork to restore focus to detail-more-menu")
        }
        waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-detail",
            expectedAssetSubstring: initialDetailAsset,
            forbiddenAssetSubstrings: [option1Asset],
            in: app,
            context: "Phase09_Detail_AfterCancelPreservesInitial"
        )

        // Reopen to prove Menu discarded uncommitted preview
        guard openDetailArtworkFromMore(moreMenu, in: app) else { return }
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

        // Commit via Apply -> dismisses & restores focus to originating More trigger AND updates Detail hero asset!
        remote.press(.select)
        if !waitForFocusResult(moreMenu, in: app, context: "Phase09->ApplyDismissRestoresFocus") {
            XCTFail("Expected Apply dismissal to restore focus to detail-more-menu")
        }
        waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-detail",
            expectedAssetSubstring: option1Asset,
            forbiddenAssetSubstrings: initialDetailAsset == option1Asset ? [] : [initialDetailAsset],
            in: app,
            context: "Phase09_Detail_AfterApplyUpdatesHero"
        )
        settleArtwork(seconds: 0.4)
        attachScreenshot(named: "Phase09_11_DismissFocusRestored", in: app)

        // Reopen check proves Apply persisted to SwiftData AND preview matches committed option1
        guard openDetailArtworkFromMore(moreMenu, in: app) else { return }
        XCTAssertTrue(option1.waitForExistence(timeout: 12))
        if !waitForFocusResult(option1, in: app, context: "Phase09->ReopenAfterApplyFocusesOption1") {
            XCTFail("Expected committed option1 to remain selected upon reopening")
        }
        XCTAssertEqual(option1.value as? String, "Committed")
        waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-changeartwork",
            expectedAssetSubstring: option1Asset,
            in: app,
            context: "Phase09_ChangeArtwork_ReopenAfterApply"
        )

        // Reset / Restore Default Artwork via native Artwork Options menu -> restores option0 on both picker and Detail!
        remote.press(.select)
        if waitForFocusResult(applyButton, in: app, context: "Phase09->FocusApplyBeforeRestoreMenu") {
            remote.press(.left)
            if waitForFocusResult(artworkMoreMenu, in: app, context: "Phase09->FocusArtworkMoreMenu") {
                remote.press(.select)
                if let restoreOption = waitForMenuOption(titled: "Restore Default Artwork", exactMatch: false, in: app, timeout: 8) {
                    for _ in 0..<8 {
                        if elementOrDescendantHasFocus(restoreOption) { break }
                        remote.press(.down)
                    }
                    XCTAssertTrue(elementOrDescendantHasFocus(restoreOption), "Expected focus on Restore Default Artwork menu item")
                    remote.press(.select)
                    waitForHeroArtworkProbe(
                        identifier: "hero-artwork-probe-changeartwork",
                        expectedAssetSubstring: option0Asset,
                        forbiddenAssetSubstrings: [option1Asset],
                        in: app,
                        context: "Phase09_ChangeArtwork_AfterRestoreDefault"
                    )
                    XCTAssertEqual(option0.value as? String, "Committed", "Restore Default Artwork must recommit option0")
                } else {
                    XCTFail("Expected 'Restore Default Artwork' action inside artwork-more-menu")
                }
            } else {
                XCTFail("Expected left navigation from Apply to focus artwork-more-menu")
            }
        } else {
            XCTFail("Expected Select on option1 to move focus to artwork-apply-button")
        }

        remote.press(.menu)
        if !waitForFocusResult(moreMenu, in: app, context: "Phase09->FinalDismissFocus") {
            XCTFail("Expected final Menu dismiss to restore focus to detail-more-menu")
        }
        waitForHeroArtworkProbe(
            identifier: "hero-artwork-probe-detail",
            expectedAssetSubstring: initialDetailAsset,
            forbiddenAssetSubstrings: [option1Asset],
            in: app,
            context: "Phase09_Detail_AfterRestoreDefault"
        )

        let summary = "Phase09 Checks — Card0=\(card0Frame), PlayBest=\(playBestFrame), Status=\(statusCaptionText)"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }
    }

    func testPhase10_1NativeSearchAndTwoColumnSettings() {
        let app = XCUIApplication()
        let remote = XCUIRemote.shared

        // Startup storage failure stays on a real native retry screen.
        app.launchArguments = ["-previewStorageRecovery", "-previewCatalogSeed"]
        app.launch()
        let retryStorage = app.buttons["startup-storage-retry"]
        XCTAssertTrue(retryStorage.waitForExistence(timeout: 12))
        XCTAssertTrue(waitForFocusResult(retryStorage, in: app, context: "StartupStorage->Retry"))
        remote.press(.select)
        XCTAssertTrue(app.buttons["home-ambient-hero"].waitForExistence(timeout: 12)
                      || app.buttons["card-home-movie-37724"].exists)
        XCTAssertFalse(retryStorage.exists)
        app.terminate()

        // A failed initial catalog load must show an actionable screen, not black.
        app.launchArguments = ["-screenshotTab", "HomeRecovery"]
        app.launch()
        let recovery = app.staticTexts["catalog-recovery-title"]
        let retryCatalog = app.buttons["catalog-recovery-retry"]
        XCTAssertTrue(recovery.waitForExistence(timeout: 10))
        XCTAssertTrue(waitForFocusResult(retryCatalog, in: app, context: "HomeRecovery->Retry"))
        attachScreenshot(named: "HomeRecovery_NoContent", in: app)
        remote.press(.select)
        XCTAssertTrue(app.buttons["home-ambient-hero"].waitForExistence(timeout: 10)
                      || app.buttons["card-home-movie-37724"].exists,
                      "Retry must replace the failure state when catalog data arrives")
        XCTAssertFalse(recovery.exists)
        app.terminate()

        // Launch the production catalog destination with a deterministic add-on and no TMDB match.
        app.launchArguments = ["-screenshotTab", "AddonSeriesDetail"]
        app.launch()
        let play = app.buttons["detail-play-button"]
        let s1 = app.buttons["series-season-pill-1"]
        let s2 = app.buttons["series-season-pill-2"]
        XCTAssertTrue(play.waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["detail-watched-button"].exists)
        XCTAssertTrue(app.buttons["detail-more-menu"].exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "detail-metadata-line").firstMatch.exists)
        XCTAssertTrue(s1.waitForExistence(timeout: 8))
        XCTAssertTrue(s2.exists)
        XCTAssertTrue(app.buttons["episode-card-S1-E1"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["episode-card-S2-E3"].exists)
        XCTAssertTrue(waitForFocusResult(play, in: app, context: "AddonSeries->Play"))
        attachScreenshot(named: "AddonSeries_Initial", in: app)
        remote.press(.down)
        XCTAssertTrue(waitForFocusResult(s1, in: app, context: "AddonSeries->Season1"))
        remote.press(.right)
        XCTAssertTrue(waitForFocusResult(s2, in: app, context: "AddonSeries->Season2"))
        remote.press(.select)
        let addonEpisode = app.buttons["episode-card-S2-E3"]
        let opaqueEpisode = app.buttons["episode-card-S2-E4"]
        XCTAssertTrue(addonEpisode.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["episode-card-S1-E1"].exists)
        remote.press(.down)
        XCTAssertTrue(waitForFocusResult(addonEpisode, in: app, context: "AddonSeries->Episode3"))
        attachScreenshot(named: "AddonSeries_S2_E3", in: app)
        remote.press(.right)
        XCTAssertTrue(waitForFocusResult(opaqueEpisode, in: app, context: "AddonSeries->Episode4"))
        XCTAssertFalse(app.staticTexts["Cinemeta"].exists, "Hide the metadata badge without altering the add-on")
        remote.press(.select, forDuration: 1)
        guard let sourceOption = waitForMenuOption(titled: "Choose Stream Source", exactMatch: false, in: app, timeout: 8) else {
            XCTFail("Expected Choose Stream Source in the episode's native menu")
            return
        }
        for _ in 0..<8 {
            if elementOrDescendantHasFocus(sourceOption) { break }
            remote.press(.down)
        }
        guard elementOrDescendantHasFocus(sourceOption) else {
            XCTFail("Siri Remote could not reach Choose Stream Source")
            return
        }
        remote.press(.select)

        let sourceClose = app.buttons["stream-picker-close"]
        XCTAssertTrue(sourceClose.waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["Requested series/custom-episode-four"].waitForExistence(timeout: 8),
                      "The source picker must request the selected episode's exact opaque ID")
        let viewport = app.descendants(matching: .any).matching(identifier: "series-stream-picker-viewport").firstMatch
        XCTAssertTrue(viewport.waitForExistence(timeout: 8))
        let width = extractProbeField("w", from: viewport.label).flatMap(Double.init) ?? 0
        let height = extractProbeField("h", from: viewport.label).flatMap(Double.init) ?? 0
        XCTAssertEqual(width, Double(app.frame.width), accuracy: 4, "Series picker must cover the full app width")
        XCTAssertEqual(height, Double(app.frame.height), accuracy: 4, "Series picker must cover the full app height")
        XCTAssertTrue(app.staticTexts["Addon Series Fixture"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["S2 · E4"].exists, "No episode chip in the source identity")
        XCTAssertFalse(app.staticTexts["Addon Series Fixture · S2:E4"].exists, "No episode number in the dock subtitle")
        XCTAssertFalse(app.staticTexts["Cinemeta"].exists, "Metadata provider badge must not be visible")
        settleArtwork(seconds: 0.6)
        attachScreenshot(named: "Series_Public_FullScreen_StreamPicker", in: app)

        remote.press(.menu)
        XCTAssertTrue(waitForFocusResult(opaqueEpisode, in: app, context: "AddonSeries->FullScreenSourceBackToEpisode4"))
        XCTAssertFalse(sourceClose.exists)
        remote.press(.select)
        XCTAssertTrue(app.alerts.staticTexts["Requested series/custom-episode-four"].waitForExistence(timeout: 8),
                      "Playing an add-on episode must request its exact opaque provider ID")
        remote.press(.select)
        XCTAssertTrue(waitForFocusResult(opaqueEpisode, in: app, context: "AddonSeries->ReturnEpisode4"))
        app.terminate()

        app.launchArguments = ["-screenshotTab", "AddonSeriesDetail", "-previewAddonResume"]
        app.launch()
        XCTAssertTrue(app.buttons["episode-card-S2-E3"].waitForExistence(timeout: 12))
        XCTAssertTrue(waitForFocusResult(play, in: app, context: "AddonSeries->Resume"))
        XCTAssertTrue(play.label.contains("Resume S2, E3"))
        attachScreenshot(named: "AddonSeries_Resume", in: app)
        remote.press(.select)
        XCTAssertTrue(app.alerts.staticTexts["Requested series/tt99999999:2:3"].waitForExistence(timeout: 8),
                      "Resume must route to the stored episode, not the series or episode one")
        app.terminate()

        app.launchArguments = ["-screenshotTab", "AddonSeriesDetail", "-previewAddonEmpty"]
        app.launch()
        let retryEpisodes = app.buttons["series-episodes-retry"]
        XCTAssertTrue(retryEpisodes.waitForExistence(timeout: 12))
        XCTAssertFalse(play.isEnabled, "Missing episode metadata must not send a series-level playback request")
        app.terminate()

        app.launchArguments = ["-screenshotTab", "AddonMovieDetail"]
        app.launch()
        let addonPlay = app.buttons["addon-movie-play"]
        XCTAssertTrue(addonPlay.waitForExistence(timeout: 12), "A catalog movie must show Play while credits load")
        let creditedName = app.staticTexts["Sample Performer"].firstMatch
        XCTAssertTrue(creditedName.waitForExistence(timeout: 8), "Show credits from the original add-on without a TMDB identity")
        XCTAssertFalse(app.staticTexts["More Like This"].exists, "Do not invent recommendations for an unknown movie ID")
        attachScreenshot(named: "AddonMovie_Cast", in: app)
        app.terminate()

        app.launchArguments = ["-screenshotTab", "AddonMovieDetail", "-previewAddonEmpty"]
        app.launch()
        XCTAssertTrue(addonPlay.waitForExistence(timeout: 12), "Absent credits must not disable Play")
        XCTAssertFalse(app.staticTexts["Cast"].exists, "Do not display an empty cast shelf")
        XCTAssertFalse(app.staticTexts["More Like This"].exists)
        app.terminate()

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

        app.terminate()
        app.launchArguments = ["-screenshotTab", "Settings", "-previewCatalogSeed", "-settingsCategory", "subtitles", "-previewLongSettingsValue"]
        app.launch()
        ensureSidebarCollapsed(via: remote, in: app)
        let longFont = app.buttons["settings-tile-subtitles-font"]
        let adjacentStyle = app.buttons["settings-tile-subtitles-style"]
        let openAllSubtitles = app.buttons["settings-open-all-subtitles"]
        XCTAssertTrue(longFont.waitForExistence(timeout: 10))
        XCTAssertTrue(adjacentStyle.exists && openAllSubtitles.exists)
        XCTAssertTrue(longFont.label.contains("Custom Subtitle Font") && longFont.label.contains("58 pt"))
        XCTAssertEqual(longFont.frame.minY, adjacentStyle.frame.minY, accuracy: 2)
        XCTAssertLessThan(longFont.frame.maxX, adjacentStyle.frame.minX)
        XCTAssertLessThan(longFont.frame.maxY, openAllSubtitles.frame.minY)
        XCTAssertTrue(app.frame.contains(longFont.frame), "Long text must keep the native settings card inside the viewport")
        settleArtwork(seconds: 0.6)
        attachScreenshot(named: "Settings_LongSubtitleFont", in: app)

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
        for control in [subtitles, style, audio, chapters, info, timeline] {
            XCTAssertTrue(control.waitForExistence(timeout: 10), "Expected HUD control \(control.identifier)")
        }

        if !waitForFocusResult(subtitles, in: app, context: "Phase10_2->InitialSubtitlesFocus") {
            XCTFail("Expected initial Player HUD focus on hud-subtitles")
        }

        // Verify exact bottom-right 5-control order: Subtitles -> Aa -> Audio -> Chapters -> Source Info
        XCTAssertFalse(playPause.exists, "The standalone left Play/Pause button must not exist")
        XCTAssertLessThan(subtitles.frame.minX, style.frame.minX, "Subtitles must precede Subtitle Style (Aa)")
        XCTAssertLessThan(style.frame.minX, audio.frame.minX, "Subtitle Style (Aa) must precede Audio")
        XCTAssertLessThan(audio.frame.minX, chapters.frame.minX, "Audio must precede Chapters/Options")
        XCTAssertLessThan(chapters.frame.minX, info.frame.minX, "Chapters/Options must precede Source Information (i)")
        XCTAssertGreaterThan(timeline.frame.minY, subtitles.frame.maxY - 4, "Playback timeline must sit below bottom controls")

        settleArtwork(seconds: 1.5)
        attachScreenshot(named: "Phase10_2_01_PlayerHUD_Initial", in: app)

        // 2. Use the hardware transport key with focus still on a HUD control.
        func waitForPlaybackState(_ state: String) -> Bool {
            let predicate = NSPredicate { _, _ in
                (timeline.value as? String)?.hasSuffix(", " + state) == true
            }
            return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: 5) == .completed
        }
        XCTAssertTrue(waitForPlaybackState("Playing"))
        remote.press(.playPause)
        XCTAssertTrue(waitForPlaybackState("Paused"), "Remote Play/Pause must pause without a visible transport button")
        attachScreenshot(named: "Phase10_2_02_PlayerHUD_RemotePaused", in: app)
        remote.press(.playPause)
        XCTAssertTrue(waitForPlaybackState("Playing"), "Remote Play/Pause must resume playback")

        // 3. Navigate down from the right control row to the timeline and verify seeking.
        remote.press(.down)
        if !waitForFocusResult(timeline, in: app, context: "Phase10_2->TimelineFocused") {
            XCTFail("Expected D-Pad down from Subtitles to focus Playback Timeline")
        }
        let timelineBefore = (timeline.value as? String) ?? ""
        let elapsedTime = app.staticTexts["hud-elapsed-time"]
        let remainingTime = app.staticTexts["hud-remaining-time"]
        XCTAssertTrue(elapsedTime.exists)
        XCTAssertTrue(remainingTime.exists)
        XCTAssertGreaterThanOrEqual(elapsedTime.frame.minY, timeline.frame.maxY)
        XCTAssertGreaterThanOrEqual(remainingTime.frame.minY, timeline.frame.maxY)
        XCTAssertLessThan(elapsedTime.frame.maxX, remainingTime.frame.minX)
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
            remote.press(.left)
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
        XCTAssertEqual(audioTrack1.value as? String, "Selected", "Moving focus must not change the active audio track")
        XCTAssertFalse(audioTrack2.isSelected, "A focused audio row is not selected until activated")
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
        let playerSourceShelf = app.descendants(matching: .any)
            .matching(identifier: "stream-picker-source-shelf").firstMatch
        let playerStreamCard3 = app.buttons["stream-card-3"]
        XCTAssertTrue(playerSourceShelf.waitForExistence(timeout: 6), "Expected a visible source shelf inside the player sheet")
        XCTAssertTrue(playerStreamCard3.waitForExistence(timeout: 6), "Expected a fourth source card in the seeded player sheet")
        let fourCardsFit = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard playerStreamCard0.exists, playerStreamCard3.exists, playerSourceShelf.exists else { return false }
            let shelf = playerSourceShelf.frame
            let last = playerStreamCard3.frame
            return shelf.width > 0 && shelf.height > 0 && last.width >= 400
                && last.maxX <= shelf.maxX + 1 && last.minX >= shelf.minX - 1
                && last.midY >= shelf.minY && last.midY <= shelf.maxY
                && app.frame.contains(CGPoint(x: last.maxX - 2, y: last.midY))
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [fourCardsFit], timeout: 6), .completed,
                       "Expected the entire fourth card to fit the visible source shelf")
        XCTAssertFalse(hudTitle.exists, "The underlying HUD must not expose a second title behind the stream picker")
        settleArtwork(seconds: 0.8)
        attachScreenshot(named: "Phase10_2_15_Player_StreamPicker", in: app)

        remote.press(.menu)
        let pickerDismissedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !playerStreamCard0.exists }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [pickerDismissedExp], timeout: 8), .completed, "Menu press must dismiss Player Stream Picker")
        if !waitForFocusResult(chapters, in: app, context: "Phase10_2->StreamPickerDismissFocusRestored") {
            XCTFail("Dismissing Stream Picker from Player must restore focus to hud-chapters")
        }
        XCTAssertTrue(hudTitle.waitForExistence(timeout: 5), "Restore the player title after the sheet dismisses")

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
        func assertCaptionClear(_ caption: XCUIElement, of panel: XCUIElement,
                                timeline: XCUIElement, context: String,
                                file: StaticString = #filePath, line: UInt = #line) {
            let clear = NSPredicate { _, _ in
                guard caption.exists, panel.exists, timeline.exists else { return false }
                let cue = caption.frame
                guard !cue.isEmpty, !panel.frame.isEmpty, !timeline.frame.isEmpty else { return false }
                return !cue.intersects(panel.frame.insetBy(dx: -3, dy: -3))
                    && cue.maxY <= timeline.frame.minY - 3
            }
            XCTAssertEqual(
                XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: clear, object: nil)], timeout: 6), .completed,
                "Subtitle must clear the panel and timeline in \(context); cue: \(caption.frame), panel: \(panel.frame), timeline: \(timeline.frame)",
                file: file, line: line
            )
        }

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

        // 1. Opening the panel once exposes the real track buttons and Search/Sync.
        remote.press(.select)
        let subtitlePopover = app.descendants(matching: .any).matching(identifier: "subtitle-popover").firstMatch
        let searchRow = app.buttons["search-subtitles"]
        let selectedArabicID = "subtitle-ext-preview_ar_2"
        let alternateEmbeddedID = "subtitle-emb-101"
        let alternateArabicID = "subtitle-ext-preview_ar_1"
        let offID = "subtitle-track-off"

        XCTAssertTrue(subtitlePopover.waitForExistence(timeout: 8), "Expected compact Subtitle Selection popover")
        waitForFocus(searchRow)
        XCTAssertFalse(app.buttons["subtitle-native-track-picker"].exists, "No second picker button should appear")
        XCTAssertTrue(app.buttons[alternateArabicID].exists)
        let primaryTracks = app.descendants(matching: .any).matching(identifier: "subtitle-inline-tracks").firstMatch
        XCTAssertTrue(primaryTracks.exists)
        XCTAssertFalse(primaryTracks.buttons[offID].exists, "Off must not be part of the primary track group")
        XCTAssertTrue(waitForInlineSubtitleValue("Selected", id: selectedArabicID, in: app))
        XCTAssertTrue(app.buttons["subtitle-open-sync"].exists)
        XCTAssertTrue(app.buttons["subtitle-toggle-auto-sync"].exists)
        XCTAssertTrue(app.buttons["subtitle-toggle-fix-rtl"].exists)
        XCTAssertTrue(app.buttons["subtitle-toggle-fix-punctuation"].exists)
        let timeline = app.buttons["hud-timeline"]
        XCTAssertTrue(timeline.exists)
        XCTAssertFalse(subtitlePopover.frame.intersects(timeline.frame), "Inline tracks must not cover the timeline")
        attachScreenshot(named: "Phase10_3_01_Subtitles_SelectionOpened", in: app)

        // 2. The secondary Off action clears the active track and the actual cue.
        guard focusInlineSubtitleControl(offID, in: app) else { return }
        remote.press(.select)
        XCTAssertTrue(waitForInlineSubtitleValue("Off", id: offID, in: app))
        XCTAssertNotEqual(app.buttons[selectedArabicID].value as? String, "Selected")
        let offSelectedExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !overlayText.exists }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [offSelectedExp], timeout: 5), .completed)
        attachScreenshot(named: "Phase10_3_04_Subtitles_OffSelected", in: app)

        // 3. Re-select an external Arabic track directly and verify its real cue.
        guard focusInlineSubtitleControl(selectedArabicID, in: app) else { return }
        remote.press(.select)
        XCTAssertTrue(waitForInlineSubtitleValue("Selected", id: selectedArabicID, in: app))
        XCTAssertTrue(overlayText.waitForExistence(timeout: 5))
        attachScreenshot(named: "Phase10_3_02_Subtitles_ArabicSelected", in: app)

        // 4. Navigate through the inventory; moving focus must not change selection.
        guard focusInlineSubtitleControl(alternateEmbeddedID, in: app) else { return }
        XCTAssertTrue(waitForInlineSubtitleValue("Selected", id: selectedArabicID, in: app))
        XCTAssertNotEqual(app.buttons[alternateEmbeddedID].value as? String, "Selected")
        attachScreenshot(named: "Phase10_3_03_Subtitles_AltTrackFocused", in: app)
        guard focusInlineSubtitleControl("subtitle-emb-105", in: app) else { return }
        attachScreenshot(named: "StageD_SubtitleInventoryEnd", in: app)
        remote.press(.menu)
        waitForFocus(subtitlesBtn)
        remote.press(.select)
        waitForFocus(searchRow)
        XCTAssertTrue(waitForInlineSubtitleValue("Selected", id: selectedArabicID, in: app),
                      "Dismissing and reopening must not select a different track")

        // 5. An embedded selection updates the real track, then restore the mixed external track.
        guard focusInlineSubtitleControl(alternateEmbeddedID, in: app) else { return }
        remote.press(.select)
        XCTAssertTrue(waitForInlineSubtitleValue("Selected", id: alternateEmbeddedID, in: app))

        guard focusInlineSubtitleControl(alternateArabicID, in: app) else { return }
        remote.press(.select)
        let mixedCueExp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            overlayText.exists && overlayText.label.contains("MI6") && overlayText.label.contains("(007)")
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [mixedCueExp], timeout: 5), .completed, "Selecting mixed Arabic/English track must render balanced (007) and MI6")
        assertCaptionClear(overlayText, of: subtitlePopover, timeline: app.buttons["hud-timeline"], context: "subtitle selection actions")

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
        assertCaptionClear(overlayText, of: stylePopover, timeline: app.buttons["hud-timeline"], context: "subtitle style")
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
        assertCaptionClear(syncOverlayText, of: syncPopover, timeline: app.buttons["hud-timeline"], context: "subtitle sync")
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

    // MARK: - Phase 12.1-A1: Hardened Lab Evidence Helpers (Strict Focus Preconditions & Typed Telemetry)

    private func assertLabFocus(
        _ element: XCUIElement,
        in app: XCUIApplication,
        context: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        if !waitForFocusResult(element, in: app, context: context) {
            XCTFail("Focus precondition failed [\(context)]: expected focus on '\(element.identifier)'", file: file, line: line)
        }
    }

    private func moveLabFocus(
        toward target: XCUIElement,
        direction: XCUIRemote.Button,
        maxSteps: Int,
        in app: XCUIApplication,
        context: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let remote = XCUIRemote.shared
        for _ in 0..<maxSteps {
            if elementOrDescendantHasFocus(target) { return }
            remote.press(direction)
            RunLoop.current.run(until: Date().addingTimeInterval(0.22))
        }
        assertLabFocus(target, in: app, context: context, file: file, line: line)
    }

    private func parseLabNumericTelemetry(_ raw: String) -> [String: Double] {
        var result: [String: Double] = [:]
        for pair in raw.split(separator: ";") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            if parts.count == 2, let value = Double(parts[1].trimmingCharacters(in: .whitespaces)) {
                result[parts[0].trimmingCharacters(in: .whitespaces)] = value
            }
        }
        return result
    }

    private func recordLabEvidence(
        named attachmentName: String,
        experiment: String,
        candidate: String,
        backdrop: String,
        focusedId: String,
        stateSummary: String,
        in app: XCUIApplication
    ) {
        attachScreenshot(named: attachmentName, in: app)
        let payload: [String: String] = [
            "attachment": attachmentName,
            "experiment": experiment,
            "candidate": candidate,
            "backdrop": backdrop,
            "focusedId": focusedId,
            "state": stateSummary
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
           let json = String(data: data, encoding: .utf8) {
            print("[LabEvidence]\(json)")
        }
    }

    // MARK: - Phase 12.1-A / A1: Native Control Laboratory Verification & 4K Capture (Experiments A1–A9)

    func testPhase12_1A_ControlLabExperimentsA1ToA5AndNativeMenu() {
        let app = XCUIApplication()
        let remote = XCUIRemote.shared

        // =========================================================================
        // 1. Experiment A1 (Dark & Bright): Verify 5-control order, zero clipping,
        //    A1-3 (.glass), A1-4 (.glass(.clear)), A1-6 (.plain), real Popover Open & Focus Restore
        // =========================================================================
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A1", "-labBackdrop", "dark"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "native-control-laboratory-root").firstMatch.waitForExistence(timeout: 12))

        let a1_3Sub = app.buttons["lab-a1-3-subtitles"]
        let a1_3Aa = app.buttons["lab-a1-3-style"]
        let a1_3Audio = app.buttons["lab-a1-3-audio"]
        let a1_3Chapters = app.buttons["lab-a1-3-chapters"]
        let a1_3Info = app.buttons["lab-a1-3-info"]
        let a1_4Sub = app.buttons["lab-a1-4-subtitles"]
        let a1_6Sub = app.buttons["lab-a1-6-subtitles"]
        let a1_5Sub = app.buttons["lab-a1-5-subtitles"]
        let a1Status = app.staticTexts["lab-a1-status"]

        XCTAssertTrue(a1_3Sub.waitForExistence(timeout: 10))
        XCTAssertTrue(a1_3Aa.exists && a1_3Audio.exists && a1_3Chapters.exists && a1_3Info.exists)
        XCTAssertLessThan(a1_3Sub.frame.minX, a1_3Aa.frame.minX)
        XCTAssertLessThan(a1_3Aa.frame.minX, a1_3Audio.frame.minX)
        XCTAssertLessThan(a1_3Audio.frame.minX, a1_3Chapters.frame.minX)
        XCTAssertLessThan(a1_3Chapters.frame.minX, a1_3Info.frame.minX)
        XCTAssertTrue(a1_5Sub.exists, "Historical baseline A1-5 must be present")
        XCTAssertLessThanOrEqual(a1_5Sub.frame.maxY, 1080, "A1-5 baseline row must not clip off the bottom of the 1080p viewport")

        assertLabFocus(a1_3Sub, in: app, context: "Phase12_1A1->A1_3_GlassFocused")
        settleArtwork(seconds: 0.5)
        recordLabEvidence(
            named: "Phase12_1A_A1_CircularHUD_Dark",
            experiment: "A1",
            candidate: "A1-3 (.glass 52x52)",
            backdrop: "dark",
            focusedId: "lab-a1-3-subtitles",
            stateSummary: "5-control order verified; A1-3 Subtitles focused; A1-5 maxY=\(Int(a1_5Sub.frame.maxY))",
            in: app
        )

        // Focus A1-4 (.glass(.clear)) & A1-6 (.plain + .circle)
        moveLabFocus(toward: a1_4Sub, direction: .down, maxSteps: 2, in: app, context: "Phase12_1A1->A1_4_GlassClearFocused")
        settleArtwork(seconds: 0.35)
        recordLabEvidence(
            named: "Phase12_1A_A1_GlassClearFocused_Dark",
            experiment: "A1",
            candidate: "A1-4 (.glass(.clear) 52x52)",
            backdrop: "dark",
            focusedId: "lab-a1-4-subtitles",
            stateSummary: "A1-4 clear glass Subtitles focused",
            in: app
        )

        moveLabFocus(toward: a1_6Sub, direction: .down, maxSteps: 2, in: app, context: "Phase12_1A1->A1_6_PlainCircleFocused")
        settleArtwork(seconds: 0.35)
        recordLabEvidence(
            named: "Phase12_1A_A1_PlainCircleFocused_Dark",
            experiment: "A1",
            candidate: "A1-6 (.plain + .circle 32x32)",
            backdrop: "dark",
            focusedId: "lab-a1-6-subtitles",
            stateSummary: "A1-6 plain circle Subtitles focused",
            in: app
        )

        // Return focus to A1-3 Subtitles, press Select to genuinely open diagnostic popover, then dismiss & assert exact restoration
        moveLabFocus(toward: a1_3Sub, direction: .up, maxSteps: 3, in: app, context: "Phase12_1A1->A1_ReturnToA1_3")
        remote.press(.select)
        let popoverPanel = app.staticTexts["lab-a1-popover-panel"]
        let popoverDismiss = app.buttons["lab-a1-popover-dismiss"]
        XCTAssertTrue(popoverPanel.waitForExistence(timeout: 6), "Selecting A1-3 Subtitles must open inline diagnostic popover")
        assertLabFocus(popoverDismiss, in: app, context: "Phase12_1A1->A1_PopoverDismissFocused")
        settleArtwork(seconds: 0.35)
        recordLabEvidence(
            named: "Phase12_1A_A1_PopoverOpened",
            experiment: "A1",
            candidate: "A1-3 Popover Opened",
            backdrop: "dark",
            focusedId: "lab-a1-popover-dismiss",
            stateSummary: "Inline popover open from A1-3-subtitles",
            in: app
        )

        remote.press(.select)
        let popoverClosedExp = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in !popoverPanel.exists && a1Status.label.contains("Restored -> A1-3-subtitles") },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [popoverClosedExp], timeout: 6), .completed, "Dismissing popover must update status to Restored -> A1-3-subtitles")
        assertLabFocus(a1_3Sub, in: app, context: "Phase12_1A1->A1_PopoverDismissFocusRestored")
        settleArtwork(seconds: 0.35)
        recordLabEvidence(
            named: "Phase12_1A_A1_CircularHUD_PopoverAndFocusRestored",
            experiment: "A1",
            candidate: "A1-3 Restored",
            backdrop: "dark",
            focusedId: "lab-a1-3-subtitles",
            stateSummary: a1Status.label,
            in: app
        )

        let a1Metrics = "A1-1=\(app.buttons["lab-a1-1-subtitles"].value as? String ?? "?") A1-2=\(app.buttons["lab-a1-2-subtitles"].value as? String ?? "?") A1-3=\(a1_3Sub.value as? String ?? "?") A1-4=\(a1_4Sub.value as? String ?? "?") A1-6=\(a1_6Sub.value as? String ?? "?") A1-5=\(a1_5Sub.value as? String ?? "?")"
        app.terminate()

        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A1", "-labBackdrop", "bright"]
        app.launch()
        let brightA1_3Sub = app.buttons["lab-a1-3-subtitles"]
        XCTAssertTrue(brightA1_3Sub.waitForExistence(timeout: 10))
        assertLabFocus(brightA1_3Sub, in: app, context: "Phase12_1A1->A1_BrightInitialFocus")
        settleArtwork(seconds: 0.5)
        recordLabEvidence(
            named: "Phase12_1A_A1_CircularHUD_Bright",
            experiment: "A1",
            candidate: "A1-3 (.glass 52x52)",
            backdrop: "bright",
            focusedId: "lab-a1-3-subtitles",
            stateSummary: "A1-3 Subtitles focused over Bright Artwork",
            in: app
        )
        app.terminate()

        // =========================================================================
        // 2. Experiment A2: Subtitles (12 Realistic Tracks) + Genuine Native Menu +
        //    Genuine Picker(.menu) + Flat Row Selected!=Focused + Scroll + Separate Audio Mode
        // =========================================================================
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A2", "-labBackdrop", "dark"]
        app.launch()
        let nativeMenuBtn = focusableControl(identifier: "lab-a2-native-menu", fallbackLabel: "Open Native Subtitles Menu", in: app)
        let nativePickerBtn = focusableControl(identifier: "lab-a2-native-picker", fallbackLabel: "Subtitle Track", in: app)
        let a2Status = app.staticTexts["lab-a2-status"]
        XCTAssertTrue(nativeMenuBtn.waitForExistence(timeout: 12))
        XCTAssertTrue(nativePickerBtn.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "lab-a2-2-column").firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "lab-a2-3-column").firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "lab-a2-4-column").firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "lab-a2-5-baseline-column").firstMatch.exists)
        assertLabFocus(nativeMenuBtn, in: app, context: "Phase12_1A1->A2_NativeMenuInitialFocus")
        settleArtwork(seconds: 0.45)
        recordLabEvidence(
            named: "Phase12_1A_A2_MenuRows_Comparison",
            experiment: "A2",
            candidate: "A2-1..A2-6 Subtitles Side-by-Side",
            backdrop: "dark",
            focusedId: "lab-a2-native-menu",
            stateSummary: a2Status.label,
            in: app
        )

        // Open genuine native SwiftUI Menu -> verify realistic Subtitle_Selection.png entries -> dismiss & verify focus restore
        remote.press(.select)
        guard let searchMenuItem = waitForMenuOption(titled: "Search Subtitles", exactMatch: false, in: app, timeout: 8) else {
            logAccessibilitySnapshot(in: app, context: "Phase12_1A1->A2_NativeMenuOpened")
            XCTFail("Expected genuine native SwiftUI Menu in A2 to open with 'Search Subtitles...'")
            return
        }
        XCTAssertTrue(searchMenuItem.exists)
        settleArtwork(seconds: 0.45)
        recordLabEvidence(
            named: "Phase12_1A_A2_NativeMenu_Opened",
            experiment: "A2",
            candidate: "A2-1 Native SwiftUI Menu (Subtitles)",
            backdrop: "dark",
            focusedId: "native-menu-item",
            stateSummary: "Native Menu open with Search Subtitles + 12 realistic tracks",
            in: app
        )
        remote.press(.menu)
        assertLabFocus(nativeMenuBtn, in: app, context: "Phase12_1A1->A2_NativeMenuDismissRestore")

        // Open genuine native Picker(.menu) (A2-6) -> capture -> dismiss & verify focus restore
        moveLabFocus(toward: nativePickerBtn, direction: .down, maxSteps: 2, in: app, context: "Phase12_1A1->A2_NativePickerFocus")
        remote.press(.select)
        guard let pickerTrackItem = waitForMenuOption(titled: "Arabic · RaYY00aN", exactMatch: false, in: app, timeout: 8) else {
            logAccessibilitySnapshot(in: app, context: "Phase12_1A1->A2_NativePickerOpened")
            XCTFail("Expected genuine native Picker(.menu) in A2-6 to open with realistic subtitle tracks")
            return
        }
        XCTAssertTrue(pickerTrackItem.exists)
        settleArtwork(seconds: 0.45)
        recordLabEvidence(
            named: "Phase12_1A_A2_NativePicker_Opened",
            experiment: "A2",
            candidate: "A2-6 Native Picker(.menu)",
            backdrop: "dark",
            focusedId: "native-picker-item",
            stateSummary: "Native Picker(.menu) opened with 12 realistic subtitle tracks",
            in: app
        )
        remote.press(.menu)
        assertLabFocus(nativePickerBtn, in: app, context: "Phase12_1A1->A2_NativePickerDismissRestore")

        // Navigate into A2-3 flat rows -> focus `en-pgs-1` while `ar-bander` remains selected (Selected != Focused) -> scroll to Subtitle Sync
        let a2_3Target = app.buttons["lab-a2-3-en-pgs-1"]
        let a2_3Sync = app.buttons["lab-a2-3-sync"]
        var reachedA2_3 = false
        for _ in 0..<4 {
            let a2_3Focused = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lab-a2-3-' AND hasFocus == true")).firstMatch
            if a2_3Focused.exists {
                reachedA2_3 = true
                break
            }
            remote.press(.right)
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        XCTAssertTrue(reachedA2_3, "D-Pad right must move focus cleanly into A2-3 flat menu column")
        for _ in 0..<8 {
            if elementOrDescendantHasFocus(a2_3Target) { break }
            let focusedRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lab-a2-3-' AND hasFocus == true")).firstMatch
            if focusedRow.exists && a2_3Target.exists && focusedRow.frame.minY > a2_3Target.frame.minY {
                remote.press(.up)
            } else {
                remote.press(.down)
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.22))
        }
        assertLabFocus(a2_3Target, in: app, context: "Phase12_1A1->A2_3_SelectedVsFocused")
        XCTAssertTrue(a2Status.label.contains("Selected: ar-bander"), "Moving focus to en-pgs-1 must keep ar-bander selected (selected != focused)")
        settleArtwork(seconds: 0.35)
        recordLabEvidence(
            named: "Phase12_1A_A2_FlatRows_SelectedVsFocused",
            experiment: "A2",
            candidate: "A2-3 Flat .borderless (Full-Row Focus)",
            backdrop: "dark",
            focusedId: "lab-a2-3-en-pgs-1",
            stateSummary: "Selected=ar-bander while Focused=en-pgs-1 (full-row focus verified)",
            in: app
        )

        // Scroll down past the 12 tracks to Subtitle Sync... (proves scrollable depth beyond initial viewport)
        moveLabFocus(toward: a2_3Sync, direction: .down, maxSteps: 14, in: app, context: "Phase12_1A1->A2_3_ScrollToSubtitleSync")
        settleArtwork(seconds: 0.35)
        recordLabEvidence(
            named: "Phase12_1A_A2_FlatRows_ScrolledToSync",
            experiment: "A2",
            candidate: "A2-3 Flat .borderless (Scrolled Footer)",
            backdrop: "dark",
            focusedId: "lab-a2-3-sync",
            stateSummary: "Scrolled past 12 tracks to Subtitle Sync footer",
            in: app
        )
        app.terminate()

        // Separate Audio Domain evaluation (-labA2Audio)
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A2", "-labBackdrop", "dark", "-labA2Audio"]
        app.launch()
        let audioMenuBtn = focusableControl(identifier: "lab-a2-native-menu", fallbackLabel: "Open Native Audio Menu", in: app)
        let audioStatus = app.staticTexts["lab-a2-status"]
        XCTAssertTrue(audioMenuBtn.waitForExistence(timeout: 10))
        XCTAssertTrue(audioStatus.label.contains("Domain: Audio"), "Expected A2 separate Audio evaluation mode")
        assertLabFocus(audioMenuBtn, in: app, context: "Phase12_1A1->A2_AudioInitialFocus")
        settleArtwork(seconds: 0.4)
        recordLabEvidence(
            named: "Phase12_1A_A2_Audio_Comparison",
            experiment: "A2",
            candidate: "A2 Audio Separate Domain",
            backdrop: "dark",
            focusedId: "lab-a2-native-menu",
            stateSummary: audioStatus.label,
            in: app
        )

        remote.press(.select)
        guard let atmosItem = waitForMenuOption(titled: "Dolby TrueHD Atmos", exactMatch: false, in: app, timeout: 8) else {
            logAccessibilitySnapshot(in: app, context: "Phase12_1A1->A2_AudioNativeMenuOpened")
            XCTFail("Expected genuine native Audio Menu to display Dolby TrueHD Atmos track")
            return
        }
        XCTAssertTrue(atmosItem.exists)
        settleArtwork(seconds: 0.4)
        recordLabEvidence(
            named: "Phase12_1A_A2_Audio_NativeMenu_Opened",
            experiment: "A2",
            candidate: "A2-1 Native Menu (Audio)",
            backdrop: "dark",
            focusedId: "native-audio-menu-item",
            stateSummary: "Separate Audio native menu opened with 5 realistic audio tracks",
            in: app
        )
        remote.press(.menu)
        assertLabFocus(audioMenuBtn, in: app, context: "Phase12_1A1->A2_AudioMenuDismissRestore")
        app.terminate()

        // =========================================================================
        // 3. Experiment A3: All 6 Glass & Material Surfaces Across ALL 6 Controlled Environments
        //    (Pure Black, Dark, Bright, Saturated, Video Still, Live AVPlayer Video)
        // =========================================================================
        for (bgArg, shotName) in [
            ("black", "Phase12_1A_A3_Materials_Black"),
            ("dark", "Phase12_1A_A3_Materials_Dark"),
            ("bright", "Phase12_1A_A3_Materials_Bright"),
            ("saturated", "Phase12_1A_A3_Materials_Saturated"),
            ("videostill", "Phase12_1A_A3_Materials_VideoStill"),
            ("livevideo", "Phase12_1A_A3_Materials_LiveVideo")
        ] {
            app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A3", "-labBackdrop", bgArg]
            app.launch()
            let badge = app.staticTexts["lab-env-badge"]
            let a3FirstRow = app.buttons["lab-a3-1-ar"]
            let a3LastCol = app.staticTexts["lab-a3-5"]
            XCTAssertTrue(badge.waitForExistence(timeout: 10))
            XCTAssertTrue(a3FirstRow.waitForExistence(timeout: 8))
            XCTAssertTrue(a3LastCol.exists)
            XCTAssertLessThanOrEqual(a3LastCol.frame.maxX, 1920, "A3-5 column must not clip past the 1920pt trailing viewport edge")
            assertLabFocus(a3FirstRow, in: app, context: "Phase12_1A1->A3_\(bgArg)_FullRowFocus")
            if bgArg == "livevideo" {
                let readyExp = XCTNSPredicateExpectation(
                    predicate: NSPredicate { _, _ in !badge.label.contains("PREPARING") },
                    object: nil
                )
                XCTAssertEqual(XCTWaiter.wait(for: [readyExp], timeout: 12), .completed, "Live video environment must finish preparing")
            }
            settleArtwork(seconds: 0.55)
            recordLabEvidence(
                named: shotName,
                experiment: "A3",
                candidate: "A3-1..A3-5 (6 Surfaces, Full-Row Focus)",
                backdrop: bgArg,
                focusedId: "lab-a3-1-ar",
                stateSummary: badge.label,
                in: app
            )
            app.terminate()
        }

        // =========================================================================
        // 4. Experiment A4: Truly Unmodified Intrinsic (A4-0), Compact Sweep (A4-2-52),
        //    and Strictly Verified Baseline Icon-Only Play (A4-4-play — NEVER Resume!)
        // =========================================================================
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A4", "-labBackdrop", "dark"]
        app.launch()
        let a4_0Play = app.buttons["lab-a4-0-play"]
        let a4Min52 = app.buttons["lab-a4-2-52"]
        let a4BaselinePlay = app.buttons["lab-a4-4-play"]
        XCTAssertTrue(a4Min52.waitForExistence(timeout: 10))
        XCTAssertTrue(a4_0Play.exists && a4BaselinePlay.exists)
        assertLabFocus(a4Min52, in: app, context: "Phase12_1A1->A4_Play52InitialFocus")
        let a4Metrics = "A4-0=\(a4_0Play.value as? String ?? "?") A4-1=\(app.buttons["lab-a4-1-play"].value as? String ?? "?") A4-40=\(app.buttons["lab-a4-2-40"].value as? String ?? "?") A4-52=\(a4Min52.value as? String ?? "?") A4-64=\(app.buttons["lab-a4-2-64"].value as? String ?? "?") Baseline=\(a4BaselinePlay.value as? String ?? "?")"
        settleArtwork(seconds: 0.45)
        recordLabEvidence(
            named: "Phase12_1A_A4_PlayCapsules_Dark",
            experiment: "A4",
            candidate: "A4-2-52 (minW=52 focused)",
            backdrop: "dark",
            focusedId: "lab-a4-2-52",
            stateSummary: a4Metrics,
            in: app
        )

        // Focus truly unmodified A4-0 Play (up from A4-2-52, then left if needed)
        remote.press(.up)
        RunLoop.current.run(until: Date().addingTimeInterval(0.22))
        moveLabFocus(toward: a4_0Play, direction: .left, maxSteps: 3, in: app, context: "Phase12_1A1->A4_0_UnmodifiedIntrinsicFocus")
        settleArtwork(seconds: 0.35)
        recordLabEvidence(
            named: "Phase12_1A_A4_IntrinsicUnmodifiedFocused",
            experiment: "A4",
            candidate: "A4-0 (Unmodified .glass .capsule .small)",
            backdrop: "dark",
            focusedId: "lab-a4-0-play",
            stateSummary: "A4-0 intrinsic size=\(a4_0Play.value as? String ?? "?")",
            in: app
        )

        // Navigate down the leftmost column directly to A4-4-play (Baseline icon-only Play) and STRICTLY assert focus!
        for _ in 0..<5 {
            if elementOrDescendantHasFocus(a4BaselinePlay) { break }
            if elementOrDescendantHasFocus(app.buttons["lab-a4-4-resume"]) {
                remote.press(.left)
            } else {
                remote.press(.down)
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.22))
        }
        assertLabFocus(a4BaselinePlay, in: app, context: "Phase12_1A1->A4_4_BaselinePlayFocus")
        settleArtwork(seconds: 0.4)
        recordLabEvidence(
            named: "Phase12_1A_A4_PlayCapsules_BaselineFocused",
            experiment: "A4",
            candidate: "A4-4 Baseline Icon-Only Play Focused",
            backdrop: "dark",
            focusedId: "lab-a4-4-play",
            stateSummary: "Baseline Play focused (NOT Resume): \(a4BaselinePlay.value as? String ?? "?")",
            in: app
        )
        app.terminate()

        // =========================================================================
        // 5. Experiment A5: Season Selectors (8 Seasons Selected=S1 != Focused=S2 on A5-6,
        //    Unrestricted Native Picker(.segmented) on 8 & 38 Seasons, Focus INSIDE 38-Season Row)
        // =========================================================================
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A5", "-labBackdrop", "dark"]
        app.launch()
        let a5_6_S2 = app.buttons["lab-a5-6-s2"]
        let a5SegBlock = app.staticTexts["lab-a5-4-block"]
        let a5SegNote = app.staticTexts["lab-a5-4-note"]
        let scenario38 = app.buttons["lab-a5-scenario-38seasons"]
        XCTAssertTrue(a5_6_S2.waitForExistence(timeout: 10))
        XCTAssertTrue(a5SegBlock.exists && scenario38.exists)
        assertLabFocus(a5_6_S2, in: app, context: "Phase12_1A1->A5_6_S2InitialFocus")
        let seg8Val = "\(a5SegBlock.label) | \(a5SegNote.exists ? a5SegNote.label : "")"
        XCTAssertTrue(a5SegBlock.label.contains("ALL 8 Seasons"), "Unrestricted A5-4 Picker(.segmented) must receive all 8 seasons, got: \(seg8Val)")
        settleArtwork(seconds: 0.45)
        recordLabEvidence(
            named: "Phase12_1A_A5_Seasons_8",
            experiment: "A5",
            candidate: "A5-6 (.bordered) Focused S2 != Selected S1",
            backdrop: "dark",
            focusedId: "lab-a5-6-s2",
            stateSummary: "8 seasons; S1 selected, S2 focused; A5-4=\(seg8Val)",
            in: app
        )

        // Move up to scenario bar, strictly focus & activate 38 Seasons, then move focus DOWN into season selector!
        let scenario1 = app.buttons["lab-a5-scenario-1season/limited"]
        for _ in 0..<4 {
            if elementOrDescendantHasFocus(scenario38) || elementOrDescendantHasFocus(scenario1)
                || app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lab-a5-scenario-' AND hasFocus == true")).firstMatch.exists {
                break
            }
            remote.press(.up)
            RunLoop.current.run(until: Date().addingTimeInterval(0.22))
        }
        moveLabFocus(toward: scenario38, direction: .right, maxSteps: 5, in: app, context: "Phase12_1A1->A5_Focus38Scenario")
        remote.press(.select)
        let seg38Exp = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in a5SegBlock.label.contains("ALL 38 Seasons") },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [seg38Exp], timeout: 6), .completed, "Activating 38 Seasons must pass all 38 seasons to A5-4 without artificial .prefix(4)")
        let seg38Val = "\(a5SegBlock.label) | \(a5SegNote.exists ? a5SegNote.label : "")"

        // Move focus DOWN out of the scenario bar directly into A5-6 (Row 1) so 38-season capture shows focused season pill!
        remote.press(.down)
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        let focusedInA5_6 = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lab-a5-6-s' AND hasFocus == true")).firstMatch
        XCTAssertTrue(focusedInA5_6.waitForExistence(timeout: 5), "Focus must move down into A5-6 38-season row before capturing A5_02")
        settleArtwork(seconds: 0.45)
        recordLabEvidence(
            named: "Phase12_1A_A5_Seasons_38",
            experiment: "A5",
            candidate: "38-Season Stress (Focus Inside A5-6 Row)",
            backdrop: "dark",
            focusedId: focusedInA5_6.identifier,
            stateSummary: "38 seasons active; A5-4 unrestricted=\(seg38Val)",
            in: app
        )
        app.terminate()

        let summary = "Phase12_1A A1-A5 Metrics — \(a1Metrics) | \(a4Metrics) | A5Seg8=[\(seg8Val)] A5Seg38=[\(seg38Val)]"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }
    }

    func testPhase12_1A_ControlLabExperimentsA6ToA9() {
        let app = XCUIApplication()
        let remote = XCUIRemote.shared

        // =========================================================================
        // 1. Experiment A6: Matched 16:9 Episode Cards, Stream .card, Settings Tile,
        //    and Circular Cast Focus Geometry (Zero Top-Bar Scroll Overlap!)
        // =========================================================================
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A6", "-labBackdrop", "dark"]
        app.launch()
        let a6Media = app.buttons["lab-a6-borderless-media"]
        let a6EpBorderless = app.buttons["lab-a6-borderless-episode"]
        let a6EpCard = app.buttons["lab-a6-card-episode"]
        let a6StreamCard = app.buttons["lab-a6-native-stream-card"]
        let a6CastCircleBorder = app.buttons["lab-a6-cast-circle-border"]
        let labRootBadge = app.staticTexts["native-control-laboratory-root"]
        XCTAssertTrue(a6Media.waitForExistence(timeout: 10))
        XCTAssertTrue(a6EpBorderless.exists && a6EpCard.exists && a6StreamCard.exists && a6CastCircleBorder.exists)
        XCTAssertEqual(a6EpBorderless.frame.width, a6EpCard.frame.width, accuracy: 32, "Matched Episode .borderless and .card widths must not diverge")
        assertLabFocus(a6Media, in: app, context: "Phase12_1A1->A6_InitialMediaFocus")
        settleArtwork(seconds: 0.45)
        recordLabEvidence(
            named: "Phase12_1A_A6_CardsAndCast_Dark",
            experiment: "A6",
            candidate: "A6-1 & A6-2 Matched 16:9 Cards",
            backdrop: "dark",
            focusedId: "lab-a6-borderless-media",
            stateSummary: "EpBorderlessW=\(Int(a6EpBorderless.frame.width)) EpCardW=\(Int(a6EpCard.frame.width))",
            in: app
        )

        // Move down to Row 2: Stream Picker .card (and Settings tile visible on same row)
        moveLabFocus(toward: a6StreamCard, direction: .down, maxSteps: 3, in: app, context: "Phase12_1A1->A6_StreamCardFocus")
        settleArtwork(seconds: 0.4)
        recordLabEvidence(
            named: "Phase12_1A_A6_StreamAndSettingsCardFocused",
            experiment: "A6",
            candidate: "A6-3 Native .card Stream Card",
            backdrop: "dark",
            focusedId: "lab-a6-native-stream-card",
            stateSummary: "Native .card Stream Card focused alongside manual baseline & Settings tile",
            in: app
        )

        // Move down to Row 3: Circular Cast Portraits -> focus A6-5b (.borderless + .buttonBorderShape(.circle))
        remote.press(.down)
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        moveLabFocus(toward: a6CastCircleBorder, direction: .right, maxSteps: 2, in: app, context: "Phase12_1A1->A6_CastCircleBorderFocus")
        XCTAssertGreaterThan(a6CastCircleBorder.frame.minY, labRootBadge.frame.maxY, "Scrolled A6 row must never bleed over top navigation bar")
        settleArtwork(seconds: 0.4)
        recordLabEvidence(
            named: "Phase12_1A_A6_CardsAndCast_StreamAndCastFocused",
            experiment: "A6",
            candidate: "A6-5b Portrait-Only .borderless + .circle",
            backdrop: "dark",
            focusedId: "lab-a6-cast-circle-border",
            stateSummary: "Circular Cast A6-5b focused; minY=\(Int(a6CastCircleBorder.frame.minY)) > navMaxY=\(Int(labRootBadge.frame.maxY))",
            in: app
        )
        app.terminate()

        // =========================================================================
        // 2. Experiment A7: ALL 6 Artwork Modes (1..6 Single-Variable Isolation) + Bundled Repo Asset
        // =========================================================================
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A7", "-labBackdrop", "black"]
        app.launch()
        let mode1Btn = app.buttons["lab-a7-mode-1"]
        let mode2Btn = app.buttons["lab-a7-mode-2"]
        let mode3Btn = app.buttons["lab-a7-mode-3"]
        let mode4Btn = app.buttons["lab-a7-mode-4"]
        let mode5Btn = app.buttons["lab-a7-mode-5"]
        let mode6Btn = app.buttons["lab-a7-mode-6"]
        let a7Telemetry = app.staticTexts["lab-a7-telemetry"]
        XCTAssertTrue(mode1Btn.waitForExistence(timeout: 10))
        XCTAssertTrue(a7Telemetry.waitForExistence(timeout: 8))
        assertLabFocus(mode1Btn, in: app, context: "Phase12_1A1->A7_Mode1Focus")
        let mode1Summary = a7Telemetry.label
        XCTAssertTrue(mode1Summary.contains("V-Crop 54."), "Mode 1 must report ~54.4% vertical crop, got: \(mode1Summary)")
        settleArtwork(seconds: 0.4)
        recordLabEvidence(
            named: "Phase12_1A_A7_Artwork_Mode1_ShallowBaseline",
            experiment: "A7",
            candidate: "Mode 1 Shallow 492pt w780 1x Center",
            backdrop: "black",
            focusedId: "lab-a7-mode-1",
            stateSummary: mode1Summary,
            in: app
        )

        // Mode 2: Full-Image 16:9 Backdrop
        moveLabFocus(toward: mode2Btn, direction: .right, maxSteps: 2, in: app, context: "Phase12_1A1->A7_Mode2Focus")
        remote.press(.select)
        let m2Exp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in a7Telemetry.label.contains("FULL-IMAGE") }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [m2Exp], timeout: 5), .completed)
        settleArtwork(seconds: 0.4)
        recordLabEvidence(
            named: "Phase12_1A_A7_Artwork_Mode2_FullBackdrop",
            experiment: "A7",
            candidate: "Mode 2 Full-Image 16:9 Backdrop",
            backdrop: "black",
            focusedId: "lab-a7-mode-2",
            stateSummary: a7Telemetry.label,
            in: app
        )

        // Mode 3: Tall Backdrop Extending Behind Cards
        moveLabFocus(toward: mode3Btn, direction: .right, maxSteps: 2, in: app, context: "Phase12_1A1->A7_Mode3Focus")
        remote.press(.select)
        let m3Exp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in a7Telemetry.label.contains("TALL BACKDROP") }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [m3Exp], timeout: 5), .completed)
        settleArtwork(seconds: 0.4)
        recordLabEvidence(
            named: "Phase12_1A_A7_Artwork_Mode3_TallBackdrop",
            experiment: "A7",
            candidate: "Mode 3 Tall 760pt Top-Aligned 2x",
            backdrop: "black",
            focusedId: "lab-a7-mode-3",
            stateSummary: a7Telemetry.label,
            in: app
        )

        // Mode 4: Top-Aligned No Pre-Crop vs Center Pre-Crop (492pt)
        moveLabFocus(toward: mode4Btn, direction: .right, maxSteps: 2, in: app, context: "Phase12_1A1->A7_Mode4Focus")
        remote.press(.select)
        let m4Exp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in a7Telemetry.label.contains("TOP-ALIGNED NO PRE-CROP") }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [m4Exp], timeout: 5), .completed)
        settleArtwork(seconds: 0.4)
        recordLabEvidence(
            named: "Phase12_1A_A7_Artwork_Mode4_TopAlignedVsCenter",
            experiment: "A7",
            candidate: "Mode 4 Top-Aligned vs Center Pre-Crop",
            backdrop: "black",
            focusedId: "lab-a7-mode-4",
            stateSummary: a7Telemetry.label,
            in: app
        )

        // Mode 5: 1x vs 2x Density + Aspect-Fit vs Fill
        moveLabFocus(toward: mode5Btn, direction: .right, maxSteps: 2, in: app, context: "Phase12_1A1->A7_Mode5Focus")
        remote.press(.select)
        let m5Exp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in a7Telemetry.label.contains("1× vs 2×") }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [m5Exp], timeout: 5), .completed)
        settleArtwork(seconds: 0.4)
        recordLabEvidence(
            named: "Phase12_1A_A7_Artwork_Mode5_Density",
            experiment: "A7",
            candidate: "Mode 5 1x vs 2x & Fit vs Fill",
            backdrop: "black",
            focusedId: "lab-a7-mode-5",
            stateSummary: a7Telemetry.label,
            in: app
        )

        // Mode 6: Single-Variable Isolation (isolate Source=w780, Height=492pt while toggling Scale=2x & Crop=Top-Aligned)
        moveLabFocus(toward: mode6Btn, direction: .right, maxSteps: 2, in: app, context: "Phase12_1A1->A7_Mode6Focus")
        remote.press(.select)
        let m6Exp = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in a7Telemetry.label.contains("SINGLE-VARIABLE ISOLATION") }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [m6Exp], timeout: 5), .completed)
        let isoCropBtn = app.buttons["lab-a7-iso-crop"]
        XCTAssertTrue(isoCropBtn.waitForExistence(timeout: 5))
        remote.press(.down)
        RunLoop.current.run(until: Date().addingTimeInterval(0.22))
        if !elementOrDescendantHasFocus(isoCropBtn) {
            let focusedIso = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lab-a7-iso-' AND hasFocus == true")).firstMatch
            let dir: XCUIRemote.Button = (focusedIso.exists && focusedIso.frame.minX > isoCropBtn.frame.minX) ? .left : .right
            moveLabFocus(toward: isoCropBtn, direction: dir, maxSteps: 4, in: app, context: "Phase12_1A1->A7_IsoCropFocus")
        }
        remote.press(.select) // Isolate Crop: Center Pre-Crop -> Top-Aligned (holding Source=w780, Scale=1x, Height=492pt constant!)
        settleArtwork(seconds: 0.4)
        recordLabEvidence(
            named: "Phase12_1A_A7_Artwork_Mode6_SingleVariableIsolation",
            experiment: "A7",
            candidate: "Mode 6 Single-Variable Isolation (Top-Aligned Crop Only)",
            backdrop: "black",
            focusedId: "lab-a7-iso-crop",
            stateSummary: a7Telemetry.label,
            in: app
        )

        // Switch fixture to Bundled Repo Asset (`Top Shelf Image Wide`) to test non-synthetic textured emblem in Mode 5
        let bundledAssetBtn = app.buttons["lab-a7-kind-bundledasset"]
        XCTAssertTrue(bundledAssetBtn.exists)
        remote.press(.up)
        RunLoop.current.run(until: Date().addingTimeInterval(0.22))
        remote.press(.up)
        RunLoop.current.run(until: Date().addingTimeInterval(0.22))
        moveLabFocus(toward: bundledAssetBtn, direction: .right, maxSteps: 6, in: app, context: "Phase12_1A1->A7_BundledAssetFocus")
        remote.press(.select)
        settleArtwork(seconds: 0.45)
        recordLabEvidence(
            named: "Phase12_1A_A7_Artwork_BundledAsset",
            experiment: "A7",
            candidate: "Bundled Repo Asset (Top Shelf Wide)",
            backdrop: "black",
            focusedId: "lab-a7-kind-bundledasset",
            stateSummary: a7Telemetry.label,
            in: app
        )
        app.terminate()

        // =========================================================================
        // 3. Experiment A8: Typed Numeric Pairwise Collision Verification (ZERO `.contains("-")`!)
        // =========================================================================
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A8", "-labBackdrop", "videostill"]
        app.launch()
        let strategyBtn = app.buttons["lab-a8-toggle-strategy"]
        let inventoryBtn = app.buttons["lab-a8-toggle-inventory"]
        let multilineBtn = app.buttons["lab-a8-toggle-multiline"]
        let a8Telemetry = app.staticTexts["lab-a8-clearance-telemetry"]
        XCTAssertTrue(strategyBtn.waitForExistence(timeout: 10))
        XCTAssertTrue(inventoryBtn.exists && multilineBtn.exists && a8Telemetry.waitForExistence(timeout: 8))
        assertLabFocus(strategyBtn, in: app, context: "Phase12_1A1->A8_StrategyInitialFocus")

        let baseCollidingExp = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                let vals = self.parseLabNumericTelemetry(a8Telemetry.value as? String ?? "")
                return (vals["menuHudGap"] ?? 999) < 0 && vals["collides"] == 1
            },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [baseCollidingExp], timeout: 6), .completed, "Baseline A8 geometry must emit negative numeric menuHudGap & collides=1")
        let baseRaw = a8Telemetry.value as? String ?? ""
        let baseVals = parseLabNumericTelemetry(baseRaw)
        XCTAssertLessThan(baseVals["menuHudGap"] ?? 999, 0, "Expected numeric menuHudGap < 0 in baseline, got: \(baseRaw)")
        XCTAssertLessThan(baseVals["subHudGap"] ?? 999, 0, "Expected numeric subHudGap < 0 in baseline, got: \(baseRaw)")
        XCTAssertEqual(baseVals["collides"], 1, "Expected collides=1 in baseline, got: \(baseRaw)")
        settleArtwork(seconds: 0.35)
        recordLabEvidence(
            named: "Phase12_1A_A8_Placement_CurrentCollision",
            experiment: "A8",
            candidate: "Current Fixed Offsets (Collision)",
            backdrop: "videostill",
            focusedId: "lab-a8-toggle-strategy",
            stateSummary: baseRaw,
            in: app
        )

        // Toggle to Proposed Dynamic Clearance -> verify ALL pairwise clearances numerically!
        remote.press(.select)
        let proposedClearExp = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                let vals = self.parseLabNumericTelemetry(a8Telemetry.value as? String ?? "")
                return (vals["menuHudGap"] ?? -1) >= 12
                    && (vals["subHudGap"] ?? -1) >= 12
                    && vals["menuSubArea"] == 0
                    && vals["collides"] == 0
            },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [proposedClearExp], timeout: 6), .completed, "Proposed A8 geometry must achieve numeric collision-free clearance")
        let propRaw = a8Telemetry.value as? String ?? ""
        let propVals = parseLabNumericTelemetry(propRaw)
        XCTAssertGreaterThanOrEqual(propVals["menuHudGap"] ?? -1, 12)
        XCTAssertGreaterThanOrEqual(propVals["subHudGap"] ?? -1, 12)
        XCTAssertEqual(propVals["menuSubArea"] ?? -1, 0)
        XCTAssertGreaterThanOrEqual(propVals["menuTopSafe"] ?? -1, 16)
        XCTAssertEqual(propVals["collides"], 0)
        settleArtwork(seconds: 0.35)
        recordLabEvidence(
            named: "Phase12_1A_A8_Placement_ProposedClearance",
            experiment: "A8",
            candidate: "Proposed Dynamic Clearance (4 Tracks, Tight Height)",
            backdrop: "videostill",
            focusedId: "lab-a8-toggle-strategy",
            stateSummary: propRaw,
            in: app
        )

        // Toggle 18-Track Large Inventory + 2-Line Arabic AX1 Stress -> verify pairwise clearances STILL hold!
        moveLabFocus(toward: inventoryBtn, direction: .right, maxSteps: 2, in: app, context: "Phase12_1A1->A8_InventoryFocus")
        remote.press(.select)
        moveLabFocus(toward: multilineBtn, direction: .right, maxSteps: 2, in: app, context: "Phase12_1A1->A8_MultilineFocus")
        remote.press(.select)
        let stressClearExp = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                let vals = self.parseLabNumericTelemetry(a8Telemetry.value as? String ?? "")
                return (inventoryBtn.value as? String) == "18"
                    && (multilineBtn.value as? String) == "multiline"
                    && (vals["menuHudGap"] ?? -1) >= 12
                    && (vals["subHudGap"] ?? -1) >= 12
                    && vals["menuSubArea"] == 0
                    && vals["collides"] == 0
            },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [stressClearExp], timeout: 6), .completed, "18-track + 2-line Arabic AX1 stress must remain collision-free")
        let stressRaw = a8Telemetry.value as? String ?? ""
        settleArtwork(seconds: 0.35)
        recordLabEvidence(
            named: "Phase12_1A_A8_Placement_ProposedLargeInventory",
            experiment: "A8",
            candidate: "Proposed Dynamic Clearance (18 Tracks + 2-Line Arabic AX1)",
            backdrop: "videostill",
            focusedId: "lab-a8-toggle-multiline",
            stateSummary: stressRaw,
            in: app
        )
        app.terminate()

        // =========================================================================
        // 4. Experiment A9: Unclamped Dynamic Type (Large -> AX1) + Real System A11y Readout
        //    + Explicitly Labeled [Sim] Reduce Transparency & High Contrast
        // =========================================================================
        app.launchArguments = ["-screenshotTab", "nativecontrollab", "-labExperiment", "A9", "-labBackdrop", "dark"]
        app.launch()
        let largeBtn = app.buttons["lab-a9-size-large(default)"]
        let ax1Btn = app.buttons["lab-a9-size-ax1"]
        let reduceTransBtn = app.buttons["lab-a9-reduce-transparency"]
        let highContrastBtn = app.buttons["lab-a9-high-contrast"]
        let sysA11yStatus = app.staticTexts["lab-a9-system-a11y-status"]
        XCTAssertTrue(largeBtn.waitForExistence(timeout: 10))
        XCTAssertTrue(ax1Btn.exists && reduceTransBtn.exists && highContrastBtn.exists && sysA11yStatus.exists)
        XCTAssertTrue(sysA11yStatus.label.contains("System Env (Live):"), "A9 must expose live system accessibility environment readout")
        assertLabFocus(largeBtn, in: app, context: "Phase12_1A1->A9_LargeInitialFocus")
        settleArtwork(seconds: 0.45)
        recordLabEvidence(
            named: "Phase12_1A_A9_TypeA11y_Large",
            experiment: "A9",
            candidate: "Dynamic Type Large (Default)",
            backdrop: "dark",
            focusedId: "lab-a9-size-large(default)",
            stateSummary: sysA11yStatus.label,
            in: app
        )

        moveLabFocus(toward: ax1Btn, direction: .right, maxSteps: 5, in: app, context: "Phase12_1A1->A9_AX1Focus")
        remote.press(.select)
        let ax1Exp = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in sysA11yStatus.label.contains("Preview=accessibility1") },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [ax1Exp], timeout: 5), .completed, "Selecting AX1 must update preview Dynamic Type to accessibility1")
        settleArtwork(seconds: 0.45)
        recordLabEvidence(
            named: "Phase12_1A_A9_TypeA11y_AX1",
            experiment: "A9",
            candidate: "Dynamic Type AX1 (Zero Header Truncation)",
            backdrop: "dark",
            focusedId: "lab-a9-size-ax1",
            stateSummary: sysA11yStatus.label,
            in: app
        )

        moveLabFocus(toward: reduceTransBtn, direction: .right, maxSteps: 2, in: app, context: "Phase12_1A1->A9_ReduceTransFocus")
        remote.press(.select)
        XCTAssertEqual(reduceTransBtn.value as? String, "ON")
        moveLabFocus(toward: highContrastBtn, direction: .right, maxSteps: 2, in: app, context: "Phase12_1A1->A9_HighContrastFocus")
        remote.press(.select)
        XCTAssertEqual(highContrastBtn.value as? String, "ON")
        settleArtwork(seconds: 0.45)
        recordLabEvidence(
            named: "Phase12_1A_A9_TypeA11y_ReduceTransHighContrast",
            experiment: "A9",
            candidate: "AX1 + [Sim] Reduce Transparency + [Sim] High Contrast",
            backdrop: "dark",
            focusedId: "lab-a9-high-contrast",
            stateSummary: "\(sysA11yStatus.label) | SimRT=ON | SimHC=ON",
            in: app
        )
        app.terminate()

        let summary = "Phase12_1A A6-A9 Metrics — A7Mode1=[\(mode1Summary)] | A8Base=[\(baseRaw)] | A8Prop=[\(propRaw)] | A8Stress=[\(stressRaw)]"
        print(summary)
        XCTContext.runActivity(named: summary) { _ in }
    }
}
