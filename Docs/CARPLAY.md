# CarPlay validation boundary

Current milestone: the minimal iPhone app. App Store Connect, entitlement setup, and physical receiver validation are deferred at the user's request. The default Harbor scheme contains no CarPlay scene or video entitlement, and hides CarPlay diagnostics. The separately compiled HarborCarPlay configuration retains the foundation described below for the next stage.

Harbor's native path and VLC path are deliberately independent. AVPlayer supports native external playback, while the integrated VLCKit 3.6.0 API renders locally into a `UIView` (`VLCMediaPlayer.drawable`). VLCKit also exposes renderer discovery and `setRendererItem`, but those APIs do not establish a CarPlay video transport. The inspected API has no documented CarPlay video handoff. A video-capable route picker is included for device testing; selecting a destination is not evidence that VLC delivers video there.

The app does not put custom VLC views into the CarPlay template window, use screen mirroring as a substitute, or reintroduce the reference's unproven FFmpeg → localhost HLS bridge. Its VLC receiver probe starts the same VLC engine used on the phone, advertises video metadata, and lets the supported system routing behavior be observed. It is an experiment, not an implemented guarantee of receiver video output.

The native list uses `CPListTemplate`, `CPPlaybackConfiguration(preferredPresentation: .video, …)`, and `CPSessionConfiguration.supportsVideoPlayback` on iOS 26.4+. It starts with the public HTTPS Apple BipBop HLS control. Playlist rows use a separate AVPlayer engine directly; unsupported IPTV formats can fail even when VLC plays them on the phone. Switching engines stops the previous engine. Disconnecting a CarPlay session stops playback owned by the car. Phone backgrounding pauses phone-owned playback. Audio interruptions pause playback, and loss of an audio output pauses it to avoid unexpected speaker output.

`supportsVideoPlayback` describes session capability; availability may change during the session. Harbor does not override system or vehicle restrictions. A native `.video` presentation may become audio-only according to system policy. Apple describes these distinctions in [preparing an app for CarPlay](https://developer.apple.com/documentation/carplay/preparing-your-ios-app-for-carplay-development), [session video capability](https://developer.apple.com/documentation/carplay/cpsessionconfiguration/supportsvideoplayback), and [external AVPlayer playback](https://developer.apple.com/documentation/avfoundation/avplayer/usesexternalplaybackwhileexternalscreenisactive).

## Signing

Bundle ID: `com.erhan.harboriptv`. This is a fresh identity. The standard Harbor scheme has empty custom entitlements. HarborCarPlay is a build configuration of the same new app target and requests only `com.apple.developer.carplay-video`.

The 29 November 2026 automatic provisioning attempt for this new identity failed with:

> Entitlement com.apple.developer.carplay-video not found and could not be included in profile.

No matching approved video profile was available. The successful phone build's embedded profile and signed entitlements match the new bundle ID and do **not** contain CarPlay video. NextGen approval does not grant Harbor that capability. Request approval for Harbor and regenerate its profile, then run `Scripts/check-signing.py /path/to/Harbor.app --require-carplay` against the actual device build before receiver testing. A simulator entitlement or successful simulator build does not establish device provisioning.

## Physical receiver procedure

Keep the vehicle parked, use a receiver documented to support video-in-car, and record the exact vehicle/head-unit model, firmware, iPhone/iOS version, app build, connection type, and entitlement/profile check. Ordinary CarPlay support is insufficient. No Honda video compatibility is claimed.

1. Connect the signed HarborCarPlay build. Confirm the app is available and the native template list appears. Record session video capability. If unavailable, record **unsupported session**, without bypassing restrictions.
2. Select **Play native HLS sample**. Confirm moving picture on the receiver, then audible sound from the vehicle speakers. Confirm pause/resume and reconnect. Record external playback and route signals as supplementary evidence only. A failure here leaves routing/vehicle support unresolved, irrespective of VLC behavior.
3. Stop playback. Select **VLC receiver probe · unproven**, using the identical sample. Confirm the phone decoder's behavior separately. Use the system route picker if the receiver is offered. Verify moving receiver picture and vehicle sound together, without screen mirroring. Phone video or routed audio alone is a **failed or inconclusive video-delivery test**.
4. Repeat with authorized playlist content: first native-compatible HTTPS HLS, then representative VLC-only IPTV formats. Keep native-format failures separate from receiver-routing failures. Never add a bridge based only on phone-side playback success.
5. Verify system-enforced video unavailability, disconnect cleanup, interruption, and stopping one engine when the other starts. Do not simulate driving through unsafe physical operation.

Accept VLC-to-CarPlay video only after **both picture and sound** work on supported physical receiver hardware. As of this validation, that result remains **unproven**. The cable-connected iPhone 12 Pro (iOS 26.5.2) passed native and VLC phone playback checks and exposed only its integrated display; no physical CarPlay receiver was available to this session. The available UI automation surface also did not expose the Simulator application, so the CarPlay template UI was compiled but not interactively validated.

## Receiver evidence record

| Check | Native HLS | VLC sample | Playlist content |
| --- | --- | --- | --- |
| Supported physical vehicle/head unit | Not available | Not available | Not available |
| Signed video entitlement + matching profile | Blocked | Blocked | Blocked |
| Moving receiver picture | Not tested | Not tested | Not tested |
| Audible vehicle sound | Not tested | Not tested | Not tested |
| System restrictions and reconnect | Not tested | Not tested | Not tested |
| Conclusion | Physical routing unproven | VLC video delivery unproven | Format and receiver support unproven |
