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

## Black-picture isolation follow-up — 29 November 2026

The user confirmed that subtitles are visible over the black picture. This establishes that the receiver's player interface and subtitle overlay render; it does not establish visible video frames.

- Both the existing advanced HEVC control and a temporary AVC-only Apple MPEG-TS HLS master produced a black receiver picture. The user directly confirmed the AVC comparison on the Mac display. The original shared diagnostic URL was restored after the comparison.
- An independent, muted macOS AVFoundation pixel-buffer check decoded three nonblack frames from the AVC control at approximately 0.2, 0.5, and 0.8 seconds. The source is not simply an all-black video. This was a source/decoder check, not an iPhone player or receiver acceptance test.
- The receiver reports successful decompression, rendering status, and a video-layer frame of approximately 740 × 416 points. CoreMedia also reports `DisplaySize: 0 × 0`; because the actual layer bounds are nonzero, that statistic alone does not establish a layout defect.
- A temporary build omitted the phone player's presentation and eager view loading during car playback. The receiver picture remained black. Both changes were reverted; no speculative playback fix was retained.
- Finder relocation restored normal simulator launch from `/Applications/CarPlay Simulator.app` instead of App Translocation. The black picture persisted, so translocation was not the video fix.
- Copying the built-in Standard Video Playback profile through the simulator editor omitted its video capability; Harbor disappeared in that copied session. The standard video-capable profile was restored. The simulator also crashed during profile editing. Neither observation establishes the cause of the black picture.

The evidence points toward the simulator's video rendering/compositing path, but an Apple simulator defect is **not confirmed**. There is no verified app-side fix yet. Apple’s downloads catalogue offers **Additional Tools for Xcode 27.3 beta 2**, dated 16 November 2026. Testing that simulator separately is the next comparison; Chrome blocked its official download with `ERR_BLOCKED_BY_CLIENT`, so it was not installed or tested. No claim is made that the newer version fixes this issue.

The normal CarPlay app configuration was rebuilt and restored on the connected iPhone, with the saved connection retained. No provider stream was selected during these comparisons. Evidence is under `/tmp/harbor-black-screen-20261129`, including source-frame statistics, receiver rendering logs, both experimental build logs, and the restoration build/signing/install results. Raw logs stay local; only sanitized findings belong in a bug report.

## Newer simulator and minimal native control — 29 November 2026

The user downloaded the official Additional Tools for Xcode 27.3 beta 2 package. Its simulator and embedded frameworks pass Apple's strict/deep code-signature verification. The new simulator is installed separately at `/Applications/CarPlay Tools 27.3 beta 2/CarPlay Simulator.app`; the original 27.2 simulator remains available. Both identify as version 4.0, but the Xcode build changes from `27B45` to `27C5035e`, and the simulator executable and LunaUI receiver framework have different SHA-256 hashes.

The newer simulator connects to the same iPhone and exposes Harbor in Standard Video Playback. The user confirmed the actual display still shows a black video image with working playback controls. Backing up and regenerating `~/Library/CarPlaySimulator` did not resolve the black picture; the user confirmed this clean-state run too. Original simulator state was subsequently restored. A custom profile with explicit physical dimensions did not expose Harbor as a video app, so that comparison could not test video rendering and establishes no dimension-related cause.

A temporary, separately compiled minimal control replaced both app entry and CarPlay delegate. It did not instantiate AppModel, PlaybackCoordinator, VLC, or the phone AVPlayerViewController. One CPListItem with `.video` presentation directly configured a playback/longFormVideo audio session, started an AVPlayer with the original Apple sample, and published basic video metadata. The signed control was installed and its native list was observed before playback. Its receiver capture again showed a black image, while receiver logs reported successful HEVC decompression, nonzero layer bounds, and ready-for-display status. This result narrows the issue beyond Harbor's coordinator and VLC, but is not a separate physical-receiver test or proof of a specific Apple defect.

All temporary source changes were reverted, and the normal signed HarborCarPlay build was rebuilt, installed, and launched. The saved connection was retained. The newer simulator was reopened for the user. No verified video fix resulted from the update, state reset, or minimal control. The remaining useful comparison is the same native control on a separate Mac/OS setup or supported physical video receiver; the current setup cannot distinguish a simulator/macOS rendering failure from every shared system-routing condition.

