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

Historical acceptance documents retain their dated results, with a current-scope notice. Prior App Store metadata and research remain historical artifacts; `Docs/AppStore/README.md` marks their old CarPlay name/claims as obsolete for submission. The obsolete CarPlay visual concepts were subsequently removed at the owner's request during documentation cleanup. The then-untracked CarPlay investigation was left untouched by that implementation; it is now preserved in the [historical archive](Archive/CARPLAY-CASTING-AUDIT.md).

No App Store Connect draft, uploaded/TestFlight build, App ID capability, provisioning profile or live subscription was modified. This change prepares the local source project. Store copy and screenshots must reflect the new iPhone/iPad scope before a future submission.


## VLC maintenance follow-up — 1 December 2026

The owner requested reuse of this version as a simple, fast VLC IPTV player, with a future $5 lifetime purchase instead of subscriptions. When asked about the trial, the owner explicitly deferred the monetization decision and asked to prioritize player simplicity and efficiency. This pass therefore preserves the working billing implementation and access checks. No trial, lifetime product, storefront price, purchase migration or external configuration change is included.

### Audit and controlled scope

The existing player was already one VLC engine. The provider, encrypted catalogue, lazy shelves, paged grids and artwork caches remain useful and were not removed merely to reduce file counts. Phases 1–5 remain the accepted data/browsing baseline. Read-only inspection covered the current coordinator, VLC wrapper, controls, subscription integration, library repository, artwork cache and persistence/roadmap documentation.

The available native reference's `Sources/NextGenVLCPlayer/VLCPlaybackClockObservation.swift`, `VLCPlayerView.swift` and `Sources/NextGenPlayback/PlaybackViewSessionLifecycle.swift` were inspected. They retain separate clock and terminal-cleanup concerns for their larger player. This app needs no new lifecycle service or copied reference components for the bounded cleanup below.

The concrete avoidable work was eager VLC initialization during `AppModel` creation; repeated identical `@Published` state writes on every clock callback; repeated Now Playing dictionary publication; duplicate audio deactivation from Close followed by the cover's dismissal callback; and an unused multi-engine protocol after CarPlay removal. The controls also showed the implementation label “VLC playback” and displayed Play while opening even though that action paused opening playback.

The implemented slice changes only existing playback owners and the thin player header. It introduces no new browsing/storage architecture, decoder, dependency, cache policy or layout redesign. Further audio-threading, query/import changes and wider device performance work require their own audit, plan and validation before proceeding.

### Changes

