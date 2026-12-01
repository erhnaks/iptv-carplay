# EASY IPTV Player engineering rules

These owner-required rules apply to all future development in this repository.

## Brand and product direction — 1 December 2026

The release brand is **EASY IPTV Player**, a separate product and brand. Product priorities are fast startup, efficient browsing/playback, stability and clear native controls. Keep presentation restrained: no decorative effects, gratuitous animation, ornamental panels or unrelated feature expansion. Favourites and history controls should improve everyday use without complicating the player.

Do not present EASY as NextGen, a NextGen edition or a rebrand of NextGen. The native reference remains a read-only engineering reference where required; its branding, marketing and product promises are not this app's identity. A separate EASY-specific privacy page may be hosted on the existing NextGen IPTV Player website; a new domain is not required. Historical reference/provenance records remain intact. Existing EAZY/NextGen-facing labels and links are release-cleanup gaps, not approved EASY branding. Preserve the technical bundle identifier and user-data/keychain identities unless a separately validated migration is explicitly requested.

## Current product scope — 1 December 2026

The owner explicitly requested removal of CarPlay and all related video,
conversion, decoding and receiver experiments. The product is now a simple
iPhone/iPad IPTV player using its existing VLC playback path. This direction
supersedes earlier requirements to retain CarPlay contracts and receiver
acceptance. Do not reintroduce CarPlay scenes, entitlements, configurations,
local HLS delivery, remux/transcode probes or experimental routing controls.
Preserve provider integrity, saved connections, caches, preferences and billing.
See `Docs/PLAYER-SIMPLIFICATION.md` for removal scope and validation.

The owner's next commercial target is a $5 lifetime purchase with no recurring
subscription. The owner explicitly deferred trial/pricing/billing implementation
while improving the player. Preserve the current access checks until that
separate migration is implemented and validated; do not treat player cleanup as
a payment unlock. Do not add new monetization flows during this maintenance pass.

## Provider data integrity

The provider is the source of truth. Caching, pagination, persistence and UI
presentation must preserve the provider's content and ordering.

- Preserve original stream URLs, container declarations, stream IDs, category
  IDs, category order, content order, and episode order. Retain raw values
  separately from derived display values and internal scoped identifiers.
- Never guess stream extensions, container formats, URLs, missing metadata or
  provider response structures. Do not replace container extensions or rewrite
  provider URLs based on assumptions. Protocol-required URL construction must
  have explicit evidence and focused tests; it must not override a supplied URL.
- Parse defensively: providers use alternative parameter names, different
  casing, nulls, empty strings, inconsistent scalar types and nested structures.
  Missing or malformed optional fields must not crash or hide valid content.
- Never automatically alphabetize provider content unless the user explicitly
  requests it. Preserve explicit source ordinals through storage and queries.
- Do not silently remove valid items or categories. Conflicting duplicate IDs
  need an explicit, tested policy that preserves distinct valid content.
- Do not fabricate names, season/episode numbers, artwork, ratings or other
  metadata. Localized interface placeholders must remain distinguishable from
  provider metadata.
- Never expose credentials, authentication tokens, signed URLs or sensitive
  provider fields through metadata, logs, errors, fixtures or reports.

## Investigation and controlled implementation

- Investigate existing architecture, data flow, networking, storage, caching and
  reusable components before introducing new patterns.
- Use the native reference project at
  `/Volumes/Predator_Storage_1TB/Development/NEXTGEN_IPTV_PLAYER` when available.
  Inspect actual implementation before adapting it. Report unavailable reference
  source explicitly; never invent its implementation. Reference access does not
  authorize copying user data, credentials, databases, accounts or private SDKs.
- For this architecture/layout refactor, deliver the audit and phased plan for
  owner review and approval before changing production code. Recording these
  rules and performing read-only investigation/baseline measurements are allowed.
- The owner approved Phase 1 (provider integrity) on 29 November 2026. Validate
  this slice before starting Phase 2; persistence work is outside this slice.