Evidence: `/tmp/harbor-carplay-27.3-comparison` contains version hashes, original-state backups, signature/build/install results, minimal control source snapshots, and renderer logs. No issue report or logs were sent to Apple or another party. No provider playback was used for these tests.

## Manual picture observed; capture-related blackout — 29 November 2026

After the normal app was restored and the newer simulator reopened, the user reported visible video. When the assistant next accessed the simulator and requested its screenshot, the capture was black; the user immediately reported that taking control coincided with the actual display turning black. The user also reports a blackout when attempting screen capture. All simulator automation and screenshots were stopped at the user's request.

This changes the current interpretation: black automated captures cannot establish that native receiver playback fails during unattended manual use. Capture protection or capture-related rendering behavior is a plausible explanation, not a confirmed diagnosis. Apple's AVSampleBufferDisplayLayer [preventsCapture](https://developer.apple.com/documentation/avfoundation/avsamplebufferdisplaylayer/preventscapture) API documents video-layer capture protection; its presence or exact behavior in this simulator session was not verified. The earlier user-confirmed black observations remain valid observations, but do not establish a persistent decoder or Harbor defect. Neither the simulator update alone nor a particular app code change is established as the fix.

Continue video acceptance manually without automation, screenshots, screen sharing, or recording. CarPlay's current Channels list uses the same model section selected on iPhone: select Live TV or Movies on iPhone and wait for loading, then select the desired row from Channels on CarPlay. Starting a row on iPhone uses VLC; starting from CarPlay uses AVPlayer. Provider format compatibility and visible picture plus sound still require manual verification. Physical receiver validation remains separate.

## On-iPhone compatibility prototype

The user selected on-iPhone conversion and explicitly required manual simulator testing. No simulator control, screenshots, recording, or UI automation were used while implementing this prototype.

The CarPlay **Playback mode** selector now offers:

- **Native · prefer provider HLS**: AVPlayer receives the source directly. An Xtream live HLS alternative is used only when provider output declarations permit it, without changing the original phone URL or substituting VOD extensions. Explicit direct-source URLs are preserved.
- **Repackage on iPhone** (initial default): VLC remuxes the source into a FIFO-backed MPEG-TS stream, preserving codecs. AVC and HEVC video are accepted; streams needing video conversion produce an actionable error rather than silently claiming compatibility.
- **Convert to H.264 on iPhone**: VLC's existing x264/AAC modules prepare H.264/AAC MPEG-TS, capped by the configured 1280×720, 30 fps settings. This is software encoding and needs further sustained thermal/battery validation.

A Swift segmenter identifies AVC/HEVC random-access units (including streams without TS random-access flags), repeats PAT/PMT headers at segment starts, and publishes an HLS playlist after sufficient independent segments are ready. FIFO backpressure limits conversion lead; twelve playlist segments and three request-grace segments are retained. It does not spool an entire input movie to disk. Partial streams, startup/delivery timeouts, and incompatible video produce failure messages. Phone background preparation uses a finite system background task; CarPlay disconnection and replacement stop the producer, AVPlayer, listener, and worker and clean temporary output.

The temporary Network.framework HTTP listener excludes cellular interfaces, uses a fresh session token, serves only its health/playlist/segment routes, checks request sizes, and supports HEAD and single byte ranges. It exposes no provider URL. Native AVPlayer/AirPlay still performs output routing. The default endpoint uses a local iPhone interface, with a **Delivery address for next stream** choice in phone playback checks. Receiver access was verified from this Mac; availability over every physical CarPlay transport is not established. On-iPhone processing alone is not proof of physical receiver delivery. VOD playback currently seeks only within its prepared rolling HLS window, not the whole original movie.

### Checks completed without simulator control

