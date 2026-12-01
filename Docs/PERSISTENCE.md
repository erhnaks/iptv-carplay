# Provider catalogue persistence — Phase 2

Owner approval: 29 November 2026. This phase adds catalogue and episode persistence to the existing iOS app. It does not implement the later category-selector, streaming-shelf or premium-detail phases.

## Assessment and reference

Before this change, `ConnectionStore` saved a single connection in Keychain. `AppModel` held whole prepared sections in memory and downloaded the selected library again after process restart. Category offsets avoided repeat category scans, but title searches materialized full matching arrays. UI and CarPlay then sliced those arrays. There was no database or catalogue migration to preserve.

The read-only native NextGen reference uses `SQLiteProviderImportRepository`, `SQLiteDatabaseConnection`, `CatalogBrowseIndexesSQLiteMigration`, `SQLiteStoreLocationPolicy` and `SQLiteSensitiveStorage`. Relevant patterns are transactional staging/promotion, explicit provider order, bounded indexed hydration, encrypted sensitive fields and separation of rebuildable catalogues from durable user data. This implementation adapts those patterns to this app's smaller single-connection architecture; it does not copy its database, user data or private dependencies.

## Owners and data flow

- `PlaylistService`/`XtreamService`: existing networking and defensive parsing.
- `LibraryRepository`: cache freshness, shared episode requests, cancellation, storage fallback and bounded page access.
- `CatalogStore`: one actor owns schema, encrypted serialization, transactions and queries.
- `CatalogDatabase`: internal SQLite statements/bindings. No statement escapes its operation; transactions never suspend.
- `AppModel`: selected connection/kind, import lifecycle, snapshot headers and displayed state. It no longer retains complete channel arrays on the normal persisted path.
- `LibraryBrowser`, `SeriesView`, CarPlay: hydrate bounded pages through the same repository.

The saved connection, setup completion, appearance and subscriptions retain their existing stores. No third-party dependency is added. SQLite, CryptoKit and Security are platform frameworks.

## Storage and schema

The rebuildable database lives at Application Support/ProviderCache/catalog-v1.sqlite, excluded from backup. iOS directory protection is completeUntilFirstUserAuthentication. The independent 256-bit AES-GCM key remains in Keychain, accessible after first unlock on this device. Removing a playlist does not rotate that shared key or alter preferences.

Provider/account scope is a keyed HMAC over the exact encoded connection URL, mode, credentials and selected output. Display-name changes reuse the same scope. Different accounts, URLs, modes and outputs do not share records. Database identifiers do not contain plaintext connections. URLs, opaque metadata, category records and header attributes are encrypted, with generation/row context authenticated. Display titles, group labels and internal category memberships are searchable SQLite fields under file protection; this is field encryption, not whole-database encryption. Errors never include SQL messages, bound values or provider payloads.

Schema version 1:

| Table | Purpose and access path |
| --- | --- |
| snapshots | Generation, opaque scope, content kind, row count, saved time, encrypted category/header summary; scope/kind index |
| active | One promoted generation per scope/kind; composite primary key |
| items | Encrypted original Channel/ProviderRecord plus searchable title/group; primary key generation/ordinal |
| memberships | One distinct item membership per source category; primary key generation/category/ordinal |

The secondary memberships(generation, ordinal) index makes cascading bulk deletion efficient. Row ordinals are explicit encounter positions, independent of duplicate provider IDs and channel IDs. Duplicate/empty category records remain in the ordered encrypted header; duplicate category IDs share their original membership semantics.

The later favourites/history resolver adds `resource_lookup` and `resource_indexed` to v1 databases. The 1 December [performance maintenance](PERFORMANCE.md) adds `resource_lookup_item(generation,ordinal)` so resource foreign-key checks/cascades seek each deleted item directly. Existing databases receive this additive index without changing provider rows or user-data stores. If the disk budget prevents index creation, the optional speedup defers and the valid cache stays readable offline.

A category query starts with the membership primary key and joins the item primary key, ordered by membership ordinal. CROSS JOIN fixes the outer loop: without it, the measured SQLite plan selected the entire item generation first. Count queries use the covering membership key without decrypting rows. Unfiltered pages use the item primary key. A test checks the actual category query plan for both indexed searches and absence of full scans/temporary sorting.

The storage actor now reuses up to 64 totals keyed by immutable generation, source category and exact trimmed query. Each page still validates the active generation first. Repeated search pages avoid another full COUNT scan; page selection and first-time substring counts retain the search/OFFSET limitations below. Storage-unavailable in-memory paging uses category offsets directly and retains only the requested page while counting search matches.

Existing search semantics remain localizedStandardContains for titles/groups, via a SQLite scalar function. Substring search still scans the selected generation/category; it is cancellable and runs off the UI thread, hydrating only the requested page. This is not an indexed full-text-search claim. OFFSET is currently used within an indexed generation/category; deep pages still traverse preceding index entries.

## Atomic updates and failure policy

A valid parsed result is checked against both displayed and persisted prior counts before replacement. In one BEGIN IMMEDIATE transaction, new generations are inserted with reused prepared statements, row counts verified, active pointers promoted, and obsolete generations removed. M3U's three content kinds update together. A failed insert, disk limit, interruption, cancellation or failed commit rolls the transaction back; old rows are never deleted outside that transaction. SQLite's rollback journal and FULL synchronous mode provide recovery on interrupted writes.

