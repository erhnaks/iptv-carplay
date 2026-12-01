# CarPlay casting and screen capture audit

Historical investigation. CarPlay and receiver experiments were subsequently removed at the owner’s request; this proposal is superseded and is not authorization to restore them. See [player simplification](../PLAYER-SIMPLIFICATION.md).

Date: 1 December 2026. Status: investigation and proposed work for owner review.
No production implementation, entitlement change, installation or release is
authorized by this document. This does not start roadmap Phase 6.

## Requirement and evidence boundary

The owner requires video on the vehicle display only while parked. A button
labelled "I'm parked" is not verification of vehicle state. Zero GPS speed also
does not distinguish Park from waiting in traffic. The receiver/system's native
video restrictions must remain effective; an unknown or unsupported custom
display path cannot be accepted as enforcing this requirement.

The owner reports that CarScreen: Video & Navigation, App Store ID 6824029240,
appeared on the Honda CR-V immediately after cable connection. Opening its icon
and casting a movie from its iPhone player produced vehicle video. That is a
reported physical result, not a test performed during this audit. The owner also
reports that it could show video while the vehicle was moving. This audit does
not establish another developer's implementation or its legal status.

The supplied CarScreen screenshots describe a separate whole-phone feature:
Start mirroring, select CarScreen, Start Broadcast, then open another app. They
show instructions and a disconnected vehicle, not evidence that this capture
flow was used in the successful movie-casting test. Navigation and mirroring
features do not prove the app's signed entitlements or receiver transport.

## Existing application

- `App/MediaDetailView.swift` and `App/LibraryView.swift` start phone playback
  through `VLCPlaybackEngine`. Its drawable is a local `UIView`.
- `App/Playback/PlayerView.swift` includes `AVRoutePickerView`, prioritizing
  video destinations. It does not implement a handoff from local VLC to the
  native or compatibility engine. A route button alone does not establish VLC
  external video delivery. This is a confirmed integration gap, not proof of
  the complete cause of the Honda failure.
- `PlaybackCoordinator` already owns VLC, AVPlayer and the compatibility
  pipeline. `CompatibilityPlaybackEngine` outputs through the existing native
  engine. Reuse these owners rather than introducing another playback service.
- `CarPlaySceneDelegate` uses the video entitlement, native templates and
  `CPPlaybackConfiguration`. It guards browsing and car playback on session
  video support. It does not implement a custom drawing window.
- The project has no screen-capture implementation or broadcast extension.
  Its minimum iOS version is 26.4.
- The native reference project is available. Its inspected
  `Sources/NextGenKSPlayer/KSPlayerView.swift` configures a long-form-video audio
  session. That is not evidence of a CarPlay mirroring or parked-state solution.
  No reference credentials, account data or databases were accessed.

## Checks performed in this audit

Actual signed artifacts were checked with `Scripts/check-signing.py`, and their
built Info.plists were inspected. Artifacts are under
`/Volumes/Predator_Storage_1TB/Development/HarborBuilds/2026-11-30/phase5/DeviceData/Build/Products`.

| Artifact | Identity/profile match | Unexpired profile | Video entitlement in app and profile | CarPlay scene |
| --- | --- | --- | --- | --- |
| `CarPlay-iphoneos/Harbor.app` | Pass | Pass | Yes | Yes |
| `Release-iphoneos/Harbor.app` | Pass | Pass | No | No |

The CarPlay artifact also declares background audio and `LongFormVideo` initial
route sharing. The Release artifact declares neither. These checks establish
artifact configuration, not which artifact was installed during the Honda test.
CoreDevice inventory currently marks the recorded iPhone 12 Pro unavailable;
the current installation and Honda session could not be inspected. No device
was installed, launched, reset or captured. No new build, playback, frame-rate,
device-memory or physical receiver result is claimed.

## Verified platform distinctions

1. **Capture is separate from vehicle presentation.** Current Apple guidance
   supports screen capture through ScreenCaptureKit on iOS 27. The local
   `iPhoneOS27.2.sdk` confirms `SCContentSharingPicker` availability from iOS
   27.0. ReplayKit's picker and broadcast APIs remain declared but are
   deprecated from iOS 27; deprecation is not proof that existing apps stop
   working. Earlier advice that every new capture implementation requires a
   broadcast extension was incomplete. Preserve iOS 26.4 support: any newer
   capture feature needs availability guards and a separately validated older
   OS policy. Do not raise the deployment target as an incidental change.
2. **Capture does not supply a car receiver or Park interlock.** Captured
   samples need a compatible presentation/transport path. They do not make an
   unsupported receiver video-capable or establish its gear state.
3. **Capability is not current permission.** The SDK and Apple documentation
   state that `supportsVideoPlayback` remains constant for a session while
   video availability may change. The inspected `CPLimitableUserInterface`
   flags concern keyboards and lists; they are not a public Park signal.
4. **Native presentation owns the video restriction.** Apple states that its
   CarPlay video presentation can become audio-only when video is unavailable.
   A custom drawing surface must not be assumed to receive this protection.
5. **An icon can be supported without claiming video support.** Apple documents
   an audio entitlement for apps supporting audio listening, and its WWDC26
   session recommends combining audio/video entitlements for suitable apps.
   However, current entitlement-reference search results contain conflicting
   combination notes. Verify the permitted combination against current Apple
   guidance and actual provisioning before promising a combined configuration.
   An audio-only diagnostic configuration avoids assuming that combination.
   Either approach requires appropriate capability approval/provisioning and
   an actual audio browsing/playback mode. Our current blanket video guards
   would need adaptation. Adding an entitlement alone would neither provide
   that mode nor enable video on an unsupported receiver.
