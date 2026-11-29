import XCTest
import UIKit

final class HarborUITests: XCTestCase {
    @MainActor
    func testNativeSampleThenVLCSampleReachPlaying() {
        let app = XCUIApplication()
        app.launchEnvironment["HARBOR_SUBSCRIPTIONS_TEST_STATE"] = "active"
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
        app.launchEnvironment["HARBOR_SUBSCRIPTIONS_TEST_STATE"] = "active"
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
        openSetup(app, url: url)
        app.buttons["connectPlaylist"].tap()
        finishImport(app)
        let row = app.buttons["channel-0"]
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        app.terminate()
        app.launch()
        XCTAssertTrue(row.waitForExistence(timeout: 30), "Connection must survive process restart")
        app.buttons["chooseCategory"].tap()
        app.buttons["category-m3u:Sports"].tap()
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
        XCTAssertTrue(app.textFields["playlistName"].waitForExistence(timeout: 5), "Removal must return directly to the form")
    }

    @MainActor
    func testXtreamLoginCategoriesAndPersistence() {
        continueAfterFailure = false
        let app = cleanApp()
        beginSetup(app)
        app.segmentedControls["sourceType"].buttons["Xtream"].tap()
        let server = app.textFields["playlistURL"]
        server.tap()
        server.typeText("http://127.0.0.1:18761/panel\n")
        let username = app.textFields["xtreamUsername"]
        username.tap(); username.typeText("demo\n")
        let password = app.secureTextFields["xtreamPassword"]
        password.tap(); password.typeText("demo\n")
        app.buttons["Show password"].tap()
        XCTAssertEqual(app.textFields["xtreamPassword"].value as? String, "demo")
        app.buttons["Hide password"].tap()
        app.buttons["connectPlaylist"].tap()
        // iOS may offer to save a manually entered password after the form closes.
        let savePrompt = app.buttons["Not Now"]
        if savePrompt.waitForExistence(timeout: 5) { savePrompt.tap() }
        finishImport(app)
        if savePrompt.waitForExistence(timeout: 3) { savePrompt.tap() }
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
        XCTAssertTrue(app.staticTexts["Pilot"].exists)
        XCTAssertLessThan(app.buttons["episode-0"].frame.minY, app.buttons["episode-1"].frame.minY)
        XCTAssertTrue(app.buttons["episode-0"].label.contains("Second season"))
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
        capture(app, "initialConnectionForm")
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
        finishImport(app)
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
        finishImport(app)
        XCTAssertTrue(app.staticTexts["Xtream news"].waitForExistence(timeout: 20))
        capture(app, "detectedXtreamLibrary")
        app.tabBars.buttons["Settings"].tap()
        app.buttons["settingsAddPlaylist"].tap()
        app.segmentedControls["sourceType"].buttons["M3U"].tap()
        fillPlaylistName(app)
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
        finishImport(app)
        XCTAssertTrue(app.staticTexts["Harbor test channel"].waitForExistence(timeout: 20))
        removeConnection(app)
    }

