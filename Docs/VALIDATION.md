# MVP validation — 29 November 2026

Harbor IPTV is an independent iPhone app, bundle ID `com.erhan.harboriptv`. Current MVP accepts one saved M3U or Xtream source and provides Live TV, Movies, Series, categories, search, and VLC playback. Xtream series opens a numerically ordered episode list. App Store Connect and CarPlay entitlement/receiver work remain deferred.

The latest signed build was installed and launched on the cable-connected **iPhone 12 Pro, iOS 26.5.2**. Its existing saved connection was not removed by device tests. No real provider credentials were copied from NextGen or used in automated tests.

## Import limits removed

The initial 12 MB, 50,000-item, and 1 MB-line restrictions were inappropriate for the requested providers. All app-imposed download-size, item-count, and line-length caps have been removed from both provider paths. Production M3U import now uses the reference buffered UTF-8 file reader and streaming entry callback. Downloads stay on disk, parser cancellation is preserved, and temporary files are removed after import. Bounded diagnostic warning samples do not limit imported content.

A regression fixture with **65,536 entries**, total size above the former 12 MB cap, and a comment line above the former 1 MB cap imports successfully. This verifies the former limit failures without accessing any user playlist. It does not claim unlimited physical device resources or successful access to a particular provider.

## Checks

- **18 core tests passed**, including streaming large-file import; BOM/CRLF and quoted metadata; M3U grouping/classification; unsafe scheme filtering; stream-manifest rejection; Xtream endpoint/credential encoding; numeric/string fields; explicit account rejection; provider output negotiation; category order/deduplication; unknown and uncategorized rows; movie URLs; series episode ordering; and connection encoding.
- M3U HTTP import, category filtering, section selection, and Keychain persistence/removal passed simulator integration checks during this update.
- Xtream provider-only UI flow passed: pasted-URL login, live category filtering, Movies catalogue, Series catalogue and ordered episode list, credentials surviving process restart, and removal. No player was started during this check. The earlier manual-field automation attempt encountered the system Passwords save prompt; the final test uses the supported pasted-URL path to avoid that unrelated modal.
- The new iPhone build compiled, signed, installed, and launched. Its embedded provisioning profile matches the app identity and has no CarPlay video entitlement.
- Existing native/VLC phone playback checks passed on iPhone 12 Pro earlier in this update. Further sample-player reruns were stopped at the user's request. Default validation now selects provider/category/persistence flows only.
- Actual provider access, account permissions, and each provider's stream compatibility still require the user's own test. No physical CarPlay video delivery is established.

Core test evidence: `/tmp/harbor-iptv-streaming-core.log`. Xtream UI result: `/tmp/harbor-iptv-build/XtreamURLFlow.xcresult`. Signed device build: `/tmp/harbor-iptv-mvp-final-device.log`. Device install/launch: `/tmp/harbor-iptv-mvp-install.log` and `/tmp/harbor-iptv-mvp-launch.log`.

All build products, package caches, temporary fixtures, screenshots, and test results stay outside the checkout under `/tmp/harbor-iptv-build`. The temporary fixture contains synthetic `demo` credentials and public sample media only. NextGen was inspected using `git show` on `codex-apple-carplay-trial`; its working tree and branch were unchanged. No commits were made.
