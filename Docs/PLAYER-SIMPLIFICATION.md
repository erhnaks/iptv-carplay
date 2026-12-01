# iPhone/iPad player simplification — 1 December 2026

The owner explicitly requested removal of CarPlay and all related video/decoding experiments, leaving a simple IPTV player. This request supersedes the earlier instruction to preserve CarPlay contracts. No further browsing, detail or persistence redesign is included.

## Investigation and decision

The app already played normal IPTV streams through `VLCPlaybackEngine`. CarPlay was a separate scene and two custom configurations in the same target and bundle ID. Its compatibility engine inspected codecs, optionally remuxed or transcoded through a private Objective-C producer, segmented MPEG-TS, hosted a temporary HLS HTTP endpoint and handed playback to AVPlayer. Debug launch hooks, startup measurements, receiver signals and alternate provider HLS URLs supported that experiment. AVPlayer's remaining phone usage was a diagnostic sample control.

The native reference checkout was available. `Sources/NextGenVLCPlayer/VLCPlayerView.swift` was inspected for its existing player/state boundary. No reference player, SDK, credentials, account data or database was copied. The existing app-owned VLC implementation remains the playback owner.

## Delivered scope and changed files

- Removed `App/CarPlay`, `App/HarborCarPlay.entitlements`, the `HarborCarPlay` scheme, and the `CarPlay`/`CarPlayRelease` configurations from the checked-in project and `Scripts/generate-project.rb`.
- Removed `CompatibilityPlaybackEngine`, `NativePlaybackEngine`, `BridgeHTTPServer`, `BridgeVLCProducer.h/.m`, the bridging header, `BridgeSourceResolver`, `BridgeWorker`, `TransportStreamSegmenter`, `PlaybackPreparation` and `PlaybackStartupTiming`.
- Simplified `HarborApp`, `PlaybackCoordinator`, `PlaybackEngine`, `PlayerView` and `VLCPlaybackEngine`. Removed CarPlay destinations/capability checks, sample launch hooks, codec probes, conversion controls, HLS delivery and experimental route-picker UI. Live TV and detail actions call the same direct VLC playback entry point.
- Replaced `DiagnosticsView` with `LicensesView`, reachable directly from Settings. Preserved VLCKit notices, removed obsolete app diagnostic-sample attribution and included the already-bundled RevenueCat license. Removed unused experiment/car questionnaire strings; translated the license entry across the ten existing settings languages.
- Removed the derived alternate playback URL from `Channel` and Xtream mapping. Kept original URLs, protocol construction, container declarations, authentication, raw provider metadata and ordering. Removed the obsolete debug-source call from `AppModel`.
- Removed experiment tests, bridge checker and obsolete receiver procedure. Updated provider-integrity/cache tests, billing configuration checks, generic signing checker, README, engineering scope and current architecture notes. The validation script now removes stale copied Swift sources before materializing its generated test package.
- Added a legacy-channel/cache regression and an end-to-end IPTV playback, Pause/resume, dismissal and license-screen check. Existing import, cache, browsing, detail and subscription tests remain.

The public VLCKit binary still contains its normal decoding implementation and bundled codecs. Those are necessary for IPTV playback; no additional transcoder or decoder dependency was introduced or copied.

## Data and regression boundaries

The bundle identifier remains `com.erhan.harboriptv`. Keychain access, encrypted catalogue/detail caches, preferences, source ordering, artwork handling and RevenueCat identity remain in place. There is no schema change, reset, uninstall or migration. Older cached channel JSON may contain the removed optional derived URL; Codable ignores that obsolete field while preserving the original provider channel data.

All playback starts/resumes still require Pro. Subscription expiry still stops playback; five-minute access refresh, media commands, audio interruptions, headphone disconnection, background pause and dismissal handling remain. Debug uses RevenueCat Test Store by default and Release uses the Apple key. Removing the Objective-C bridge exposed an implicit Foundation import in `SubscriptionStore`; that file now imports Foundation explicitly.

