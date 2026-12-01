# App Store copy and screenshots

## Current player listing — 1 December 2026

The owner selected **Easy IPTV Player Xtream & M3U** (29 characters) and **Simple setup. Tap play. Watch.** (30 characters). Name, subtitle, promotional text, description and keywords were saved in App Store Connect version 1.0 across all 13 existing localizations. Every localized subtitle uses 30 characters. All five fields were compared with intended values after reloading the relevant pages; all matched. The version remains Prepare for Submission. No review submission, release, billing, build or media change was made.

`metadata-player-draft.json` retains the saved English copy. `metadata-player-verification-2026-12-01.json` records all 13 locales, translated subtitles, field lengths and verification. `screenshots-player-brief.json` remains a production brief; it is not a set of new storefront images. Previously uploaded media still needs replacement before submission.

Positioning: a simple iPhone/iPad player for the customer's own Xtream connection or M3U playlist, with M3U8 stream playback. Direct HLS manifests are rejected by playlist import; do not imply a separate direct-M3U8 setup mode. See `App/Core/PlaylistService.swift` and the existing HLS-rejection coverage in `Tests/CoreTests/PlaylistTests.swift`.

The saved copy includes the current subscription disclosure because playback still requires Pro. The intended lifetime purchase remains deferred; do not publish a price or a pay-once/no-subscription claim before that migration is implemented and validated. The updated public text fields contain no CarPlay or EAZY references. The planned screenshot headlines contain no removed-platform claims.

Capture actual current app UI with a dedicated simulator and synthetic, rights-cleared content. Keep captures, compositions and exports outside the checkout. The screenshot brief is a production plan, not a set of captured or upload-ready images. Existing UI tests already create screenshot attachments, but those acceptance captures are not automatically storefront assets.

Before submission, replace all old screenshots and previews in every localization/custom product page; review existing header assets; align the app's displayed brand, icon and paywall naming; and check that support/privacy/terms pages cover the new brand. Current localized display names still say EAZY IPTV, and the icon source is `App/AppIcon.icon/Assets/wheel-play.svg`; review its visual branding before capture. This metadata task does not change production code, billing or account capabilities.

## Historical records

The dated 29 November JSON records and `metadata.json` capture the previous App Store Connect draft and its verification. They are historical evidence, not current product metadata.

On 1 December 2026 the owner removed CarPlay from the source project. These older drafts and the concepts under `output/app-store/luxury-v1` still contain the previous name and CarPlay claims. Do not submit or reuse them as current marketing. No App Store Connect metadata, App ID capabilities, uploaded builds or live subscriptions were changed by the local source cleanup.

See [current source scope and validation](../PLAYER-SIMPLIFICATION.md). New store copy and screenshots must reflect the iPhone/iPad player before a future submission.
