# CarPlay validation boundary

Current milestone: the minimal iPhone app. On 29 November 2026, the user authorized app registration and entitlement setup. **Harbor Player** is now registered in App Store Connect, and CarPlay Video is enabled on its explicit App ID with a verified development provisioning profile. The signed CarPlay configuration has been installed and launched on the wired iPhone 12 Pro. The official standalone CarPlay Simulator now connects to the wired iPhone 12 Pro (iOS 27.2.1). Harbor’s native template list and playlist browsing work. The native HLS control produces audio but a black picture; simulator video rendering and physical receiver validation remain unresolved. The default Harbor scheme contains no CarPlay scene or video entitlement and hides CarPlay diagnostics. The separately compiled HarborCarPlay configuration retains the foundation described below.

Harbor's native path and VLC path are deliberately independent. AVPlayer supports native external playback, while the integrated VLCKit 3.6.0 API renders locally into a `UIView` (`VLCMediaPlayer.drawable`). VLCKit also exposes renderer discovery and `setRendererItem`, but those APIs do not establish a CarPlay video transport. The inspected API has no documented CarPlay video handoff. A video-capable route picker is included for device testing; selecting a destination is not evidence that VLC delivers video there.

The app does not put custom VLC views into the CarPlay template window, use screen mirroring as a substitute, or reintroduce the reference's unproven FFmpeg → localhost HLS bridge. Its VLC receiver probe starts the same VLC engine used on the phone, advertises video metadata, and lets the supported system routing behavior be observed. It is an experiment, not an implemented guarantee of receiver video output.

The native list uses `CPListTemplate`, `CPPlaybackConfiguration(preferredPresentation: .video, …)`, and `CPSessionConfiguration.supportsVideoPlayback` on iOS 26.4+. It starts with the public HTTPS Apple BipBop HLS control. Playlist rows use a separate AVPlayer engine directly; unsupported IPTV formats can fail even when VLC plays them on the phone. Switching engines stops the previous engine. Disconnecting a CarPlay session stops playback owned by the car. Phone backgrounding pauses phone-owned playback. Audio interruptions pause playback, and loss of an audio output pauses it to avoid unexpected speaker output.

