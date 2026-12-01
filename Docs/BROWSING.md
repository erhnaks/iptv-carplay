# Shared category browsing — Phase 3

The owner approved this phase after catalogue persistence. It covers one category selector and browsing-state restoration across Live TV, Movies and Series. This slice did not include shelf layouts, premium details or playlist-name removal. Phase 4 subsequently adds shelves, grids and playlist-name removal; see [LAYOUTS.md](LAYOUTS.md).

## Assessment and reference

The existing iOS browser already shared a private picker, but filtered all category metadata inside its view body. Selection, search and scroll state were owned by a short-lived browser view. Changing tabs destroyed that view. Content pages were already indexed and bounded by Phase 2.

The native NextGen reference was read before implementation: Apps/iOS/TouchLibraryCategoryPanel.swift (`TouchLibraryCategoryPresentation` and `TouchLibraryCategoryToggle`) shares category chrome across its touch libraries; Apps/iOS/LibraryViews.swift remembers selected sources by browse context and scrolls its selector to the current choice. This app adapts the shared-control/context patterns with a native SwiftUI sheet and an accessible labelled red control. It does not copy NextGen's custom overlay framework, user data or private dependencies.

## Components and data flow

`CategorySelector.swift` owns the shared category action and selection interface. Phase 4 replaces the original red labelled action with a native circular floating button and X dismissal; the original phase results below are historical. It displays the currently selected provider category and exposes it to VoiceOver. The selector preserves provider order, highlights the selected row, retains empty/duplicate categories, and searches metadata without fetching category content.

Search is debounced, runs in a cancellable detached task, and checks cancellation during large scans. Empty queries reuse the metadata array. Phase 4 uses a native virtualized list for all category metadata and scrolls to the selected category, without manual category batch buttons. Phase 4 keeps All categories available as a native toolbar action independently of the scrolling rows. Category selection reads a scoped database page through the existing repository rather than loading other categories' content.

`PlaylistIdentity` centralizes the existing connection identity encoding: exact URL, mode, credentials and output, excluding display name. Catalogue scope hashing is unchanged. Episode request sharing, browse preferences and catalogue caches use the same normalization.

`BrowseState` holds category ID, query, catalogue generation, an internal row anchor and its matching-page offset. Valid selections survive refresh, including empty categories. Missing categories return to All categories. Positional anchors are cleared whenever the catalogue generation changes, since provider refreshes can assign the same internal row ID to different content.

`BrowseStateStore` saves one authenticated AES-GCM record per playlist/section in Application Support/BrowsingState, using the existing device-only Keychain key. Connection URLs, credentials, category IDs and search text do not appear in filenames or plaintext preferences. This user-owned state is independent of catalogue retention and eviction. Explicit playlist removal clears only that connection's browsing records. Per-session sequence fences reject delayed saves and permit a later reimport. The model retains state in memory if secure preference storage is unavailable.

The browser records the row at its viewport centre, coalesces saves while scrolling, and remembers its selection before leaving. A departing tab keeps its own rows until its bookmark is captured; another tab's loading revision must not clear them. Returning to a screen or reopening the app reads the anchor's 100-item page and scrolls to the anchor. Earlier content remains available through Show previous, with later pages through Show more. Restore uses row identity within the same generation, not exact pixels. Programmatic layout must not overwrite the restored bookmark before user scrolling. No preceding catalogue hydration is required.

## Limits and validation

Initial provider imports and substring content searches retain Phase 2's limitations. There is no new provider pagination assumption, networking endpoint, database schema migration, playback policy or CarPlay UI change. Category metadata can be held in memory while category contents remain paged. New selector labels are checked across all ten form/settings languages; semantic surfaces support System/Light/Dark and iPad layouts.

Core tests cover encrypted preference round trips, account/mode/output/kind isolation, renames, delayed writes/removal/reimport, generation changes, missing categories, malformed preferences, cancellation and 10,000-category source ordering. A deep-page test corrupts preceding encrypted rows and proves the restored page can be hydrated without decoding that prefix. UI tests exercise independent Live/Movie/Series selections, restarts, a selected category beyond the first metadata page, deep content anchors and earlier-page access. Results and measured work are recorded in VALIDATION.md.

Apple API references: [scroll geometry](https://developer.apple.com/documentation/swiftui/scrollgeometry), [ScrollViewReader](https://developer.apple.com/documentation/swiftui/scrollviewreader).