- 27 core tests pass, including keyframe boundaries, fragmented TS input, repeated PSI tables, PTS wrap, NAL keyframes without random-access flags, HLS rollover/end markers, and advertised provider HLS alternatives without original-URL mutation.
- A real Apple TS fixture exposed missing random-access indicators; the segmenter was corrected and its HLS output decoded to three nonblack AVFoundation frames.
- Ten HTTP checks pass: token isolation, traversal rejection, health, playlist body, unsupported methods, bounded/suffix/invalid/multiple ranges, and HEAD behavior.
- On iPhone 12 Pro, both Repackage and Convert prepared public Apple HLS into independently reachable phone-hosted HLS. Mac AVFoundation decoded three nonblack frames from each. No simulator window was inspected.
- A synthetic fourteen-second HEVC/PCM MOV copied to iPhone converted to H.264/AAC. Its output PMT declares stream types 27 and 15, its playlist has ENDLIST, and Mac AVFoundation decoded three nonblack frames over the iPhone endpoint. The first attempt to fetch the fixture from a temporary Mac HTTP source failed before any source request; the on-device-file test removes that fixture-host reachability dependency.
- Timed stop returned the backend to Stopped, and the normal signed CarPlay build was restored and launched for manual testing. Both the CarPlay configuration and standard iPhone Debug configuration build successfully; the installed CarPlay app passes build/profile entitlement checks. These backend tests do not establish audible sound or visible picture in the user's simulator for their provider streams.

### Manual provider acceptance procedure

1. Keep screenshot, recording, screen sharing, and automated simulator inspection off. If Harbor's launcher is stale after installation, manually restart the CarPlay simulator and reopen Harbor.
2. On iPhone, choose **Live TV**, wait for catalogue loading, and leave titles unplayed. On CarPlay choose **Playback mode → Repackage on iPhone**, open **Live TV**, and choose one authorized channel. Allow time for the initial segments. If the app requests conversion, choose **Convert to H.264 on iPhone** and reselect that channel. Record moving receiver picture, audible sound, mode, and pause/resume result.
3. Stop that playback. On iPhone choose **Movies** and wait for loading. On CarPlay choose **Movies**, then one authorized VOD. Test Repackage, then Convert if needed. Confirm picture and sound; test seeking only within the prepared portion.
4. If either fails, record the on-screen preparation/error message. Phone **Playback checks** shows prepared segments and delivery-request counts. Debug builds also write a private app-container `Documents/CarPlayCompatibility.json` report without provider URL, title, or credentials. It includes session delivery URLs, so keep the raw report local. `Scripts/check-bridge.py` checks a copied report's local endpoint without screen capture; it does not fetch a provider source.

Evidence is under `/tmp/harbor-onphone-bridge`: core/build/signing logs, HTTP checks, public/synthetic fixture output checks, private endpoint reports, and decoder statistics. Acceptance was pending at this checkpoint; subsequent investigation and the final user-confirmed milestone are recorded below.

### Manual success and different-VOD preparation timeout

The user reported successful simulator playback after installing the on-iPhone pipeline. The title kind, selected mode, and audible-sound result were not independently confirmed. A later, different VOD timed out in Repackage mode with zero prepared segments and zero delivery requests. That places this failure before native receiver delivery; it does not identify whether the source failed to supply data or the packager failed to produce segments.

Source-read bytes, FIFO bytes, detected output video type, and producer state are now retained in the private diagnostic report, including on failure. A timeout with neither source nor FIFO bytes now directs the user to check the same title on iPhone. No source URL or title is added to diagnostics.

A separate startup pacing defect was reproduced with a FIFO integration fixture containing ten-second keyframe intervals: the old worker stopped at two segments because the generated lead exceeded sixteen seconds before the three-segment startup threshold. Backpressure now starts only once the startup segment threshold is reached. The same test now reaches three segments; all 28 core tests pass. The signed CarPlay update builds successfully. This fix is not asserted to explain the reported zero-segment VOD failure; retry in Convert mode and the new counters are needed to isolate that case. Simulator control and capture remain off.

### Switching lifecycle correction

The user narrowed the failure to replacing an already playing stream. The next diagnostic report showed zero packaged bytes, a stopped producer, and stale source-read statistics. VLCKit 3.6.0's [`VLCMediaPlayer.stop`](https://github.com/videolan/vlckit/blob/3.6.0/Sources/VLCMediaPlayer.m) calls `libvlc_media_player_stop_async`; its bundled [async-stop patch](https://github.com/videolan/vlckit/blob/3.6.0/libvlc/patches/0027-lib-media_player-add-stop-set_media-async-support.patch) emits stopped before the input/output thread finishes closing. Harbor had finished its FIFO drain immediately after that asynchronous call and reused the player for the next title.

Each compatibility stream now owns a fresh VLC player. A small Objective-C bridge creates it through VLCKit's public advanced initializer and uses the existing binary's public synchronous libVLC stop on a background queue. The FIFO drain remains alive until that stop completes and the worker exits. Startup waits for prior teardown, old-player callbacks are rejected by identity, and temporary files are removed after their writers have closed. This does not introduce a library dependency or use private VLCKit instance access. The project generator includes the Objective-C source and Swift bridging-header settings.