- `PlaybackCoordinator.swift` lazily creates and configures VLC only when authorized playback needs it. Browsing and rejected playback do not initialize the player.
- The coordinator uses its concrete VLC engine directly. The obsolete protocol was removed, and its remaining state/trace declarations moved from `PlaybackEngine.swift` to `PlaybackState.swift`; the checked-in project points to the new file, and the generator discovers it normally.
- UI state publishes only on state changes. Now Playing clock-only updates publish when the whole elapsed second changes; state and duration changes still publish immediately. This follows [Apple's elapsed-playback-time contract](https://developer.apple.com/documentation/mediaplayer/mpnowplayinginfopropertyelapsedplaybacktime), under which the system calculates elapsed time from the previous time and rate without frequent refreshes.
- Stop/dismiss cleanup is idempotent. Idle catalogue loads and repeated dismissals do not deactivate audio again. `VLCPlaybackEngine.play` avoids a second native stop when the coordinator already cleared its media.
- `PlayerView.swift` retains title, close, video, loading state, status, Play/Pause and failure guidance. The redundant engine label and its unused English/Turkish strings are removed. Opening playback correctly shows Pause, matching the existing action.
- The existing playback UI test now closes the first channel and starts a second channel, verifying reuse after dismissal. Playback and access tests share the existing phone/iPad tab-selection behavior through one test helper. Provider services, original URLs/container declarations, cache/data schema, shelf/detail behavior, preferences, supported OS versions and billing code are unchanged.

### Comparable synthetic observations

A desktop harness compiles the actual before/after coordinator source with the real Combine publisher and fake VLC, audio-session, Now Playing and billing owners. Only platform imports are substituted; source snapshots and harness are outside the checkout. The baseline includes the then-existing protocol conformance; the after build uses the concrete engine. Each run exercises the same operations and 100 unchanged-state clock callbacks across ten seconds of simulated media time.

| Observation | Before | After |
| --- | ---: | ---: |
| VLC instances constructed before playback | 1 | 0 |
| Audio deactivations for two idle cleanup calls | 2 | 0 |
| UI state publications for 100 unchanged-state clock callbacks | 100 | 0 |
| Now Playing updates for those 100 callbacks | 100 | 10 |
| Audio deactivations for Close followed by dismissal | 2 | 1 |

The harness also asserts successful start, Pause/resume and immediate Now Playing rates, close, rejected playback without Pro, and stopping an active player when access is revoked. These are call/publication counts with test doubles, not iPhone/iPad launch timings, frame rates, memory, video startup, battery or thermal measurements. Delaying VLC creation removes startup work but can move that initialization cost to the first playback request; no net first-play latency improvement is claimed.

### Follow-up validation

Completed on Xcode 27.2 / iOS 27.2 simulators:

- `PlaybackAndAccess.xcresult` passes all three selected scenarios on both iPhone 18 Pro and iPad (A16): direct IPTV playback, Pause/resume, close and second-channel reuse, licenses; authorized movie-detail playback and return; and rejected playback/empty restore without access. This is three scenarios on two devices, six successful runs, zero failures or skips. `test-summary.json` records the per-device results.
- Debug simulator build/test and the Release device-SDK build pass. Release uses `CODE_SIGNING_ALLOWED=NO`; this is compilation evidence, not a signed physical-device install or distribution build. Logs are `debug-tests.log` and `release-build.log`.
- The synthetic before/after harness passes its lifecycle, access-revocation and immediate playback-rate assertions. `baseline-counts.json`, `after-counts.json` and `count-comparison.json` record the comparable counts above; `After/PlaybackCoordinator.swift` was checked against the current production source with only platform imports substituted.
- The checked-in project and an externally regenerated project resolve every source file, include `PlaybackState.swift` and omit the obsolete engine protocol file. The generator itself is unchanged.
- Setup/settings/detail localization still validates 101 strings across ten languages. Debug/Release billing-key selection and `git diff --check` pass. No core/provider/cache source changed, so the earlier 109-test core run is historical evidence rather than a repeated run in this slice.
- `Attachments/manifest.json` identifies captured phone/iPad player screens. Both were visually inspected: video is visible, title/close and playback controls remain readable, and the implementation-only subtitle is gone.

The native builds report no app-source compiler warnings. The cloned external DerivedData cache emitted stale absolute-path warnings while rebuilding dependencies; these are new build-environment warnings, not source diagnostics. The existing App Intents extraction notice remains. The result bundle reports the previously observed synchronous audio-session API warning, without a new runtime-warning class in these selected scenarios.

Evidence lives outside the checkout at `/Volumes/Predator_Storage_1TB/Development/HarborBuilds/2026-12-01/player-efficiency`. It includes the actual before/after source snapshots, `Harness.swift`, result bundle, screenshots, logs and `source-manifest.json`. Disposable phone/iPad simulators were removed after validation. No user device, saved connection, uploaded build, App Store setting or billing product was changed.

Existing synchronous audio-session activation/deactivation remains; this slice reduces unnecessary calls without changing its concurrency contract. Full physical-device performance acceptance and the previously observed cached-browsing runtime warning are not resolved or reclassified by this cleanup. No earlier test count is presented as a new run.


## Saved playlist editing — 1 December 2026

The owner requested Edit and Remove for the saved playlist in Settings. The existing Remove action was already implemented with confirmation, but lived below all other settings. Add/replace used one form and saved to the same Keychain record only after successful import. The native reference's `Apps/iOS/PlaylistManagementViews.swift` was inspected for its editor-sheet and delete-confirmation interaction; no reference database, account or service was copied.

### Delivered behavior

Edit and Remove now sit together in the Playlist section. Edit reuses the renamed `PlaylistSetupView` and existing validation/progress/cancellation UI. The form prefills the saved name, mode, exact M3U/base URL and Xtream credentials, with the password masked initially. The primary action becomes Save changes. Cancel and interactive dismissal discard the transient form values.

`PlaylistSetupDraft` moved from the view into the core module so its prefill and URL/output-preservation policy can be tested directly. An unchanged Xtream base retains its exact saved URL; editing credentials/server retains the saved output declaration unless a new pasted address explicitly supplies another output. A name-only edit of a saved credential-bearing M3U does not re-prompt for Xtream or switch its mode.

`AppModel.updateConnection` compares the existing provider identity, which already excludes display names. Name-only edits update Keychain without a provider request, cache import, generation replacement or playback stop; Settings stays selected. URL, account, mode or output changes use the existing validated replacement pipeline. Failed/cancelled requests retain the old Keychain connection and catalogue. No database schema, billing, provider parsing, stream construction or cache policy changes are included.

Remove uses the existing delete operation and native destructive styling, now beside the saved connection. Confirmation includes Cancel; cancel keeps the playlist. Confirming returns to the connection form and removes the saved connection through its established owner.

Changed production files: `App/SetupView.swift`, `App/AppModel.swift`, `App/LibraryView.swift`, new `App/Core/PlaylistSetupDraft.swift`, localized Edit/Save strings and the Xcode source reference. Supporting changes cover six draft-policy tests, two end-to-end Settings scenarios, localization validation inputs, `Scripts/validate.sh` and this documentation. Risk concentrates in prefilled credentials/output preservation, offline rename identity, replacement rollback and shared add/edit form routing.

### Validation

115 core tests pass, including six new draft/prefill/output-preservation tests. `PhoneVerified.xcresult` passes both new edit scenarios: offline M3U rename with unchanged provider-request count, cancellation, failed replacement rollback, successful URL replacement, restart, removal cancellation/confirmation; and Xtream prefill, password masking/reveal, failed credentials with retained saved connection, successful source/output edit and restart. The native Settings/appearance regression also passed in `PhoneFinal.xcresult` before the final test text-entry stabilization. No failures in older bundles are counted as acceptance.

Intermediate UI runs exposed duplicated native alert accessibility nodes, a segmented-control assertion that needed `isSelected`, contextual/keyboard selection differences and a test expectation that did not match the fixture's explicitly disabled account status. Test selectors/text entry were corrected. Removal now uses a native alert attached to its button so Cancel is visibly available on both layouts; the native popover hid its cancellation action. Playlist-name autocorrection is disabled so user labels remain as typed. Phone captures in `PhoneAttachments` were visually inspected.

Debug build/test and the final development-signed Release device build pass. Strict code-signature and profile/identity checks pass. Localization validates 103 strings across ten languages; billing-key selection, regenerated-project source inclusion and `git diff --check` pass. Provider parsing/order, database schema, cache policy and subscription enforcement are unchanged.

The owner then requested installing the iPhone 14 build for hands-on testing instead of waiting for further simulator work. The additional `IPadVerified.xcresult` run was stopped at that request; final iPad edit acceptance is not claimed. The earlier Settings/appearance scenario passed on iPad before the final confirmation/text-entry changes. Physical-device edit acceptance remains the owner's next check.

Evidence is outside the checkout at `/Volumes/Predator_Storage_1TB/Development/HarborBuilds/2026-12-01/settings-playlist-edit`. Builds reuse existing external DerivedData/package caches rather than cloning their absolute paths. Device update evidence is recorded in `install.json`, `launch.json` and `signing-current.json`. The app is updated under the existing bundle identifier; no uninstall or user-data reset is part of deployment.

## Fullscreen playback controls — 1 December 2026

Owner requested removal of white player chrome, overlay transport controls,
playing-item information, timeline, ten-second skips and audio/subtitle selection.
Inspected existing player/coordinator and the available native reference's VLC
seek and track mapping before changing the two existing playback owners.

- `PlayerView` now uses an edge-to-edge black video surface with safe-area-aware
  white controls over dark gradients. Title, close, Play/Pause, timeline/time,
  ten-second skips and audio/subtitle selectors remain in the player.
- Tap the video to show/hide controls. Controls hide after five seconds of
  playback, remain visible when paused/failed, and do not auto-hide while
  scrubbing, choosing tracks or using VoiceOver.
- `VLCPlaybackEngine` exposes an equatable controls snapshot, updating the player
  without publishing progress through the application-wide coordinator. Time is
  rounded to whole seconds. Seek targets clamp to VLC's supplied duration;
  unknown-duration/non-seekable streams disable seek controls. Rapid skip taps
  accumulate against a short-lived pending target. Seeking never calls Play.
- Track names/order/IDs come directly from VLC. Selection uses actual track IDs;
  subtitle Off uses VLC's documented `-1`. Missing track types disable selectors.
- Player strings checked across all ten supported interface languages. Existing
  provider construction, saved connections, caches and billing were not changed.

Validation: Debug and Release device builds succeeded; signature/profile checks
passed. Only the existing AppIntents metadata-extraction warning appeared.
External desktop harness exercised the actual engine source with stubbed VLC:
seek bounds, repeated skips, non-finite targets, paused seeking, non-seekable guard,
track ID mapping/selection, subtitle Off and reset passed. This is logic evidence,
not native decoding, physical-device interaction or performance evidence.
Translation validation passed (112 checked strings across ten languages), as did
`git diff --check`. Build logs and the harness live outside the checkout under
`HarborBuilds/2026-12-01/player-controls`.

Release installation on the paired iPhone 14 Pro succeeded. Automatic launch was
blocked by the locked device; owner must unlock and open EAZY IPTV for testing.
Remaining acceptance: inspect portrait/landscape player on device, scrub and use
repeated skips on seekable VOD, switch supplied audio/subtitle tracks, disable
subtitles, verify pause/resume/close and disabled seeking on non-seekable Live TV.

## Seekbar regression — 1 December 2026

Owner reported that seeking into the middle of a provider video ended/stopped
playback. Investigation inspected the current player, installed VLCKit 3.6
headers and the native NextGen seek/transport-intent implementation. The original
slider reset its draft when editing began, committed only through SwiftUI's
editing callback, and sent normalized position requests. A one-second pending
request also appeared as playback time before native acknowledgement.

Changes are contained to playback presentation/engine, source registration,
localization coverage and focused UI fixture/tests:

- `PlaybackSeekSlider` uses native UISlider tracking events. Touch drag previews
  remain local; release commits, cancellation discards, a touch without movement
  does not seek, and accessibility changes commit without requiring touch-up.
  Final identical value-change/release events submit only one seek.
- VLC receives absolute millisecond timestamps. Bounds and actual seekability
  remain enforced; stream URLs, formats and provider data are untouched.
- Pause intent survives VLC buffering callbacks. The native clock remains
  separate from the requested position; while paused, the slider can retain its
  requested position until acknowledgement. Rapid ±10-second commands retain
  their target for up to five seconds while playing, or while paused until
  acknowledgement/resume. Engine elapsed time remains native clock data.
- End/error status is retained if VLC subsequently emits stopped, until explicit
  cleanup or a new play. Diagnostics contain only numeric seek/transport values;
  raw VLC logging stays disabled and Release tracing requires the existing
  diagnostics environment flag.

Evidence: original finite-video UI test failed after a paused 25% seek. A later
instrumented observation showed 0:19 / 63% instead of the requested quarter
position, despite Paused status. This established a timeline regression; it did
not establish the provider-specific middle-seek failure on the synthetic clip.
The public [VLCKit 3.x source](https://github.com/videolan/vlckit/blob/3.0/Sources/VLCMediaPlayer.m)
confirms that public time/position getters are event-cached, supporting the
separation between requested paused position and actual clock acknowledgement.

The owner tested the installed absolute-timestamp/native-slider fix on the paired
iPhone 14 Pro and reported “perfecto working”. Safe device capture showed middle
seek targets followed by active video/playing state, including a later second
position, with no stop/end event observed for those attempts. This is one owner
stream/session acceptance, not a promise that all provider endpoints seek.

External engine/coordinator harnesses exercised actual source with stubbed VLC
and UISlider: timestamp units, bounds, delayed repeated skips, actual-vs-requested
progress, paused buffering/resume, non-seekable guard, terminal outcomes, reset,
release-only commit, duplicate suppression, no-op touch, cancellation and
accessibility adjustment passed. These are logic checks, not native playback.
Native UI regression uses a finite 30-second synthetic MP4 supplied outside the
checkout to `Scripts/fixture-server.py --port 18770 --video-fixture <file>`; its
HTTP handler supports byte ranges. Build/results/capture artifacts stay outside
the checkout under `HarborBuilds/2026-12-01/seekbar`. No real credentials enter
fixtures, tests or this report. Earlier EPG/App Store work remains independent.

Final acceptance: native finite-video UI regression passed in 45.2 seconds,
covering touch mid-seek followed by advancing playback, paused quarter-position
seek, resume with native clock in the new range, ±10 seconds and dismissal.
Exported paused/playing overlays were inspected. A preliminary check was also
corrected to reveal auto-hidden controls before reading their accessibility
labels; test artifacts retain the earlier failures. Final Debug/Release device
builds and strict signature/profile validation passed; only the existing
AppIntents metadata-extraction warning remained. Localization check covered 121
keys across ten languages. Final Release installed on the same iPhone 14 Pro,
including the paused-position and duplicate-submission refinements. The earlier
owner device retest established that the middle-seek fix worked on their stream.
