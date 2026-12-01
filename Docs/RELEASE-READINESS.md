# Release status

**Submitted for App Review — owner-reported, 1 December 2026.** The owner reported submission before this documentation cleanup. No live App Store Connect inspection was performed here; the submitted build number, review status, included purchase products, approval and public release are not independently established.

## Current source and recorded evidence

| Area | Current record |
| --- | --- |
| Identity | EASY IPTV Player brand; listing/localized display name **Easy IPTV Player Xtream & M3U**. Bundle identifier remains `com.erhan.harboriptv`. Checked-in project defaults are **1.0 (2)**; these do not identify the submitted archive. |
| Product | iPhone/iPad VLC player, one saved M3U/Xtream connection, provider-ordered browsing/details, local favourites/history and independent EPG. CarPlay/receiver experiments are removed. |
| Validation | Latest recorded full core suite: **186 tests** (154 XCTest + 32 Swift Testing), focused phone/iPad regressions, Debug simulator build and unsigned Release compilation. See [performance acceptance](PERFORMANCE.md) and [validation history](VALIDATION.md); these are earlier results, not tests rerun for this cleanup. |
| Billing | Existing `pro` access enforcement and RevenueCat-managed paywall/offers remain. The owner deferred paywall experiments. Lifetime configuration is a separate dated checkpoint, not proof of a lifetime-only migration or inclusion in the submission. See [subscriptions](SUBSCRIPTIONS.md). |
| Privacy and naming | App-owned required-reason declarations and published store privacy answers are recorded in [privacy/name acceptance](PRIVACY.md). Current source links to EASY-specific privacy and terms paths on the existing website; no public-page verification was repeated here. |
| Store copy/media | The localized player listing and delivered phone/iPad graphics are recorded in [App Store evidence](AppStore/README.md). Earlier Prepare for Submission observations describe their original checkpoints. |

## Remaining engineering evidence

Submission does not itself establish final physical-device performance, representative large-provider memory/scrolling behavior, or Apple Sandbox purchase/restore acceptance. These remain documented separately from review status in the [roadmap](ROADMAP.md), [performance limits](PERFORMANCE.md) and [billing record](SUBSCRIPTIONS.md).

The earlier privacy audit records missing vendor privacy packaging in the pinned VLC artifact. Its resolution in the submitted distribution archive is not documented here. Exact shipped-binary license/source-material acceptance also remains bounded by [dependency provenance](DEPENDENCIES.md). Preserve these evidence limits until actual archive/vendor results are recorded.

## Historical audit

The [pre-submission readiness audit](Archive/RELEASE-READINESS-2026-12-01.md) retains original findings and the library-control plan. Later privacy/name work, validation-script fixes, version changes and the owner-reported submission supersede its next-step recommendations. Do not read that audit's old missing-form or upload findings as a current account inspection.

This cleanup changes repository documentation and unused artifacts only. It makes no app, billing, store-account or public-site changes.
