# Movie and series details — Phase 5

Historical acceptance record. CarPlay scope was subsequently removed on 1 December 2026; see [current player simplification](PLAYER-SIMPLIFICATION.md). Earlier build/configuration results below describe their original checkpoints.

Continuation requested by the owner on 30 November 2026 after reading the completed Phase 1–4 handoff. This document records the code audit and implementation plan before production changes.

## Audit and reference

At baseline commit `6beff64`, `PosterItemLink` starts movie playback directly and pushes `SeriesView` for Xtream series. `SeriesView` presents 100-record episode pages through `LibraryRepository`; `XtreamService` retains each episode's raw metadata but drops the top-level series info. There is no movie-detail request or cache. `CatalogStore` already owns encrypted transactional snapshots and `ArtworkCache` owns bounded HTTP/decoded artwork reuse. Playback and subscription enforcement belong to `PlaybackCoordinator` and remain there.

Read-only NextGen inspection at commit `42660213c7981c93ecef52dba120e9f42d560482` (the inspected files were clean) covers `Apps/iOS/ContentDetailViews.swift` (one scroll container, proportional cinematic hero, backdrop/poster candidates, readable gradient, shared metadata/actions), `ContentDetailPresentation.swift` (stable presentation ownership), `ContentItemPresentationMetadata.swift`, `SeriesEpisodePresentationMetadata.swift`, `XtreamAPIClient.fetchMovieInfo` (`get_vod_info`, `vod_id`), and `Sources/NextGenArtwork/ArtworkImagePipeline.swift` (request-scope/URL/pixel cache identity). Adapt the focused presentation and request patterns; do not copy private SDKs, app data, credentials, title-normalization guesses, or inferred season/episode numbers.

## Controlled implementation plan

1. Add a defensive, allowlisted presentation mapper over retained provider metadata. Keep the raw payload separate; omit absent/malformed facts and sensitive fields. Cover aliases, casing, nested objects, scalar types and ordered artwork candidates. Never change a supplied playback URL or container.
2. Reuse the encrypted snapshot owner for bounded movie-detail records. Add an optional header field so existing version-1 snapshots remain readable without schema replacement. Movie details expire after six hours, show cached content immediately, and retain the last valid snapshot on failed/empty/malformed/canceled refresh. Scope movie cache entries and shared requests by exact account identity, content kind, catalogue generation and positional row identity, preserving conflicting duplicate IDs. Limit detail records to 128 per retained provider scope.
3. Retain top-level series metadata alongside the existing episode snapshot. One `get_series_info` response supplies detail metadata and bounded episode pages; do not introduce a parallel series-info service or another episode download. Existing one-hour freshness and 128-series retention remain.
4. Route posters to one reusable detail presentation. Show provider backdrop with proportional poster fallback, a prominent native Play action for playable movies/M3U entries, meaningful metadata only, and ordered paged series episodes with consistent thumbnails. Keep browsing mounted and keep subscription/playback policy in its current owner.
5. Extend existing artwork presentation for ordered fallback candidates, including failed backdrops. Reuse the same bounded cache and off-main decoding. Validate phone/iPad, Light/Dark, rotation, Dynamic Type, detail return, source ordering, cache reuse and subscription gating. Build Debug, Release, CarPlay and CarPlayRelease; verify actual signed CarPlay entitlements where signing is available.

## Risks and acceptance evidence

Main risks are optional-header backward decoding, duplicate/scope leakage, stale responses, extra series requests, navigation restoration, long metadata at accessibility sizes, and accidental playback-gate bypass. Focused core tests and synthetic loopback UI fixtures must exercise these paths. Keep all build/test artifacts outside the checkout. Record actual results after implementation; Phase 6 performance and physical-receiver acceptance remain separate.

## Implementation and cache policy