- The owner subsequently approved Phase 2 (database and caching). Its provider
  catalogue/episode cache must remain separate from Keychain connections and
  user preferences. See `Docs/PERSISTENCE.md` for schema, policy and limitations.
- The owner approved Phase 3: shared category selection and scoped browsing-state restoration.
  Shelf/detail redesign remains outside this slice.
- The owner subsequently approved Phase 4: Live TV list refinement, shared Movie/Series
  shelves, 20-item previews, incremental Show All grids, and removal of the playlist-name
  row under search. The owner clarified that all Movie/Series category rows must remain
  vertically navigable in a lazy list; fetch at most 20 posters only for needed rows.
  Do not gate category rows behind batch buttons. The shared category control is circular,
  opens a searchable list, closes with X/selection, and scrolls VOD to the chosen category.
  Use native button styles, system typography and semantic colors; no custom red styling.
  The category opener uses a prominent system-accent circle with a high-contrast icon
  in both Light and Dark appearances; do not use a faint bordered-only treatment.
  Premium detail screens remain outside Phase 4.
- On 30 November 2026 the owner requested continuation of the next unfinished
  phase: Phase 5, movie/series details, safe provider metadata, ordered episodes
  and detail/artwork caching. Read `Docs/DETAILS.md` for its audit, controlled
  plan and acceptance record. Validate this slice before Phase 6; final device
  performance remains later work.
- Keep phases small and controlled. Complete and validate each phase before the
  next. Identify changed files, regression risks and acceptance evidence.
- Follow SOLID and DRY where useful; maintain clear boundaries between network,
  parsing, persistence, business logic, playback and presentation.
- Reuse existing owners. Avoid oversized views, overlapping services,
  unnecessary abstractions and unnecessary third-party dependencies.
- Remove obsolete code only after verifying it has no remaining users.
- Preserve supported iOS versions, localization, light/dark/System appearance,
  Dynamic Type, iPad layouts, rotation and constrained window widths.
- Do not regress iPhone/iPad playback, subscription enforcement, playlist
  management or active playlist selection.

## Category loading and state

- Never load/render every category and all its content simultaneously merely
  to display category navigation. Category metadata must be independently usable.
- Use lazy category loading, incremental rendering, and efficient paged queries.
  Support thousands of categories and hundreds of thousands of media items.
- Fetch selected-category content only when needed; avoid repeated network
  requests, coalesce identical concurrent requests, and cancel obsolete work.
- Keep expensive parsing, filtering, decoding and database work off the UI thread.
- Restore selection and appropriate scroll anchors per playlist, content kind
  and category. Stale responses must not update a different scope or selection.
- Use one shared searchable category selector for Live TV, Movies and Series.
  Adapt the native NextGen category-button interaction where appropriate;
  preserve provider order and clearly indicate the current selection.

## Browsing layouts

- Live TV uses an efficient list with consistent logo bounds, readable channel
  names, source ordering, and EPG information when available. Missing artwork
  or EPG must degrade gracefully without blocking browsing or playback.
- Movies and Series share one reusable browsing architecture: vertically
  arranged category rows, horizontal poster shelves, at most 20 initial posters
  per category, and a clear Show All action.
- Show All opens the complete category using incremental loading. The 20-poster
  preview is never a catalogue/import limit. Load more category rows progressively.
- Preserve scroll position when returning from detail screens.
- Movie/series posters use consistent 2:3 bounds with proportional images and
  placeholders for absent or invalid artwork. Episode thumbnails also use
  consistent bounds. Avoid stretching and layout shifts.
- Cache downloads and downsampled decoded artwork; prevent repeated downloads
  and excessive decoding during scrolling.
- Remove the playlist-name row beneath search and its redundant spacing when
  the approved UI phase is implemented. Preserve playlist management and scope.

## Details and metadata

- Inspect native NextGen movie and series details before implementing ours.
- Use a cinematic hero from provider backdrop artwork, with provider poster
  fallback, proportional images, readable overlays/gradients and prominent play.