    @MainActor
    func testLargeLibraryCategoryAndSearch() {
        let app = cleanApp()
        openSetup(app, url: "http://127.0.0.1:18761/large.m3u")
        app.buttons["connectPlaylist"].tap()
        finishImport(app)
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 45))
        app.buttons["chooseCategory"].tap()
        let categorySearch = app.searchFields.firstMatch
        categorySearch.tap()
        categorySearch.typeText("Group 99")
        app.buttons["category-m3u:Group%2099"].tap()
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
    func testLocalizedConnectionForms() {
        for (language, locale, placeholder) in [
            ("fr", "fr_FR", "ex. Mon salon"),
            ("ar", "ar_SA", "مثال: غرفة معيشتي")
        ] {
            let app = XCUIApplication()
        app.launchEnvironment["HARBOR_SUBSCRIPTIONS_TEST_STATE"] = "active"
            app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", locale]
            app.launch()
            XCTAssertTrue(app.textFields["playlistName"].waitForExistence(timeout: 10))
            XCTAssertEqual(app.textFields["playlistName"].placeholderValue, placeholder)
            XCTAssertTrue(app.textFields["xtreamUsername"].exists)
            XCTAssertTrue(app.buttons["connectPlaylist"].isHittable)
            XCTAssertFalse(app.buttons["pastePlaylist"].exists)
            capture(app, "\(language)XtreamForm")
            app.segmentedControls["sourceType"].buttons["M3U"].tap()
            XCTAssertFalse(app.textFields["xtreamUsername"].exists)
            capture(app, "\(language)M3UForm")
            app.terminate()
        }
    }

    @MainActor
    func testImportProgressCancelRetryAndRestart() {
        let app = cleanApp()
        openSetup(app, url: "http://127.0.0.1:18761/slow.m3u")
        app.buttons["connectPlaylist"].tap()
        XCTAssertTrue(app.buttons["cancelImport"].waitForExistence(timeout: 10))
        capture(app, "importProgress")
        app.buttons["cancelImport"].tap()
        XCTAssertTrue(app.textFields["playlistURL"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["playlistName"].value as? String, "My test playlist")
        app.buttons["connectPlaylist"].tap()
        finishImport(app)
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["chooseCategory"].waitForExistence(timeout: 20))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["My test playlist"].exists)
        removeConnection(app)
    }

    @MainActor
    func testFreshInstallShowsFormAndKeepsSavedConnection() {
        let app = cleanApp()
        openSetup(app, url: "http://127.0.0.1:18761/playlist.m3u")
        app.buttons["connectPlaylist"].tap()
        finishImport(app)
        app.terminate()
        // Fresh installation preferences may coexist with a surviving Keychain entry.
        app.launchArguments += ["-playlistSetup.completed", "NO"]
        app.launch()
        XCTAssertTrue(app.textFields["playlistName"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.segmentedControls["sourceType"].exists)
        XCTAssertTrue(app.textFields["xtreamUsername"].exists)
        XCTAssertEqual(app.buttons["connectPlaylist"].label, "Add playlist")
        XCTAssertFalse(app.buttons["Get started"].exists)
        XCTAssertFalse(app.buttons["pastePlaylist"].exists)
        capture(app, "directXtreamForm")
        app.segmentedControls["sourceType"].buttons["M3U"].tap()
        capture(app, "directM3UForm")
        app.terminate()
        app.launchArguments.removeLast(2)
        app.launch()
        XCTAssertTrue(app.buttons["chooseCategory"].waitForExistence(timeout: 20))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["My test playlist"].exists)
        removeConnection(app)
    }

    @MainActor
    func testSettingsManagementAndAppearancePersistence() {
        let app = cleanApp()
        openSetup(app, url: "http://127.0.0.1:18761/playlist.m3u")
        app.buttons["connectPlaylist"].tap()
        finishImport(app)
        XCTAssertFalse(app.buttons["Playlist options"].exists)
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(app.buttons["chooseCategory"].isHittable)
            capture(app, "iPadLandscapeLibrary")
            XCUIDevice.shared.orientation = .portrait
        }
        app.tabBars.buttons["Settings"].tap()
        let refresh = app.buttons["refreshPlaylist"]
        XCTAssertTrue(refresh.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settingsAddPlaylist"].exists)
        capture(app, "settingsPlaylistManagement")
        refresh.tap()
        let refreshed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: refresh)
        XCTAssertEqual(XCTWaiter.wait(for: [refreshed], timeout: 20), .completed)

        let appearance = app.buttons["appearanceSetting"]
        for _ in 0..<5 {
            if appearance.exists && appearance.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(app.buttons["appLanguageSetting"].exists)
        appearance.tap()
        app.buttons["Dark"].tap()
        if app.navigationBars.buttons["Settings"].exists { app.navigationBars.buttons["Settings"].tap() }
        XCTAssertTrue(appearance.label.contains("Dark") || (appearance.value as? String) == "Dark")
        capture(app, "settingsDarkAppearance")
        app.terminate(); app.launch()
        app.tabBars.buttons["Settings"].tap()
        for _ in 0..<5 {
            if appearance.exists && appearance.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(appearance.label.contains("Dark") || (appearance.value as? String) == "Dark")
        appearance.tap()
        app.buttons["Light"].tap()
        if app.navigationBars.buttons["Settings"].exists { app.navigationBars.buttons["Settings"].tap() }
        XCTAssertTrue(appearance.label.contains("Light") || (appearance.value as? String) == "Light")
        capture(app, "settingsLightAppearance")
        appearance.tap()
        app.buttons["System"].tap()
        if app.navigationBars.buttons["Settings"].exists { app.navigationBars.buttons["Settings"].tap() }
        for _ in 0..<5 {
            if app.buttons["settingsAddPlaylist"].isHittable { break }
            app.swipeDown()
        }
        app.buttons["settingsAddPlaylist"].tap()
        XCTAssertTrue(app.textFields["playlistName"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].firstMatch.tap()
        removeConnection(app)
    }

    @MainActor
    func testIncompleteEmptyAndCategoryFailureRefreshKeepExistingLibrary() {
        continueAfterFailure = false
        let app = cleanApp()
        openSetup(app, url: "http://127.0.0.1:18761/integrity-refresh/get.php?username=demo&password=demo")
        app.buttons["connectPlaylist"].tap()
        let prompt = app.alerts["Use Xtream instead?"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        prompt.buttons["Use Xtream"].firstMatch.tap()
        finishImport(app)
        for _ in 0..<3 {
            XCTAssertTrue(app.staticTexts["Xtream news"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.staticTexts["Xtream sports"].exists)
            app.tabBars.buttons["Settings"].tap()
            app.buttons["refreshPlaylist"].tap()
            let error = app.alerts["Couldn't continue"]
            XCTAssertTrue(error.waitForExistence(timeout: 20))
            error.buttons["OK"].tap()
            app.tabBars.buttons["Live TV"].tap()
        }
        XCTAssertTrue(app.staticTexts["Xtream news"].exists)
        XCTAssertTrue(app.staticTexts["Xtream sports"].exists)
        app.buttons["chooseCategory"].tap()
        XCTAssertTrue(app.buttons["category-provider:2"].exists)
        XCTAssertTrue(app.buttons["category-provider:1"].exists)
        app.buttons["Done"].tap()
        removeConnection(app)
    }

    @MainActor
    func testAuthenticatedVODOnlyAccountCanImportAndBrowseMovies() {
        continueAfterFailure = false
        let app = cleanApp()
        openSetup(app, url: "http://127.0.0.1:18761/vod-only/get.php?username=demo&password=demo")
        app.buttons["connectPlaylist"].tap()
        let prompt = app.alerts["Use Xtream instead?"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        prompt.buttons["Use Xtream"].firstMatch.tap()
        finishImport(app)
        app.tabBars.buttons["Movies"].tap()
        XCTAssertTrue(app.staticTexts["Xtream movie"].waitForExistence(timeout: 20))
        removeConnection(app)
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
            finishImport(app)
            let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "channel-")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 180), "Authorized provider library should load")
            app.buttons["chooseCategory"].tap()
            XCTAssertTrue(app.buttons["category-all"].waitForExistence(timeout: 5))
            app.buttons["Done"].firstMatch.tap()
            app.tabBars.buttons["Settings"].tap()
            let expected = choice == "Keep M3U" ? "M3U playlist · stored on this iPhone" : "Xtream account · stored on this iPhone"
            XCTAssertTrue(app.staticTexts[expected].waitForExistence(timeout: 5))
            removeConnection(app)
        }
    }

    @MainActor
    private func cleanApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["HARBOR_SUBSCRIPTIONS_TEST_STATE"] = "active"
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
        if app.tabBars.buttons["Settings"].exists { removeConnection(app) }
        return app
    }

    @MainActor
    private func beginSetup(_ app: XCUIApplication) {
        if !app.textFields["playlistName"].exists {
            app.tabBars.buttons["Settings"].tap()
            app.buttons["settingsAddPlaylist"].tap()
        }
        XCTAssertTrue(app.segmentedControls["sourceType"].waitForExistence(timeout: 5))
        app.segmentedControls["sourceType"].buttons["M3U"].tap()
        fillPlaylistName(app)
    }

    @MainActor
    private func fillPlaylistName(_ app: XCUIApplication) {
        let name = app.textFields["playlistName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("My test playlist\n")
    }

    @MainActor
    private func openSetup(_ app: XCUIApplication, url: String) {
        beginSetup(app)
        let input = app.textFields["playlistURL"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap(); input.typeText(url)
        XCTAssertEqual(input.value as? String, url)
    }

    @MainActor
    private func finishImport(_ app: XCUIApplication) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            app.buttons["chooseCategory"].exists && !app.buttons["connectPlaylist"].exists && !app.buttons["cancelImport"].exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 45), .completed)
    }

    @MainActor
    private func removeConnection(_ app: XCUIApplication) {
        // Native search hides the tab bar while editing; leave it before navigating.
        for title in ["Close", "Cancel"] {
            let exitSearch = app.navigationBars.buttons[title].firstMatch
            if exitSearch.exists && exitSearch.isHittable { exitSearch.tap(); break }
        }
        app.tabBars.buttons["Settings"].tap()
        let remove = app.buttons["Remove playlist"].firstMatch
        for _ in 0..<5 {
            if remove.exists && remove.isHittable { break }
            app.swipeUp()
        }
        remove.tap()
        app.buttons["Remove playlist"].firstMatch.tap()
        XCTAssertTrue(app.textFields["playlistName"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

}
