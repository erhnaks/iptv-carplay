# Programme guide and independent refresh

## Requested scope and audit — 1 December 2026

Owner requested native NextGen reference, EPG fetching/matching, and separate
EPG/playlist refresh buttons. This is a contained guide feature; no catalogue,
browsing-layout, billing or playback-engine redesign is included.

Inspected the available native source at
`/Volumes/Predator_Storage_1TB/Development/NEXTGEN_IPTV_PLAYER`, commit
`42660213c7981c93ecef52dba120e9f42d560482`:

- `Sources/NextGenEPG/EPGSourcePlanner.swift`: supplied M3U guide URL or Xtream
  `xmltv.php` with credentials.
- `XMLTVParser.swift`, `XMLTVGuideNormalizer.swift`: document validation, dates,
  duplicate channel aliases, literal/case-only programme references and conflicts.
- `EPGChannelMatcher.swift`: indexed exact IDs before names, region-aware
  normalization, ambiguity handling and bulk policy without fuzzy guessing.
- `EPGProgrammeLookup.swift`: current intervals include start and exclude end;
  next programmes start strictly after the lookup time.
- `Sources/NextGenAppFeature/RemoteXMLTVImportUseCase.swift`: a malformed
  document cannot replace a working guide.
- `Sources/NextGenProvider/XtreamURLBuilder.swift`: documented XMLTV endpoint.

Current app already retained M3U header attributes and raw channel metadata in
its encrypted provider catalogue. It had no EPG fetch, matching, guide cache or
programme display. `AppModel.refresh()` refreshed the selected catalogue kind;
Settings and pull-to-refresh shared that operation. Provider catalogue SQLite,
Keychain connections and browsing preferences already have separate owners.

Implementation sequence: adapt/test pure XMLTV parsing and matching; add an
independent encrypted guide cache/repository; connect visible Live TV rows and
independent refresh controls; run core/UI checks and signed device builds.

## Result

- `App/Core/EPG` adapts the actual native parser, normalizer and matcher, without
  adding a package or accessing reference user data/private SDKs. Bulk matching
  disables fuzzy matching. Ambiguous candidates remain unmatched. Xtream stream
  IDs are not mistaken for EPG channel IDs. Provider URLs, IDs, names, ordering
  and container declarations remain untouched.
- Guide discovery uses supplied `url-tvg`, `x-tvg-url` or `tvg-url` header values
  in that order, then an explicit saved Xtream account. The original supplied
  guide URL wins. Only HTTP(S) guide downloads are supported. XMLTV credential
  query construction also percent-encodes plus signs for PHP decoders.
- Downloads use the existing disk-based loader, with guide-specific Accept,
  180-second resource timeout and 64 MiB input limit. Raw gzip feeds expand to a
  temporary file, at most 128 MiB. HTTP Content-Encoding is handled by URLSession.
  Corrupt, truncated or concatenated gzip streams fail without replacing cache.
- SAX parsing reads the file rather than a complete XML String/Data. Retained
  programmes cover the previous six hours and next seven days. Parser safety
  bounds are 100,000 channels, 250,000 retained programmes, 256 warning samples
  and 256 KiB captured element text. Exceeding record bounds rejects the document;
  these bounds never truncate the IPTV catalogue. Fatal XML errors survive the
  warning cap. External entity resolution is disabled. Numeric XMLTV timestamps
  use validated Gregorian components with explicit offsets; the native formatter
  remains as fallback for its other supported forms.
- `EPGStore` uses a separate `EPGCache/guide-v1.sqlite`, bounded to 256 MiB and
  four disposable provider scopes. Header/programme payloads use AES-GCM with
  authenticated generation/ordinal context; provider identities and channel
  lookup keys are HMACs. It reuses the existing cache key, not connection storage.
  A validated guide replaces its scope in one transaction with a reused prepared
  statement. Failed/cancelled/capacity-limited writes roll back. Empty or malformed
  guides never erase a valid snapshot. Removing a playlist removes its guide.
