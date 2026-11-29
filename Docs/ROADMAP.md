# iOS refactoring progress

Updated: 29 November 2026. The provider remains the source of truth. Each phase must be validated before starting the next; the later phases below have not started.

## Current status

Phases 1–4 are complete and validated. Two phases remain: Phase 5 (premium details and artwork) and Phase 6 (performance and final regression). Neither remaining phase has started.

| Phase | Status | Delivered scope / remaining work |
| --- | --- | --- |
| 1. Provider integrity | Complete | Defensive parsing; original URLs, declared containers, raw IDs and source ordering preserved; malformed optional data tolerated; valid content retained after failed/incomplete refreshes. |
| 2. Database and catalogue caching | Complete | Encrypted SQLite catalogue/episode persistence, indexed bounded reads, transactional replacement, playlist isolation, freshness policies, offline reuse and last-good refresh retention. |
| 3. Shared category navigation and state | Complete | One reusable searchable selector for Live TV, Movies and Series; scoped selection/query/row bookmarks; restart recovery and cancellable category search. Phase 4 subsequently refines the selector's presentation. |
| 4. Native browsing layouts | Complete | Live TV list; all Movie/Series categories in a lazy vertical list; horizontal previews capped at 20; complete-category grids in 100-item pages; 2:3 posters; bounded artwork reuse; removed playlist-name row; circular category control with X dismissal and scroll-to-category selection. Prominent system-blue styling replaces the faint outline and has passed Light/Dark verification. |
| 5. Premium details and artwork | Not started | Shared movie/series details, cinematic provider backdrop/poster fallback, defensive safe metadata mapping, prominent playback, ordered seasons/episodes, consistent episode thumbnails, and detail/backdrop/thumbnail caching. |
| 6. Performance and final regression | Not started | Comparable device measurements, large-provider stress tests, slow/offline/failure recovery, cache limits and isolation, cancellation, playback/CarPlay regressions, and final iPhone/iPad Light/Dark, rotation, accessibility and localization checks. |

## Phase 4 decisions already implemented

- Every supplied Movie/Series category stays vertically navigable in original order, including empty and duplicate categories. There are no category batch buttons.
- Only needed rows hydrate preview content, with a maximum of 20 original records per row. Offscreen rows cancel obsolete work and release preview records.
- Show All retains the complete category and incrementally reads 100 records at a time; previews never limit imports or search coverage.
- The same circular category control serves all three sections. Its list closes through X or selection. Movie/Series selection scrolls to the chosen shelf; Live TV retains its channel-filter behavior.
- Styling uses native controls, system fonts and semantic colors. The opener now uses the system-blue prominent style for visibility in both appearances; custom red styling is removed.
- Browsing and grid bookmarks remain playlist/content-kind scoped. Same-generation return navigation preserves the installed scroll position; refreshed generations invalidate positional bookmarks.
- Logos and posters share bounded decoded/HTTP image caches. Broader detail/backdrop/episode artwork work remains in Phase 5.

## Validation and boundaries

The latest completed checks include **121 core tests** and **seven distinct phone UI scenarios** across the focused browsing acceptance/regression runs. They cover 20-item previews, full Show All access, source order, 10,000-category navigation, artwork request reuse, cold/deep restoration, earlier-page access, independent section selection, Series navigation and appearance. **Four distinct iPad UI scenarios pass** across the acceptance and final contrast runs: large-category navigation, complete-category/cold-restart access, Series/episode/search navigation, and portrait/landscape Light/Dark appearance. The final stronger-blue appearance and corrected fixture teardown pass as well.

Debug, CarPlay, Release and CarPlayRelease builds passed for the browsing implementation. The final contrast-only change also passes Debug and CarPlay builds and Light/Dark visual inspection. A signed circular-control build was installed and launched over Wi-Fi on iPhone 12 Pro without uninstalling or resetting saved data; the stronger-blue signed update has also been installed and launched without resetting saved data.

There is no EPG service yet. EPG fetching/display/caching must be explicitly planned rather than described as completed. Initial imports still materialize a requested content kind; scoped substring search and deep database OFFSET traversal retain the limits documented in [PERSISTENCE.md](PERSISTENCE.md). The current product manages one saved connection; isolation tests do not imply a new multi-playlist management UI. Simulator/signature checks do not establish physical vehicle video/audio playback. Synthetic desktop timings do not establish iOS FPS, startup-time or device-memory improvements.

Architecture: [persistence](PERSISTENCE.md), [shared browsing state](BROWSING.md), [native layouts](LAYOUTS.md). Detailed results, known warnings and temporary evidence paths: [validation](VALIDATION.md).

Phase 5 requires the next approval; it is not authorized by updating this document.