`MediaMetadata` maps only known useful fields and artwork candidates, tolerating aliases, mixed scalar types, nulls and known nested metadata envelopes. Text containing URLs or credential assignments is omitted; known connection credentials are redacted. Safe display values are separate from retained raw payloads. The original `Channel`, provider URL and declared container remain the playback source even when movie details supply different source fields.

`MediaDetailState` owns only the opened screen's state. Metadata decoding/mapping and episode presentation preparation run off the UI actor. `MediaDetailView` uses one scroll container, proportional artwork, a readable cinematic scrim, a native prominent Play action and lazily presented 100-record episode pages. Movie/Series posters now push this common destination. M3U entries use their existing metadata and original playback action without guessed detail endpoints. Supplied season zero, zero-prefixed season/episode values and explicit empty season names remain distinguishable from localized interface labels. No season or episode identity is inferred from titles.

`CatalogStore` continues using schema version 1. Its encrypted header adds an optional `detailMetadata` field; older headers decode without it. Movie details are separate zero-row `detail:` snapshots, not catalogue replacements. Their keys include kind, catalogue generation, positional identity and raw provider ID under the existing account scope. They have six-hour freshness and at most 128 records per scope, within the existing database budget and catalogue scope-retention policy. Atomic snapshot promotion retains valid details on invalid or failed writes. Empty/malformed movie detail responses cannot replace useful cached information. Series top-level metadata is stored once in the existing episode header; episode rows retain their own original metadata. A refresh without useful top-level fields keeps its previous metadata, and an incomplete refresh cannot replace a valid detail header. No additional series-info request is introduced. The existing series cache remains keyed by exact account and raw series ID, matching its provider request contract; duplicate catalogue rows retain their separate catalogue records.

`ArtworkImage` now tries supplied candidates in source order and falls back after absent/failed backdrops. Every backdrop candidate fills the hero proportionally; poster fallback preserves the full image. Hero, poster and thumbnail downloads/decoded images reuse the same `ArtworkCache` owner. No URLs, provider errors or raw dictionaries are presented. Playback uses the existing subscription-enforced coordinator. Series Play selects an actually loaded playable episode in provider order and shows its supplied title. Detail errors retain visible information and expose Retry and a native Refresh details action.

The shared provider field helper now chooses a usable nonempty season-array alias when another spelling is null/malformed/empty. Both series episode ordering and detail season presentation use this same rule. The focused regression supplies null `seasons` alongside a usable `SEASONS` array and verifies explicit source order.

Artwork request sharing, negative caching and decoded-image keys now include an opaque digest of the same exact account identity used elsewhere, plus the original URL and target pixels. Display-name changes reuse this scope; account/mode/output/URL changes do not. The HTTP cache has a separate URLSession/cache directory per account and does not share cookies or credential storage. Three retained account caches have configured limits of 5 MiB memory / 42 MiB disk each (15 / 126 MiB total at rest); active transfers may temporarily defer eviction. Disk-directory retention is reconciled across restarts. The global decoded cache remains 64 MiB / 300 images, with a 300-entry, 30-second failure cache. Legacy URL-only artwork storage is disposable and is retired without touching library, Keychain or browsing data. This addresses the audited account-isolation gap; no new artwork service is introduced.

If disposable detail storage is unavailable, a valid network result remains usable for the current screen while its previously committed cache survives. Offline reuse of that new result is not guaranteed until it can be stored. Artwork HTTP freshness still follows provider cache headers. Download-body buffering retains the earlier implementation; receive-time artwork byte limits and device memory/thermal measurements are not claimed here.

The provider's series endpoint still returns the complete episode response; parsing/importing that response precedes bounded page hydration. No unsupported provider pagination or per-season endpoint is invented. Initial catalogue import, substring search, deep OFFSET traversal, EPG and physical receiver limitations remain as documented in the earlier phases.

## Acceptance — 30 November 2026

