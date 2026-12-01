# RevenueCat integration

Latest owner clarification — 1 December 2026: leave the RevenueCat-managed paywall, offers and prices as they are; experiments will come later. This supersedes proceeding with the lifetime-only paywall work in the release follow-up. No purchase/access logic or remote paywall publication changed. RevenueCat project/app display names and local app/Settings labels were cleaned up to match **Easy IPTV Player Xtream & M3U**; the existing published paywall retains its current content. See [privacy and naming acceptance](PRIVACY.md).

Historical commerce configuration checkpoint — 1 December 2026: the owner requested a **$24.99 USD lifetime purchase**, superseding the earlier $5 target and pricing deferral. App Store Connect now contains the non-consumable `com.erhan.harboriptv.lifetime` (Apple ID `6841524872`), with United States as the base country, $24.99 base price, automatic regional pricing, and all 175 storefronts selected. Its display name and description are localized for all 13 listing locales. At that configuration checkpoint, the product was **Prepare for Submission** and the task performed no review submission or release. The owner subsequently reported submitting the app; the included purchase products were not verified during documentation cleanup.

RevenueCat product `prod566e0cb1af` is attached to the existing `pro` entitlement and the `$rc_lifetime` package in offering `default`. The existing recurring products/packages and published subscription paywall remain in place. This configuration work does **not** establish a completed lifetime-only migration: the paywall and app purchase wording still need updating, a review screenshot is required, and Apple Sandbox purchase/restore/relaunch checks remain outstanding. No production code or access enforcement was changed by this storefront configuration task. The runtime behavior below describes the current integration, not a validated lifetime-only release.

Project `71ef2300`, entitlement `pro`, current offering `default`, paywall **EAZY Pro — Basic**. App Store bundle ID: `com.erhan.harboriptv`. Weekly, monthly and yearly subscriptions are $1.99, $3.99 and $29.99 USD in the US base storefront. No introductory offers. Matching RevenueCat Test Store products are attached to the same entitlement and packages. Apple subscriptions have Family Sharing enabled.

## Runtime behavior

The direct first-install connection form is preserved. A successful first import presents the published RevenueCat paywall. Closing it allows library browsing. Every playback start and resume in the shared coordinator requires an active `pro` entitlement; this covers Live TV, movies, series episodes and media remote controls.

Settings includes subscription status, View plans, Restore purchases and Manage subscription. Purchase/restore callbacks and the customer-info stream update access; a successful transaction without `pro` does not unlock playback. Closing/cancelling a paywall never grants access. Entitlement expiry (including a reported billing grace period) stops current playback and requires a fresh entitlement for resuming. Access refreshes on app activation and every five minutes during playback. A temporary network failure keeps an existing paid snapshot only until its known expiry. There is no app-owned persisted Pro boolean. Anonymous RevenueCat app-user IDs are used; playlist/provider URLs and credentials are not supplied to RevenueCat.

## Build configuration

`App/Subscriptions/RevenueCatConfiguration.swift` contains public SDK keys only. The standard Debug configuration uses Test Store by default. Set the Xcode scheme launch environment `HARBOR_REVENUECAT_STORE=appstore` to test Apple's sandbox instead. Release always compiles the Apple SDK key; environment values cannot select Test Store in Release. Only Debug and Release configurations remain after the 1 December 2026 player simplification.

Test Store and Apple SDK identity/cache storage use separate defaults domains. Apple-mode access also rejects Test Store entitlements. Test Store requires no Apple account and charges no real money. It validates the RevenueCat integration, not Apple StoreKit, Family Sharing, purchase approvals, billing retry or Apple-specific restore behavior. Recorded Test Store results do not establish Apple Sandbox acceptance. Earlier configuration records noted outstanding product review metadata/screenshots; the owner’s later app-submission report does not identify which products were included.

The SDK is pinned to `purchases-ios` **5.105.0** with both `RevenueCat` and `RevenueCatUI`. The project generator includes the dependency, new sources and localized `Subscriptions.strings`, so regenerating the project preserves this integration. SDK-owned privacy manifests are included by SwiftPM. RevenueCat purchase-history collection must be reflected in App Store privacy disclosures and the published privacy policy before release. No secret API key or Apple .p8 key is bundled.

## Validation

`PlaybackAccessTests` covers unknown/inactive access, paid cancellation before expiry, exact expiry, stale cached access, and non-expiring entitlements. `SubscriptionUITests` has two deterministic offline gate tests and one explicitly selected live Test Store test covering paywall loading, cancellation, purchase, restore and app restart. Existing catalog/setup UI tests explicitly use a Debug-only active fixture to keep billing network availability separate from importer validation.

For deterministic UI tests only, Debug accepts `HARBOR_SUBSCRIPTIONS_TEST_STATE=active` or `inactive`. These do not contact RevenueCat or create transactions. The override is compiled out of Release. Never use these fixtures as evidence that real purchases work.

Use a dedicated simulator/DerivedData directory for subscription tests while other chats work in the shared checkout. The live Test Store test selects the SDK's **Test valid purchase** action; it cannot approve an Apple payment.

The subscription UI fixture expects `Fixture` from `Scripts/fixture-server.py` to be served separately on `127.0.0.1:18762`. The existing importer suite continues to use port 18761. Before repeating the live purchase test, use a fresh simulator installation (or fresh RevenueCat test identity), since an already active Pro customer correctly skips the paywall.

Historical integration evidence (before CarPlay removal), verified on 29 November 2026 with Xcode 27.2, iOS 27.2 and the dedicated Harbor-Subscriptions simulator:

- 53 core tests passed, including the four access/expiry tests.
- All 3 subscription UI tests passed. The live test loaded the published paywall, checked all three prices and the selected yearly product, cancelled a purchase, simulated failure, completed a real RevenueCat Test Store purchase, restored it, restarted the app and entered playback. The offline test confirmed that dismissal and an empty restore never unlock playback.
- Debug build-for-testing and the arm64 simulator `CarPlayRelease` build passed.
- The production CarPlay binary contains the Apple SDK key and contains neither this project's Test Store key nor the UI-test override environment name.
- Subscription strings validated across 11 languages. A generated project in a separate temporary directory retained the SDK dependency, resources, Swedish locale and production CarPlay configuration.

Artifacts: `/tmp/harbor-revenuecat-build/SubscriptionsVerified.xcresult`, `/tmp/harbor-revenuecat-core-tests.log`, `/tmp/harbor-revenuecat-release-build.log`. These establish SDK/Test Store behavior and compilation, not Apple Sandbox billing or physical vehicle behavior.

References: [RevenueCat SDK](https://github.com/RevenueCat/purchases-ios/tree/5.105.0), [paywall callbacks](https://www.revenuecat.com/docs/tools/paywalls/displaying-paywalls), [Test Store vs. Apple Sandbox](https://www.revenuecat.com/docs/test-and-launch/sandbox).

## Release-readiness follow-up — 1 December 2026

[Release readiness](RELEASE-READINESS.md) distinguishes the configured $24.99 lifetime product from the unfinished runtime/paywall migration and Apple purchase validation. The current documentation review changes no products, offerings, access checks or purchase UI. Older engineering-rule text still records a $5/deferred target; reconcile the commercial scope explicitly when starting that migration.
