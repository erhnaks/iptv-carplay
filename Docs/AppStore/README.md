# App Store copy and screenshots

## Current player listing — 1 December 2026

The owner selected **Easy IPTV Player Xtream & M3U** (29 characters) and **Simple setup. Tap play. Watch.** (30 characters). Name, subtitle, promotional text, description and keywords were saved in App Store Connect version 1.0 across all 13 existing localizations. Every localized subtitle uses 30 characters. All five fields were compared with intended values after reloading the relevant pages; all matched. The version remains Prepare for Submission. No review submission, release, billing, build or media change was made.

`metadata-player-draft.json` retains the saved English copy. `metadata-player-verification-2026-12-01.json` records all 13 locales, translated subtitles, field lengths and verification. `screenshots-player-brief.json` now records the delivered media set. On 1 December, six new iPhone screenshots, one required iPad image and matching universal header/search artwork were placed across all 13 localizations. English US screenshots inherit the primary English set. See `media-player-verification-2026-12-01.json` for saved asset IDs, reload verification and external editable/download paths. The version remains unsubmitted.

Positioning: a simple iPhone/iPad player for the customer's own Xtream connection or M3U playlist, with M3U8 stream playback. Direct HLS manifests are rejected by playlist import; do not imply a separate direct-M3U8 setup mode. See `App/Core/PlaylistService.swift` and the existing HLS-rejection coverage in `Tests/CoreTests/PlaylistTests.swift`.

The saved copy includes the current subscription disclosure because playback still requires Pro. The intended lifetime purchase remains deferred; do not publish a price or a pay-once/no-subscription claim before that migration is implemented and validated. The updated public text fields contain no CarPlay or EAZY references. The planned screenshot headlines contain no removed-platform claims.

Capture actual current app UI with a dedicated simulator and synthetic, rights-cleared content. Keep captures, compositions and exports outside the checkout. The delivered graphics use actual captures from two dedicated simulator capture scenarios, with a synthetic provider, original demo artwork/video and a disposable source copy. Both scenarios passed on iPhone 18 Pro and iPad Pro 13-inch. This is capture evidence, not device performance or real billing evidence. Caption translations reuse English app UI; text and layout remain editable through the packaged JSON and Swift renderer.

Main version screenshot/header/search placements are replaced. Before submission, review any separately managed custom product pages or app previews; align the app's displayed brand, icon and paywall naming; and check that support/privacy/terms pages cover the new brand. Current localized display names still say EAZY IPTV, and the icon source is `App/AppIcon.icon/Assets/wheel-play.svg`; review its visual branding before capture. This metadata task does not change production code, billing or account capabilities.

## Historical records

The dated 29 November JSON records and `metadata.json` capture the previous App Store Connect draft and its verification. They are historical evidence, not current product metadata.

On 1 December 2026 the owner removed CarPlay from the source project. These older drafts and the concepts under `output/app-store/luxury-v1` still contain the previous name and CarPlay claims. Do not submit or reuse them as current marketing. No App Store Connect metadata, App ID capabilities, uploaded builds or live subscriptions were changed by the local source cleanup.

See [current source scope and validation](../PLAYER-SIMPLIFICATION.md). New store copy and screenshots must reflect the iPhone/iPad player before a future submission.

On the owner’s follow-up, the iPad set was expanded to six ordered images per localization at 2064 × 2752. All 13 localized iPad sets were reloaded and verified. The downloadable package and editable renderer include the full iPad sequence.
