# Privacy declarations and display-name cleanup — 1 December 2026

The owner requested release items 1 and 3, then clarified that RevenueCat manages the paywall and explicitly deferred paywall/offer changes and experiments. The existing published paywall, packages, prices and purchase/access logic are retained. The separate request to remove CarPlay branding and use the current App Store name is included.

## App-owned required-reason APIs

`App/Resources/PrivacyInfo.xcprivacy` now declares the actual app-owned uses below. Reason definitions were checked against Apple's current `NSPrivacyAccessedAPITypeReasons` documentation, including its public documentation JSON, before editing the manifest.

| Category | Reason | Actual use |
| --- | --- | --- |
| User defaults | `CA92.1` | Setup completion, appearance and app-private RevenueCat defaults domains. No shared App Group or managed-device defaults. |
| File timestamps | `C617.1` | Artwork cache directory modification dates and downloaded-file metadata inside the app's own cache/temporary container. |
| System boot time | `35F9.1` | Elapsed playback seek deadlines and checkpoint throttling using `ProcessInfo.systemUptime`. Boot time/uptime values are not uploaded. |

No disk-space or keyboard-list reason is invented for app code that does not use those covered APIs. SQLite's internal page budget is not a device free-space measurement.

## Collected data and store responses

The app uses RevenueCat-generated anonymous customer IDs. It does not configure a custom identified user, email/name/phone attributes, advertising identifiers, attribution collection, Firebase or another analytics SDK. The live RevenueCat Integrations page, filtered to **Active / All types** with no search, reports no matching integrations.

| Data | Purposes | Linked to identity | Tracking |
| --- | --- | --- | --- |
| Purchase history | App functionality and analytics | No | No |
| Product interaction | Analytics | No | No |

Purchase history supports receipt/entitlement checks and RevenueCat's purchase dashboard. The pinned RevenueCatUI source automatically records paywall impressions and closes; its event serialization includes purchase initiation/cancellation/errors and paywall/package context. Product-interaction disclosure covers this existing paywall analytics behavior. This is distinct from local channel browsing, searches, favourites and playback history, which are not sent to RevenueCat. Provider/account credentials are not passed to the purchase SDK.

The anonymous/unlinked purchase classification follows RevenueCat's current Apple App Privacy guidance and its bundled manifest. Applying the same classification to paywall interactions is based on their use of the same anonymous SDK identity, the absence of identity attributes and the verified absence of active external integrations. Any future identified login, attribution integration or diagnostics/analytics configuration change needs a fresh disclosure review.

The SDK's optional diagnostics default to disabled. Pinned SDK source states remote enablement requires the developer's request or explicit approval; this task enables neither local nor remote diagnostics. No crash/performance collection is added to the app.

Both data types and their purposes/linkage/tracking answers have been saved in App Store Connect for app `6840588035`. The preview shows **Data Not Linked to You: Purchases, Usage Data**. The account owner completed the final publication agreement in the browser. The App Store Connect status was then independently verified as published; no app-review submission was performed. The existing privacy-policy URL remains in place pending the separately approved EASY-specific page.

## Dependency boundary

The built app includes the pinned RevenueCat SDK's manifest: app-private defaults and unlinked, non-tracking purchase history for functionality. The app manifest additionally records purchase analytics and automatic paywall interactions, so relying only on the SDK's minimal declaration is avoided.

The pinned dynamic MobileVLCKit 3.6.0 distribution has no `PrivacyInfo.xcprivacy` in its framework bundle/artifact. Its imported symbols include `NSUserDefaults`, `mach_absolute_time`, `stat`/`fstat`/`fstatat`/`lstat` and `fstatfs`. Imports alone do not prove every code path is exercised or establish an approved reason. The app-owned manifest cannot substitute for the framework's own required-reason declarations. Vendor framework privacy packaging remains a release gate; this task does not alter/re-sign the third-party binary or fabricate vendor declarations. This is separate from the completed app-owned declarations and store data answers.

## Naming scope

RevenueCat project `71ef2300` and App Store app entry `app32c00cba91` were renamed to **Easy IPTV Player Xtream & M3U**, matching App Store Connect. The dashboard reported successful project/app updates. Their technical identifiers, SDK keys and bundle identifier remain unchanged. The paywall itself was inspected and exited without editing or publishing it.

The app's base/localized display names and local-network permission text now use that same name. Local Settings purchase-status labels and app attribution use the new brand; the footer retains its existing Pro/subscription meaning without EAZY branding. An unused parked-iPhone/CarPlay purchase string was removed from all eleven subscription translation tables after confirming it had no source callers. Historical reference/provenance documentation and technical identifiers retain their original names.

## Validation

All 23 changed plist/string resource files pass `plutil` validation. All ten localized display-name tables match the App Store name; all eleven subscription tables contain the updated footer key and omit obsolete parked text. Existing setup/settings localization checks pass for 143 keys across ten languages. Debug/Release billing-key isolation checks pass, as does `git diff --check`.

Debug simulator and unsigned device Release builds pass, with only the existing AppIntents metadata-extraction warning. Built Debug/Release app resources are checked against the source declaration and display name. The RevenueCat manifest is bundled; the VLC framework issue above remains open. No distribution upload or app-review submission is included.

The phone Settings/appearance/restart scenario passes in 62.5 seconds. The locked-playback/empty-restore test initially passed its playback/restore checks but failed its final status lookup because history/EPG sections left that lazy row below the viewport. Captured hierarchy confirmed the new application display name and the offscreen status section. The test helper now scrolls to reveal the status row and also verifies its new brand label; the complete rerun passes in 34.9 seconds. No purchase logic was changed to fix this test. Evidence is outside the checkout in `/tmp/easy-iptv-release-privacy/Phone.xcresult` and `PhoneVerified.xcresult`; the initial failed case is excluded from acceptance.

## Primary references

- [Apple required-reason API declarations](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api)
- [Apple approved API reasons](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons)
- [Apple App Privacy definitions](https://developer.apple.com/app-store/app-privacy-details/)
- [RevenueCat Apple App Privacy guidance](https://www.revenuecat.com/docs/platform-resources/apple-platform-resources/apple-app-privacy)
- [RevenueCat automatic paywall impressions](https://www.revenuecat.com/docs/getting-started/tracking-custom-paywall-impressions)
- Pinned `purchases-ios` 5.105.0 source: `Sources/PrivacyInfo.xcprivacy`, `Sources/Purchasing/Configuration.swift`, `RevenueCatUI/PaywallView.swift`, `RevenueCatUI/Purchasing/PaywallEventTracker.swift` and `Sources/Paywalls/Events/Networking/EventsRequest+Paywall.swift`.