- `EPGRepository` coalesces concurrent refreshes and owns cancellation and matching
  indexes off the main actor. The lookup index is `(generation, channel, start,
  end)`. Batched window queries select current/next before decrypting payloads;
  rows do not fetch their own guide or scan every programme in Swift.
- `EPGModel` owns independent loading/error/date state. Live rows register only
  while displayed and coalesce into one lookup batch. Current/next update each
  minute while rows are present. Cached data appears first; six-hour freshness
  determines whether initial connection/source configuration fetches a guide.
  Manual refresh always bypasses freshness. Failed refresh preserves prior data.
- Live TV shows supplied current title/time and next title when matched. Missing
  EPG does not block channels or playback. Settings has separate Refresh playlist
  and Refresh EPG buttons, EPG progress, last successful update and safe failure
  state. The Live TV refresh menu exposes both actions. Pull-to-refresh continues
  to refresh only the playlist/current content kind.

## Validation and limits

Artifacts, fixture state, build logs, results and synthetic measurements are
outside the checkout under `HarborBuilds/2026-12-01/epg`.

Core coverage includes native parser/matcher regressions, exact ID precedence,
region/case ambiguity, invalid dates/intervals, bounded warnings, malformed XML,
gzip expansion/truncation/capacity, source priority/query encoding, defensive
channel aliases, cache restart/account isolation, transactional rollback,
coalesced refresh/cancellation, current/next boundaries and empty-guide retention.
A synthetic desktop case parses/stores 2,000 channels and 20,000 programmes, then
queries one 100-channel batch. These are desktop logic/timing checks, not iPhone
frame-rate, memory, battery or provider performance measurements.

Focused UI fixture checks actual guide display, independent request counts for
both refresh actions, failure retention and offline restart. Fixtures contain
only synthetic names/accounts and run on a separate local port/simulator.

Known limits: no custom-guide editor, multiple-source merger, manual channel
mapping, programme reminder, full timeline grid or user offset editor is added.
A plain M3U without a supplied guide URL has no EPG source. The saved guide is
scoped by connection; replacing its supplied guide URL retains the old valid
snapshot until a successful guide refresh. No real-provider matching success or
physical-device interaction/performance is claimed by synthetic tests.

Acceptance evidence on 1 December 2026:

- Full core run: 127 XCTest checks and 32 Swift Testing checks passed. Final
  cancellation/parser-bound changes additionally passed all 12 EPG XCTest cases.
- Focused signed-simulator UI test passed in 48.2 seconds, including independent
  request counts, retained display after malformed refresh and restart using the
  cached guide while its guide fixture remained malformed. Exported
  `EPGNowNext` screenshot was inspected; both explicit ID and alias matches show
  supplied current title, time interval and next title in native Live TV rows.
- Initial unsigned-simulator attempt failed at Keychain connection saving;
  signing was corrected. A subsequent runner stopped during preparation; the
  bounded retry passed. These failures were environment/setup failures and are
  retained in separate result bundles rather than hidden from the record.
- Translations: 121 checked keys across ten interface languages; format arguments
  matched. Whitespace validation passed.
- Latest focused synthetic desktop run: 2,000 channels/20,000 programmes parsed
  in approximately 0.38 seconds, encrypted save in 0.87 seconds, and one 100-channel
  now/next batch in 0.012 seconds. Debug desktop results under variable host load;
  they are not physical-device results or controlled before/after measurements.
- Signed Release build/profile validation succeeded. iPhone installation attempt
  failed because the paired iPhone 14 Pro became unavailable; no uninstall/reset
  was performed. Device acceptance remains pending reconnection.
- Final Debug and Release device configurations both built successfully after the
  parser/cancellation changes. Deep/strict code signature and provisioning-profile
  validation passed. Only the pre-existing AppIntents metadata-extraction warning
  remained. The EPG-only simulator and fixture server were removed/stopped after
  validation; other simulators and user data were left intact.