**137 core tests pass** (121 baseline plus 16 detail/artwork scenarios). They cover defensive safe mapping, aliases and scalar types, supplied zero/zero-prefixed values, unchanged source URLs/containers, explicit season-array aliases, encrypted restart, duplicate/account/kind/generation isolation, exact six-hour expiry, bounded retention, atomic refresh rollback, compatible optional headers, shared requests and independent cancellation. Three filesystem tests exercise cold-start disk retention, protected active scopes, deterministic expiry ties and preservation of unrelated preference/files. Those filesystem results are synthetic desktop checks, not a live iPad disk-count or device-memory measurement.

**Seven distinct phone scenarios pass** across the focused runs. `PhoneComplete.xcresult` passes five final detail/appearance/playback-gate cases. The additional deep-grid/20-poster/Show All/return case passes in `PhoneVerified.xcresult`, and the Series shelf/search/return case passes in `PhoneDetailsFinal.xcresult`. Those latter bundles also retain superseded intermediate failures; their overall status is not presented as all-pass.

**Six distinct iPad scenarios pass**: four detail/appearance/Series-return cases in the all-pass `IPadComplete.xcresult`, movie preview/deep-grid/cache reuse in `ArtworkScoped.xcresult`, and exact-same-URL/different-account isolation in the all-pass `ArtworkIsolationVerified.xcresult`. The earlier account test in `ArtworkScoped` stopped at an ambiguous native alert selector; its corrected targeted run supersedes that failure. Its movie detail/cache and shelf/grid cases pass. Light/Dark, portrait/landscape and accessibility text-size screenshots were visually inspected on phone and iPad. Split-window and manual VoiceOver checks are not claimed.

The network fixtures verify one `get_vod_info` on initial movie opening, exactly one additional request for a deliberately failed manual refresh, and no new detail request on fresh cached restart. One `get_series_info` supplies metadata and all 205 episodes through three bounded pages; header Play/player dismissal does not trigger another episode download. Two accounts with identical artwork URLs produce separate image requests, while same-account shelf/grid/detail artwork reuses cached responses.

Debug, Release, CarPlay and CarPlayRelease builds pass after the final cache-policy extraction. Strict signatures and actual identity/profile checks pass for all three signed device configurations; both CarPlay configurations contain matching signed/provisioned video entitlements. The final production/configuration hash manifest matches the checkout. Localization verifies 101 keys across ten languages; all four billing-key configurations and `git diff --check` pass. Existing VLCKit framework-header/App Intents warning classes remain. Simulator AVAudioSession/automation warnings are separate from app compiler diagnostics; no new app compiler warning was identified.

Temporary evidence is outside the checkout at `/Volumes/Predator_Storage_1TB/Development/HarborBuilds/2026-11-30/phase5`, also reachable through `/tmp/eazy-phase5`. It includes `acceptance-summary.json`, `core-acceptance.log`, the result bundles named above, exported phone/iPad attachments, `*-acceptance-build.log`, actual signing reports and `production-manifest.json`. Initial disk-full/interrupted runs, paging-transition and pull-refresh assertions, and the superseded alert selector failure remain diagnostic evidence, not passing acceptance. An attempted simulator directory-count probe raced disposable-simulator deletion; no such measurement is claimed. Its intended retention checks are covered by the isolated filesystem tests. A sub-microsecond wall-clock precision issue in an expiry-boundary fixture was removed by using an exact fixed test date; the final full core suite passes.

This task's temporary build outputs and this project's older reusable build/evidence caches were moved to the external drive with their previous paths retained through symbolic links. The TestFlight archive, project/user data and native reference were preserved. Task-created simulators and loopback servers are removed/stopped after validation. No physical device app was installed or reset, no real provider account was used, and this Phase 5 change was not uploaded to TestFlight. The earlier 1.0 (1) upload remains the previous source snapshot.

## Changed owners and remaining risk

