import XCTest

final class SubscriptionUITests: XCTestCase {
    @MainActor
    func testLockedPlaybackAndEmptyRestoreRemainLocked() {
        let app = launch(state: "inactive")
        importFixture(app)
        dismissUnavailablePaywall(app)
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 15))
        app.buttons["channel-0"].tap()
        XCTAssertTrue(app.buttons["restorePurchases"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["closePlayer"].exists, "No engine/player may open without Pro")
        app.buttons["restorePurchases"].tap()
        XCTAssertTrue(app.alerts.staticTexts["No active subscription found."].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        dismissUnavailablePaywall(app)
        app.buttons["channel-0"].tap()
        XCTAssertTrue(app.buttons["dismissSubscriptionPaywall"].waitForExistence(timeout: 10), "Dismiss/empty restore must not unlock")
        dismissUnavailablePaywall(app)
        app.libraryTab("Settings").tap()
        assertStatus("Not subscribed", in: app)
    }

    @MainActor
    func testActiveProAllowsPlayback() {
        let app = launch(state: "active")
        importFixture(app)
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 20))
        app.buttons["channel-0"].tap()
        XCTAssertTrue(app.buttons["closePlayer"].waitForExistence(timeout: 15))
        app.buttons["closePlayer"].tap()
    }

    @MainActor
    func testMovieAndM3UEpisodeDetailPlaybackRequirePro() {
        let app = launch(state: "inactive")
        importFixture(app); dismissUnavailablePaywall(app)
        for (tab, id) in [("Movies", "channel-4"), ("Series", "channel-5")] {
            app.libraryTab(tab).tap()
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 10)); app.buttons[id].tap()
            let play = app.buttons["detailPlay"]
            XCTAssertTrue(play.waitForExistence(timeout: 10)); play.tap()
            XCTAssertTrue(app.buttons["dismissSubscriptionPaywall"].waitForExistence(timeout: 10))
            XCTAssertFalse(app.buttons["closePlayer"].exists, "Detail Play must retain the shared subscription gate")
            app.buttons["dismissSubscriptionPaywall"].tap()
            XCTAssertTrue(play.waitForExistence(timeout: 5))
            app.buttons["detailContentActions"].tap()
            XCTAssertTrue(app.buttons["playFromBeginning"].waitForExistence(timeout: 5))
            app.buttons["playFromBeginning"].tap()
            XCTAssertTrue(app.buttons["dismissSubscriptionPaywall"].waitForExistence(timeout: 10))
            XCTAssertFalse(app.buttons["closePlayer"].exists, "Play from beginning must retain the shared subscription gate")
            app.buttons["dismissSubscriptionPaywall"].tap()
            app.navigationBars.buttons[tab].firstMatch.tap()
        }
    }

    @MainActor
    func testActiveProCanPlayFromMovieDetails() {
        let app = launch(state: "active")
        importFixture(app)
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 15))
        app.libraryTab("Movies").tap()
        XCTAssertTrue(app.buttons["channel-4"].waitForExistence(timeout: 10)); app.buttons["channel-4"].tap()
        XCTAssertTrue(app.buttons["detailPlay"].waitForExistence(timeout: 10)); app.buttons["detailPlay"].tap()
        XCTAssertTrue(app.buttons["closePlayer"].waitForExistence(timeout: 15))
        app.buttons["closePlayer"].tap()
        XCTAssertTrue(app.buttons["detailPlay"].waitForExistence(timeout: 5), "Player dismissal must return to details")
    }

    /// Uses the real published paywall, SDK and RevenueCat Test Store backend.
    /// Explicitly selected during integration validation, outside the offline regression suite.
    @MainActor
    func testLiveTestStorePurchaseRestoreAndPlayback() {
        let app = launch(state: nil)
        importFixture(app)
        let subscribe = app.buttons["Subscribe"].firstMatch
        XCTAssertTrue(subscribe.waitForExistence(timeout: 60), "Published RevenueCat paywall must load")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "$1.99")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "$3.99")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "$29.99")).firstMatch.exists)
        subscribe.tap()
        let purchase = app.alerts["Test Store Purchase"]
        XCTAssertTrue(purchase.waitForExistence(timeout: 10), "Only the no-money Test Store may be used here")
        XCTAssertTrue(purchase.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "com.erhan.harboriptv.pro.yearly")).firstMatch.exists)
        purchase.buttons["Cancel"].tap()
        XCTAssertTrue(subscribe.waitForExistence(timeout: 10), "Cancellation must leave paywall open")
        subscribe.tap()
        XCTAssertTrue(purchase.waitForExistence(timeout: 10))
        purchase.buttons["Test failed purchase"].tap()
        XCTAssertTrue(app.alerts.buttons["OK"].waitForExistence(timeout: 15))
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(subscribe.waitForExistence(timeout: 10), "Failure must not unlock or dismiss")
        subscribe.tap()
        XCTAssertTrue(purchase.waitForExistence(timeout: 10))
        purchase.buttons["Test valid purchase"].tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 45), "Real Test Store Pro entitlement must dismiss paywall")
        app.libraryTab("Settings").tap()
        assertStatus("Active", in: app)
        app.buttons["restorePurchases"].tap()
        XCTAssertTrue(app.alerts.staticTexts["Purchases restored."].waitForExistence(timeout: 30))
        app.alerts.buttons["OK"].tap()
        app.terminate()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 30))
        app.buttons["channel-0"].tap()
        XCTAssertTrue(app.buttons["closePlayer"].waitForExistence(timeout: 15), "Pro must survive process restart")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "RevenueCat-TestStore-Pro-playback"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["closePlayer"].tap()
    }

    @MainActor
    private func launch(state: String?) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-playlistSetup.completed", "NO"]
        if let state { app.launchEnvironment["HARBOR_SUBSCRIPTIONS_TEST_STATE"] = state }
        app.launchEnvironment["HARBOR_REVENUECAT_STORE"] = "test"
        app.launch()
        return app
    }

    @MainActor
    private func importFixture(_ app: XCUIApplication) {
        XCTAssertTrue(app.segmentedControls["sourceType"].waitForExistence(timeout: 15))
        app.segmentedControls["sourceType"].buttons["M3U"].tap()
        let name = app.textFields["playlistName"]
        name.tap(); name.typeText("Subscription test\n")
        let url = app.textFields["playlistURL"]
        url.tap(); url.typeText("http://127.0.0.1:18762/playlist.m3u\n")
        app.buttons["connectPlaylist"].tap()
    }

    @MainActor
    private func dismissUnavailablePaywall(_ app: XCUIApplication) {
        let close = app.buttons["dismissSubscriptionPaywall"]
        XCTAssertTrue(close.waitForExistence(timeout: 15))
        close.tap()
        XCTAssertTrue(app.buttons["channel-0"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func assertStatus(_ value: String, in app: XCUIApplication) {
        let status = app.descendants(matching: .any)["subscriptionStatus"].firstMatch
        // History/EPG sections can leave this lazy Settings row below the viewport.
        for _ in 0..<6 {
            if status.exists && status.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertTrue(status.label.contains("Easy IPTV Player Xtream & M3U"))
        XCTAssertEqual(status.value as? String, value)
    }
}