`supportsVideoPlayback` describes session capability; availability may change during the session. Harbor does not override system or vehicle restrictions. A native `.video` presentation may become audio-only according to system policy. Apple describes these distinctions in [preparing an app for CarPlay](https://developer.apple.com/documentation/carplay/preparing-your-ios-app-for-carplay-development), [session video capability](https://developer.apple.com/documentation/carplay/cpsessionconfiguration/supportsvideoplayback), and [external AVPlayer playback](https://developer.apple.com/documentation/avfoundation/avplayer/usesexternalplaybackwhileexternalscreenisactive).

## Signing

Bundle ID: `com.erhan.harboriptv`. This is a fresh identity. The standard Harbor scheme has empty custom entitlements. HarborCarPlay is a build configuration of the same new app target and requests only `com.apple.developer.carplay-video`.

The initial 29 November 2026 automatic provisioning attempt, before explicit App ID registration, failed with:

> Entitlement com.apple.developer.carplay-video not found and could not be included in profile.

That blocker was resolved later the same day. The developer portal exposed CarPlay Video as an available team capability. A new explicit App ID, `com.erhan.harboriptv` (portal ID `H9B953MR3W`), was registered with that capability enabled. The separate [Harbor Player app record](https://appstoreconnect.apple.com/apps/6840588035/distribution/info) has Apple ID `6840588035`, SKU `harbor-player-ios`, primary language English (U.K.), and limited app access.

An automatically generated development profile named `iOS Team Provisioning Profile: com.erhan.harboriptv` matches `3PXBS44WX7.com.erhan.harboriptv`, includes the iPhone 12 Pro, and expires 29 November 2027. `Scripts/check-signing.py ... --require-carplay` passed against the actual signed HarborCarPlay device build: identity matches, profile is unexpired, and **both signed app and embedded profile contain `com.apple.developer.carplay-video = true`**. Evidence is saved at `/tmp/harbor-registration-20261129/entitlement-verification.json`; build log is in the same directory. No app build was uploaded or submitted for review during registration, and no player or receiver tests were run in this setup step. Distribution provisioning will be checked separately when preparing TestFlight/App Store delivery.

The standard phone configuration still requests no custom CarPlay entitlement. A simulator build or entitlement file alone is not provisioning evidence; the signed development build above is the verified result. Receiver video delivery is still unproven.

## Physical receiver procedure

Keep the vehicle parked, use a receiver documented to support video-in-car, and record the exact vehicle/head-unit model, firmware, iPhone/iOS version, app build, connection type, and entitlement/profile check. Ordinary CarPlay support is insufficient. No Honda video compatibility is claimed.

1. Connect the signed HarborCarPlay build. Confirm the app is available and the native template list appears. Record session video capability. If unavailable, record **unsupported session**, without bypassing restrictions.
2. Select **Play native HLS sample**. Confirm moving picture on the receiver, then audible sound from the vehicle speakers. Confirm pause/resume and reconnect. Record external playback and route signals as supplementary evidence only. A failure here leaves routing/vehicle support unresolved, irrespective of VLC behavior.
3. Stop playback. Select **VLC receiver probe · unproven**, using the identical sample. Confirm the phone decoder's behavior separately. Use the system route picker if the receiver is offered. Verify moving receiver picture and vehicle sound together, without screen mirroring. Phone video or routed audio alone is a **failed or inconclusive video-delivery test**.
4. Repeat with authorized playlist content: first native-compatible HTTPS HLS, then representative VLC-only IPTV formats. Keep native-format failures separate from receiver-routing failures. Never add a bridge based only on phone-side playback success.
5. Verify system-enforced video unavailability, disconnect cleanup, interruption, and stopping one engine when the other starts. Do not simulate driving through unsafe physical operation.

Accept VLC-to-CarPlay video only after **both picture and sound** work on supported physical receiver hardware. As of this validation, that result remains **unproven**. Earlier phone playback checks passed on the cable-connected iPhone 12 Pro. Following its update to iOS 27.2.1, the standalone simulator’s native template UI was interactively validated. No physical CarPlay receiver was available.

## Receiver evidence record

| Check | Native HLS | VLC sample | Playlist content |
| --- | --- | --- | --- |
| Supported physical vehicle/head unit | Not available | Not available | Not available |
| Signed video entitlement + matching development profile | Verified | Verified | Verified |
| Moving receiver picture | Not tested | Not tested | Not tested |
| Audible vehicle sound | Not tested | Not tested | Not tested |
| System restrictions and reconnect | Not tested | Not tested | Not tested |
| Conclusion | Physical routing unproven | VLC video delivery unproven | Format and receiver support unproven |

## CarPlay Simulator results — 29 November 2026

Environment: Xcode 27.2; official standalone **CarPlay Simulator**, build 4.0, from Apple’s **Additional Tools for Xcode 27.2**; **Standard Video Playback (1920×1080)** profile; cable-connected **iPhone 12 Pro, iOS 27.2.1**. The installed simulator’s Apple signature and strict/deep verification pass. The read-only installer volume was detached after installation.

Device Hub’s integrated simulator could not discover the working USB transport, even after the iPhone update and reconnect. CoreDevice install/launch and IORegistry confirmed the cable connection. The standalone simulator resolved that discovery problem. It initially required Siri; after the user enabled Siri, CarPlay connected and Harbor’s native list appeared. Restarting the standalone simulator after replacing the installed app also resolved a stale launcher state.

| Simulator check | Observed result |
| --- | --- |
| Harbor native template list | Passed; native HLS control, Channels, and VLC probe visible |
| Playlist channel browsing | Passed; rows open from the native list |
| Session video capability | `supportsVideoPlayback = true` |
| Native HLS control, original Apple 4:3 BipBop | Playing state and progressing time; user confirmed Mac audio and black picture |
| Native HLS control, current Apple advanced BipBop | Playing state; external playback becomes active; receiver picture remains black |
| Native control pause | Passed; app trace transitions to paused |
| Simulator fullscreen comparison | Black picture persists |
| Simulator UI policy | Full user interface selected; no policy setting changed |
| IPTV through native AVPlayer | Some selected streams fail with AVFoundation -11850 / underlying CoreMedia -12939; this does not characterize VLC format support |
| VLC receiver probe | VLC backend reached playing; receiver picture and sound together were not established |
| Physical vehicle | Not available; no receiver acceptance result |

The shared diagnostic sample now uses the master linked by [Apple’s current HLS example](https://developer.apple.com/streaming/examples/advanced-stream-hevc.html). Its manifest includes AVC/AAC variants as well as other combinations. The original sample was Apple’s `bipbop_4x3` master. Changing the sample did not resolve the black display. Both the native control and VLC probe use the same current URL so future comparisons remain controlled.

Receiver logs report incoming video frames and `AVSampleBufferVideoRenderer.readyForDisplay = true`; AVPlayer reports external playback active. These are supplementary signals, **not proof of visible video**. The user directly confirmed the original sample was black on the actual Mac display, ruling out a capture-only explanation for that observation. The cause of the display failure remains undiagnosed; no Apple simulator defect or app defect is asserted as established.

The device build succeeds and the actual signed app/profile again pass `Scripts/check-signing.py --require-carplay`. Development-only playback traces omit URLs, titles, credentials, and metadata; they record engine, destination, control-sample identity, external playback transitions, and error domain/code. Evidence is outside the checkout under `/tmp/harbor-carplay-diagnostic-20261129`: build/install logs, private console/receiver logs, `signing.json`, and sanitized `summary.json`. The sample was paused, then Harbor was relaunched normally to stop media and detach the console. Saved connection retained. No further phone-player validation was performed.

Next diagnostic boundary: obtain moving picture plus sound with the native control before interpreting VLC receiver behavior. Neither phone VLC video, Mac audio, native external-playback status, nor a progressing receiver timer establishes VLC-to-CarPlay video. A supported physical video receiver is still required for final validation. Ordinary CarPlay support does not establish Honda video support. See [Apple’s simulator testing guidance](https://developer.apple.com/documentation/carplay/testing-your-app-in-carplay-simulator).
