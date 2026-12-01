# Performance maintenance — 1 December 2026

The owner requested code, SQL and data-read review with bottleneck fixes. This is bounded maintenance of the approved catalogue, guide and browsing owners, not a new architecture or layout phase. Existing uncommitted UI/library-control changes are preserved.

## Audit and controlled sequence

1. Catalogue replacement: `resource_lookup` has a `(generation,item,ordinal)` primary key, but its foreign key targets `(generation,ordinal)`. Deleting each item searches all resources in its generation. Add the missing child-key index for existing and new databases, then test upgrade, cascades and rollback.
2. Catalogue reads: repeated search pages rerun the same full count; category previews count the same memberships on return. Reuse only a bounded number of generation/category/query totals. Keep active-generation validation, exact localized substring semantics, provider order and bounded payload reads. Deep OFFSET traversal remains a known limit.
3. Storage-unavailable fallback: category paging builds a complete matching channel array before slicing it. Slice indexed category offsets directly for unfiltered reads; retain only the requested page while counting search matches. Preserve total/offset semantics and cancellation.
4. EPG: the window query includes encrypted payloads for all remaining programmes before ranking. Select current/next ordinals with indexed seeks for each requested channel in one bounded batch; hydrate at most two records per channel. Preserve earliest start/source-ordinal tie rules, overlap handling and time boundaries.
5. Validate focused regressions and the full core suite, compare identical synthetic desktop workloads, then build Debug/Release and run relevant simulator browsing/cache/EPG checks. Physical-device performance remains separate acceptance.
6. A tablet regression exposed restored shelf controls obscured by the fixed search field. Validate the saved bookmark flow, align category restoration to the top within the existing owner, and strengthen the native UI scenario to require visible category controls.

Existing architecture already keeps SQL, parsing and image decoding off the UI actor, uses prepared transactional bulk inserts, atomic catalogue promotion, indexed membership joins, bounded visible pages, lazy 20-poster previews, request coalescing and account-scoped artwork caches. No new service or dependency is needed. The available native NextGen reference was inspected read-only (`CatalogBrowseIndexesSQLiteMigration` and `SQLiteProviderImportRepository`); its additive scoped indexes and transactional promotion are consistent with this approach. No reference user data or private SDK was accessed.

## Baseline evidence

Baseline core suite: 147 XCTest cases and 32 Swift Testing cases pass. External evidence lives under `/tmp/easy-iptv-performance`.

Synthetic desktop SQLite prototype (in-memory, synthetic identifiers only): deleting 10,000 items/resources took 2,035 ms without the child-key index and 20 ms with it. Query plans change from generation-only resource search to covering `(generation,ordinal)` search. For 33,600 guide records and 100 requested channels, median of five batches was 86.6 ms for window ranking versus 0.50 ms for ordinal selection, with identical results. These are SQL microbenchmarks, not app startup, frame-rate, device-memory or iPhone/iPad measurements.

## Implemented changes and regression risks

Production changes are limited to `CatalogStore.swift`, `LibraryCatalog.swift`, `LibraryRepository.swift`, `EPG/EPGStore.swift` and the restoration anchor in `PosterLibraryView.swift`. Pre-existing menu/control edits in that last file remain intact. Existing v1 catalogue databases receive an additive `resource_lookup_item(generation,ordinal)` index; provider payloads, encryption contexts and user-owned stores do not change. Index creation is synchronous on the existing non-UI storage owner and needs additional cache disk space on first open. If the optional index exceeds the disk budget, its failed DDL rolls back and the cache remains readable offline using the old access path. Other schema/database errors still follow existing error handling. Cancellation is not swallowed.

Count reuse retains at most 64 exact generation/category/trimmed-query entries with recent-use eviction. Every page still checks the active scope/kind/generation before consulting the cache; replacing a generation cannot reuse old totals. No entire search-result list or decrypted catalogue is cached. Search page selection still uses SQLite OFFSET; the first count still scans title/group fields.

The fallback computes unfiltered pages directly from the existing ordered category offsets. Searches count all matches but retain at most the requested 500-record capped page, rather than a complete matching Channel array. The full imported section still resides in memory on this storage-unavailable path.

EPG retains the existing covering programme index. One SQL statement per batch of at most 100 requested IDs performs two correlated ordinal lookups per channel and primary-key hydration of at most current/next records. This intentionally uses bounded indexed lookups within a batch. It does not issue one database call per row or load/rank all future payloads. Equal-start ties still use source ordinal; expired records are excluded. A small equal-start tie sort may remain in SQLite, and current-programme lookup can inspect older index entries.

Focused regressions cover existing-database index recreation, index-upgrade capacity failure with retained offline reads, preserved lookup resolution, replacement cascades, foreign-key integrity, query/category/account/generation isolation, count-cache eviction, Unicode matching, stale-page rejection, fallback order/aliases/empty and deep pages, offset/limit bounds, cancellation, EPG overlap/start/stop ties and >100-channel batching. A SQLite VM-step regression with 2,001 deliberately corrupt unselected future payloads proves the requested two programmes remain readable with fewer than 1,000 query VM steps. Existing tests also cover interrupted replacement, disk capacity, prior-generation retention and separate durable favourites/history.

## Actual-source desktop measurements

