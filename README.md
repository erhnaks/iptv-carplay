# EASY IPTV Player

A native iPhone/iPad IPTV player for the user's own M3U playlist or Xtream connection. SwiftUI browsing uses an encrypted SQLite catalogue cache and VLC playback. Provider URLs, containers, metadata and source order remain authoritative.

**Release status:** submitted for App Review, reported by the owner on **1 December 2026**. Approval and public release are not established by that report. See [release status and evidence](Docs/RELEASE-READINESS.md).

The current listing and installed display name are **Easy IPTV Player Xtream & M3U**. Technical project name `Harbor` and bundle identifier `com.erhan.harboriptv` remain unchanged to preserve existing data and purchase identity.

## Build and run

Open `Harbor.xcodeproj`, select **Harbor**, and run on an iPhone/iPad simulator or a device signed with your team. Deployment target: **iOS 26.4+**; recorded builds use **Xcode 27.2**. Public Swift packages are pinned; the native reference checkout is not required to build.

The checked-in project is ready to open. To regenerate it, install the `xcodeproj` Ruby gem and run:

```sh
ruby Scripts/generate-project.rb
```

This rewrites the generated project and schemes. For an actual signed build, inspect its identity/profile with:

```sh
python3 Scripts/check-signing.py /path/to/Harbor.app
```

## Current behavior

- One saved M3U/Xtream connection, with import, edit, refresh and removal in Settings. Credentials stay in the device-only Keychain; failed replacements retain the working connection and catalogue.
- Live TV lists, shared searchable category selection, Movies/Series shelves with at most 20 initial posters, complete paged Show All grids, safe details and provider-ordered episodes.
- Independent EPG refresh, account-scoped artwork/detail caches, offline catalogue reuse and last-good content after failed refreshes.
- Local favourites with manual ordering, watch progress/resume, Play from beginning and scoped history removal.
- System/Light/Dark appearance, Dynamic Type, native iPad layouts and localized controls. Existing feature-specific translation limits remain documented.

Every playback start/resume requires RevenueCat `pro` access. The owner deferred paywall/offer experiments; existing billing remains active. A configured lifetime product does not establish a completed lifetime-only migration. See [billing and access](Docs/SUBSCRIPTIONS.md).

CarPlay and conversion/receiver experiments are removed. Cloud sync, downloads and multiple-connection management are outside the current scope. Follow [engineering rules](AGENTS.md) before changing production code.

## Validation

```sh
bash Scripts/validate.sh
```

The script runs localization/billing checks, core tests and selected simulator regressions. It uses disposable loopback fixtures and `/tmp/harbor-iptv-build` for build outputs, package caches and results. Override `HARBOR_BUILD_ROOT` only with a directory outside the checkout; use `HARBOR_SIMULATOR_ID` to select an available iPhone simulator. Simulator signing must stay enabled for Keychain access. The playback fixture uses a public Apple HLS sample and requires internet access.

The latest recorded full core suite is **186 tests**, from [performance maintenance](Docs/PERFORMANCE.md); this documentation cleanup does not rerun app tests or establish device performance. See [validation history](Docs/VALIDATION.md) for exact evidence and limits.

## Documentation

Start with the [documentation index](Docs/README.md). It separates current implementation guides, release/store evidence and superseded historical records. Detailed connection behavior is in [playlist setup](Docs/PLAYLISTS.md); remaining engineering work is in the [roadmap](Docs/ROADMAP.md).
