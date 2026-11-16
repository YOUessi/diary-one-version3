#!/bin/bash
set -euo pipefail
nex29_sim="${1:?Simulator UUID required}"
nex29_dd="${2:?Absolute DerivedData path required}"
nex29_out="${3:?New absolute evidence directory required}"
case "$nex29_dd:$nex29_out" in /*:/*) ;; *) exit 2;; esac
[ ! -e "$nex29_out" ] || { echo 'Evidence directory already exists.' >&2; exit 2; }
cd "$(dirname "$0")/.."
mkdir -p "$nex29_out"
nex29_args=(-project DiaryOne.xcodeproj -destination "platform=iOS Simulator,id=$nex29_sim" -derivedDataPath "$nex29_dd" CODE_SIGNING_ALLOWED=NO 'SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG DIARY_ONE_INTERNAL NEXLEAP_FRONTEND_REVIEW' MARKETING_VERSION=1.1 CURRENT_PROJECT_VERSION=1029.1 INFOPLIST_KEY_CFBundleDisplayName=Nexleap)
nex29_step() { local name="$1"; shift; if ! "$@" > "$nex29_out/$name.log" 2>&1; then tail -n 25 "$nex29_out/$name.log" >&2; return 1; fi; }
git rev-parse HEAD > "$nex29_out/input_commit.txt"
git diff --stat > "$nex29_out/input_changes.txt"
nex29_step guard bash scripts/check_xcode_project_guard.sh
nex29_step internal xcodebuild build-for-testing -scheme DiaryOneInternal "${nex29_args[@]}"
nex29_step runner xcodebuild build-for-testing -scheme DiaryOne "${nex29_args[@]}"
nex29_app="$nex29_dd/Build/Products/Debug-iphonesimulator/DiaryOneInternal.app"
nex29_step install xcrun simctl install "$nex29_sim" "$nex29_app"
nex29_installed="$(xcrun simctl get_app_container "$nex29_sim" com.nexleap.diaryone.internal app)"
for nex29_file in DiaryOneInternal DiaryOneInternal.debug.dylib Info.plist; do
    [ -f "$nex29_app/$nex29_file" ] || continue
    cmp "$nex29_app/$nex29_file" "$nex29_installed/$nex29_file"
    shasum -a 256 "$nex29_app/$nex29_file" >> "$nex29_out/binary_identity.txt"
done
nex29_step unit xcodebuild test-without-building -scheme DiaryOneInternal "${nex29_args[@]}" -only-testing:DiaryOneTests/Nexleap1029DiarySelectionTests -only-testing:DiaryOneTests/Nexleap1029MediaTests -only-testing:DiaryOneTests/MemorySearchPresentationTests -only-testing:DiaryOneTests/Nexleap1029SettingsTests -only-testing:DiaryOneTests/APP121IdentityTests -only-testing:DiaryOneTests/LocalProfileEditorTests -only-testing:DiaryOneTests/DiaryReadingPositionTests -only-testing:DiaryOneTests/APP116ImportMetadataContractTests -only-testing:DiaryOneTests/Build2BPlaybackTests -parallel-testing-enabled NO -resultBundlePath "$nex29_out/Unit.xcresult"
nex29_step ui xcodebuild test-without-building -scheme DiaryOne "${nex29_args[@]}" -only-testing:DiaryOneUITests/Nexleap1029NavigationUITests -only-testing:DiaryOneUITests/Nexleap1029SettingsUITests -only-testing:DiaryOneUITests/Nexleap1029ChapterUITests -parallel-testing-enabled NO -test-timeouts-enabled YES -default-test-execution-time-allowance 90 -maximum-test-execution-time-allowance 150 -resultBundlePath "$nex29_out/UI.xcresult"
for nex29_result in Unit UI; do
    xcrun xcresulttool get test-results summary --path "$nex29_out/$nex29_result.xcresult" > "$nex29_out/$nex29_result-summary.json"
done
echo '1029 selected native gates completed. Real services require separate integration acceptance.'
