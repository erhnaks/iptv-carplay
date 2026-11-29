# Harbor IPTV

A self-contained iPhone MVP for one saved **M3U or Xtream** source, Live TV / Movies / Series browsing, categories, search, and VLC playback. SwiftUI screens sit over small import/provider services, a device-only Keychain store, and replaceable playback engines. English source strings provide readable fallback text for every app-owned label; Turkish translations are retained. System colors and semantic backgrounds follow light/dark appearance. Deployment target: iOS 26.4+, using Xcode 27.2.

Open `Harbor.xcodeproj` and run **Harbor** on an iPhone simulator or your own signed iPhone. The public Swift package is pinned; no access to the reference repository or private dependencies is required. The checked-in project is ready to open. To regenerate it, run `ruby Scripts/generate-project.rb` with the `xcodeproj` gem installed; this rewrites the generated project and its schemes.

Tap **Add playlist**, then choose **M3U** or **Xtream**. M3U takes the original playlist URL. Xtream takes server URL, username, and password; alternatively paste a provider `get.php` URL in Xtream mode and leave both credential fields blank. Base paths such as `/panel` are retained while PHP endpoint suffixes are normalized. When a pasted M3U link contains Xtream credentials, a native prompt offers **Use Xtream**, **Keep M3U**, or **Cancel** before contacting either endpoint. Detection is syntactic and does not promise API support. A failed detected-Xtream attempt offers the original M3U URL as an explicit fallback. M3U mode never silently changes to Xtream.

Use the native Live TV, Movies, Series, and Connection tabs. In each content tab, then filter with **All categories** and search by title or category. Xtream sections load on demand; series opens episodes in numeric season/episode order. M3U categories come from `group-title`; explicit metadata and conventional provider paths distinguish movies/episodes, with unknown entries remaining in Live TV. Provider category order and IDs are preserved; duplicate IDs are ignored and missing category references remain browsable. Manual category renaming/reordering/hiding is outside this MVP. Category membership is indexed once off the main thread. Search is cancellable and debounced, and results display in batches of 100 with **Show more**; batching does not limit import size or search coverage. Provider logos/covers appear when supplied, with native symbol placeholders otherwise.

Connection credentials stay only in this app's device Keychain, without sync or transfer to another device. No provider credentials or user data are copied from NextGen. A failed new import does not overwrite the saved connection. Catalogue data reloads from the provider on launch; an offline catalogue is outside this slice. Refresh is available in the library menu and Connection tab; change/remove and playback checks are in Connection. Onboarding includes a user-triggered Paste control and keeps Add playlist visible above the bottom safe area. Unsupported M3U directives, including custom headers, are reported and ignored. HTTP is allowed for user-supplied providers; HTTPS is recommended.

There are **no app-imposed download-size, item-count, or M3U line-length caps**. M3U downloads go to a temporary file and use the reference parser's streaming line/entry API. The full playlist is not loaded into a single Data/String or duplicated entry array. Cancellation and normal system network handling remain available. Xtream JSON downloads are file-backed and memory-mapped for decoding; loaded catalogue rows remain in memory.

The default app focuses on the iPhone: add a playlist, browse channels, and play with VLC. **Playback checks** provides the same public Apple HLS sample through AVPlayer and VLC, plus library licenses. CarPlay session diagnostics are hidden in the default app.

**HarborCarPlay** retains the initial foundation in the same app target and bundle ID, using a separate `CarPlay` build configuration requesting only `com.apple.developer.carplay-video`. On 29 November 2026, **Harbor Player** was registered in [App Store Connect](https://appstoreconnect.apple.com/apps/6840588035/distribution/info) with bundle ID `com.erhan.harboriptv`, SKU `harbor-player-ios`, and primary language English (U.K.). CarPlay Video was enabled on this new explicit App ID using the team's available capability. A signed development build and matching profile were verified to contain the video entitlement, and the profile includes iPhone 12 Pro. The standard Harbor configuration still has no CarPlay scene or restricted entitlement. Simulator and physical receiver validation remain separate work.

The native CarPlay list starts with the HLS control, followed by paginated playlist browsing using AVPlayer and an explicitly unproven VLC receiver probe. Video capability is checked before starting from CarPlay. iOS and the vehicle enforce video availability. VLC phone video and audio routing do not establish VLC CarPlay video delivery. Native HLS routing does not establish general IPTV format support. Ordinary CarPlay support does not establish Honda video compatibility.

The CarPlay development build includes **Auto · choose compatible playback**, **Native · prefer provider HLS**, **Repackage on iPhone**, **Convert audio only · preserve video**, and **Convert to H.264 on iPhone** in its Playback mode list. Auto first tries native playback for an existing HLS URL or explicitly advertised provider HLS alternative. Otherwise it inspects actual stream codecs, preserves AVC/AAC when suitable, converts other audio to AAC while copying AVC video, and uses full H.264/AAC conversion when required. HEVC can remain unchanged through native HLS; the MPEG-TS bridge conservatively converts it to AVC. Startup fallbacks are bounded and stop once playback has begun. Existing saved mode choices are preserved; choose Auto once to enable it on an existing install.

A Swift MPEG-TS segmenter feeds AVPlayer through a temporary, token-scoped iPhone HLS endpoint. No separate conversion server is used. The receiver must be able to reach that endpoint; the current Mac/simulator setup's network reachability has been checked, while physical-car transport remains unverified. VOD seeking through the bridge is limited to the prepared rolling window; native playback retains its own seeking behavior. Full video conversion can increase battery use and heat. Original URLs and phone VLC playback remain available. Choose the content section on iPhone, then start playback from its matching CarPlay list. See the manual test procedure in `Docs/CARPLAY.md`.

Phone **Connection → Playback checks → Startup timing** now shows the most recent Auto/compatibility startup, its preparation attempts, current waiting stage, pause time, and observed stage durations. Timings include source-data observation, stream preparation, independent-frame wait, chunk buffering, native-player loading, and local HLS delivery signals. They can overlap and do not establish visible receiver picture or sound. Debug builds retain the latest 20 finished timing records without source URLs or credentials. Buffering and codec-selection policy are unchanged by this instrumentation.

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
