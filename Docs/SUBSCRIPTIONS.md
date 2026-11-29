# RevenueCat integration

Project `71ef2300`, entitlement `pro`, current offering `default`, paywall **EAZY Pro — Basic**. App Store bundle ID: `com.erhan.harboriptv`. Weekly, monthly and yearly subscriptions are $1.99, $3.99 and $29.99 USD in the US base storefront. No introductory offers. Matching RevenueCat Test Store products are attached to the same entitlement and packages. Apple subscriptions have Family Sharing enabled.

## Runtime behavior

The direct first-install connection form is preserved. A successful first import presents the published RevenueCat paywall. Closing it allows library browsing. Every playback start and resume in the shared coordinator requires an active `pro` entitlement; this covers phone playback, series episodes, diagnostics, CarPlay and remote playback controls. CarPlay shows an instruction to subscribe/restore on the iPhone while safely parked, rather than a purchase flow in the vehicle. CarPlay capability checks and playback preparation remain in place.

Settings includes subscription status, View plans, Restore purchases and Manage subscription. Purchase/restore callbacks and the customer-info stream update access; a successful transaction without `pro` does not unlock playback. Closing/cancelling a paywall never grants access. Entitlement expiry (including a reported billing grace period) stops current playback and requires a fresh entitlement for resuming. Access refreshes on app activation, CarPlay connection and every five minutes during playback, including background CarPlay sessions. A temporary network failure keeps an existing paid snapshot only until its known expiry. There is no app-owned persisted Pro boolean. Anonymous RevenueCat app-user IDs are used; playlist/provider URLs, credentials and car preferences are not supplied to RevenueCat.

## Build configuration

`App/Subscriptions/RevenueCatConfiguration.swift` contains public SDK keys only. The standard Debug configuration uses Test Store by default. The custom CarPlay configuration uses the Apple SDK key: Xcode compiles SwiftPM dependencies as Release for this configuration even though the app defines DEBUG, and the SDK intentionally crashes with a Test Store key in that case. Set the Xcode scheme launch environment `HARBOR_REVENUECAT_STORE=appstore` to test Apple's sandbox instead. Release always compiles the Apple SDK key; environment values cannot select Test Store in Release. The CarPlay scheme archives/profiles with `CarPlayRelease` (production key, CarPlay entitlement and no DEBUG overrides), while its development launch still uses `CarPlay` with the Apple SDK key.

Test Store and Apple SDK identity/cache storage use separate defaults domains. Apple-mode access also rejects Test Store entitlements. Test Store requires no Apple account and charges no real money. It validates the RevenueCat integration, not Apple StoreKit, Family Sharing, purchase approvals, billing retry or Apple-specific restore behavior. Finish Apple Sandbox testing before release; the App Store products still need review metadata/screenshots and submission alongside the initial app version.

The SDK is pinned to `purchases-ios` **5.105.0** with both `RevenueCat` and `RevenueCatUI`. The project generator includes the dependency, new sources and localized `Subscriptions.strings`, so regenerating the project preserves this integration. SDK-owned privacy manifests are included by SwiftPM. RevenueCat purchase-history collection must be reflected in App Store privacy disclosures and the published privacy policy before release. No secret API key or Apple .p8 key is bundled.

## Validation

`PlaybackAccessTests` covers unknown/inactive access, paid cancellation before expiry, exact expiry, stale cached access, and non-expiring entitlements. `SubscriptionUITests` has two deterministic offline gate tests and one explicitly selected live Test Store test covering paywall loading, cancellation, purchase, restore and app restart. Existing catalog/setup UI tests explicitly use a Debug-only active fixture to keep billing network availability separate from importer validation.

For deterministic UI tests only, Debug accepts `HARBOR_SUBSCRIPTIONS_TEST_STATE=active` or `inactive`. These do not contact RevenueCat or create transactions. The override is compiled out of Release. Never use these fixtures as evidence that real purchases work.

Use a dedicated simulator/DerivedData directory for subscription tests while other chats work in the shared checkout. The live Test Store test selects the SDK's **Test valid purchase** action; it cannot approve an Apple payment.

The subscription UI fixture expects `Fixture` from `Scripts/fixture-server.py` to be served separately on `127.0.0.1:18762`. The existing importer suite continues to use port 18761. Before repeating the live purchase test, use a fresh simulator installation (or fresh RevenueCat test identity), since an already active Pro customer correctly skips the paywall.

Verified on 29 November 2026 with Xcode 27.2, iOS 27.2 and the dedicated Harbor-Subscriptions simulator:

- 53 core tests passed, including the four access/expiry tests.
- All 3 subscription UI tests passed. The live test loaded the published paywall, checked all three prices and the selected yearly product, cancelled a purchase, simulated failure, completed a real RevenueCat Test Store purchase, restored it, restarted the app and entered playback. The offline test confirmed that dismissal and an empty restore never unlock playback.
- Debug build-for-testing and the arm64 simulator `CarPlayRelease` build passed.
- The production CarPlay binary contains the Apple SDK key and contains neither this project's Test Store key nor the UI-test override environment name.
- Subscription strings validated across 11 languages. A generated project in a separate temporary directory retained the SDK dependency, resources, Swedish locale and production CarPlay configuration.

Artifacts: `/tmp/harbor-revenuecat-build/SubscriptionsVerified.xcresult`, `/tmp/harbor-revenuecat-core-tests.log`, `/tmp/harbor-revenuecat-release-build.log`. These establish SDK/Test Store behavior and compilation, not Apple Sandbox billing or physical vehicle behavior.

References: [RevenueCat SDK](https://github.com/RevenueCat/purchases-ios/tree/5.105.0), [paywall callbacks](https://www.revenuecat.com/docs/tools/paywalls/displaying-paywalls), [Test Store vs. Apple Sandbox](https://www.revenuecat.com/docs/test-and-launch/sandbox).