- Reuse defensive metadata mapping and presentation for meaningful supplied
  title/original title, plot, release information, duration, genre, cast,
  director, rating, country, language, video/audio information and other safe
  provider metadata. Support aliases, nested values and inconsistent types.
- Display only meaningful available metadata. Avoid empty sections, meaningless
  placeholders masquerading as facts, and raw sensitive dictionary dumps.
- Series details show supplied seasons/episodes in source order, available
  thumbnails, titles, numbers, duration, plot and useful safe metadata.
  Fetch additional episode/detail information only when needed.

## Cache safety

- Evaluate category, live/VOD/series, season/episode, detail, image and EPG caches.
- Show valid cached content immediately and refresh in the background when
  appropriate. Define freshness/invalidation policies per data type.
- Scope caches, requests and stored records by stable playlist/provider identity;
  never mix content between playlists, accounts, content kinds or generations.
- Failed, incomplete or canceled refreshes must not replace valid cached content
  or leave a previously populated library unnecessarily empty.
- Bound cache growth. Separate disposable image caches from persistent playlist,
  application and user-owned data. Eviction must not erase user-owned state.
- Provider failures must retain the last valid snapshot and expose refresh state.

## Database and synchronization

- Audit the actual schema, relationships, indexes, query plans, category and
  playlist predicates, transactions, duplicates, concurrency, memory and
  migrations. State explicitly when no database exists.
- Introduce storage complexity only for demonstrated performance, reliability or
  maintainability benefit. Reuse/adapt established native reference patterns.
- Use transactions and prepared/batched writes for bulk operations. Avoid N+1
  access, unnecessary reads and full scans on indexed browsing paths.
- Query only fields/records needed by the current screen. Index real query
  patterns, including playlist/kind/category scope and explicit provider order.
- Keep expensive reads/writes off the main thread with deliberate concurrency.
- Stage and validate replacement generations before atomic promotion. A failed
  synchronization must not corrupt, empty or replace the valid active catalogue.
- Never delete valid existing data before replacement validation succeeds.
  Distinguish confirmed empty responses from malformed or incomplete responses;
  document the empty-result policy rather than guessing.
- Preserve existing user data, connections and settings during schema changes.
  Migrations and failed/interrupted import recovery need focused validation.

## Testing and measurements

- Cover small and very large playlists; varied containers, aliases and scalar
  types; missing/malformed optional metadata/artwork; empty categories; source
  order that differs from alphabetical/numeric order; and many seasons/episodes.
- Cover slow/failed requests, cancellation, duplicate concurrent work, restart
  with cache, refresh rollback, playlist isolation and multiple saved playlists.
  Report unsupported existing capabilities rather than claiming coverage.
- Verify unchanged source URLs/container declarations, source ordering, shared
  selector, list responsiveness, 20-item shelf previews, complete paged Show All,
  safe useful details, stable artwork bounds, cache reuse and efficient queries.
- Validate playback, playlist and subscription regressions proportionate
  to each phase. Simulator playback does not establish physical-device performance.
- Build supported configurations and distinguish pre-existing warnings from new
  warnings. Do not claim tests, device checks or performance gains without evidence.
- Measure comparable before/after timings, memory, query/request counts and UI
  behavior where relevant. Label synthetic desktop results as such; they are not
  iPhone/iPad frame-rate or device-memory measurements.
- Keep temporary fixtures, benchmarks, build outputs and test artifacts outside
  the checkout. Never use real credentials in synthetic tests or audit reports.

Priority: provider integrity, stability, responsiveness, persistence/caching,
maintainable architecture, then premium presentation. Never trade compatibility
or stability for visual changes.

## Approved library controls — 1 December 2026

The owner approved local favourites for Live/Movies/Series, manual ordering within
favourites, native content/visible menus, Play from beginning and scoped history
removal. Preserve provider order and playback authorization. See
`Docs/LIBRARY-CONTROLS.md` for storage policy, implementation and acceptance.
This approval does not include billing, branding or privacy-site changes.
