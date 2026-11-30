# Native browsing layouts — Phase 4

The owner approved this phase after shared category selection and state restoration. It adds a Live TV list refinement and one shared Movies/Series shelf and grid architecture. Premium details, provider detail requests and the final performance phase remain separate work.

## Assessment and reference

Before this change, all three sections used the same paged `List` in `LibraryView.swift`. Its category queries, defensive parsing, encrypted cache and row restoration already worked. VOD had no poster shelves or complete-category screen. The playlist identity row beneath search repeated information available in Settings.

The native NextGen source was inspected at `Apps/iOS/LibraryViews.swift`, specifically `PosterCatalogGridView` and `PosterGridCard`: bounded browse pages, adaptive grid columns, separate card components, proportional poster bounds and local scroll state. This app reuses those patterns with its existing repository, provider models and navigation. It does not copy NextGen's private dependencies, artwork metadata, user state or data.

## Owners and bounded reads

- Live TV retains `LibraryBrowser` and its native paged list, category selector, content search and same-generation bookmarks. Logos stay inside 58-point square bounds, preserving their proportions. Missing/failed images use a native symbol. The playlist-name/source-type row and introductory spacing have been removed; playlist management remains in Settings.
- `LibraryRepository.shelfPreview` reads at most 20 original records for one needed category. Empty and duplicate categories remain present. Every category header remains available in the lazy vertical list, without category batch controls. Metadata is available to the shared selector without hydrating other categories' contents. A categoryless nonempty source gets a clearly labelled All categories presentation without changing its underlying content.
- `PosterLibraryView` owns one shared Movies/Series entry point. All categories form vertical rows with horizontal poster strips and a Show All action. Each row requests its preview on appearance, cancels obsolete work, and releases its preview records on disappearance. Fixed row bounds and retained horizontal anchors avoid layout shifts and preserve return navigation. A nonempty content search uses the grid directly and does not need shelf previews. Snapshot validation retains Phase 2's separate initial 100-row cache read; the preview limit describes each shelf request, not a claim about all startup I/O.
- `PosterCatalogView` serves both Show All and scoped content searches. It hydrates 100 original records at a time, uses adaptive grid columns and exposes subsequent pages. Restored pages also expose Show previous. Preview limits never cap imports, query coverage or the complete category. Database OFFSET traversal and initial-import memory limits are unchanged.
- `PosterItemLink` shares poster actions. Movies and playable M3U entries retain their original VLC playback action; Xtream series opens the existing paged episode list. No replacement URL, container extension, metadata or detail endpoint is guessed.

Provider-facing networking, parsing, database schema and CarPlay pagination are unchanged. Shared source/model types retain their existing contracts.

## Restoration and appearance

`BrowseState` gains optional shelf and grid bookmarks, preserving decoding of Phase 3 records. Preferences remain authenticated and encrypted per exact playlist identity/content kind. A grid bookmark includes its category, query, generation and 100-item page offset, so it cannot restore into a different scope. A new generation clears positional bookmarks. Reopening Show All or returning from episode navigation retains its grid; the shelf's horizontal scroll state remains installed while a destination is pushed. Cold restart restores the last vertical category anchor and the matching grid page, rather than decoding all preceding content. Root category selection scrolls to its shelf and stays separate from the category opened through Show All. Content search covers the whole content kind.

All posters use 2:3 image bounds, proportional fill/crop and consistent title space. Original artwork dimensions cannot resize a shelf. The same cards appear in shelves and grids. Semantic surfaces follow System/Light/Dark; adaptive grids and native tabs/sidebar support iPad orientation and constrained widths. Dynamic Type scales cards, permits longer captions and stacks shelf headings/actions at accessibility sizes.

## Artwork reuse and limits

`ArtworkCache` shares exact-URL requests and decoded thumbnails between logos, shelves and grids. Image I/O decoding/downsampling runs outside the UI actor. Decoded images have a 64 MiB cost limit and 300-item count limit; the dedicated URL cache has 16 MiB memory and 128 MiB disk capacity and follows HTTP cache policy. A bounded 30-second failure cache prevents broken artwork from being repeatedly requested during scrolling. Each consumer cancels its own wait; the final departing consumer cancels the shared transfer. Errors never expose artwork URLs or provider payloads. Caches live separately from persistent playlist and browsing data.

There is no new EPG service in this phase; the current import model does not supply programme schedules. No fabricated programme data is displayed. Hero/backdrop/detail presentation and broader episode-artwork work remain in Phase 5. Comprehensive device performance and physical CarPlay playback validation remain in Phase 6; build/signature checks alone do not prove receiver video or sound.

Acceptance results and measured local hydration work are recorded in [VALIDATION.md](VALIDATION.md).

Phase 5 subsequently routes `PosterItemLink` to the shared movie/series detail destination; its paged episode content replaces the earlier plain `SeriesView`. Shelf/grid paging, provider records and bookmarks retain their existing owners. See [DETAILS.md](DETAILS.md).

## Category interaction and system styling

The owner clarified this interaction during implementation. The native NextGen `TouchLibraryCategoryToggle`, `TouchLibraryCategoryPanel.choose`, and `TouchLibraryCategoryPresentation` were read directly: a circular floating control opens searchable category navigation, an X closes it, and choosing a category closes the panel. This app uses one native prominent circular SF Symbol button and a native sheet with the same circular X action. Full-row rectangular hit targets include category names, counts and intervening space. Movie/Series selection scrolls the existing lazy category list; it does not replace that list with a single-category filter. Live TV retains its existing channel-filter contract.

The selector exposes every metadata row through a native virtualized List, with cancellable search and scroll-to-selected behavior. All categories is a native toolbar action; the circle/X sits in a transparent native safe-area inset with no full-width footer surface. Native interactive keyboard dismissal and a search-presentation guard prevent automatic selection scrolling from interrupting typing. Custom red backgrounds, red selection marks and the full-width category footer are removed. At the owner’s request, the circle uses the system-blue prominent button style and its contrasting icon, rather than a faint bordered treatment, in both appearances. System fonts, semantic primary/secondary foregrounds and native button interaction states follow [Apple button guidance](https://developer.apple.com/design/human-interface-guidelines/buttons) and [dynamic system color guidance](https://developer.apple.com/design/human-interface-guidelines/color). Show All has a minimum 44-point target.
