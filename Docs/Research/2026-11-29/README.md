# IPTV player naming and App Store research

Historical naming/store research from 29 November 2026. Names, CarPlay claims and draft status below are superseded. See [current release status](../../RELEASE-READINESS.md) and [current store records](../../AppStore/README.md).

Research date: **29 November 2026**, Europe/London. Internal research and preparation record. App Store draft updated; not submitted.

**Selected name: EAZY CarPlay - IPTV Player** — **26/30 characters**, preserving owner's spelling and hyphen. Owner's proposed English subtitle **Live TV, Xtream & M3U** uses **21/30 characters**. Recommended expansion: **Live TV, Xtream, M3U & Video** — **28/30 characters**. Keep selected title identical across localizations; localize subtitle and supporting keywords.

Adding `Video` complements `CarPlay` already in title and targets the measured US `carplay video` phrase (volume 39, difficulty 18). This is a keyword-coverage recommendation, not proof of a ranking increase. Keep `m3u8` in keyword field. English subtitle contains Live TV, Xtream, M3U and Video; avoid repeating them in English keyword field. [Measured phrase](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=carplay%20video&store=ios)

Selected title was accepted when saving the draft. App Review acceptance remains unverified. Selected title includes Apple's CarPlay mark; previously identified naming-guideline concern remains documented below. Earlier Tivzo and Vistuno collision checks do not establish availability of this selected name. No name guarantees immediate indexing or first place: Apple also considers downloads, ratings, reviews and relevance. [Apple search guidance](https://developer.apple.com/app-store/search/)

## Store draft saved