On the connected iPhone, six backend preparations alternated public Apple HLS in Repackage mode and the synthetic HEVC/PCM VOD in Convert mode. All six produced the startup segments in 0.8–2.1 seconds; each replacement after the first also cancelled an opening session after 100 ms. Three seconds of additional production before each replacement exercised buffered output teardown. The run ended Stopped with counters reset. Both app configurations build, entitlement/signing checks pass, and all 28 core tests still pass. Evidence is in `switch-results.json`, `switch-final-report.json`, and `switch-*.log` under the private evidence directory. Normal app launch was restored without preflight flags. These checks bypass native output and do not replace manual provider-to-provider picture/sound switching acceptance. The simulator was neither controlled nor captured.

### Provider first-selection failure after switching update

The user subsequently supplied a screenshot of the producer-failure alert and confirmed that the first selected title also failed, while the same title played with picture and sound in the phone's regular VLC player. Its private report showed Repackage mode, producer error, zero reported source/FIFO bytes, and zero prepared segments. The generic "conversion failed" wording did not accurately identify the active mode or establish the cause. The repeated public/synthetic backend checks therefore do not establish provider acceptance, and neither a remaining switching defect nor a packaging/codec failure is ruled out for this title.

The alert now describes stream preparation without asserting encoding was in use. A bounded VLC diagnostic collector immediately reduces errors/warnings to fixed labels and HTTP status numbers; it never retains raw messages, URLs, credentials, headers, or titles. Those labels are included in the private report. Checks against the existing macOS VLCKit binary pass for HTTP status classification, broken-pipe classification, exclusion of supplied URL/credential text, and bounded signal storage. The signed CarPlay diagnostic update builds, installs, and launches successfully; English and Turkish resources lint successfully. The user has been asked to retry the phone-playable title in Convert mode. No further simulator control, capture, or automatic playback was performed for this comparison. Results remain pending.

The next retry confirmed Convert mode but reported DNS-resolution and HTTP-connection failures before receiving stream data. This does not establish a codec failure or explain why phone VLC previously worked. The diagnostic build now performs a bounded, ephemeral URLSession HEAD check after producer failure, recording only HTTP status or URL-loading error code. Native AVPlayer failures also retain domain/code and underlying error codes; a failed prepared playlist is retained without source URLs for protocol inspection. These diagnostics are not presented as a fix for the provider failure.

For backend reproduction, a DEBUG-only last-source bookmark is saved in a separate device-only Keychain service. It is never included in reports. The `source:last` preflight selector can replay it without native output or simulator interaction. Normal app launch and connection removal clear the bookmark. The updated CarPlay build/profile checks pass and the app is installed normally; selecting the failing title once is required to populate the new diagnostics and bookmark. Provider acceptance remains unresolved.

### Source recovery and final manual acceptance

The user explicitly authorized taking control for the remaining investigation. The exact selected source was replayed through both the regular phone engine and the compatibility backend. The phone engine reached Playing; a later conversion run prepared eight H.264 segments and its phone-hosted HLS decoded to three nonblack 854×480 frames in headless macOS AVFoundation. A diagnostic HEAD request had returned 502, while a later bounded GET succeeded and followed the provider's redirect to its streaming endpoint. These results show intermittent source opening and a HEAD/GET distinction; they do not establish one persistent provider outage or prove that every DNS failure has the same cause.

Compatibility playback now performs one bounded recovery when VLC reports DNS failure before output starts. It first completes producer teardown, follows the provider's HTTP(S) redirects with URLSession, cancels the probe after headers, then passes the returned URL unchanged to a fresh producer. It preserves the original source for future selections and does not rewrite hosts or drop signed query parameters. A second failure is reported rather than retried indefinitely. The standalone resolver checks pass for redirect following, exact query preservation, the byte-range request, HTTP 403 rejection, and non-HTTP URL rejection. The successful provider preparation described above did not need this recovery branch, so its causal contribution to that success is not claimed. Diagnostic GET error samples are bounded, and raw response text is discarded; private debug reports may include source/response host names and extension, without full source URL or credentials.

