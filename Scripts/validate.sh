#!/bin/bash
set -euo pipefail
repo_root="$(cd "$(dirname "$0")/.." && pwd)"
build_root="${HARBOR_BUILD_ROOT:-/tmp/harbor-iptv-build}"
python3 - "$repo_root" "$build_root" <<'PY'
import pathlib, sys
repo, build = map(lambda x: pathlib.Path(x).resolve(), sys.argv[1:])
if build == repo or repo in build.parents:
    raise SystemExit('HARBOR_BUILD_ROOT must be outside the repository')
PY
mkdir -p "$build_root"
cd "$repo_root"
python3 Scripts/check-setup-localization.py
python3 Scripts/check-billing-configuration.py
simulator_id="${HARBOR_SIMULATOR_ID:-$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for group in json.load(sys.stdin)["devices"].values() for d in group if d["name"] == "iPhone 18 Pro"))')}"
if ! xcrun simctl list devices booted | rg -q "$simulator_id"; then
    xcrun simctl boot "$simulator_id"
fi
# Simulator apps must be ad-hoc signed for Keychain access. Do not disable code signing.
mkdir -p "$build_root/CorePackage/Sources/HarborCore" "$build_root/CorePackage/Tests/HarborCoreTests"
# Do not compile sources removed since a previous validation run.
rm -f "$build_root/CorePackage/Sources/HarborCore/"*.swift "$build_root/CorePackage/Tests/HarborCoreTests/"*.swift
cp Scripts/CoreTests.Package.swift "$build_root/CorePackage/Package.swift"
cp App/Core/*.swift "$build_root/CorePackage/Sources/HarborCore/"
mkdir -p "$build_root/CorePackage/Sources/HarborCore/EPG"
rm -f "$build_root/CorePackage/Sources/HarborCore/EPG/"*.swift
cp App/Core/EPG/*.swift "$build_root/CorePackage/Sources/HarborCore/EPG/"
cp Tests/CoreTests/*.swift "$build_root/CorePackage/Tests/HarborCoreTests/"
swift test --package-path "$build_root/CorePackage" --scratch-path "$build_root/CoreTests"
python3 Scripts/fixture-server.py &
fixture_pid=$!
python3 Scripts/fixture-server.py --port 18762 &
subscription_fixture_pid=$!
trap 'kill "$fixture_pid" "$subscription_fixture_pid" 2>/dev/null || true' EXIT
sleep 0.2
kill -0 "$subscription_fixture_pid" 2>/dev/null || { echo 'Subscription fixture server could not start; port 18762 may be in use.' >&2; exit 1; }
kill -0 "$fixture_pid" 2>/dev/null || { echo 'Fixture server could not start; port 18761 may be in use.' >&2; exit 1; }
test_stamp="$(date +%Y%m%d-%H%M%S)"
xcodebuild -project Harbor.xcodeproj -scheme Harbor -configuration Debug \
    -destination "platform=iOS Simulator,id=$simulator_id" \
    -derivedDataPath "$build_root/DerivedData" \
    -clonedSourcePackagesDirPath "$build_root/SourcePackages" \
    -resultBundlePath "$build_root/Tests-$test_stamp.xcresult" \
    -only-testing:HarborUITests/HarborUITests/testIPTVPlaybackControlsAndLicenses \
    -only-testing:HarborUITests/HarborUITests/testM3UImportCategoriesAndPersistence \
    -only-testing:HarborUITests/HarborUITests/testXtreamLoginCategoriesAndPersistence \
    -only-testing:HarborUITests/HarborUITests/testDetectedXtreamChoiceAndOriginalM3U \
    -only-testing:HarborUITests/HarborUITests/testDetectedXtreamAndFailureFallback \
    -only-testing:HarborUITests/HarborUITests/testLargeLibraryCategoryAndSearch \
    -only-testing:HarborUITests/HarborUITests/testLocalizedConnectionForms \
    -only-testing:HarborUITests/HarborUITests/testImportProgressCancelRetryAndRestart \
    -only-testing:HarborUITests/HarborUITests/testFreshInstallShowsFormAndKeepsSavedConnection \
    -only-testing:HarborUITests/HarborUITests/testSettingsManagementAndAppearancePersistence \
    -only-testing:HarborUITests/HarborUITests/testSettingsEditM3URenameOfflineFailureRollbackAndRemoval \
    -only-testing:HarborUITests/HarborUITests/testSettingsEditXtreamPrefillRejectsBadCredentialsAndSavesChanges \
    -only-testing:HarborUITests/HarborUITests/testIncompleteEmptyAndCategoryFailureRefreshKeepExistingLibrary \
    -only-testing:HarborUITests/HarborUITests/testAuthenticatedVODOnlyAccountCanImportAndBrowseMovies \
    -only-testing:HarborUITests/HarborUITests/testCachedXtreamSectionsAndEpisodesSurviveOfflineRestartWithoutRequests \
    -only-testing:HarborUITests/HarborUITests/testCachedM3UAllKindsSurviveOfflineRestartWithoutRequests \
    -only-testing:HarborUITests/SubscriptionUITests/testLockedPlaybackAndEmptyRestoreRemainLocked \
    -only-testing:HarborUITests/SubscriptionUITests/testActiveProAllowsPlayback \
    -only-testing:HarborUITests/HarborUITests/testSharedCategorySelectionRestoresPerKindAcrossRestart \
    -only-testing:HarborUITests/HarborUITests/testTenThousandCategorySearchAndSelectedRowRestoration \
    -only-testing:HarborUITests/HarborUITests/testScrollAnchorRestoresBeyondFirstPageWithoutLoadingPrefix \
    -only-testing:HarborUITests/HarborUITests/testMovieShelvesPreviewAndIncrementalShowAll \
    -only-testing:HarborUITests/HarborUITests/testSeriesShelvesPagingSearchAndEpisodeReturn \
    -only-testing:HarborUITests/HarborUITests/testPosterShelvesLightDarkAndIPadLayout \
    -only-testing:HarborUITests/HarborUITests/testAllCategoryShelvesAndCircularPickerJump \
    -only-testing:HarborUITests/HarborUITests/testMovieDetailsMetadataCacheAndBrowseReturn \
    -only-testing:HarborUITests/HarborUITests/testSeriesDetailOrderedPagingAndSingleRequest \
    -only-testing:HarborUITests/HarborUITests/testDetailLightDarkRotationAndDynamicType \
    -only-testing:HarborUITests/SubscriptionUITests/testMovieAndM3UEpisodeDetailPlaybackRequirePro \
    -only-testing:HarborUITests/SubscriptionUITests/testActiveProCanPlayFromMovieDetails \
    -only-testing:HarborUITests/HarborUITests/testArtworkSameURLIsIsolatedAcrossAccounts \
    -parallel-testing-enabled NO test
