# Harbor IPTV

A self-contained iPhone MVP for one saved **M3U or Xtream** source, Live TV / Movies / Series browsing, categories, search, and VLC playback. SwiftUI screens sit over small import/provider services, a device-only Keychain store, and replaceable playback engines. English and Turkish strings are included. Deployment target: iOS 26.4+, using Xcode 27.2.

Open `Harbor.xcodeproj` and run **Harbor** on an iPhone simulator or your own signed iPhone. The public Swift package is pinned; no access to the reference repository or private dependencies is required. The checked-in project is ready to open. To regenerate it, run `ruby Scripts/generate-project.rb` with the `xcodeproj` gem installed; this rewrites the generated project and its schemes.

Tap **Add playlist**, then choose **M3U** or **Xtream**. M3U takes the original playlist URL. Xtream takes server URL, username, and password; alternatively paste a provider `get.php` URL in Xtream mode and leave both credential fields blank. Base paths such as `/panel` are retained while PHP endpoint suffixes are normalized. M3U mode never silently changes to Xtream.

Choose Live TV, Movies, or Series, then filter with **All categories** and search by title or category. Xtream sections load on demand; series opens episodes in numeric season/episode order. M3U categories come from `group-title`; explicit metadata and conventional provider paths distinguish movies/episodes, with unknown entries remaining in Live TV. Provider category order and IDs are preserved; duplicate IDs are ignored and missing category references remain browsable. Manual category renaming/reordering/hiding is outside this MVP.

Connection credentials stay only in this app's device Keychain, without sync or transfer to another device. No provider credentials or user data are copied from NextGen. A failed new import does not overwrite the saved connection. Catalogue data reloads from the provider on launch; an offline catalogue is outside this slice. Refresh and remove are in the playlist menu. Unsupported M3U directives, including custom headers, are reported and ignored. HTTP is allowed for user-supplied providers; HTTPS is recommended.

There are **no app-imposed download-size, item-count, or M3U line-length caps**. M3U downloads go to a temporary file and use the reference parser's streaming line/entry API. The full playlist is not loaded into a single Data/String or duplicated entry array. Cancellation and normal system network handling remain available. Xtream JSON downloads are file-backed and memory-mapped for decoding; loaded catalogue rows remain in memory.

The default app focuses on the iPhone: add a playlist, browse channels, and play with VLC. **Playback checks** provides the same public Apple HLS sample through AVPlayer and VLC, plus library licenses. CarPlay session diagnostics are hidden in the default app.

**HarborCarPlay** retains the initial foundation in the same app target and bundle ID, using a separate `CarPlay` build configuration requesting only `com.apple.developer.carplay-video`. Entitlement and App Store Connect setup are deferred to the next stage. The standard Harbor configuration has no CarPlay scene or restricted entitlement. CarPlay needs a newly approved App ID and a matching profile; adding an entitlement file is not approval.

The native CarPlay list starts with the HLS control, followed by paginated playlist browsing using AVPlayer and an explicitly unproven VLC receiver probe. Video capability is checked before starting from CarPlay. iOS and the vehicle enforce video availability. VLC phone video and audio routing do not establish VLC CarPlay video delivery. Native HLS routing does not establish general IPTV format support. Ordinary CarPlay support does not establish Honda video compatibility.

Run core tests and provider/category simulator checks with:

```sh
bash Scripts/validate.sh
```

The script uses `/tmp/harbor-iptv-build` for all build outputs, package caches, and test results. Override `HARBOR_BUILD_ROOT` with another directory outside the repository and `HARBOR_SIMULATOR_ID` with an available iPhone simulator. It starts a disposable loopback playlist server and stops it on exit. Simulator signing must remain enabled for Keychain access.

The default validation run covers import, authentication errors, category browsing, and persistence. The existing native/VLC sample test is optional and excluded from that run; it is not repeatedly run for provider-only changes.

Core tests use a small Swift package materialized outside the checkout from `Scripts/CoreTests.Package.swift` and the original source/test files. Keeping the test manifest outside the workspace root also prevents automatic Swift package indexing from creating a local `.build` directory. The iOS app is opened through its Xcode project.

For device signing, select your own team in Xcode. To inspect an actual signed build:

```sh
python3 Scripts/check-signing.py /path/to/Harbor.app
python3 Scripts/check-signing.py /path/to/Harbor.app --require-carplay
```

See [validation results](Docs/VALIDATION.md), [receiver test procedure](Docs/CARPLAY.md), and [dependency/license provenance](Docs/DEPENDENCIES.md). No subscriptions, CloudKit, profiles, EPG, downloads, or migration code are included.