The simulator was found disconnected, reconnected, and Harbor reopened. With the user's control authorization, only launcher/menu captures were used to find the app and select a live channel; no captured black video was used as an acceptance judgment. The actual receiver run in Convert mode reached native Playing, external playback active, and segment requests, with no native error. The user confirmed audible sound, then requested control stop. All UI control stopped, the normal app remained installed without preflight flags, and the live channel was left playing.

The user subsequently reported that all requested manual tests, including switching, work: “all are tested. switched. all are working.” This records the simulator playback/switching milestone as user-confirmed. No additional simulator actions, app restarts, installations, or playback changes were made after that report. Physical vehicle/Honda support, long-run thermal and battery behavior, and arbitrary full-VOD seeking remain outside this acceptance result. Both app configurations build, the signed CarPlay entitlement/profile checks pass, and all 28 core tests pass. Additional evidence includes `provider-phone-comparison.json`, `provider-endpoint-check.json`, `provider-decoded.log`, `resolver-check.log`, and `actual-live-report.json` in the private evidence directory. Source and session-address reports stay local.

## Auto mode and audio-only conversion

Before this change, the clean working baseline was saved as annotated local tag `milestone/carplay-playback-2026-11-29`, pointing to commit `a579e9e84cb439aecec539bf6b02d1a52055b239`. A signed app copy, source archive, signing report, and SHA-256 manifest are preserved outside the checkout in `/Volumes/Predator_Storage_1TB/Development/HarborMilestones/2026-11-29-carplay-playback`. No remote push was performed.

CarPlay's Playback mode control is now a native list containing Auto and the four explicit alternatives. Existing saved choices remain selected; new installs default to Auto. Choosing a mode applies to the next title selection. Auto uses an existing `.m3u8` URL or explicitly advertised provider HLS alternative for its initial native attempt, preserving the original source for fallback. It does not guess a new provider extension or infer codecs from a title suffix.

For the bridge, Auto reads input track codec information and the actual MPEG-TS program map. Compatible AVC/AAC is repackaged. AVC with other or unknown audio is prepared with AAC while retaining compressed video; the VLC transcode chain omits a video encoder. Other video uses the existing full H.264/AAC encoder. The TS bridge conservatively converts HEVC; direct native HLS remains the path for preserving supported HEVC. Explicit Audio-only mode requires AVC video. These are compatibility choices, not universal codec/receiver guarantees.

Fallback attempts progress only forward and never revisit a preparation stage. Source/authentication failures do not trigger a ladder of codec conversions. Once native playback reports Playing, further errors are surfaced instead of automatically restarting a VOD from the beginning. Switching and DNS recovery retain the tested asynchronous teardown protections. Phone Playback checks shows the preparation actually in use, and direct-native playback does not display the bridge's limited-seeking notice.

### Backend validation

All work for this update used source/build/backend tools; the simulator was neither controlled nor captured. iOS initially blocked launch while the phone was locked; the user unlocked it before device tests continued.

| Synthetic input | Auto bridge result | Output |
| --- | --- | --- |
| H.264 / AAC MOV | Repackage | H.264 / AAC |
| H.264 / PCM MOV | Repackage → Audio-only | H.264 / AAC |
| HEVC / PCM MOV | Repackage → full conversion | H.264 / AAC |

All three preparations ran on the connected iPhone and their generated HLS decoded to three nonblack frames in headless Mac AVFoundation checks. A compressed-video payload check compared AVC slice hashes before and after audio-only conversion: all 402 output VCL units matched unchanged source units. The fourteen-second synthetic source contained 420 units, so this verifies passthrough of the emitted video, not exact preservation of every source frame or start time. The fixture output duration was approximately 13.43 seconds. Long-session continuity and sync still require broader testing.

Six additional device preparations alternated the AVC/PCM and AVC/AAC fixtures within one engine, correctly alternating Audio-only and Repackage. All reached startup readiness; each replacement after the first also cancelled an opening session after 100 ms. These are backend preparation checks with native output disabled, not receiver acceptance or measured provider startup latency.

All 36 core tests pass, including eight new tests for codec selection, PMT/FourCC interpretation, native fallback order, bounded attempts, source-error handling, and preventing a restart after Playing. Both app configurations build; the installed CarPlay app passes entitlement/profile checks. English and Turkish resource files lint. Evidence is under `/tmp/harbor-auto-mode`, including fixture reports, `matrix-results.json`, `decode-results.json`, `iphone-video-copy-check.json`, and build/test/signing logs. Normal app launch was restored without preflight flags and the temporary fixture files are removed on normal startup. Receiver acceptance was then left to the user's manual test.

