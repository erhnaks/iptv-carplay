import XCTest

final class HarborUITests: XCTestCase {
    @MainActor
    func testNativeSampleThenVLCSampleReachPlaying() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
        for sample in ["nativeSample", "vlcSample"] {
            app.buttons["diagnostics"].tap()
            app.buttons[sample].tap()
            let state = app.staticTexts["playbackState"]
            XCTAssertTrue(state.waitForExistence(timeout: 10))
            let playing = NSPredicate(format: "label == %@", "Playing")
            expectation(for: playing, evaluatedWith: state)
            waitForExpectations(timeout: 45)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = sample
            shot.lifetime = .keepAlways
            add(shot)
            app.buttons["closePlayer"].tap()
        }
    }

    @MainActor
    func testM3UImportCategoriesAndPersistence() throws {
        // Real network import, using a disposable loopback server on the simulator host.
        let url = ProcessInfo.processInfo.environment["HARBOR_TEST_PLAYLIST_URL"] ?? "http://127.0.0.1:18761/playlist.m3u"
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
        if app.buttons["addPlaylist"].exists { app.buttons["addPlaylist"].tap() }
        else {
            app.buttons["Playlist options"].tap()
            app.buttons["Add playlist"].tap()
        }
        let input = app.textFields["playlistURL"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText(url)
        app.buttons["connectPlaylist"].tap()
        let row = app.buttons["channel-0"]
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        app.terminate()
        app.launch()
        XCTAssertTrue(row.waitForExistence(timeout: 30), "Connection must survive process restart")
        app.buttons["chooseCategory"].tap()
        app.buttons["category-m3u:sports"].tap()
        XCTAssertTrue(app.buttons["channel-2"].waitForExistence(timeout: 5))
        XCTAssertFalse(row.exists)
        app.buttons["chooseCategory"].tap()
        app.buttons["category-all"].tap()
        app.tabBars.buttons["Movies"].tap()
        XCTAssertTrue(app.staticTexts["M3U test movie"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Live TV"].tap()
        let libraryShot = XCTAttachment(screenshot: app.screenshot())
        libraryShot.name = "channelLibrary"
        libraryShot.lifetime = .keepAlways
        add(libraryShot)
        removeConnection(app)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["addPlaylist"].waitForExistence(timeout: 5), "Removal must survive process restart")
    }

    @MainActor
    func testXtreamLoginCategoriesAndPersistence() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
        if app.buttons["addPlaylist"].exists { app.buttons["addPlaylist"].tap() }
        else {
            app.buttons["Playlist options"].tap()
            app.buttons["Add playlist"].tap()
        }
        app.segmentedControls["sourceType"].buttons["Xtream"].tap()
        let server = app.textFields["playlistURL"]
        server.tap()
        // Pasted provider URL also exercises credential extraction without
        // triggering an unrelated system Passwords save prompt in automation.
        server.typeText("http://127.0.0.1:18761/panel/get.php?username=demo&password=demo&output=m3u8")
        app.buttons["connectPlaylist"].tap()
        XCTAssertTrue(app.staticTexts["Xtream news"].waitForExistence(timeout: 20))
        app.buttons["chooseCategory"].tap()
        app.buttons["category-provider:2"].tap()
        XCTAssertTrue(app.staticTexts["Xtream sports"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Xtream news"].exists)
        app.tabBars.buttons["Movies"].tap()
        XCTAssertTrue(app.staticTexts["Xtream movie"].waitForExistence(timeout: 20))
        app.tabBars.buttons["Series"].tap()
        XCTAssertTrue(app.staticTexts["Xtream series"].waitForExistence(timeout: 20))
        app.staticTexts["Xtream series"].tap()
        XCTAssertTrue(app.buttons["episode-0"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["S01E01 · Pilot"].exists)
        let episodesShot = XCTAttachment(screenshot: app.screenshot())
        episodesShot.name = "xtreamEpisodes"; episodesShot.lifetime = .keepAlways; add(episodesShot)
        app.terminate(); app.launch()
        XCTAssertTrue(app.staticTexts["Xtream news"].waitForExistence(timeout: 20), "Xtream credentials must survive process restart")
        let libraryShot = XCTAttachment(screenshot: app.screenshot())
        libraryShot.name = "xtreamLibrary"; libraryShot.lifetime = .keepAlways; add(libraryShot)
        removeConnection(app)
    }

    @MainActor
    func testDetectedXtreamChoiceAndOriginalM3U() {
        let app = cleanApp()
        capture(app, "welcome")
        openSetup(app, url: "http://127.0.0.1:18761/panel/get.php?username=demo&password=demo&output=m3u8")
        capture(app, "setup")
        app.buttons["connectPlaylist"].tap()
        let prompt = app.alerts["Use Xtream instead?"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        capture(app, "xtreamChoice")
        prompt.buttons["Cancel"].tap()
        XCTAssertTrue(app.textFields["playlistURL"].exists)
        XCTAssertFalse(app.staticTexts["Xtream news"].exists)
        app.buttons["connectPlaylist"].tap()
        prompt.buttons["Keep M3U"].firstMatch.tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Harbor test channel"].exists)
        removeConnection(app)
    }

    @MainActor
    func testDetectedXtreamAndFailureFallback() {
        let app = cleanApp()
        openSetup(app, url: "http://127.0.0.1:18761/panel/get.php?username=demo&password=demo&output=m3u8")
        app.buttons["connectPlaylist"].tap()
        app.alerts.buttons["Use Xtream"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Xtream news"].waitForExistence(timeout: 20))
        capture(app, "detectedXtreamLibrary")
        app.tabBars.buttons["Connection"].tap()
        app.buttons["Change connection"].tap()
        let input = app.textFields["playlistURL"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("http://127.0.0.1:18761/panel/get.php?username=denied&password=demo")
        app.buttons["connectPlaylist"].tap()
        app.alerts.buttons["Use Xtream"].firstMatch.tap()
        let fallback = app.buttons["fallbackM3U"]
        XCTAssertTrue(fallback.waitForExistence(timeout: 20))
        capture(app, "xtreamFallback")
        fallback.tap()
        XCTAssertTrue(app.staticTexts["Harbor test channel"].waitForExistence(timeout: 20))
        removeConnection(app)
    }

    @MainActor
    func testLargeLibraryCategoryAndSearch() {
        let app = cleanApp()
        openSetup(app, url: "http://127.0.0.1:18761/large.m3u")
        app.buttons["connectPlaylist"].tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 45))
        app.buttons["chooseCategory"].tap()
        let categorySearch = app.searchFields.firstMatch
        categorySearch.tap()
        categorySearch.typeText("Group 99")
        app.buttons["category-m3u:group 99"].tap()
        XCTAssertTrue(app.buttons["channel-99"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["channel-0"].exists)
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("Large channel 19999")
        XCTAssertTrue(app.buttons["channel-19999"].waitForExistence(timeout: 5), "Search must reach beyond the first display batch")
        capture(app, "largeCategorySearch")
        removeConnection(app)
    }

    @MainActor
    func testEnglishFallbackScreens() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]
        app.launch()
        if app.tabBars.buttons["Connection"].exists { removeConnection(app) }
        XCTAssertTrue(app.staticTexts["Your TV.\nA calmer place."].waitForExistence(timeout: 5))
        capture(app, "englishFallbackWelcome")
        app.buttons["addPlaylist"].tap()
        XCTAssertTrue(app.textFields["playlistURL"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Make yourself at home."].exists)
        capture(app, "englishFallbackSetup")
        app.buttons["Cancel"].firstMatch.tap()
    }

    // Opt-in only. Source is supplied through a private file outside the checkout.
    // Normal validation never accesses a real provider.
    @MainActor
    func testAuthorizedSourceBothImportChoices() throws {
        guard let path = ProcessInfo.processInfo.environment["HARBOR_AUTHORIZED_SOURCE_FILE"] else {
            throw XCTSkip("No explicitly authorized provider source supplied")
        }
        let source = try String(contentsOfFile: path, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let app = cleanApp()
        for choice in ["Keep M3U", "Use Xtream"] {
            openSetup(app, url: source)
            app.buttons["connectPlaylist"].tap()
            let prompt = app.alerts["Use Xtream instead?"]
            XCTAssertTrue(prompt.waitForExistence(timeout: 5))
            prompt.buttons[choice].firstMatch.tap()
            let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "channel-")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 180), "Authorized provider library should load")
            app.buttons["chooseCategory"].tap()
            XCTAssertTrue(app.buttons["category-all"].waitForExistence(timeout: 5))
            app.buttons["Done"].firstMatch.tap()
            app.tabBars.buttons["Connection"].tap()
            let expected = choice == "Keep M3U" ? "M3U playlist · stored on this iPhone" : "Xtream account · stored on this iPhone"
            XCTAssertTrue(app.staticTexts[expected].waitForExistence(timeout: 5))
            removeConnection(app)
        }
    }

    @MainActor
    private func cleanApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
        if app.tabBars.buttons["Connection"].exists { removeConnection(app) }
        return app
    }

    @MainActor
    private func openSetup(_ app: XCUIApplication, url: String) {
        app.buttons["addPlaylist"].tap()
        let input = app.textFields["playlistURL"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap(); input.typeText(url)
    }

    @MainActor
    private func removeConnection(_ app: XCUIApplication) {
        // Native search hides the tab bar while editing; leave it before navigating.
        for title in ["Close", "Cancel"] {
            let exitSearch = app.navigationBars.buttons[title].firstMatch
            if exitSearch.exists && exitSearch.isHittable { exitSearch.tap(); break }
        }
        app.tabBars.buttons["Connection"].tap()
        let remove = app.buttons["Remove playlist"].firstMatch
        for _ in 0..<5 {
            if remove.exists && remove.isHittable { break }
            app.swipeUp()
        }
        remove.tap()
        app.buttons["Remove playlist"].firstMatch.tap()
        XCTAssertTrue(app.buttons["addPlaylist"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

}
