import XCTest
import UIKit

final class HarborUITests: XCTestCase {
    @MainActor
    func testFavouritesMenusOrderingAndRestart() {
        continueAfterFailure=false
        let app=watchFixture()
        tab("Movies",in:app).tap()
        for id in [0,1] {
            let poster=app.buttons["channel-\(id)"]
            XCTAssertTrue(poster.waitForExistence(timeout:15)); poster.press(forDuration:1)
            let add=app.buttons["Add favourite"]
            XCTAssertTrue(add.waitForExistence(timeout:5)); add.tap()
        }
        app.buttons["openFavourites"].tap()
        let first=app.descendants(matching:.any)["favourite-0"].firstMatch
        let second=app.descendants(matching:.any)["favourite-1"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout:10)); XCTAssertTrue(second.exists)
        XCTAssertLessThan(first.frame.minY,second.frame.minY)
        app.buttons["Edit"].tap()
        let handles=app.buttons.matching(NSPredicate(format:"label BEGINSWITH 'Reorder'"))
        XCTAssertEqual(handles.count,2,app.debugDescription)
        handles.element(boundBy:0).press(forDuration:0.5,thenDragTo:handles.element(boundBy:1))
        let reordered=XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in first.frame.minY > second.frame.minY },object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[reordered],timeout:8),.completed,app.debugDescription)
        app.buttons["Done"].tap(); capture(app,"favouritesManualOrder")
        app.terminate(); app.launch(); tab("Movies",in:app).tap()
        XCTAssertTrue(app.buttons["openFavourites"].waitForExistence(timeout:15)); app.buttons["openFavourites"].tap()
        XCTAssertTrue(first.waitForExistence(timeout:10)); XCTAssertGreaterThan(first.frame.minY,second.frame.minY)
        app.buttons["favouriteActions-1"].tap(); app.buttons["Remove favourite"].tap()
        let removed=XCTNSPredicateExpectation(predicate:NSPredicate { _,_ in !second.exists },object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[removed],timeout:8),.completed)
        removeConnection(app)
    }

    @MainActor
    func testHistoryActionsResetAndAccountClear() {
        continueAfterFailure=false
        let app=watchFixture()
        tab("Movies",in:app).tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout:15)); app.buttons["channel-0"].tap()
        app.buttons["detailContentActions"].tap(); app.buttons["Add favourite"].tap()
        app.buttons["detailPlay"].tap(); watchSeekAndClose(app,fraction:0.45)
        app.buttons["detailContentActions"].tap()
        XCTAssertTrue(app.buttons["Remove watch history"].waitForExistence(timeout:5)); app.buttons["Remove watch history"].tap()
        app.buttons["detailPlay"].tap(); waitForWatchClock(app,minimum:0,maximum:8)
        watchSeekAndClose(app,fraction:0.45)
        app.buttons["detailContentActions"].tap(); app.buttons["Play from beginning"].tap()
        waitForWatchClock(app,minimum:0,maximum:8)
        watchSeekAndClose(app,fraction:0.45)
        app.navigationBars.buttons["Movies"].firstMatch.tap()
        tab("Settings",in:app).tap()
        let clear=app.buttons["clearWatchHistory"]
        for _ in 0..<6 where !clear.isHittable { app.swipeUp() }
        XCTAssertTrue(clear.isHittable); clear.tap()
        let confirm=app.alerts.buttons["confirmClearWatchHistory"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout:5)); confirm.tap()
        app.terminate(); app.launch(); tab("Movies",in:app).tap()
        XCTAssertTrue(app.buttons["openFavourites"].waitForExistence(timeout:15)); app.buttons["openFavourites"].tap()
        XCTAssertTrue(app.descendants(matching:.any)["favourite-0"].firstMatch.waitForExistence(timeout:10))
        app.buttons["favourite-0"].firstMatch.tap(); app.buttons["detailPlay"].tap()
        waitForWatchClock(app,minimum:0,maximum:8); app.buttons["closePlayer"].tap()
        capture(app,"historyClearKeepsFavourite")
        removeConnection(app)
    }

    @MainActor
    func testLiveAndSeriesFavouriteScopes() {
        continueAfterFailure=false
        let app=watchFixture()
        let actions=app.buttons["Content actions"].firstMatch
        XCTAssertTrue(actions.waitForExistence(timeout:10)); actions.tap(); app.buttons["Add favourite"].tap()
        app.buttons["openFavourites"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label == %@","Live fixture")).firstMatch.waitForExistence(timeout:10))
        tab("Series",in:app).tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout:15)); app.buttons["channel-0"].tap()
        XCTAssertTrue(app.buttons["detailContentActions"].waitForExistence(timeout:10))
        app.buttons["detailContentActions"].tap(); app.buttons["Add favourite"].tap()
        app.navigationBars.buttons["Series"].firstMatch.tap()
        app.buttons["openFavourites"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label == %@","Watch series")).firstMatch.waitForExistence(timeout:10))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format:"label == %@","Live fixture")).firstMatch.exists)
        capture(app,"seriesFavouritesScope")
        removeConnection(app)
    }

    @MainActor
    func testMovieWatchProgressResumeRestartAndCompletion() {
        continueAfterFailure = false
        let app = watchFixture()
        tab("Movies", in: app).tap()
        let movie = app.buttons["channel-0"]
        XCTAssertTrue(movie.waitForExistence(timeout: 15)); movie.tap()
        app.buttons["detailPlay"].tap()
        watchSeekAndClose(app, fraction: 0.45)
        capture(app, "movieProgressDetail")
        app.navigationBars.buttons["Movies"].firstMatch.tap()
        capture(app, "movieProgressShelf")
        app.terminate(); app.launch()
        tab("Movies", in: app).tap()
        XCTAssertTrue(movie.waitForExistence(timeout: 15)); movie.tap()
        app.buttons["detailPlay"].tap()
        waitForWatchClock(app, minimum: 11, maximum: 23)
        watchSeekAndClose(app, fraction: 0.97)
        let watched = app.images.matching(NSPredicate(format: "label == %@", "Watched")).firstMatch
        XCTAssertTrue(watched.waitForExistence(timeout: 10), app.debugDescription)
        capture(app, "movieWatchedDetail")
        // A different movie stays independent despite using the same finite video fixture.
        app.navigationBars.buttons["Movies"].firstMatch.tap()
        app.buttons["channel-1"].tap(); app.buttons["detailPlay"].tap()
        waitForWatchClock(app, minimum: 0, maximum: 8)
        app.buttons["closePlayer"].tap()
        removeConnection(app)
    }

    @MainActor
    func testEpisodeWatchProgressAndSeriesResumeBeyondFirstPage() {
        continueAfterFailure = false
        let app = watchFixture()
        tab("Series", in: app).tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 15)); app.buttons["channel-0"].tap()
        let scroll = app.scrollViews.firstMatch
        let more = app.buttons["episodeLoadMore"]
        for _ in 0..<35 where !more.isHittable { scroll.swipeUp(velocity: .fast) }
        XCTAssertTrue(more.isHittable); more.tap()
        let episode = app.buttons["episode-100"]
        for _ in 0..<8 where !episode.isHittable { scroll.swipeUp() }
        XCTAssertTrue(episode.isHittable); episode.tap()
        watchSeekAndClose(app, fraction: 0.45)
        capture(app, "episodeProgressThumbnail")
        app.terminate(); app.launch()
        tab("Series", in: app).tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 15)); app.buttons["channel-0"].tap()
        XCTAssertTrue(app.staticTexts["Watch episode 101"].waitForExistence(timeout: 15), "Header resumes saved episode outside first page")
        app.buttons["detailPlay"].tap()
        waitForWatchClock(app, minimum: 11, maximum: 23)
        watchSeekAndClose(app, fraction: 0.97)
        capture(app, "seriesLatestEpisodeWatched")
        // Return to first page: unrelated episode must still begin at zero.
        let first = app.buttons["episode-0"]
        for _ in 0..<5 where !first.isHittable { app.swipeUp() }
        XCTAssertTrue(first.isHittable); first.tap()
        waitForWatchClock(app, minimum: 0, maximum: 8)
        watchSeekAndClose(app, fraction: 0.97)
        let watched = app.images.matching(NSPredicate(format: "label == %@", "Watched")).firstMatch
        XCTAssertTrue(watched.waitForExistence(timeout: 10), app.debugDescription)
        capture(app, "individualEpisodeWatched")
        removeConnection(app)
    }

    @MainActor
    func testWatchProgressAppearanceRotationAndLargeText() {
        continueAfterFailure = false
        let app = watchFixture()
        tab("Movies", in: app).tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 15)); app.buttons["channel-0"].tap()
        app.buttons["detailPlay"].tap(); watchSeekAndClose(app, fraction: 0.45)
        app.navigationBars.buttons["Movies"].firstMatch.tap()
        for appearance in ["Light", "Dark"] {
            tab("Settings", in: app).tap()
            let setting = app.buttons["appearanceSetting"]
            for _ in 0..<5 where !setting.isHittable { app.swipeUp() }
            setting.tap(); app.buttons[appearance].tap()
            if app.navigationBars.buttons["Settings"].exists { app.navigationBars.buttons["Settings"].firstMatch.tap() }
            tab("Movies", in: app).tap()
            XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 10))
            capture(app, "progressShelf" + appearance)
            XCUIDevice.shared.orientation = .landscapeLeft
            capture(app, "progressLandscape" + appearance)
            XCUIDevice.shared.orientation = .portrait
        }
        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch(); tab("Movies", in: app).tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 15))
        capture(app, "progressLargeTextShelf")
        app.buttons["channel-0"].tap()
        let play = app.buttons["detailPlay"]
        for _ in 0..<6 where !play.isHittable { app.swipeUp() }
        XCTAssertTrue(play.isHittable)
        capture(app, "progressLargeTextDetail")
        removeConnection(app)
    }

    @MainActor
    func testPausedSeekToBeginningReplacesSavedResume() {
        continueAfterFailure = false
        let app = watchFixture()
        tab("Movies", in: app).tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 15)); app.buttons["channel-0"].tap()
        app.buttons["detailPlay"].tap(); watchSeekAndClose(app, fraction: 0.45)
        app.buttons["detailPlay"].tap(); waitForWatchClock(app, minimum: 11, maximum: 23)
        watchSeekAndClose(app, fraction: 0)
        app.terminate(); app.launch(); tab("Movies", in: app).tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 15)); app.buttons["channel-0"].tap()
        app.buttons["detailPlay"].tap(); waitForWatchClock(app, minimum: 0, maximum: 8)
        app.buttons["closePlayer"].tap()
        removeConnection(app)
    }

    @MainActor
    private func watchFixture() -> XCUIApplication {
        let app = cleanApp()
        openSetup(app, url: "http://127.0.0.1:18770/watch/\(UUID().uuidString)/get.php?username=demo&password=demo")
        app.buttons["connectPlaylist"].tap()
        let prompt = app.alerts["Use Xtream instead?"].firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 5)); prompt.buttons["Use Xtream"].firstMatch.tap()
        finishImport(app)
        return app
    }

    @MainActor
    private func waitForWatchClock(_ app: XCUIApplication, minimum: Int, maximum: Int) {
        let elapsed = app.staticTexts["playbackElapsed"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            if !elapsed.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.30)).tap(); return false }
            let seconds = elapsed.label.split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 }
            return app.staticTexts["playbackState"].label == "Playing" && seconds >= minimum && seconds <= maximum
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed, app.debugDescription)
    }

    @MainActor
    private func watchSeekAndClose(_ app: XCUIApplication, fraction: CGFloat) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let slider = app.sliders["playbackPosition"]
            guard slider.exists, slider.isEnabled, slider.isHittable else { return false }
            let frame = slider.frame
            return frame.minY >= app.frame.minY && frame.maxY <= app.frame.maxY &&
                app.staticTexts["playbackState"].label == "Playing"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        // Seek while playing, as a user can. A separate Pause lookup can race the auto-hide timer.
        app.sliders["playbackPosition"].adjust(toNormalizedSliderPosition: fraction)
        app.buttons["closePlayer"].tap()
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !app.buttons["closePlayer"].exists }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 5), .completed)
    }

    @MainActor
    func testFiniteVideoSeekingKeepsTransportAndClock() {
        continueAfterFailure = false
        let app = cleanApp()
        openSetup(app, url: "http://127.0.0.1:18770/seek/playlist.m3u")
        app.buttons["connectPlaylist"].tap()
        finishImport(app)
        app.buttons["channel-0"].tap()
        let state = app.staticTexts["playbackState"]
        let slider = app.sliders["playbackPosition"]
        let elapsed = app.staticTexts["playbackElapsed"]
        func waitState(_ text: String) {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in state.exists && state.label == text }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        }
        func seconds() -> Int {
            guard elapsed.exists else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.30)).tap()
                return -1
            }
            let values = elapsed.label.split(separator: ":").compactMap { Int($0) }
            return values.reduce(0) { $0 * 60 + $1 }
        }
        waitState("Playing")
        let rendered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            slider.exists && slider.isEnabled && slider.isHittable && slider.frame.maxY <= app.frame.maxY
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [rendered], timeout: 10), .completed)
        // Real touch drag, rather than only the accessibility setter.
        let start = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
        let middle = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: middle)
        waitState("Playing")
        let advancing = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let position = seconds()
            return position >= 17 && position < 25 && state.label == "Playing"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [advancing], timeout: 8), .completed)
        if !app.buttons["Pause"].exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.30)).tap()
        }
        app.buttons["Pause"].tap()
        waitState("Paused")
        slider.adjust(toNormalizedSliderPosition: 0.25)
        let pausedSeek = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in seconds() >= 6 && seconds() <= 9 && state.label == "Paused" }, object: nil)
        let pausedResult = XCTWaiter.wait(for: [pausedSeek], timeout: 8)
        capture(app, "pausedSeekObservation")
        XCTAssertEqual(pausedResult, .completed, "After paused seek: elapsed=\(elapsed.label), state=\(state.label), slider=\(slider.value ?? "nil")")
        app.buttons["Play"].tap()
        waitState("Playing")
        let resumedClock = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in seconds() >= 9 && seconds() < 15 && state.label == "Playing" }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [resumedClock], timeout: 6), .completed)
        app.buttons["Forward 10 seconds"].tap()
        waitState("Playing")
        app.buttons["Back 10 seconds"].tap()
        waitState("Playing")
        capture(app, "finiteVideoSeekControls")
        app.buttons["closePlayer"].tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testEPGMatchingIndependentRefreshAndOfflineRestart() async throws {
        continueAfterFailure = false
        let app = cleanApp()
        let caseID = UUID().uuidString
        let base = "http://127.0.0.1:18769/epg/\(caseID)"
        func counts(_ fail: Bool = false) async throws -> [String: Any] {
            let (data, _) = try await URLSession.shared.data(from: URL(string: base + "/control" + (fail ? "?fail=1" : ""))!)
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        func reveal(_ identifier: String, up: Bool = true) {
            for _ in 0..<6 where !app.buttons[identifier].isHittable {
                if up { app.swipeUp() } else { app.swipeDown() }
            }
            XCTAssertTrue(app.buttons[identifier].isHittable)
        }
        openSetup(app, url: base + "/playlist.m3u")
        app.buttons["connectPlaylist"].tap()
        finishImport(app)
        XCTAssertTrue(app.staticTexts["Current EPG fixture"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Next: Next EPG fixture"].firstMatch.exists)
        let initial = try await counts()
        tab("Settings", in: app).tap()
        reveal("refreshEPG")
        app.buttons["refreshEPG"].tap()
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in app.buttons["refreshEPG"].isEnabled }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        let epgOnly = try await counts()
        XCTAssertEqual(epgOnly["guide"] as? Int, (initial["guide"] as? Int ?? 0) + 1)
        XCTAssertEqual(epgOnly["playlist"] as? Int, initial["playlist"] as? Int)
        reveal("refreshPlaylist", up: false)
        app.buttons["refreshPlaylist"].tap()
        let playlistReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in app.buttons["refreshPlaylist"].isEnabled }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [playlistReady], timeout: 15), .completed)
        let playlistOnly = try await counts()
        XCTAssertEqual(playlistOnly["playlist"] as? Int, (initial["playlist"] as? Int ?? 0) + 1)
        XCTAssertEqual(playlistOnly["guide"] as? Int, epgOnly["guide"] as? Int)
        _ = try await counts(true)
        reveal("refreshEPG")
        app.buttons["refreshEPG"].tap()
        XCTAssertTrue(app.staticTexts["EPG couldn't be refreshed. Your saved guide is still available."].waitForExistence(timeout: 15))
        let failed = try await counts()
        tab("Live TV", in: app).tap()
        XCTAssertTrue(app.staticTexts["Current EPG fixture"].firstMatch.waitForExistence(timeout: 10))
        capture(app, "EPGNowNext")
        app.terminate(); app.launch()
        XCTAssertTrue(app.staticTexts["Current EPG fixture"].firstMatch.waitForExistence(timeout: 10))
        let restarted = try await counts()
        XCTAssertEqual(restarted["guide"] as? Int, failed["guide"] as? Int)
        XCTAssertEqual(restarted["playlist"] as? Int, failed["playlist"] as? Int)
    }

    @MainActor
    func testSettingsEditM3URenameOfflineFailureRollbackAndRemoval() async throws {
        continueAfterFailure = false
        let app = cleanApp()
        let caseID = UUID().uuidString
        let originalURL = "http://127.0.0.1:18761/cache-panel/\(caseID)/get.php?username=demo&password=demo"
        openSetup(app, url: originalURL)
        app.buttons["connectPlaylist"].tap()
        XCTAssertTrue(app.alerts["Use Xtream instead?"].waitForExistence(timeout: 5))
        app.alerts.buttons["Keep M3U"].firstMatch.tap()
        finishImport(app)
        let control = URL(string: "http://127.0.0.1:18761/cache-control?case=\(caseID)&offline=1")!
        let (beforeData, _) = try await URLSession.shared.data(from: control)
        let before = try XCTUnwrap(try JSONSerialization.jsonObject(with: beforeData) as? [String: Any])

        tab("Settings", in: app).tap()
        XCTAssertTrue(app.buttons["settingsEditPlaylist"].isHittable)
        XCTAssertTrue(app.buttons["Remove playlist"].isHittable)
        app.buttons["settingsEditPlaylist"].tap()
        XCTAssertEqual(app.textFields["playlistName"].value as? String, "My test playlist")
        XCTAssertEqual(app.textFields["playlistURL"].value as? String, originalURL)
        XCTAssertTrue(app.segmentedControls["sourceType"].buttons["M3U"].isSelected)
        replacePlaylistField(app.textFields["playlistName"], with: "Renamed offline", in: app)
        app.buttons["connectPlaylist"].tap()
        XCTAssertTrue(app.staticTexts["Renamed offline"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts["Use Xtream instead?"].exists)
        let (afterData, _) = try await URLSession.shared.data(from: control)
        let after = try XCTUnwrap(try JSONSerialization.jsonObject(with: afterData) as? [String: Any])
        XCTAssertEqual(after["requests"] as? Int, before["requests"] as? Int)

        app.buttons["settingsEditPlaylist"].tap()
        replacePlaylistField(app.textFields["playlistName"], with: "Discard this name", in: app)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Renamed offline"].exists)
        app.buttons["settingsEditPlaylist"].tap()
        replacePlaylistField(app.textFields["playlistURL"], with: "http://127.0.0.1:18761/missing-playlist.m3u", in: app)
        app.buttons["connectPlaylist"].tap()
        XCTAssertTrue(app.staticTexts["Let’s check that connection"].waitForExistence(timeout: 20))
        app.buttons["Cancel"].firstMatch.tap()
        app.terminate(); app.launch()
        XCTAssertTrue(app.staticTexts["Harbor test channel"].waitForExistence(timeout: 10))
        tab("Settings", in: app).tap()
        XCTAssertTrue(app.staticTexts["Renamed offline"].exists)
        app.buttons["settingsEditPlaylist"].tap()
        XCTAssertEqual(app.textFields["playlistURL"].value as? String, originalURL)
        replacePlaylistField(app.textFields["playlistURL"], with: "http://127.0.0.1:18761/playlist.m3u", in: app)
        app.buttons["connectPlaylist"].tap()
        finishImport(app)
        tab("Settings", in: app).tap()
        app.buttons["settingsEditPlaylist"].tap()
        XCTAssertEqual(app.textFields["playlistURL"].value as? String, "http://127.0.0.1:18761/playlist.m3u")
        app.buttons["Cancel"].firstMatch.tap()
        capture(app, "settingsEditAndRemovePlaylist")
        app.buttons["settingsRemovePlaylist"].tap()
        XCTAssertTrue(app.alerts["Remove this saved connection?"].waitForExistence(timeout: 5))
        app.alerts.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Renamed offline"].exists)
        removeConnection(app)
        app.terminate(); app.launch()
        XCTAssertTrue(app.textFields["playlistName"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testSettingsEditXtreamPrefillRejectsBadCredentialsAndSavesChanges() {
        continueAfterFailure = false
        let app = cleanApp()
        openSetup(app, url: "http://127.0.0.1:18761/panel/get.php?username=demo&password=demo&output=m3u8")
        app.buttons["connectPlaylist"].tap()
        XCTAssertTrue(app.alerts["Use Xtream instead?"].waitForExistence(timeout: 5))
        app.alerts.buttons["Use Xtream"].firstMatch.tap()
        finishImport(app)
        tab("Settings", in: app).tap()
        app.buttons["settingsEditPlaylist"].tap()
        XCTAssertTrue(app.segmentedControls["sourceType"].buttons["Xtream"].isSelected)
        XCTAssertEqual(app.textFields["playlistURL"].value as? String, "http://127.0.0.1:18761/panel")
        XCTAssertEqual(app.textFields["xtreamUsername"].value as? String, "demo")
        XCTAssertTrue(app.secureTextFields["xtreamPassword"].exists)
        app.buttons["Show password"].tap()
        XCTAssertEqual(app.textFields["xtreamPassword"].value as? String, "demo")
        replacePlaylistField(app.textFields["xtreamPassword"], with: "wrong-fixture", in: app)
        XCTAssertEqual(app.textFields["xtreamPassword"].value as? String, "wrong-fixture")
        app.buttons["connectPlaylist"].tap()
        XCTAssertTrue(app.buttons["connectPlaylist"].waitForExistence(timeout: 20))
        let rejected = app.staticTexts["Your provider reports that this account is disabled or inactive."]
        for _ in 0..<3 where !rejected.exists { app.swipeUp() }
        XCTAssertTrue(rejected.waitForExistence(timeout: 10))
        app.buttons["Cancel"].firstMatch.tap()
        app.terminate(); app.launch()
        XCTAssertTrue(app.staticTexts["Xtream news"].waitForExistence(timeout: 10))
        tab("Settings", in: app).tap()
        app.buttons["settingsEditPlaylist"].tap()
        app.buttons["Show password"].tap()
        XCTAssertEqual(app.textFields["xtreamPassword"].value as? String, "demo")
        replacePlaylistField(app.textFields["playlistName"], with: "Edited Xtream", in: app)
        XCTAssertEqual(app.textFields["playlistName"].value as? String, "Edited Xtream")
        // A supplied output query explicitly replaces the old declaration.
        replacePlaylistField(app.textFields["playlistURL"], with: "http://127.0.0.1:18761/panel?output=TS", in: app)
        app.buttons["connectPlaylist"].tap()
        finishImport(app)
        app.terminate(); app.launch()
        XCTAssertTrue(app.staticTexts["Xtream news"].waitForExistence(timeout: 10))
        tab("Settings", in: app).tap()
        capture(app, "xtreamNameAfterEditedRestart")
        XCTAssertTrue(app.staticTexts["Edited Xtream"].exists)
        app.buttons["settingsEditPlaylist"].tap()
        XCTAssertEqual(app.textFields["playlistURL"].value as? String, "http://127.0.0.1:18761/panel")
        XCTAssertTrue(app.secureTextFields["xtreamPassword"].exists)
        capture(app, "editSavedXtreamPlaylist")
        app.buttons["Cancel"].firstMatch.tap()
        removeConnection(app)
    }

    @MainActor
    private func replacePlaylistField(_ field: XCUIElement, with value: String, in app: XCUIApplication) {
        field.tap()
        // Keyboard shortcuts and contextual menus vary across simulator keyboards.
        // Reposition to the visible right edge and delete; repeat for long scrolled URLs.
        for _ in 0..<5 {
            let current = field.value as? String ?? ""
            if current.isEmpty || current == field.placeholderValue { break }
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        let cleared = field.value as? String ?? ""
        XCTAssertTrue(cleared.isEmpty || cleared == field.placeholderValue)
        field.typeText(value + "\n")
    }

    @MainActor
    func testIPTVPlaybackControlsAndLicenses() {
        continueAfterFailure = false
        let app = cleanApp()
        openSetup(app, url: "http://127.0.0.1:18761/playlist.m3u")
        app.buttons["connectPlaylist"].tap()
        finishImport(app)
        let channel = app.buttons["channel-0"]
        XCTAssertTrue(channel.waitForExistence(timeout: 20))
        channel.tap()
        let state = app.staticTexts["playbackState"]
        XCTAssertTrue(state.waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "label == %@", "Playing"), evaluatedWith: state)
        waitForExpectations(timeout: 45)
        app.buttons["Pause"].tap()
        expectation(for: NSPredicate(format: "label == %@", "Paused"), evaluatedWith: state)
        waitForExpectations(timeout: 10)
        app.buttons["Play"].tap()
        expectation(for: NSPredicate(format: "label == %@", "Playing"), evaluatedWith: state)
        waitForExpectations(timeout: 15)
        capture(app, "simpleIPTVPlayer")
        app.buttons["closePlayer"].tap()
        XCTAssertTrue(channel.waitForExistence(timeout: 5))
        // Reuse the same player after dismissal; cleanup must not kill the next session.
        app.buttons["channel-1"].tap()
        XCTAssertTrue(state.waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "label == %@", "Playing"), evaluatedWith: state)
        waitForExpectations(timeout: 45)
        app.buttons["closePlayer"].tap()
        XCTAssertTrue(channel.waitForExistence(timeout: 5))
        tab("Settings", in: app).tap()
        let licenses = app.buttons["licenses"]
        for _ in 0..<4 where !licenses.exists { app.swipeUp() }
        XCTAssertTrue(licenses.waitForExistence(timeout: 5))
        licenses.tap()
        XCTAssertTrue(app.navigationBars["Open-source licenses"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "VLCKit")).firstMatch.exists)
        capture(app, "simpleIPTVLicenses")
        app.buttons["Done"].tap()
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
        tab("Movies", in: app).tap()
        XCTAssertTrue(app.staticTexts["M3U test movie"].waitForExistence(timeout: 5))
        tab("Live TV", in: app).tap()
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
        tab("Movies", in: app).tap()
        XCTAssertTrue(app.staticTexts["Xtream movie"].waitForExistence(timeout: 20))
        tab("Series", in: app).tap()
        XCTAssertTrue(app.staticTexts["Xtream series"].waitForExistence(timeout: 20))
        app.staticTexts["Xtream series"].tap()
        XCTAssertTrue(app.buttons["episode-0"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Pilot"].exists)
        XCTAssertLessThan(app.buttons["episode-0"].frame.minY, app.buttons["episode-1"].frame.minY)
        XCTAssertTrue(app.buttons["episode-0"].label.contains("Second season"))
        let episodesShot = XCTAttachment(screenshot: app.screenshot())
        episodesShot.name = "xtreamEpisodes"; episodesShot.lifetime = .keepAlways; add(episodesShot)
        app.terminate(); app.launch()
        XCTAssertTrue(app.staticTexts["Xtream sports"].waitForExistence(timeout: 20), "Xtream credentials and selected Live category must survive process restart")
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
        tab("Settings", in: app).tap()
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
        tab("Settings", in: app).tap()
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
        tab("Settings", in: app).tap()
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
            let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let size = XCUIScreen.main.screenshot().image.size
                return size.width > size.height
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 10), .completed)
            XCTAssertTrue(app.buttons["chooseCategory"].isHittable)
            capture(app, "iPadLandscapeLibrary")
            XCUIDevice.shared.orientation = .portrait
            let portrait = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let size = XCUIScreen.main.screenshot().image.size
                return size.width < size.height
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [portrait], timeout: 10), .completed)
        }
        tab("Settings", in: app).tap()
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
        tab("Settings", in: app).tap()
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
            tab("Settings", in: app).tap()
            app.buttons["refreshPlaylist"].tap()
            let error = app.alerts["Couldn't continue"]
            XCTAssertTrue(error.waitForExistence(timeout: 20))
            error.buttons["OK"].tap()
            tab("Live TV", in: app).tap()
        }
        XCTAssertTrue(app.staticTexts["Xtream news"].exists)
        XCTAssertTrue(app.staticTexts["Xtream sports"].exists)
        app.buttons["chooseCategory"].tap()
        XCTAssertTrue(app.buttons["category-provider:2"].exists)
        XCTAssertTrue(app.buttons["category-provider:1"].exists)
        app.buttons["closeCategories"].tap()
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
        tab("Movies", in: app).tap()
        XCTAssertTrue(app.staticTexts["Xtream movie"].waitForExistence(timeout: 20))
        removeConnection(app)
    }

    @MainActor
    func testCachedXtreamSectionsAndEpisodesSurviveOfflineRestartWithoutRequests() async throws {
        continueAfterFailure = false
        let app = cleanApp()
        let caseID = UUID().uuidString
        openSetup(app, url: "http://127.0.0.1:18761/cache-panel/\(caseID)/get.php?username=demo&password=demo")
        app.buttons["connectPlaylist"].tap()
        let prompt = app.alerts["Use Xtream instead?"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        prompt.buttons["Use Xtream"].firstMatch.tap()
        finishImport(app)
        XCTAssertTrue(app.staticTexts["Xtream news"].waitForExistence(timeout: 20))
        tab("Movies", in: app).tap()
        XCTAssertTrue(app.staticTexts["Xtream movie"].waitForExistence(timeout: 20))
        tab("Series", in: app).tap()
        XCTAssertTrue(app.staticTexts["Xtream series"].waitForExistence(timeout: 20))
        app.staticTexts["Xtream series"].tap()
        XCTAssertTrue(app.buttons["episode-0"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Pilot"].exists)
        let control = URL(string: "http://127.0.0.1:18761/cache-control?case=\(caseID)&offline=1")!
        let (beforeData, _) = try await URLSession.shared.data(from: control)
        let before = try XCTUnwrap(try JSONSerialization.jsonObject(with: beforeData) as? [String: Any])
        // This fixture has no valid EPG. Its independent failed-guide retry is
        // not a catalogue/episode request; valid EPG offline reuse has its own test.
        let previousRequests = try XCTUnwrap(before["requests"] as? Int) - (before["guide_requests"] as? Int ?? 0)
        app.terminate(); app.launch()
        XCTAssertTrue(app.staticTexts["Xtream news"].waitForExistence(timeout: 10), "Cached Live TV must open offline")
        tab("Movies", in: app).tap()
        XCTAssertTrue(app.staticTexts["Xtream movie"].waitForExistence(timeout: 5))
        tab("Series", in: app).tap()
        XCTAssertTrue(app.staticTexts["Xtream series"].waitForExistence(timeout: 5))
        app.staticTexts["Xtream series"].tap()
        XCTAssertTrue(app.buttons["episode-0"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Pilot"].exists)
        let (afterData, _) = try await URLSession.shared.data(from: control)
        let after = try XCTUnwrap(try JSONSerialization.jsonObject(with: afterData) as? [String: Any])
        let catalogueRequests = try XCTUnwrap(after["requests"] as? Int) - (after["guide_requests"] as? Int ?? 0)
        XCTAssertEqual(catalogueRequests, previousRequests, "Fresh persisted catalogues/episodes must not re-request provider content")
        app.terminate(); app.launch()
        tab("Settings", in: app).tap()
        app.buttons["refreshPlaylist"].tap()
        let error = app.alerts["Couldn't continue"]
        XCTAssertTrue(error.waitForExistence(timeout: 20))
        error.buttons["OK"].tap()
        tab("Live TV", in: app).tap()
        XCTAssertTrue(app.staticTexts["Xtream news"].waitForExistence(timeout: 5))
        app.terminate(); app.launch()
        XCTAssertTrue(app.staticTexts["Xtream news"].waitForExistence(timeout: 5), "Failed refresh must preserve disk cache too")
        removeConnection(app)
    }

    @MainActor
    func testCachedM3UAllKindsSurviveOfflineRestartWithoutRequests() async throws {
        continueAfterFailure = false
        let app = cleanApp()
        let caseID = UUID().uuidString
        openSetup(app, url: "http://127.0.0.1:18761/cache-panel/\(caseID)/get.php?username=demo&password=demo")
        app.buttons["connectPlaylist"].tap()
        let prompt = app.alerts["Use Xtream instead?"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        prompt.buttons["Keep M3U"].firstMatch.tap()
        finishImport(app)
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 20))
        let control = URL(string: "http://127.0.0.1:18761/cache-control?case=\(caseID)&offline=1")!
        let (beforeData, _) = try await URLSession.shared.data(from: control)
        let before = try XCTUnwrap(try JSONSerialization.jsonObject(with: beforeData) as? [String: Any])
        let previousRequests = try XCTUnwrap(before["requests"] as? Int)
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 5))
        tab("Movies", in: app).tap()
        XCTAssertTrue(app.staticTexts["M3U test movie"].waitForExistence(timeout: 5))
        tab("Series", in: app).tap()
        XCTAssertTrue(app.staticTexts["M3U test episode"].waitForExistence(timeout: 5))
        let (afterData, _) = try await URLSession.shared.data(from: control)
        let after = try XCTUnwrap(try JSONSerialization.jsonObject(with: afterData) as? [String: Any])
        XCTAssertEqual(after["requests"] as? Int, previousRequests)
        removeConnection(app)
    }

    @MainActor
    func testSharedCategorySelectionRestoresPerKindAcrossRestart() {
        continueAfterFailure = false
        let app = cleanApp()
        openSetup(app, url: "http://127.0.0.1:18761/panel/get.php?username=demo&password=demo")
        app.buttons["connectPlaylist"].tap()
        let prompt = app.alerts["Use Xtream instead?"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        prompt.buttons["Use Xtream"].firstMatch.tap()
        finishImport(app)
        app.buttons["chooseCategory"].tap()
        app.buttons["category-provider:2"].tap()
        XCTAssertTrue(app.staticTexts["Xtream sports"].waitForExistence(timeout: 10))
        tab("Movies", in: app).tap()
        XCTAssertTrue(app.staticTexts["Xtream movie"].waitForExistence(timeout: 10))
        app.buttons["chooseCategory"].tap()
        app.buttons["category-provider:1"].tap()
        tab("Series", in: app).tap()
        XCTAssertTrue(app.staticTexts["Xtream series"].waitForExistence(timeout: 10))
        app.buttons["chooseCategory"].tap()
        app.buttons["category-provider:1"].tap()
        tab("Live TV", in: app).tap()
        XCTAssertTrue(app.staticTexts["Xtream sports"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Xtream news"].exists)
        XCTAssertEqual(app.buttons["chooseCategory"].value as? String, "Sports")
        app.buttons["chooseCategory"].tap()
        XCTAssertTrue(app.buttons["category-provider:2"].isSelected)
        app.buttons["closeCategories"].tap()
        app.terminate(); app.launch()
        XCTAssertTrue(app.staticTexts["Xtream sports"].waitForExistence(timeout: 5))
        tab("Movies", in: app).tap()
        XCTAssertTrue(app.staticTexts["Xtream movie"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["chooseCategory"].value as? String, "Cinema")
        tab("Series", in: app).tap()
        XCTAssertTrue(app.staticTexts["Xtream series"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["chooseCategory"].value as? String, "Drama")
        capture(app, "sharedCategorySeries")
        removeConnection(app)
    }

    @MainActor
    func testTenThousandCategorySearchAndSelectedRowRestoration() {
        continueAfterFailure = false
        let app = cleanApp()
        openSetup(app, url: "http://127.0.0.1:18761/categories.m3u")
        app.buttons["connectPlaylist"].tap()
        finishImport(app)
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 30))
        app.buttons["chooseCategory"].tap()
        let search = app.searchFields.firstMatch
        search.tap(); search.typeText("Group 1001")
        app.buttons["category-m3u:Group%201001"].tap()
        XCTAssertTrue(app.buttons["channel-8999"].waitForExistence(timeout: 10))
        app.buttons["chooseCategory"].tap()
        XCTAssertTrue(app.buttons["category-m3u:Group%201001"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["category-m3u:Group%201001"].isSelected)
        XCTAssertTrue(app.buttons["category-m3u:Group%201001"].isHittable)
        XCTAssertFalse(app.buttons["categoriesMore"].exists)
        capture(app, "tenThousandCategorySelected")
        app.buttons["category-all"].tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 5))
        removeConnection(app)
    }

    @MainActor
    func testScrollAnchorRestoresBeyondFirstPageWithoutLoadingPrefix() {
        continueAfterFailure = false
        let app = cleanApp()
        openSetup(app, url: "http://127.0.0.1:18761/large.m3u")
        app.buttons["connectPlaylist"].tap()
        finishImport(app)
        let more = app.buttons["loadMore"]
        for _ in 0..<24 {
            if more.exists && more.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(more.isHittable)
        more.tap()
        for _ in 0..<4 { app.swipeUp() }
        let visible = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "channel-")).allElementsBoundByIndex.filter { $0.isHittable }
        XCTAssertGreaterThan(visible.count, 1)
        let anchor = visible[visible.count / 2].identifier
        let number = Int(anchor.replacingOccurrences(of: "channel-", with: "")) ?? 0
        XCTAssertGreaterThanOrEqual(number, 100)
        tab("Movies", in: app).tap()
        tab("Live TV", in: app).tap()
        let restored = app.buttons[anchor]
        let hit = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: restored)
        XCTAssertEqual(XCTWaiter.wait(for: [hit], timeout: 10), .completed)
        app.terminate(); app.launch()
        let restarted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: app.buttons[anchor])
        XCTAssertEqual(XCTWaiter.wait(for: [restarted], timeout: 10), .completed)
        capture(app, "restoredDeepScrollAnchor")
        let previous = app.buttons["loadPrevious"]
        for _ in 0..<20 {
            if previous.exists && previous.isHittable { break }
            app.swipeDown()
        }
        XCTAssertTrue(previous.isHittable)
        previous.tap()
        func previousRecordIsVisible() -> Bool {
            app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "channel-")).allElementsBoundByIndex.contains {
                guard let id = Int($0.identifier.replacingOccurrences(of: "channel-", with: "")) else { return false }
                return id < 100 && $0.isHittable
            }
        }
        for _ in 0..<6 {
            if previousRecordIsVisible() { break }
            app.swipeDown(velocity: .slow)
        }
        XCTAssertTrue(previousRecordIsVisible(), "Previous-page records must remain reachable after preserving the current anchor")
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
            app.buttons["closeCategories"].firstMatch.tap()
            tab("Settings", in: app).tap()
            let expected = choice == "Keep M3U" ? "M3U playlist · stored on this iPhone" : "Xtream account · stored on this iPhone"
            XCTAssertTrue(app.staticTexts[expected].waitForExistence(timeout: 5))
            removeConnection(app)
        }
    }

    @MainActor
    func testMovieShelvesPreviewAndIncrementalShowAll() async throws {
        continueAfterFailure = false
        let app = shelfFixture()
        XCTAssertFalse(app.staticTexts["My test playlist"].exists, "Playlist name belongs in Settings, not beneath search")
        tab("Movies", in: app).tap()
        let showAll = app.descendants(matching: .any)["showAll-provider:z"]
        XCTAssertTrue(showAll.waitForExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts["My test playlist"].exists)
        let shelf = app.scrollViews["shelfPosters-provider:z"]
        let twentieth = app.buttons["channel-19"]
        for _ in 0..<15 {
            if twentieth.exists && twentieth.isHittable { break }
            shelf.swipeLeft()
        }
        XCTAssertTrue(twentieth.isHittable, "All twenty preview items remain reachable in provider order")
        XCTAssertFalse(app.buttons["channel-20"].exists, "Preview must stop at twenty, not truncate the catalogue")
        capture(app, "movieShelfTwentyPreview")
        let previewRequests = try await artworkCounts(app)
        XCTAssertEqual(previewRequests["portrait.png"], 1, "Repeated visible posters must share a single artwork request")
        XCTAssertEqual(previewRequests["wide.png"], 1)
        showAll.tap()
        let more = app.buttons["posterLoadMore"]
        let grid = app.scrollViews["posterGrid"]
        for _ in 0..<40 {
            if more.exists && more.isHittable { break }
            grid.swipeUp(velocity: .fast)
        }
        XCTAssertTrue(more.isHittable)
        more.tap()
        let last = app.buttons["channel-129"]
        for _ in 0..<15 {
            if last.exists && last.isHittable { break }
            grid.swipeUp(velocity: .fast)
        }
        XCTAssertTrue(last.isHittable, "Show All must reach the final provider item after incremental loading")
        XCTAssertFalse(more.exists)
        capture(app, "movieShowAllFinalPage")
        last.tap()
        XCTAssertTrue(app.buttons["detailPlay"].waitForExistence(timeout: 10))
        app.navigationBars.buttons["Zeta"].firstMatch.tap()
        XCTAssertTrue(last.isHittable, "Returning from details must preserve the deep grid viewport")
        let gridRequests = try await artworkCounts(app)
        XCTAssertEqual(gridRequests["portrait.png"], previewRequests["portrait.png"])
        XCTAssertEqual(gridRequests["wide.png"], previewRequests["wide.png"], "Grid scrolling must reuse downloaded/decoded artwork")
        let visible = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "channel-")).allElementsBoundByIndex.filter { $0.isHittable }
        let priorVisibleIDs = Set(visible.map(\.identifier))
        XCTAssertTrue(priorVisibleIDs.allSatisfy { (Int($0.replacingOccurrences(of: "channel-", with: "")) ?? 0) >= 100 })
        // The title-free shelf root gives this native back button the label "Back".
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(twentieth.waitForExistence(timeout: 5))
        let shelfRestored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: twentieth)
        XCTAssertEqual(XCTWaiter.wait(for: [shelfRestored], timeout: 10), .completed,
            "Returning from Show All must retain the shelf's horizontal position")
        showAll.tap()
        waitForGridNeighborhood(app, identifiers: priorVisibleIDs)
        app.terminate(); app.launch()
        tab("Movies", in: app).tap()
        for _ in 0..<6 {
            if showAll.exists && showAll.isHittable { break }
            app.scrollViews["posterShelves"].swipeDown()
        }
        XCTAssertGreaterThanOrEqual(showAll.frame.minY, app.searchFields.firstMatch.frame.maxY,
            "Restored category controls must remain below the fixed search field")
        showAll.tap()
        waitForGridNeighborhood(app, identifiers: priorVisibleIDs)
        let previousGridPage = app.buttons["posterLoadPrevious"]
        for _ in 0..<12 {
            if previousGridPage.exists && previousGridPage.isHittable { break }
            app.scrollViews["posterGrid"].swipeDown()
        }
        XCTAssertTrue(previousGridPage.isHittable, "Cold launch must open the bookmarked page with access to earlier records")
        capture(app, "movieColdGridBookmark")
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        let empty = app.descendants(matching: .any)["showAll-provider:empty"]
        for _ in 0..<8 {
            if empty.exists && empty.isHittable { break }
            app.scrollViews["posterShelves"].swipeUp()
        }
        empty.tap()
        XCTAssertTrue(app.staticTexts["Nothing here yet"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        removeConnection(app)
    }

    @MainActor
    func testSeriesShelvesPagingSearchAndEpisodeReturn() {
        continueAfterFailure = false
        let app = shelfFixture()
        tab("Series", in: app).tap()
        let first = app.staticTexts["Series z 130"]
        XCTAssertTrue(first.waitForExistence(timeout: 20))
        first.tap()
        XCTAssertTrue(app.staticTexts["Shelf episode"].firstMatch.waitForExistence(timeout: 10))
        app.navigationBars.buttons["Series"].firstMatch.tap()
        XCTAssertTrue(first.isHittable, "Episode navigation must preserve the browsing view")
        XCTAssertFalse(app.buttons["shelvesMore"].exists, "All category rows must be available without a batch button")
        let fifth = app.descendants(matching: .any)["showAll-provider:b"]
        for _ in 0..<8 {
            if fifth.exists && fifth.isHittable { break }
            app.scrollViews["posterShelves"].swipeUp()
        }
        XCTAssertTrue(fifth.isHittable, "All category rows must remain vertically reachable")
        capture(app, "seriesProgressiveShelves")
        app.buttons["chooseCategory"].tap()
        app.buttons["category-provider:b"].tap()
        XCTAssertTrue(app.staticTexts["Series b 001"].waitForExistence(timeout: 5))
        app.terminate(); app.launch()
        tab("Series", in: app).tap()
        XCTAssertTrue(app.staticTexts["Series b 001"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["chooseCategory"].value as? String, "Beta")
        app.buttons["chooseCategory"].tap()
        app.buttons["category-all"].tap()
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["closeCategories"])
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 10), .completed)
        let search = app.searchFields["Search titles or categories"]
        search.tap(); search.typeText("Series z 001")
        XCTAssertTrue(app.staticTexts["Series z 001"].waitForExistence(timeout: 10), "Search must reach beyond shelf previews")
        XCTAssertFalse(app.staticTexts["Series z 130"].exists)
        capture(app, "seriesScopedSearch")
        removeConnection(app)
    }

    @MainActor
    func testPosterShelvesLightDarkAndIPadLayout() {
        continueAfterFailure = false
        let app = shelfFixture()
        for appearance in ["Light", "Dark"] {
            tab("Settings", in: app).tap()
            let setting = app.buttons["appearanceSetting"]
            for _ in 0..<5 {
                if setting.exists && setting.isHittable { break }
                app.swipeUp()
            }
            setting.tap(); app.buttons[appearance].tap()
            if app.navigationBars.buttons["Settings"].exists { app.navigationBars.buttons["Settings"].firstMatch.tap() }
            tab("Movies", in: app).tap()
            XCTAssertTrue(app.descendants(matching: .any)["showAll-provider:z"].waitForExistence(timeout: 10))
            capture(app, "posterShelves" + appearance)
        }
        if UIDevice.current.userInterfaceIdiom == .pad {
            defer { XCUIDevice.shared.orientation = .portrait }
            XCUIDevice.shared.orientation = .landscapeLeft
            let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let size = XCUIScreen.main.screenshot().image.size
                return size.width > size.height
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 10), .completed)
            XCTAssertTrue(app.buttons["chooseCategory"].isHittable)
            capture(app, "iPadLandscapeShelves")
            app.descendants(matching: .any)["showAll-provider:z"].tap()
            XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 10))
            capture(app, "iPadLandscapePosterGrid")
            app.navigationBars.buttons["Movies"].firstMatch.tap()
        }
        removeConnection(app)
    }

    @MainActor
    func testAllCategoryShelvesAndCircularPickerJump() {
        continueAfterFailure = false
        let app = shelfFixture(large: true)
        tab("Movies", in: app).tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["shelvesMore"].exists)
        let toggle = app.buttons["chooseCategory"]
        XCTAssertGreaterThanOrEqual(toggle.frame.width, 44)
        XCTAssertEqual(toggle.frame.width, toggle.frame.height, accuracy: 2)
        toggle.tap()
        XCTAssertTrue(app.buttons["closeCategories"].waitForExistence(timeout: 5))
        app.searchFields["Search categories"].tap(); app.searchFields["Search categories"].typeText("Category 1001")
        app.buttons["category-provider:8999"].tap()
        let target = app.buttons["channel-8999"]
        XCTAssertTrue(target.waitForExistence(timeout: 15))
        XCTAssertTrue(target.isHittable, "Selecting a distant category must scroll to its row")
        capture(app, "categoryJumpHeading")
        let headingVisible = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"),
            object: app.descendants(matching: .any)["showAll-provider:8999"])
        XCTAssertEqual(XCTWaiter.wait(for: [headingVisible], timeout: 10), .completed)
        XCTAssertFalse(app.buttons["closeCategories"].exists, "Selection must dismiss the category list")
        capture(app, "allCategoriesJumpTo8999")
        toggle.tap()
        XCTAssertTrue(app.buttons["category-provider:8999"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["category-provider:8999"].isSelected)
        app.buttons["closeCategories"].tap()
        let returned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: target)
        XCTAssertEqual(XCTWaiter.wait(for: [returned], timeout: 10), .completed, "X must dismiss without changing the scroll target")
        toggle.tap(); app.buttons["category-all"].tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["channel-0"].isHittable)
        removeConnection(app)
    }

    @MainActor
    func testMovieDetailsMetadataCacheAndBrowseReturn() async throws {
        continueAfterFailure = false
        let app = shelfFixture(details: true)
        tab("Movies", in: app).tap()
        let poster = app.buttons["channel-0"]
        XCTAssertTrue(poster.waitForExistence(timeout: 20)); poster.tap()
        XCTAssertTrue(app.staticTexts["Provider movie detail"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["detailPlay"].waitForExistence(timeout: 5))
        capture(app, "movieDetailHero")
        let scroll = app.scrollViews.firstMatch
        for _ in 0..<4 { if app.staticTexts["Provider Director"].isHittable { break }; scroll.swipeUp() }
        XCTAssertTrue(app.staticTexts["Provider Director"].exists)
        XCTAssertFalse(app.staticTexts["never-render-secret"].exists)
        capture(app, "movieDetailMetadata")
        app.navigationBars.buttons["Movies"].firstMatch.tap()
        XCTAssertTrue(poster.isHittable, "Details must preserve the originating shelf")
        let counts = try await detailControl(app)
        XCTAssertEqual(counts["get_vod_info"], 1)
        _ = try await detailControl(app, offline: true)
        poster.tap()
        XCTAssertTrue(app.buttons["detailPlay"].waitForExistence(timeout: 5))
        let refresh = app.buttons["refreshDetails"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: refresh)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        refresh.tap()
        XCTAssertTrue(app.staticTexts["Details couldn't be refreshed. Your saved information is still available."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Provider movie detail"].firstMatch.exists, "A failed refresh must retain visible details")
        app.terminate(); app.launch()
        tab("Movies", in: app).tap()
        XCTAssertTrue(poster.waitForExistence(timeout: 10)); poster.tap()
        XCTAssertTrue(app.staticTexts["Provider movie detail"].firstMatch.waitForExistence(timeout: 10))
        let offlineCounts = try await detailControl(app)
        XCTAssertEqual(offlineCounts["get_vod_info"], 2, "The failed manual refresh must retain a fresh persisted detail without another restart request")
        capture(app, "movieDetailOfflineRestart")
        app.navigationBars.buttons["Movies"].firstMatch.tap()
        removeConnection(app)
    }

    @MainActor
    func testSeriesDetailOrderedPagingAndSingleRequest() async throws {
        continueAfterFailure = false
        let app = shelfFixture(details: true)
        tab("Series", in: app).tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 20)); app.buttons["channel-0"].tap()
        XCTAssertTrue(app.staticTexts["Provider series detail"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["detailPlay"].waitForExistence(timeout: 5))
        app.buttons["detailPlay"].tap()
        XCTAssertTrue(app.buttons["closePlayer"].waitForExistence(timeout: 10))
        app.buttons["closePlayer"].tap()
        let scroll = app.scrollViews.firstMatch
        for _ in 0..<5 { if app.buttons["episode-0"].isHittable { break }; scroll.swipeUp() }
        XCTAssertTrue(app.buttons["episode-0"].isHittable)
        XCTAssertTrue(app.staticTexts["Detail episode 205"].firstMatch.exists, "Source ordering must differ from numeric episode order")
        capture(app, "seriesDetailEpisodes")
        for _ in 0..<2 {
            let more = app.buttons["episodeLoadMore"]
            for _ in 0..<75 { if more.exists && more.isHittable { break }; scroll.swipeUp(velocity: .fast) }
            XCTAssertTrue(more.isHittable); more.tap()
            let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == false"), object: more)
            XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 10), .completed,
                "Wait for the loaded page to move or remove Show more before searching for its new position")
        }
        for _ in 0..<15 { if app.buttons["episode-204"].isHittable { break }; scroll.swipeUp(velocity: .fast) }
        XCTAssertTrue(app.buttons["episode-204"].isHittable)
        XCTAssertTrue(app.staticTexts["Detail episode 001"].exists)
        XCTAssertFalse(app.buttons["episodeLoadMore"].exists)
        let counts = try await detailControl(app)
        XCTAssertEqual(counts["get_series_info"], 1, "Top-level detail and every episode page share one provider response")
        capture(app, "seriesDetailLastPage")
        app.navigationBars.buttons["Series"].firstMatch.tap()
        XCTAssertTrue(app.buttons["channel-0"].isHittable)
        removeConnection(app)
    }

    @MainActor
    func testDetailLightDarkRotationAndDynamicType() {
        continueAfterFailure = false
        let app = shelfFixture(details: true)
        for appearance in ["Light", "Dark"] {
            tab("Settings", in: app).tap()
            let setting = app.buttons["appearanceSetting"]
            for _ in 0..<5 { if setting.isHittable { break }; app.swipeUp() }
            setting.tap(); app.buttons[appearance].tap()
            if app.navigationBars.buttons["Settings"].exists { app.navigationBars.buttons["Settings"].firstMatch.tap() }
            tab("Movies", in: app).tap()
            XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 15)); app.buttons["channel-0"].tap()
            XCTAssertTrue(app.buttons["detailPlay"].waitForExistence(timeout: 15))
            capture(app, "detail" + appearance)
            for _ in 0..<4 where !app.staticTexts["Provider Director"].isHittable { app.scrollViews.firstMatch.swipeUp() }
            capture(app, "metadataPills" + appearance)
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(app.buttons["detailPlay"].waitForExistence(timeout: 5))
            capture(app, "detailLandscape" + appearance)
            XCUIDevice.shared.orientation = .portrait
            app.navigationBars.buttons["Movies"].firstMatch.tap()
        }
        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch(); tab("Movies", in: app).tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 10)); app.buttons["channel-0"].tap()
        let play = app.buttons["detailPlay"]
        for _ in 0..<8 { if play.exists && play.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(play.isHittable)
        capture(app, "detailAccessibilityText")
        for _ in 0..<6 where !app.staticTexts["Cast & crew"].isHittable { app.scrollViews.firstMatch.swipeUp() }
        capture(app, "metadataPillsAccessibilityText")
        app.navigationBars.buttons["Movies"].firstMatch.tap()
        removeConnection(app)
    }

    @MainActor
    private func detailControl(_ app: XCUIApplication, offline: Bool = false) async throws -> [String: Int] {
        let id = try XCTUnwrap(app.launchEnvironment["HARBOR_ARTWORK_CASE"])
        let url = URL(string: "http://127.0.0.1:18761/detail-control?case=\(id)" + (offline ? "&offline=1" : ""))!
        let (data, _) = try await URLSession.shared.data(from: url)
        let state = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try XCTUnwrap(state["requests"] as? [String: Int])
    }

    @MainActor
    func testArtworkSameURLIsIsolatedAcrossAccounts() async throws {
        continueAfterFailure = false
        let app = cleanApp(), id = UUID().uuidString
        app.launchEnvironment["HARBOR_ARTWORK_CASE"] = id
        for (index, user) in ["first", "second"].enumerated() {
            openSetup(app, url: "http://127.0.0.1:18761/artwork-scope/\(id)/get.php?username=\(user)&password=fixture")
            app.buttons["connectPlaylist"].tap()
            let prompt = app.alerts["Use Xtream instead?"].firstMatch
            XCTAssertTrue(prompt.waitForExistence(timeout: 5)); prompt.buttons["Use Xtream"].firstMatch.tap()
            finishImport(app)
            XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 10))
            var requests = 0
            for _ in 0..<50 {
                requests = try await artworkCounts(app)["portrait.png"] ?? 0
                if requests == index + 1 { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTAssertEqual(requests, index + 1, "Same exact image URL must use a separate account cache; replacing a connection must not reuse the prior account's decoded or HTTP response")
        }
        removeConnection(app)
    }

    @MainActor
    private func shelfFixture(large: Bool = false, details: Bool = false) -> XCUIApplication {
        let app = cleanApp()
        let caseID = UUID().uuidString
        app.launchEnvironment["HARBOR_ARTWORK_CASE"] = caseID
        let path = details ? "details" : large ? "shelves-long" : "shelves"
        // Use the existing explicit provider-link flow; secure-field autofill UI is a separate importer test.
        openSetup(app, url: "http://127.0.0.1:18761/\(path)/\(caseID)/get.php?username=demo&password=demo")
        app.buttons["connectPlaylist"].tap()
        let prompt = app.alerts["Use Xtream instead?"].firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        prompt.buttons["Use Xtream"].firstMatch.tap()
        finishImport(app)
        return app
    }

    @MainActor
    private func waitForGridNeighborhood(_ app: XCUIApplication, identifiers: Set<String>) {
        let visible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            identifiers.contains { identifier in app.buttons[identifier].exists && app.buttons[identifier].isHittable }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 10), .completed,
            "Row-based restoration must return to the same deep grid neighborhood")
    }

    @MainActor
    private func artworkCounts(_ app: XCUIApplication) async throws -> [String: Int] {
        let caseID = try XCTUnwrap(app.launchEnvironment["HARBOR_ARTWORK_CASE"])
        let (data, _) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:18761/artwork-counts?case=\(caseID)")!)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Int])
    }

    @MainActor
    private func tab(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.libraryTab(title)
    }

    @MainActor
    private func cleanApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["HARBOR_SUBSCRIPTIONS_TEST_STATE"] = "active"
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_GB"]
        app.launch()
        if tab("Settings", in: app).exists { removeConnection(app) }
        return app
    }

    @MainActor
    private func beginSetup(_ app: XCUIApplication) {
        if !app.textFields["playlistName"].exists {
            tab("Settings", in: app).tap()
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
            let exitSearch = app.buttons[title].firstMatch
            if exitSearch.exists && exitSearch.isHittable { exitSearch.tap(); break }
        }
        // iPad can replace its floating tabs while native search is active.
        // Relaunch before fixture teardown if no Settings destination is exposed.
        if !tab("Settings", in: app).exists { app.terminate(); app.launch() }
        tab("Settings", in: app).tap()
        let remove = app.buttons["settingsRemovePlaylist"]
        for _ in 0..<5 {
            if remove.exists && remove.isHittable { break }
            app.swipeUp()
        }
        remove.tap()
        XCTAssertTrue(app.alerts["Remove this saved connection?"].waitForExistence(timeout: 5))
        app.alerts.buttons["Remove playlist"].firstMatch.tap()
        XCTAssertTrue(app.textFields["playlistName"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }

}

// Shared by importer, playback and access checks on phone and iPad.
extension XCUIApplication {
    @MainActor
    func libraryTab(_ title: String) -> XCUIElement {
        let phoneTab = tabBars.buttons[title]
        if phoneTab.exists { return phoneTab }
        // Native iPad floating tabs expose buttons outside XCUIElementTypeTabBar.
        return buttons[title].firstMatch
    }
}