### Auto version accepted

During manual testing the user initially reported a failure, then confirmed that playback started after waiting. The read-only diagnostic snapshot showed Auto using Repackage with AVC/AAC and no native error; Playing/external-playback flags alone were not treated as proof of receiver picture. The user subsequently confirmed successful playback with improved audio/video sync, followed by additional channels that took longer to start but still streamed. The user explicitly accepted this version and chose to commit it. Startup latency remains the next optimization target. Individual native/bridge path coverage and long-run drift, thermal, and battery measurements were not recorded. No simulator control, app replacement, or playback change was performed during these acceptance observations.

## Startup timing diagnostics

The next update adds observation only: buffering thresholds, segment boundaries, encoding settings, and Auto selection policy remain unchanged. On iPhone, open **Connection → Playback checks → Startup timing** after selecting a title in CarPlay. The section shows total observed startup elapsed time, preparation attempts, pause duration, the current waiting stage, and available phase intervals. Earlier attempts remain inspectable after Auto fallback or source-address recovery. Stopping, failing, or reaching the end of a short clip preserves partial timing rather than leaving its timer running.

Each user selection receives one anonymous timing ID and a monotonic clock origin. Attempts record previous-stream teardown, listener readiness, source-open request, observed input statistics, first muxed bytes, video discovery, first independent video unit, first finished segment, and startup playlist readiness. The independent-unit observation happens after the parser has a complete PES unit and program tables; it is not an exact ingress-keyframe timestamp. Input statistics are sampled, so their first observation is an upper bound on first input activity. Source-open-to-muxed-bytes includes access, demuxing, muxing, and any encoding work; it is not a measurement of DNS/TCP connection time alone.

The native output path adds item-ready, reported Playing, external-playback-state, and advancing-playback-position observations. The local server records only its first valid GET playlist request, first valid GET segment request, and first successfully sent segment response. HEAD, health, invalid-range, and rejected requests do not populate these milestones. A send completion means the response was processed by the network stack, not that the receiver decoded or displayed it. Clients can include the phone's player or a diagnostic client; the timing does not identify a physical receiver. Phase intervals can overlap and include pauses and must not be summed as independent work.

For bridged playback, timing completes only after Playing, playback-position advance, and a successful segment response have all been observed. A Playing signal with no segment delivery remains an in-progress measurement. Direct-native Auto playback has no local segment server and completes on Playing plus a subsequent position advance. Neither completion rule proves visible receiver video or audible sound. Raw monotonic uptime is not exported; offsets and durations are relative to the request/attempt. Late callbacks retain their observation time, and generation checks reject callbacks from replaced streams.

DEBUG builds add `startupTiming` to the existing private `CarPlayCompatibility.json` report and retain up to 20 finished snapshots in `Documents/CarPlayStartupTimings.json`. The timing snapshots contain preparation names, status, relative durations, event names, anonymous IDs, and a playback/backend context; they contain no provider URL, hostname, title, credentials, or session delivery token. The surrounding compatibility report retains its existing private network fields and should still stay local. Backend preparation measurements are explicitly labelled and are not receiver startup results. Canonical encoding avoids rewriting an unchanged finished history entry, and server milestones are emitted only once per attempt.

Validation: all 48 core tests pass, including 12 timing tests for per-stage waits, fallback history, pauses, short clips, out-of-order callbacks, partial failures, clock sampling, and source-free serialization. The FIFO integration test verifies observed bytes/video/keyframe/segment ordering. Seventeen local HTTP checks pass, covering existing response/range behavior and correct one-time timing events. Both app configurations build and the signed CarPlay build passes entitlement/profile checks. The three synthetic codec paths still prepare on iPhone; six mixed-source replacements pass and produce 11 distinct history records including early cancellations. Records retain fallback attempts, have nonnegative relative timing values, and carry backend context. Normal launch was restored without preflight flags. Evidence is under `/tmp/harbor-startup-timing`.

No simulator control, capture, or receiver automation was used for this update. The user chose to perform the fast/slow-channel timing comparison later, so no provider startup bottleneck or latency improvement is claimed yet. This instrumentation is intended to establish which stage should be optimized next.