[App Store Connect version 1.0](https://appstoreconnect.apple.com/apps/6840588035/distribution/ios/version/inflight) now contains the selected title and 13 localizations: English (UK/US), German, French, Spanish (Spain/Mexico), Italian, Portuguese (Portugal), Dutch, Polish, Swedish, Arabic and Turkish. Names, subtitles, descriptions, promotional text, keywords, support/marketing links and privacy URLs were reloaded and verified. Bundle ID remains `com.erhan.harboriptv`. Primary category is Entertainment; secondary is Photo & Video. Copyright is 2026 Erhan Aksu.

Latest keyword pass contains **75 refreshed/expanded observations** across 13 countries. [Refresh evidence](mobileaction-refresh.json) supplements the original 82 observations below. Metadata package and save status: [store metadata](../../AppStore/metadata.json).

Requested links saved: [Privacy](https://nextgeniptvplayer.com/privacy), [Support](https://nextgeniptvplayer.com/support), [Marketing](https://nextgeniptvplayer.com/). [Terms](https://nextgeniptvplayer.com/terms) appears in every description; existing Apple standard EULA retained. Website privacy/terms currently identify **NextGen**, including services absent from EAZY. Their scope must explicitly cover EAZY and its actual processing before launch; saving links does not resolve that mismatch.

Draft is **Prepare for Submission**, not review-ready: no build selected or screenshots uploaded; review contact/demo, age rating, content rights and App Privacy questionnaire remain incomplete. CarPlay receiver validation and legal-name acceptance remain release checks. No review submission, pricing changes or distribution changes made.

## Evidence and scope

- **82 keyword observations, 13 storefronts:** US, UK, Germany, France, Spain, Italy, Portugal, Netherlands, Poland, Sweden, Saudi Arabia, UAE and Türkiye. Countries measure storefront demand; languages describe localized metadata. Scores cannot establish total market size.
- **MobileAction source:** authenticated Keyword Inspector, Apple App Store selected. Organic results showed **28 November 2026** as last update; overview metrics did not expose separate timestamps or estimation flags. No separate iPad analysis.
- **API limitation:** signed-in account's [API Usage page](https://insights.mobileaction.co/user/settings/api-usage) showed API Keys table with **“No Rows To Show.”** No API token available; **MobileAction REST API was not used**. Live UI measurements replace API results here. Batch Performance Comparison required an upgrade and was not used. [API access documentation](https://docs.mobileaction.co/guide/introduction)
- Competitor facts come from live Apple listing pages and Apple iTunes Lookup API. Apple Search API order is a discovery sample, not a verified on-device App Store rank. MobileAction organic ranks are identified separately below.
- Volume is relative popularity, **not monthly searches**. Higher volume indicates more interest within a storefront; difficulty is a separate competitive signal. **5 is a floor/low-score observation, not proof of zero demand. N/A means unavailable, not zero.** MobileAction may estimate scores; captured UI did not identify which were estimated. [Volume methodology](https://helpcenter.mobileaction.co/en/how-mobileaction-determines-keyword-volume-data), [API metric definitions](https://docs.mobileaction.co/app-store/keyword-services)

Full observations and source URLs: [MobileAction keywords](mobileaction-keywords.json). Competitor facts: [Apple lookup evidence](app-store-competitors.json). Name screening: [short-name checks](short-name-screen.json), [earlier Vistuno screening](name-screen.json), [US search samples](apple-search-us.json).

## Naming decision

| Name | Finding | Decision |
| --- | --- | --- |
| **EAZY CarPlay - IPTV Player** | Explicit car-platform and IPTV purpose; 26 characters. Owner selected EAZY spelling and separator. | **Selected and saved.** App Review acceptance unverified. |
| **Tivzo** | Five letters, two syllables. Earlier four-storefront screening found no exact-name match; unrelated retail use exists. | Earlier proposal; superseded by owner selection. |
| **Vistuno** | Seven letters and three syllables. Earlier screening found no exact-name app match in 12 storefronts. | Rejected for this brief: distinct, but too long and no obvious meaning. |
| **Harbor** | Already project identity and registered draft, per [repository README](../../../README.md). Another [Harbor media player](https://github.com/Harborofficial/Harbor) supports IPTV, and [IPTV Harbor](https://iptvharbor.com/) sells subscriptions. | Retain only if avoiding rename matters more than category confusion. “Harbor Player” alone hides IPTV purpose. |
| **CarTV / Car TV / APTV** | Multiple unrelated sellers use these names; see competitor IDs below. | Avoid. Easy category recognition, weak brand separation. |
| **Tivelo** | Existing [IPTV media player](https://tivelo.app/). | Reject category conflict. |
| **Parkora** | Existing [parking product](https://parkora.net/en); US search also returned Parkora parkour game. | Reject for this car-focused product. |
| **Veylio / Rovela** | Existing [Veylio reading app](https://veylioapp.com/) and [Rovela app](https://apps.apple.com/us/app/rovela-life/id6838621551). | Reject avoidable app-name collisions. |

Selected public title: **EAZY CarPlay - IPTV Player**. **EAZY** is selected brand spelling, pronounced “easy.” Preserve exact title across languages and localize subtitles and screenshots. App Store draft records this name; app display-name changes remain a separate implementation task.

For new users searching category, selected title contains `IPTV`, `Player` and `CarPlay`. English subtitle adds Live TV, Xtream, M3U and Video without repeating title words. Memorability and search rank have not been measured for this title.

Existing app record `6840588035` was renamed from **Harbor Player** to **EAZY CarPlay - IPTV Player**. Bundle ID and SKU retained. Saved draft name is verified in App Store Connect.

## App Store players advertising CarPlay

**These are advertised capabilities, not physical-car verification.** No competitor installed, purchased or tested in a vehicle. An app's installable iOS minimum does not establish minimum iOS for its CarPlay video feature. Ratings below are US Apple lookup snapshots, rounded to one decimal; counts are ratings, not downloads.

| App and seller | US rating / count | Advertised car capability |
| --- | --- | --- |
| [Car TV - IPTV M3U Video Player](https://apps.apple.com/us/app/id6815615283) · Vandana Merja · `6815615283` | 4.7 / 895 | Claims M3U playback and casting/mirroring to parked car display; native video path unspecified. |
| [APTV - Car TV Player & Cast](https://apps.apple.com/us/app/id6476621657) · Ion Danilov · `6476621657` | 4.3 / 702 | Explicit playlist browsing and parked CarPlay video; says iOS 27 plus compatible vehicle. |
| [Car TV: Smart M3U IPTV Player](https://apps.apple.com/us/app/id6818414002) · ALLEY 51 CO., LTD · `6818414002` | 4.0 / 154 | Explicit car-video compatibility caveat; standard CarPlay alone insufficient. |
| [Carlizu: Car Maps & Media](https://apps.apple.com/us/app/id6818243651) · UNION COMMUNICATIONS AGENCY LIMITED · `6818243651` | 3.5 / 52 | Formerly Carvia; current listing says iOS 27 and video-capable car. M3U and Xtream. |
| [CarTV: IPTV, M3U, Xtream, Cast](https://apps.apple.com/us/app/id6834610359) · Mehmet Akif Saroglu · `6834610359` | Unrated / 0 | M3U/Xtream and parked-car positioning; explicitly does not guarantee standard CarPlay video. |
| [CarCast: M3U IPTV Player, M3U8](https://apps.apple.com/us/app/id6820999972) · Bloom Data Technology Limited · `6820999972` | Unrated / 0 | Claims car casting/mirroring and M3U; vehicle/software dependent. |
| [Car Play TV: M3U IPTV Player](https://apps.apple.com/us/app/id6778658196) · 锦菊 曾 · `6778658196` | 4.2 / 5 | Claims M3U/Xtream, CarPlay display, casting and mirroring; feature route requires verification. |
| [AutoCinema: Car IPTV Player](https://apps.apple.com/us/app/id6818349626) · ismail budak · `6818349626` | 5.0 / 1 | Explicit supported-car video with Pro; advertises iOS 26.4+ and audio fallback. Seller claim differs from native video guidance. |
| [CarPlayIPTV](https://apps.apple.com/us/app/id6823188516) · Andrii Buchkivskyi · `6823188516` | Unrated / 0 | Advertises compatible IPTV/video through supported CarPlay; install minimum iOS 27. |
| [Car Cinema: TV, IPTV & Cast](https://apps.apple.com/us/app/id6819820648) · Serhii Blinov · `6819820648` | 4.5 / 131 | Claims parked CarPlay video, M3U, provider accounts and car library browsing. |
| [APTV Player: Cast to Car](https://apps.apple.com/us/app/id6780478697) · APPLACE LIMITED · `6780478697` | 3.7 / 3 | Claims M3U casting to supported CarPlay video displays; explicit parked/vehicle caveat. |
| [Cabin Cinema: Car TV & IPTV](https://apps.apple.com/us/app/id6814788876) · Elliot Alderson · `6814788876` | Unrated / 0 | Claims parked video in supported cars, M3U/Xtream, browsing and mirroring with Pro. |

Several results need separation:

- **Carvia is now Carlizu**, same app ID `6818243651`. Old search snippets claimed operation in every CarPlay car; current listing specifies iOS 27 and a car supporting CarPlay video. Use current page, not old snippet. [Current Carlizu listing](https://apps.apple.com/us/app/carlizu-car-maps-media/id6818243651)
- **APTV is not one product.** `6476621657` is Ion Danilov's app; `1630403500` is Suzhou Xiying Guangnian's app; `6780478697` belongs to APPLACE LIMITED; `6818469083` belongs to Clayton Wullems. Match seller and ID before comparing claims.
- **RoadTV** (`6830489242`) describes CarPlay media controls and audio navigation; this does not establish dashboard video. **Car TV – IPTV Smart Player** (`6448987395`) has strong IPTV visibility, but its description alone does not establish CarPlay video. **APTV** (`1630403500`) has user reports of CarPlay use and failures; current description examined did not explicitly establish parked video. [RoadTV](https://apps.apple.com/us/app/id6830489242), [Car TV](https://apps.apple.com/us/app/car-tv-iptv-smart-player/id6448987395), [APTV](https://apps.apple.com/us/app/aptv/id1630403500)
- Search-indexed app `6800211040` could not be confirmed: direct US listing returned 404 and lookup returned no record. Do not count it as currently available.

For US `iptv carplay`, MobileAction organic results dated 28 November placed **Car TV – IPTV M3U Video Player first**, AutoCinema fourth, CarPlayIPTV fifth and APTV (`1630403500`) eighth. Top ten also contained widget/dashboard products: search intent is mixed. [MobileAction result](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=iptv%20carplay&store=ios)

Selected current reviews mention playback regressions and car-display failures in [Ion Danilov's APTV](https://apps.apple.com/us/app/aptv-car-tv-player-cast/id6476621657) and [Car TV by ALLEY 51](https://apps.apple.com/us/app/car-tv-smart-m3u-iptv-player/id6818414002). These are anecdotes, not measured failure rates. Product opportunity: make compatibility clear and let users establish working playback before a purchase decision.

## Popular keywords and practical priorities

### US keyword comparison

| US term | Volume | Difficulty | Use |
| --- | --- | --- | --- |
| [carplay](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=carplay&store=ios) | 66 | 44 | Broad compatibility intent; high competition. |
| [iptv](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=iptv&store=ios) | 57 | 25 | Core category term. |
| [live tv](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=live+tv&store=ios) | 44 | 46 | Relevant, broad; supplied-content expectations. |
| [car tv](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=car+tv&store=ios) | 40 | 31 | Mixed generic/brand intent; crowded naming. |
| [carplay video](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=carplay+video&store=ios) | 39 | 18 | Focused US car-video opportunity. |
| [xtream iptv](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=xtream+iptv&store=ios) | 37 | 19 | Format-aware intent. |
| [m3u player](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=m3u+player&store=ios) | 36 | 17 | Clear playlist-player intent. |
| [iptv player](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=iptv+player&store=ios) | 35 | 20 | Direct category/function intent. |
| [m3u8](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=m3u8&store=ios) | 32 | 10 | Relevant technical term; lower measured difficulty. |
| [xtream](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=xtream&store=ios) | 24 | 18 | Relevant login-format term. |
| [m3u](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=m3u&store=ios) | 22 | 15 | Relevant playlist format. |
| [iptv carplay](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=iptv+carplay&store=ios) | 5 | 18 | Low-score niche phrase. |
| [carplay tv](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=carplay+tv&store=ios) | 5 | 18 | Low-score niche phrase. |
| [carplay player](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=carplay+player&store=ios) | 5 | N/A | Low-score phrase; results include music players. |
| [carplay iptv](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=carplay+iptv&store=ios) | N/A | N/A | No data; not evidence of no demand. |

**Priority recommendation:** `iptv` for category, `carplay video` for focused US intent after feature validation, `m3u player`, `xtream iptv` and `m3u8` for format-aware users. `live tv` is relevant but harder and may attract people expecting included channels. `carplay` has large broad demand, including navigation, widgets and audio; relevance and conversion matter more than raw score.

Avoid building whole name around `iptv carplay` or `carplay tv`: both measured 5 in US. Reversing `iptv carplay` to `carplay iptv` returned N/A, illustrating limits of exact-phrase coverage. This does not mean Apple cannot combine separately indexed words.

### Country comparison

Cells show **volume / difficulty**, linked to measured term. These scores describe each storefront; a score of 64 in two countries does not imply equal numbers of searches.

| Storefront | `iptv` | `carplay` | Format/support term |
| --- | --- | --- | --- |
| United States | [57 / 25](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=iptv&store=ios) | [66 / 44](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=carplay&store=ios) | `m3u player` [36 / 17](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=US&keyword=m3u+player&store=ios) |
| United Kingdom | [58 / 25](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=GB&keyword=iptv&store=ios) | [62 / 55](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=GB&keyword=carplay&store=ios) | `m3u player` [5 / 22](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=GB&keyword=m3u+player&store=ios) |
| Germany | [64 / 29](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=DE&keyword=iptv&store=ios) | [64 / 50](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=DE&keyword=carplay&store=ios) | `m3u player` [36 / 23](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=DE&keyword=m3u+player&store=ios) |
| France | [65 / 34](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=FR&keyword=iptv&store=ios) | [64 / 47](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=FR&keyword=carplay&store=ios) | `m3u` [34 / 24](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=FR&keyword=m3u&store=ios) |
| Spain | [61 / 32](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=ES&keyword=iptv&store=ios) | [64 / 51](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=ES&keyword=carplay&store=ios) | `m3u` [26 / 23](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=ES&keyword=m3u&store=ios) |
| Italy | [61 / 28](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=IT&keyword=iptv&store=ios) | [51 / 52](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=IT&keyword=carplay&store=ios) | `m3u` [34 / 24](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=IT&keyword=m3u&store=ios) |
| Portugal | [62 / 29](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=PT&keyword=iptv&store=ios) | [28 / 42](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=PT&keyword=carplay&store=ios) | `m3u` [5 / 23](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=PT&keyword=m3u&store=ios) |
| Netherlands | [60 / 30](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=NL&keyword=iptv&store=ios) | [64 / 49](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=NL&keyword=carplay&store=ios) | `m3u` [5 / 21](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=NL&keyword=m3u&store=ios) |
| Poland | [47 / 18](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=PL&keyword=iptv&store=ios) | [65 / 44](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=PL&keyword=carplay&store=ios) | `m3u` [N/A / N/A](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=PL&keyword=m3u&store=ios) |
| Sweden | [59 / 30](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=SE&keyword=iptv&store=ios) | [61 / 45](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=SE&keyword=carplay&store=ios) | `m3u` [5 / 18](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=SE&keyword=m3u&store=ios) |
| Saudi Arabia | [64 / 35](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=SA&keyword=iptv&store=ios) | [63 / 59](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=SA&keyword=carplay&store=ios) | `m3u` [28 / 12](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=SA&keyword=m3u&store=ios) |
| UAE | [55 / 22](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=AE&keyword=iptv&store=ios) | [58 / 42](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=AE&keyword=carplay&store=ios) | `m3u` [5 / 10](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=AE&keyword=m3u&store=ios) |
| Türkiye bonus | [57 / 24](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=TR&keyword=iptv&store=ios) | [66 / 52](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=TR&keyword=carplay&store=ios) | `m3u` [5 / 12](https://insights.mobileaction.co/aso-intelligence/keyword/keyword-inspector/keyword-analysis?countryFilter=TR&keyword=m3u&store=ios) |

English `carplay video` measured **26 / 15 in UK**, but **5 / 30 in Germany**, **5 / N/A in France, Spain and Italy**, and **N/A in Saudi Arabia/UAE**. English US subtitle should emphasize video; use natural localized compatibility wording elsewhere.

### Local-language evidence

| Market | Measured phrase | Volume / difficulty | Implication |
| --- | --- | --- | --- |
| Germany | `fernsehen` | 35 / 35 | Relevant supporting term; avoid promising supplied broadcasts. |
| France | `lecteur iptv`; `tv en direct` | 5 / 26; 5 / 42 | Natural copy still useful; these literal phrases did not outperform `iptv`. |
| Spain | `reproductor iptv`; `tv en directo` | 5 / 31; 5 / 41 | Retain `IPTV`; localize descriptor for comprehension. |
| Italy | `lettore iptv`; `tv diretta` | N/A; 5 / 30 | Do not assign invented volume to translation. |
| Netherlands, Poland, Sweden | `iptv speler`; `odtwarzacz iptv`; `iptv spelare` | All N/A | Readable localized titles; no measured demand claim. |
| Portugal | `reprodutor iptv`; `tv em direto` | Both N/A | `iptv` is strongest tested category term. |
| Saudi Arabia | `مشغل iptv`; `بث مباشر`; `كار بلاي` | 24 / 16; 57 / 45; 55 / 47 | Arabic wording has measured demand; mix Latin IPTV/formats with Arabic benefits. |
| UAE | `بث مباشر` | 43 / 27 | Relevant Arabic term; Saudi demand cannot be transferred to UAE. |
| UAE | `مشغل iptv`; `كار بلاي` | Both N/A | Preserve Latin CarPlay and IPTV; no evidence of matching Saudi scores. |
| US Spanish | `reproductor iptv`; `tv en vivo` | N/A; 5 / 27 | Localization serves comprehension; no proven volume advantage. |
| Türkiye | `canlı tv` | 5 / 27 | Bonus localization aligned with existing Turkish app strings. |

All phrases above appear in [observations with individual source links](mobileaction-keywords.json). Other suggested words below are **relevance candidates, not measured popular keywords**.

## Localized titles and subtitles

Title below records owner's selection exactly. CarPlay positioning assumes validated release. **Current standard Harbor build has no CarPlay scene; experimental HarborCarPlay receiver delivery remains unproven**, per [repository README](../../../README.md) and the former receiver procedure (`Docs/CARPLAY.md`, subsequently removed; see [removal record](../../PLAYER-SIMPLIFICATION.md)). CarPlay wording should describe the actual release build.

Counts include spaces and punctuation. Each title/subtitle is within Apple's 30-character limit. Native-language editorial review, especially Arabic mixed-direction rendering, remains before submission. App UI language support and App Store metadata localization are separate. [Apple metadata limits](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/)

| Localization | Title | Characters | Subtitle | Characters |
| --- | --- | --- | --- | --- |
| US English (`en-US`) | `EAZY CarPlay - IPTV Player` | 26 | `Live TV, Xtream, M3U & Video` | 28 |
| UK English (`en-GB`) | `EAZY CarPlay - IPTV Player` | 26 | `Live TV, Xtream, M3U & Video` | 28 |
| US Spanish (`es-MX`) | `EAZY CarPlay - IPTV Player` | 26 | `M3U, Xtream y TV en vivo` | 24 |
| German (`de-DE`) | `EAZY CarPlay - IPTV Player` | 26 | `M3U, Xtream & Live-TV` | 21 |
| French (`fr-FR`) | `EAZY CarPlay - IPTV Player` | 26 | `M3U, Xtream et TV en direct` | 27 |
| Spain Spanish (`es-ES`) | `EAZY CarPlay - IPTV Player` | 26 | `M3U, Xtream y TV en directo` | 27 |
| Italian (`it`) | `EAZY CarPlay - IPTV Player` | 26 | `M3U, Xtream e TV in diretta` | 27 |
| Portugal Portuguese (`pt-PT`) | `EAZY CarPlay - IPTV Player` | 26 | `M3U, Xtream e TV em direto` | 26 |
| Dutch (`nl-NL`) | `EAZY CarPlay - IPTV Player` | 26 | `M3U, Xtream & live-tv` | 21 |
| Polish (`pl`) | `EAZY CarPlay - IPTV Player` | 26 | `M3U, Xtream i telewizja` | 23 |
| Swedish (`sv`) | `EAZY CarPlay - IPTV Player` | 26 | `M3U, Xtream & direktsänd TV` | 27 |
| Arabic (`ar-SA`) | `EAZY CarPlay - IPTV Player` | 26 | `بث مباشر، M3U وXtream` | 21 |
| Turkish bonus (`tr`) | `EAZY CarPlay - IPTV Player` | 26 | `M3U, Xtream ve Canlı TV` | 23 |

US Spanish uses App Store Connect **Spanish (Mexico)** (`es-MX`), while Spain uses `es-ES`. Arabic uses one Arabic metadata localization (`ar-SA`) for these drafts; Saudi and UAE keyword measurements remain separate. UK English also serves markets where Apple lists it as default/fallback. Additional localization display depends on storefront, device language and supplied metadata. This does not establish an undocumented cross-indexing guarantee. [Apple localization reference](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations)

Scope covers core launch languages above, not every EU language. Czech, Romanian, Greek, Hungarian, Danish and Finnish can follow country-specific research; English (UK) provides readable initial coverage where appropriate.

### Keyword field drafts

These fields complement CarPlay title/subtitle matrix, omit competing brands, and stay below **100 UTF-8 bytes**. Apple product-page guidance says 100 characters; App Store Connect reference specifies 100 bytes. Staying within both avoids Arabic/accent overflow. [Keyword field reference](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/)

Natural phrases retain internal spaces; commas have no surrounding spaces. No need to fill 100 bytes with weak terms. Supplied movie/series words describe user's imported catalog, not content supplied by app. Candidate words without measured scores need later validation.

| Locale | Keyword field | UTF-8 bytes |
| --- | --- | --- |
| `en-US` | `m3u8,playlist,streaming,channels,movies,series,hls,codes,online,television` | 74 |
| `en-GB` | `m3u8,playlist,streaming,channels,films,movies,series,hls,codes,online,television` | 80 |
| `es-MX` | `series,canales,películas,m3u8,vídeo,reproductor,listas,streaming,hls,codes,en línea` | 86 |
| `de-DE` | `fernsehen,filme,serien,m3u8,streaming,sender,playlist,hls,codes,online,kanäle` | 78 |
| `fr-FR` | `films,streaming,m3u8,chaînes,séries,lecteur,liste,vidéo,hls,codes,en ligne` | 77 |
| `es-ES` | `series,canales,películas,m3u8,vídeo,reproductor,listas,streaming,hls,codes,en línea` | 86 |
| `it` | `film,serie,streaming,m3u8,canali,lettore,playlist,video,hls,codes,online` | 72 |
| `pt-PT` | `filmes,séries,m3u8,canais,vídeo,leitor,listas,streaming,hls,codes,online` | 74 |
| `nl-NL` | `films,series,m3u8,zenders,video,speler,afspeellijst,streaming,hls,codes,online` | 78 |
| `pl` | `filmy,seriale,m3u8,kanały,wideo,odtwarzacz,lista,streaming,hls,codes,online` | 76 |
| `sv` | `filmer,serier,m3u8,kanaler,video,spelare,spellista,streaming,hls,codes,online` | 77 |
| `ar-SA` | `كار بلاي,مشغل,قنوات,فيديو,أفلام,مسلسلات,m3u8,hls,إيزي` | 90 |
| `tr` | `film,dizi,m3u8,kanal,video,oynatıcı,liste,streaming,hls,codes,online` | 70 |

Arabic field includes **إيزي** as proposed EAZY pronunciation, **مشغل** for player intent and **كار بلاي** for Saudi search interest. M3U and Xtream appear in Arabic subtitle. Preview right-to-left layout before publishing. Metadata does not imply Arabic channels are included.

Do not add `smarters`, `iptvx`, `tivimate`, `gse`, `uhf`, competing app names or unrelated TV services to capture their traffic. Do not claim EPG, downloads, mirroring, Plex, Jellyfin, 4K or broad casting because competitors do; current MVP does not establish those features. Apple requires relevant metadata and excludes competing names from keywords. [Search keyword rules](https://developer.apple.com/app-store/search/), [Review metadata rules](https://developer.apple.com/app-store/review/guidelines/)

## CarPlay positioning that matches product

Apple's current WWDC26 guidance distinguishes AirPlay video to supported cars from native CarPlay video browsing introduced with iOS 27. Video requires a vehicle supporting that feature and parked availability; a video-only app may not appear on unsupported car home screens. Current developer guide lists CarPlay video app minimum as iOS 27. Repository deployment target of iOS 26.4 and signed entitlement alone do not establish receiver compatibility. [Apple session](https://developer.apple.com/videos/play/wwdc2026/212/), [CarPlay developer guide](https://developer.apple.com/download/files/CarPlay-Developer-Guide.pdf)

Selected title places **CarPlay** within app name. Apple trademark guidance distinguishes qualifying compatibility references from product names; this remains an unresolved acceptance issue for selected wording. Owner preference records naming decision, not Apple authorization or approval. Competitors' names do not establish approval. Verify actual release compatibility before publishing claims. [Apple trademark guidance](https://www.apple.com/legal/intellectual-property/guidelinesfor3rdparties.html)

Suggested English description opening after validation:

> Play your own IPTV playlists on iPhone. In supported vehicles, watch compatible video with CarPlay while safely parked. Import M3U playlists or connect with Xtream. No channels or subscriptions included.

Suggested Arabic opening after validation:

> شغّل قوائم IPTV الخاصة بك على iPhone. شاهد الفيديو عبر CarPlay في السيارات المدعومة عند الوقوف بأمان. أضف قائمة M3U أو اتصل عبر Xtream. لا يتضمن التطبيق قنوات أو اشتراكات.

Never promise every CarPlay car, every stream format, video while driving or guaranteed first result. Keep supported iOS/vehicle requirements visible in description and purchase flow. CarPlay entitlement documentation, platform version and actual playback mode must agree before submission.

## Launch measurement plan

1. Check selected name in App Store Connect and complete supported-receiver validation before applying CarPlay metadata. Use exact app ID and seller when tracking competitors.
2. Start with US/UK English, German, French, Spanish and Arabic; add remaining drafts as language review and product support allow. Publish only accurate screenshots and an explicit bring-your-own-playlist statement.
3. After release, verify full brand and full title in each priority storefront. Track brand discovery separately from generic keyword discovery; no fixed indexing time promised.
4. Establish baseline, then review after 7, 14 and 28 days: keyword ranks, search impressions, product-page conversion, downloads, successful imports, playback failures and ratings. These are proposed review intervals, not ranking guarantees.
5. Test one metadata hypothesis at a time across versions. Apple's Product Page Optimization can test supported visual assets; it is not a title/subtitle A/B-testing mechanism. [Apple testing reference](https://developer.apple.com/app-store/product-page-optimization/)
6. When a MobileAction API token becomes available, refresh same country/keyword pairs through read-only keyword metadata endpoint, retain estimation flags and actual response dates, then compare with this UI baseline. No tracking mutations or account upgrade needed for this report.

Machine-readable localization drafts, character counts and keyword byte counts: [localized metadata](localized-metadata.json).
