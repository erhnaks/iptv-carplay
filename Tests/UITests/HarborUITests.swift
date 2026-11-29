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
        app.segmentedControls["libraryKind"].buttons["Movies"].tap()
        XCTAssertTrue(app.staticTexts["M3U test movie"].waitForExistence(timeout: 5))
        app.segmentedControls["libraryKind"].buttons["Live TV"].tap()
        let libraryShot = XCTAttachment(screenshot: app.screenshot())
        libraryShot.name = "channelLibrary"
        libraryShot.lifetime = .keepAlways
        add(libraryShot)
        app.buttons["Playlist options"].tap()
        app.buttons["Remove playlist"].tap()
        app.buttons["Remove playlist"].tap()
        XCTAssertTrue(app.buttons["addPlaylist"].waitForExistence(timeout: 5))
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
        app.segmentedControls["libraryKind"].buttons["Movies"].tap()
        XCTAssertTrue(app.staticTexts["Xtream movie"].waitForExistence(timeout: 20))
        app.segmentedControls["libraryKind"].buttons["Series"].tap()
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
        app.buttons["Playlist options"].tap()
        app.buttons["Remove playlist"].tap()
        app.buttons["Remove playlist"].tap()
        XCTAssertTrue(app.buttons["addPlaylist"].waitForExistence(timeout: 5))
    }

}