6. **Navigation is not a documented video workaround.** Apple reserves its
   navigation drawing window for map content. CarScreen's navigation feature
   does not prove it uses this window for video. Adding navigation solely to
   obtain a video surface is not a validated implementation plan.

No universal, documented parked-only workaround for receivers lacking native
video support was established by this investigation.

## Proposed controlled slices

### A. Resolve launcher eligibility first

Verify the exact installed build and its signed configuration when the phone is
available. In particular, distinguish the ordinary Release build, which has no
CarPlay scene/entitlement, from the video-entitled build. Check the app's
availability in the iPhone's CarPlay customization list and receiver launcher.
An absent video-only app is consistent with a session that does not advertise
video support, but that session capability has not been measured on this Honda.

The next proposed implementation slice is a properly provisioned audio-capable
CarPlay diagnostic mode for legitimate audio listening. First confirm access to
the audio capability. Use an isolated audio-only configuration if a combined
audio/video profile has not been confirmed. Adapt `CarPlaySceneDelegate` and
`PlaybackCoordinator` so ordinary audio browsing/playback is not blanket-gated
on video support; use audio presentation and appropriate Now Playing metadata.
Keep video disabled on that diagnostic path. Update entitlements, project
generation/configuration and signing validation only within the approved scope.

Acceptance: verify actual audio entitlement/profile and scene; confirm icon,
launch, bounded content list, sample audio, subscription gate and disconnect
cleanup in a non-video simulator profile, then on the parked Honda. Validate
existing video configuration separately. A successful audio-mode launcher test
is not acceptance of Honda video. The iPhone 12 Pro was checked again after the
owner emphasized the missing icon; CoreDevice still reports it unavailable.

### B. Establish a native receiver baseline

After launcher eligibility is resolved, use the existing Playback checks native
Apple HLS sample and system
route picker from the phone; full-phone capture is unnecessary for this test.
Record receiver model/firmware, iOS, connection type, video destination presence,
visible moving picture and sound. Do not infer video delivery from an audio
route, progressing clock or AVPlayer external-playback flag.

Use simulator/system restriction controls to verify unavailable-video behavior;
this does not replace physical receiver acceptance. Do not require the owner
to operate test controls while driving. A failed native sample leaves receiver
compatibility unresolved and is not justification for a navigation workaround.

### C. Complete direct casting, if B proves a compatible video path

Propose a small change in `PlayerView` and `PlaybackCoordinator` that explicitly
selects native/compatible output for casting. Retain source and playback context
so an engine switch does not guess URLs, lose provider identity or create two
concurrent streams. Keep subscription enforcement, cancellation, disconnect
cleanup, interruption handling and phone playback intact. Reuse existing
preparation/output components; identify any necessary additional files in the
implementation review.

Acceptance: one native control and representative authorized provider content
produce picture plus sound while allowed; system-unavailable video does not
remain visible. Verify stop, cancel, route loss, reconnect, engine switching,
subscription expiry and unchanged provider URL/container values. Build all four
configurations and recheck actual signed/profile entitlements.

### D. Optional screen capture, after receiver baseline succeeds

Only if whole-phone mirroring remains a requirement, prototype user-approved
ScreenCaptureKit capture on iOS 27 with synthetic visual/audio content. Validate
capture stop/cancel, background behavior, privacy-sensitive UI and bounded
buffering before connecting it to any car output. Do not record or log real
screens, credentials or provider URLs. Retain existing playback on iOS 26.4;
an older-OS capture fallback requires its own validation.

Screen samples need encoding/packaging before any AVPlayer-compatible stream;
reusability of the existing server/segmenter must be measured rather than
assumed. Prove actual receiver output and system video suppression before
integrating. Protected content may be unavailable to capture; do not promise
that mirroring captures every app or video.

## Sources

- [Apple: CarPlay video, audio/video entitlements and system behavior](https://developer.apple.com/videos/play/wwdc2026/212/)
- [Apple engineer: capability versus availability and automatic audio-only transition](https://developer.apple.com/forums/thread/831710)
- [Apple: session video capability](https://developer.apple.com/documentation/carplay/cpsessionconfiguration/supportsvideoplayback)
- [Apple: capture screen content on iOS](https://developer.apple.com/documentation/screencapturekit/capturing-screen-content-on-ios)
- [Apple: system content-sharing picker](https://developer.apple.com/documentation/screencapturekit/sccontentsharingpicker)
- [Apple: legacy broadcast picker](https://developer.apple.com/documentation/replaykit/rpsystembroadcastpickerview)
- [Apple: audio entitlement and permitted playback](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.carplay-audio)
- [Apple: capability approval and provisioning](https://developer.apple.com/documentation/carplay/preparing-your-ios-app-for-carplay-development)
- [Apple: navigation window is for maps](https://developer.apple.com/documentation/carplay/building-your-apps-initial-carplay-interface)
- [Exact CarScreen App Store identity](https://apps.apple.com/gb/app/carscreen-video-navigation/id6824029240)
- [That developer's privacy policy: mirroring/casting and directions](https://raw.githubusercontent.com/mlhkcmn05-design/carscreen/main/index.html)

Public documentation and source/header inspection are design evidence. They do
not establish CarScreen's proprietary transport, current installed artifacts,
Apple approval of a proposed feature, legal conclusions or Honda acceptance.