Populated sections reject empty or incomplete refreshes. Positively authenticated, complete empty Xtream sections remain valid for first-time/VOD-only accounts. A partial nonempty first catalogue may retain valid records with warnings and is always treated as stale. Incomplete episode results may be shown on a first load but never replace populated cached episodes or become a complete persistent snapshot. Corrupt encrypted rows cause an error instead of being silently skipped. Unknown future schema versions are left intact; the app can use network data in memory with a translated library-storage message.

Snapshot generation checks prevent pagination from joining pages from different refreshes. Navigation/import cancellation is checked during preparation, statements and row processing. SQLite's progress handler interrupts obsolete searches. Duplicate catalogue imports for the same active AppModel request are ignored; episode requests share one task with separate waiter cancellation. The final departing waiter cancels the request; removing a connection cancels its episode requests before deleting its cached scope.

If cache storage cannot accept an otherwise valid network result, the repository returns an explicit nonpersisted in-memory source, and the catalogue import reports a translated warning that browsing can continue but reopening may need an internet connection. Its old committed cache survives. This fallback retains a whole section in memory; normal persisted browsing does not.

## Freshness and bounds

| Data | Freshness |
| --- | --- |
| Live catalogue | 15 minutes |
| Movie and series catalogues | 6 hours |
| Seasons/episodes, retained in provider episode records | 1 hour |

Cached content is presented before stale refreshes. Fresh cache hits skip provider requests. A manual playlist refresh always requests the provider. Expiry marks content stale; it does not delete it. Failed refreshes keep the displayed and committed last-good catalogue. Series displays its cached page before refreshing stale data and retains rows with an error message on failure.

SQLite enforces a 512 MiB database page budget, with an 8 MiB SQLite page cache. Transactions also require rollback-journal space and staging headroom. Catalogue imports retain up to three provider/account scopes, protecting the still-saved connection while its candidate replacement awaits Keychain promotion. Episode updates prune only their own scope and never evict another provider. Up to 128 episode lists per scope are retained. Pruning is part of a successful import transaction. It never removes Keychain connections or other user-owned data. Eviction may require a later provider fetch for an old inactive scope/series. The current product still manages one saved connection; scope-isolation tests do not claim a new multiple-playlist UI.

iOS catalogue/episode pages contain 100 records; the repository caps any request at 500. CarPlay retains its prior maximum of 40 content records per page. Selecting a category reads its own indexed records and never loads other categories' contents for display. Initial imports still download and parse a full requested provider content kind; category-on-demand networking and streamed database import are not implemented here.

## Later work and regression limits

Poster/backdrop/thumbnail caching, movie-detail fetch caching and EPG caching remain with their feature phases: there is no movie-detail or EPG service in the current app, and Phase 2 retained the existing AsyncImage path. Phase 4 subsequently adds bounded shared artwork reuse for logos and posters; see [LAYOUTS.md](LAYOUTS.md). This slice retains provider artwork URLs and episode metadata but does not claim decoded-image-cache coverage. Phase 3 adds shared category selection and browsing-state restoration; see BROWSING.md. Phase 4 subsequently adds shelf layouts and complete-category grids.

The normal schema is new; migration preserves existing Keychain connections and preferences by leaving them independent. Future schema changes must use additive/transactional migration and must not delete valid catalogues as a recovery shortcut. Simulator subscription tests verify access gating, not purchases or physical receiver video. CarPlay compilation and signed entitlements do not establish physical vehicle playback. No phone frame-rate/device-memory claim is made from desktop benchmarks.

Validation results and measured tradeoffs are recorded in VALIDATION.md.

Phase 5 reuses this same version-1 snapshot schema for encrypted movie details and optional series-info headers. Its six-hour movie freshness, separate `detail:` namespace, 128-record retention, compatible header decoding and failure policy are documented in [DETAILS.md](DETAILS.md). Existing catalogue/episode rows, Keychain connections and browsing preferences remain independent.

SQLite references: [transactions and rollback](https://www.sqlite.org/lang_transaction.html), [database page limit](https://www.sqlite.org/pragma.html#pragma_max_page_count).

## Durable watch progress — 1 December 2026

Movie/episode progress now uses a separate protected `Application Support/WatchHistory/progress-v1.sqlite` database. Catalogue generation replacement, refresh, retention and removal do not touch it. No catalogue schema migration or connection/preference rewrite is introduced. See [watch progress](WATCH-PROGRESS.md) for identity, checkpoint, capacity and local-history policy.

## Favourites and current-resource resolution — 1 December 2026

Durable user-state schema 2 adds encrypted favourite bookmarks and indexed account/kind/rank ordering to the existing watch-history database. Authenticated transactional upgrade preserves schema-1 history. Deletion epochs reject pre-clear playback checkpoints; account history clear never deletes favourites or catalogue data.

Disposable catalogue schema 1 gains additive `resource_lookup(generation,item,ordinal)` and `resource_indexed(generation)` tables. New imports build keyed resource lookup entries in the promotion transaction with reused prepared inserts. Existing generations receive a cancellable one-time atomic backfill when favourites first need resolution. Requested identities resolve in SQL batches of at most 100, using the resource and item primary keys and first matching source ordinal. No per-favourite full catalogue scan or provider/detail request is added. Generation deletion cascades only disposable lookup records. The in-memory storage fallback scans once per bounded requested batch.

Favourite snapshots retain original provenance encrypted, but playback/navigation resolves the current provider row. Missing items stay as removable unavailable bookmarks; their saved URLs are never played. User ranking never changes provider catalogue/category/episode order. Favourite paging uses indexed LIMIT/OFFSET (100 plus one sentinel); deep offsets traverse preceding rank index entries. Native List retains the explicitly loaded favourite prefix, not the provider catalogue. See [library controls](LIBRARY-CONTROLS.md).