- Presentation: `MediaDetailView.swift` / `MediaDetailState.swift`; poster routing in `PosterCatalogView.swift`; removal of the now-unused `SeriesView` from `LibraryView.swift`. Shelf/grid state stays in its existing owners.
- Provider/cache: `MediaMetadata.swift`, `MovieDetailRepository.swift`, `XtreamService.swift`, `LibraryRepository.swift`, `CatalogStore.swift`, and optional metadata on the existing source/import/section types. No database schema replacement or new dependency.
- Artwork: the existing `ArtworkImage.swift` owner, account identity in `PlaylistIdentity.swift`, and the small Foundation-only `ArtworkDiskCache.swift` retention policy. Cache scopes stay associated with the account that produced each displayed row.
- Integration/evidence: Xcode source references, ten localized resources, core/UI regression tests, fixture/validation/localization scripts and repository documentation. The project generator already discovers these Swift sources.

The principal regression risks remain provider-specific metadata aliases, disposable-cache storage failures, optional-header compatibility and UI state during asynchronous scope changes. Focused synthetic checks cover those boundaries; they do not establish every provider's behavior, actual App Store purchases, physical receiver delivery or long-duration device resource use. Phase 6 performance/final regression remains unstarted.

## Metadata presentation — 1 December 2026

Owner requested organized metadata with common chips/pills, plus one decimal for
ratings with the explicit example `4.85 → 4.8`. Inspected the available native
NextGen `Apps/iOS/ContentDetailViews.swift` rating capsules and metadata panels
before adapting the presentation to this app's existing safe fields.

`DetailMetadataView` is shared by the existing Movie/Series destination. Supplied
release date, duration, genre, rating, country and language appear in compact
wrapping pills above Overview. Cast/Director remain complete, selectable text in
a grouped Cast & crew section. Video/Audio descriptions remain available inside
a native Technical details disclosure. Empty groups are omitted; an unknown
future safe field retains a normal row rather than being discarded. The original
title and ordered episode presentation remain in the existing detail owner.

Pills use system typography, semantic primary/secondary styling and a subtle
rounded background. Content-sized layout wraps rows and long values within the
available width; placement explicitly handles right-to-left layout. Accessibility
labels retain localized field names and their values even where the visible pill
uses an icon. All values remain selectable, and credits/technical descriptions
have no truncation limit. No new network request, storage schema, artwork source,
provider URL or playback path is introduced.

`MediaMetadata.Field.displayValue(locale:)` formats plain numeric ratings with
one localized decimal using Decimal/NumberFormatter and downward rounding, as
explicitly requested (`4.85` and `4.859` display as `4.8`). Integer values display
one decimal. The original field value stays untouched. No denominator/rating
scale is invented, and compound/non-numeric provider values stay as supplied.
All other metadata values retain their existing display text.

Focused metadata tests cover the requested decimal example, longer fractions,
integers, small values, comma-decimal input, Turkish display locale, compound
ratings, unchanged raw values and unchanged non-rating fields. All 14 focused
metadata tests passed. The two new section names are translated across all ten
interface languages; localization validation checks 123 keys with matching
format arguments. Build/test/screenshots are outside the checkout under
`HarborBuilds/2026-12-01/metadata-pills`.

Both existing phone UI scenarios passed: detail metadata/cache/failure/restart/
browse return, and Light/Dark/rotation/accessibility text-size navigation. Added
screenshots were inspected for the compact Light/Dark pills and full credit text;
large-text overview/credits remained readable and scrollable. Manual VoiceOver,
right-to-left visual inspection and a physical iPad check are not claimed here.
Final Debug/Release device builds and strict signature/profile checks passed.
The initial Text-concatenation deprecation was removed from accessibility labels;
only the pre-existing AppIntents metadata-extraction warning remains in the final
builds. Text selection is preserved; the technical disclosure label also has a
minimum 44-point height. No performance improvement is claimed by this cosmetic
change.

Final Release installed on the paired iPhone 14 Pro for owner testing. No uninstall
or reset was performed. The task-only simulator and synthetic fixture server were
removed/stopped after verification.
