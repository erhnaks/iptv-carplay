# iOS refactoring progress

Updated: 1 December 2026. The provider remains the source of truth. Each phase must be validated before starting the next.

## Product direction

Release as **EASY IPTV Player**, an independent brand. Fast startup, efficient resource use, stable playback and clear native controls come first. Keep favourites/history additions compact; do not add decorative effects or expand into an ornate media hub. Native reference code is engineering evidence, not release branding or permission to reuse another product's public promises/pages.

## Current status

The owner reports submission for App Review on 1 December 2026. This does not establish approval or complete Phase 6 device acceptance; see [release status](RELEASE-READINESS.md).

The owner requested a simple iPhone/iPad IPTV player on 1 December 2026. CarPlay and its video experiments are removed; [current removal scope and validation](PLAYER-SIMPLIFICATION.md) supersede historical CarPlay acceptance below. Phases 1–5 remain the browsing/cache baseline.

The 1 December follow-up prioritizes simple VLC playback. The later [commerce record](SUBSCRIPTIONS.md) configures a $24.99 lifetime product, while the runtime/paywall migration remains unfinished and existing access checks remain in force. The bounded maintenance slice removes eager VLC creation, redundant playback publications and duplicate cleanup within the existing owners; it does not complete Phase 6 device-performance acceptance. See [maintenance audit](PLAYER-SIMPLIFICATION.md#vlc-maintenance-follow-up--1-december-2026).

Phases 1–5 are complete and validated. The owner requested Phase 5 continuation on 30 November 2026. Full Phase 6 device-performance/release acceptance remains open; focused EPG/watch-progress regressions do not complete it.

EPG and watch progress were subsequently delivered on 1 December; their recorded checkpoint was **171 core tests** with focused phone/iPad simulator checks. See [EPG](EPG.md), [watch progress](WATCH-PROGRESS.md) and [release status](RELEASE-READINESS.md). Favourites, saved favourite ordering, context menus and scoped history removal were subsequently approved and implemented; see [library controls](LIBRARY-CONTROLS.md) for current acceptance and limits.

| Phase | Status | Delivered scope / remaining work |
| --- | --- | --- |
| 1. Provider integrity | Complete | Defensive parsing; original URLs, declared containers, raw IDs and source ordering preserved; malformed optional data tolerated; valid content retained after failed/incomplete refreshes. |
| 2. Database and catalogue caching | Complete | Encrypted SQLite catalogue/episode persistence, indexed bounded reads, transactional replacement, playlist isolation, freshness policies, offline reuse and last-good refresh retention. |
| 3. Shared category navigation and state | Complete | One reusable searchable selector for Live TV, Movies and Series; scoped selection/query/row bookmarks; restart recovery and cancellable category search. Phase 4 subsequently refines the selector's presentation. |
| 4. Native browsing layouts | Complete | Live TV list; all Movie/Series categories in a lazy vertical list; horizontal previews capped at 20; complete-category grids in 100-item pages; 2:3 posters; bounded artwork reuse; removed playlist-name row; circular category control with X dismissal and scroll-to-category selection. Prominent system-blue styling replaces the faint outline and has passed Light/Dark verification. |
| 5. Premium details and artwork | Complete | Shared provider-artwork details, safe supplied metadata, original-source playback, ordered paged episodes, six-hour encrypted movie details, shared series-info snapshots and bounded account-scoped artwork reuse. |
| 6. Performance and final regression | Open | Comparable device measurements, large-provider stress tests, slow/offline/failure recovery, cache limits and isolation, cancellation, iPhone/iPad playback regressions, and final iPhone/iPad Light/Dark, rotation, accessibility and localization checks. |

Latest bounded performance maintenance records **186 core tests** and focused phone/iPad simulator regressions; see [PERFORMANCE.md](PERFORMANCE.md). These supersede the earlier suite counts as the latest full-core checkpoint, while physical-device performance remains open.

## Historical Phase 5 acceptance

137 core tests pass. Focused runs establish seven distinct phone and six distinct iPad scenarios, including safe details, failure/offline retention, all 205 ordered episodes through one provider response, deep-grid return, artwork reuse/isolation, appearance/rotation/Dynamic Type and subscription gates. Debug, Release, CarPlay and CarPlayRelease pass; all signed device variants pass strict signing/profile checks and both CarPlay variants retain video entitlement. See [DETAILS.md](DETAILS.md) and [VALIDATION.md](VALIDATION.md) for exact bundles, intermediate failures and practical limits. The phase remains local; TestFlight 1.0 (1) is the earlier build.

## Phase 4 decisions already implemented

- Every supplied Movie/Series category stays vertically navigable in original order, including empty and duplicate categories. There are no category batch buttons.
- Only needed rows hydrate preview content, with a maximum of 20 original records per row. Offscreen rows cancel obsolete work and release preview records.
- Show All retains the complete category and incrementally reads 100 records at a time; previews never limit imports or search coverage.
- The same circular category control serves all three sections. Its list closes through X or selection. Movie/Series selection scrolls to the chosen shelf; Live TV retains its channel-filter behavior.
- Styling uses native controls, system fonts and semantic colors. The opener now uses the system-blue prominent style for visibility in both appearances; custom red styling is removed.
- Browsing and grid bookmarks remain playlist/content-kind scoped. Same-generation return navigation preserves the installed scroll position; refreshed generations invalidate positional bookmarks.
- Logos and posters share bounded decoded/HTTP image caches. Phase 5 subsequently extends reuse to details/backdrops/episode thumbnails and adds account isolation.

## Phase 4 validation and continuing boundaries

At the Phase 4 checkpoint, completed checks included **121 core tests** and **seven distinct phone UI scenarios** across the focused browsing acceptance/regression runs. They cover 20-item previews, full Show All access, source order, 10,000-category navigation, artwork request reuse, cold/deep restoration, earlier-page access, independent section selection, Series navigation and appearance. **Four distinct iPad UI scenarios pass** across the acceptance and final contrast runs: large-category navigation, complete-category/cold-restart access, Series/episode/search navigation, and portrait/landscape Light/Dark appearance. The final stronger-blue appearance and corrected fixture teardown pass as well.

Debug, CarPlay, Release and CarPlayRelease builds passed for the browsing implementation. The final contrast-only change also passes Debug and CarPlay builds and Light/Dark visual inspection. A signed circular-control build was installed and launched over Wi-Fi on iPhone 12 Pro without uninstalling or resetting saved data; the stronger-blue signed update has also been installed and launched without resetting saved data.

At the Phase 4 checkpoint EPG was not implemented. It has since been delivered with independent guide refresh; see [EPG.md](EPG.md). Initial imports still materialize a requested content kind; scoped substring search and deep database OFFSET traversal retain the limits documented in [PERSISTENCE.md](PERSISTENCE.md). The current product manages one saved connection; isolation tests do not imply a new multi-playlist management UI. Simulator/signature checks do not establish physical-device playback or resource performance. Removed-platform results above remain historical. Synthetic desktop timings do not establish iOS FPS, startup-time or device-memory improvements.

Architecture: [persistence](PERSISTENCE.md), [shared browsing state](BROWSING.md), [native layouts](LAYOUTS.md). Detailed results, known warnings and temporary evidence paths: [validation](VALIDATION.md).

Phase 5 continuation was requested by the owner on 30 November 2026. Its code audit, controlled plan, cache policy and acceptance record are in [DETAILS.md](DETAILS.md). Phase 6 remains outside this slice.