Identical external XCTest probe, unoptimized SwiftPM desktop build, synthetic data, one measured run per revision. Timings include the actual owners, encryption and decoding where applicable. They are indicative desktop workload timings, not device-performance guarantees; they are not directly comparable with the in-memory SQL-only prototype above.

| Workload | Before | After |
| --- | ---: | ---: |
| Replace populated 10,000-item catalogue | 2,878 ms | 573 ms |
| Read ten consecutive 100-item search pages, same query | 76.4 ms | 16.7 ms |
| Read 100 unfiltered category pages through memory fallback | 195 ms | 1.36 ms |
| Ten EPG batches, 100 channels each, 33,600 programmes | 386 ms | 40.1 ms |

Evidence: `baseline-probe.log`, `after-tests.log`, `sql-benchmark.py`, `sql-benchmark.json` and the external `PerformanceProbeTests.swift` under `/tmp/easy-iptv-performance`. Neither timing assertions nor benchmark fixtures are added to the app checkout. No iPhone/iPad memory, frame-rate, network-request reduction or startup gain is claimed from these measurements.

## Validation

The final full repository core suite passes: 154 XCTest cases and 32 Swift Testing cases (186 total), including seven new focused regressions (`final-tests.log`, external benchmark excluded). The earlier measurement run in `after-tests.log` included six new regression cases plus the separate external benchmark, also totaling 154 XCTest cases. Baseline was 147 + 32. Localization passes for 143 checked strings in ten languages; Debug/Release billing configuration and `git diff --check` pass.

Debug simulator build and unsigned device Release compilation pass. Both report only the existing AppIntents metadata-extraction warning. Initial signed Release attempt stopped at the existing project configuration's missing development team; validation then used the established `CODE_SIGNING_ALLOWED=NO` Release compile command. No installation or signing-setting change is included in this maintenance.

The initial phone offline-catalogue test reached cached Live TV, Movies, Series and episodes, then failed its aggregate request-count assertion (11 → 12). The fixture also counted the independent unavailable `xmltv.php` guide retry. The guide owner/source configuration is unchanged by this pass. A separate `guide_requests` fixture counter now lets that assertion compare only catalogue/episode requests; valid guide-cache reuse is independently checked by the existing EPG test. A direct fixture check confirms total=2, guide=1, catalogue=1 for one playlist and one unsupported guide request. Original failed results are retained in `Phone.xcresult` rather than counted as acceptance.

The initial shelf scenario verified the twenty-item preview, incremental access to item 129, detail return and unchanged artwork request counts, then failed because it searched for a `Movies` back-button label. Captured accessibility hierarchy shows the title-free root uses native identifier `BackButton` with label `Back` in the `Zeta` navigation bar. The next phone run passed the corrected offline-cache test and shelf/grid/cold-restoration checks before reaching a second stale `Movies` selector. All three grid-to-shelf back-button lookups in that scenario now use the native identifier; production navigation is unchanged. Neither incomplete shelf run is counted as full acceptance.

The recovery and corrected offline-cache scenarios emitted a SwiftUI runtime warning about publishing during view updates. The result records provide no source location/stack to attribute it; it remains a separate investigation item rather than an asserted performance regression or fix.

The tablet EPG scenario passed. The tablet shelf scenario then reached a cold-return failure. Temporary numeric bookmark tracing proved the movie bookmark survived restart with anchor 120, offset 100 and the same generation. A screenshot showed the restored shelf header/Show All button underneath the fixed search field; tapping its accessibility element focused search and never opened the grid. `PosterLibraryView` now restores the category with `.top` rather than `.center`, keeping its controls visible. The UI test additionally checks that Show All lies below search before reopening the bookmarked grid. Temporary trace code and its environment switch were removed; investigation logs/screenshots remain outside the checkout.

Final `iPadFinal.xcresult` passes the entire shelf scenario in 98.4 seconds: twenty-item previews, artwork request reuse, complete category paging to item 129, detail return, warm grid return, visible category controls after restart, cold deep-grid restoration, access to earlier records and empty-category navigation. The final Debug test build and `accepted-release-compile.log` unsigned Release build pass; only existing AppIntents metadata warnings appear in those builds.

Accepted simulator coverage comprises five distinct scenarios across six passing executions: phone large-library/category search, failed/incomplete/empty refresh retention and EPG offline refresh/restart in `Phone.xcresult`; phone fresh catalogue/episode offline reuse in `PhoneVerified.xcresult`; tablet EPG in `iPadVerified.xcresult`; and the complete tablet shelf scenario in `iPadFinal.xcresult`. Earlier failed bundles/cases are retained and explicitly excluded from acceptance. This is focused maintenance acceptance, not full Phase 6/device acceptance.

## Remaining performance acceptance

Initial Xtream imports still materialize the requested provider payload/kind; provider API pagination cannot be assumed. Substring searches still scan the selected generation/category, and deep OFFSET reads traverse preceding matches. Catalogue work shares a serial actor with replacement imports, so long writes can delay reads even though the UI actor remains free. Artwork uses existing bounded decoded/HTTP caches and request coalescing; maximum simultaneous distinct image requests and very large source-image memory use need representative device profiling before changing those policies. Existing cache budgets and durable user-data separation remain intact.

Full Phase 6 acceptance remains open: physical-device cold/warm startup, memory and scrolling/playback measurements with representative large providers, and final phone/tablet visual/accessibility/device checks. This pass does not claim that all possible bottlenecks are eliminated.