Risk concentrates in shared playback lifecycle, old cached payload decoding, license presentation and Xcode configuration removal. No physical-device, thermal, memory, frame-rate or startup-performance gain is claimed. Remaining provider-format support is the existing VLC player's support. Picture-in-picture, EPG, downloads and a multi-playlist management UI were not added.

## Validation

Completed with Xcode 27.2 and iOS 27.2 simulators:

| Check | Evidence / result |
| --- | --- |
| Core suite | `core.log`: 109 tests pass, including provider URLs/containers/order, persistence, cache isolation/rollback, detail mapping and legacy cached-channel decoding. Obsolete experiment tests were removed. |
| Retained phone regressions | `PhoneChecks.xcresult`: eight existing scenarios pass — M3U import/restart/removal, Xtream import/categories/episodes/restart, offline Xtream catalogue/episode restart, movie details/cache/return, ordered episode paging with one request, Settings/appearance persistence, Pro movie playback and locked playback/empty restore. |
| Direct IPTV playback and licenses | `PlaybackPhoneIPad.xcresult`: the corrected test passes on both iPhone 18 Pro and iPad (A16). It imports a playlist, reaches VLC Playing, pauses/resumes, closes back to browsing and opens/closes licenses. Combined evidence covers nine distinct phone scenarios and this playback scenario on iPad. |
| Builds | Debug simulator build-for-testing and final Debug build pass. Final Release device-SDK build passes with signing disabled; this is compilation evidence, not a signed-device install. Logs: `debug-build.log`, `debug-final.log`, `release-final.log`. |
| Removed capability | Built Debug bundle keeps the bundle ID and has no CarPlay scene, linked CarPlay framework or signed CarPlay entitlement. Release contains no experiment symbols, Test Store key or Debug subscription override names. `bundle-check.json` and `release-bundle-check.json`. |
| Project generation | Regenerated into the external `GeneratorCheck` directory: only Debug/Release, licenses included, obsolete sources absent. Existing checked-in project passes the same inspection. |
| Static checks | 101 setup/settings/detail strings validate across ten languages; Debug/Release billing-key checks, Ruby/shell syntax and `git diff --check` pass. |

The first phone bundle records one failure in the newly added test: the lazy Settings list had not scrolled far enough to expose the license row. Playback, Pause and resume had already passed. The test now scrolls before selecting that row; its final phone/iPad rerun passes. The first multi-device launch emitted little live output; its completed result bundle confirms both successful device runs and includes four screenshots. `PlaybackAttachments/manifest.json` identifies the phone/iPad player and license captures. Visual inspection confirmed visible video and reachable controls on both devices. The final resource-only cleanup removed the obsolete sample attribution from the notices; both configurations were rebuilt afterward.

Initial build attempts also exposed a stale absolute path in the reused external SwiftPM artifact cache and the implicit Foundation import described above. The cache was cloned/rebased outside the checkout, the import was fixed, and subsequent builds pass. These failed attempts are not counted as acceptance.

Builds retain the existing App Intents metadata-extraction notice; no new app compiler warning was observed. Simulator runs emit synchronous audio-session API warnings, and the offline-browsing run also emitted one SwiftUI publishing-during-view-update warning. No baseline attribution is claimed for that runtime warning. These diagnostics remain outside this removal slice. Physical iPhone/iPad playback, Apple Sandbox purchases, device performance and exhaustive appearance/rotation/accessibility testing were not repeated.

Evidence is outside the checkout at `/Volumes/Predator_Storage_1TB/Development/HarborBuilds/2026-12-01/player-simplification`.

## Historical records and external services

Historical acceptance documents retain their dated results, with a current-scope notice. Prior App Store metadata, research and visual concepts remain historical artifacts; `Docs/AppStore/README.md` marks their old CarPlay name/claims as obsolete for submission. The existing untracked `Docs/CARPLAY-CASTING-AUDIT.md` was left untouched.

No App Store Connect draft, uploaded/TestFlight build, App ID capability, provisioning profile or live subscription was modified. This change prepares the local source project. Store copy and screenshots must reflect the new iPhone/iPad scope before a future submission.
