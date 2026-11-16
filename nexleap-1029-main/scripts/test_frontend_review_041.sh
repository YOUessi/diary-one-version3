#!/bin/bash
# APP121: build the actual Internal app, install it, prove binary identity, then test.
# The DiaryOne scheme builds the UI runner, but does NOT update the Internal app.
set -euo pipefail
app041_sim="${1:?Pass an already-booted simulator UUID}"
app041_dd="${2:?Pass an absolute DerivedData path}"
app041_out="${3:?Pass a new absolute evidence directory}"
case "$app041_dd:$app041_out" in /*:/*) ;; *) echo 'Absolute paths required.' >&2; exit 2;; esac
[ ! -e "$app041_out" ] || { echo 'Evidence directory already exists; do not overwrite.' >&2; exit 2; }
app041_repo="$(cd "$(dirname "$0")/.." && pwd)"
cd "$app041_repo"
[ "$(xcrun simctl getenv "$app041_sim" SIMULATOR_UDID)" = "$app041_sim" ]
mkdir -p "$app041_out"
app041_destination="platform=iOS Simulator,id=$app041_sim"
app041_args=(-project DiaryOne.xcodeproj -destination "$app041_destination" -derivedDataPath "$app041_dd" CODE_SIGNING_ALLOWED=NO 'SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG DIARY_ONE_INTERNAL NEXLEAP_FRONTEND_REVIEW' MARKETING_VERSION=1.1 CURRENT_PROJECT_VERSION=1023.41 INFOPLIST_KEY_CFBundleDisplayName=Nexleap)
app041_step() {
    local name="$1"; shift
    echo "Running $name"
    if ! "$@" > "$app041_out/$name.log" 2>&1; then
        tail -n 35 "$app041_out/$name.log" >&2
        echo "Failed: $name; evidence retained at $app041_out" >&2
        return 1
    fi
}
git rev-parse HEAD > "$app041_out/input_commit.txt"
git status --short > "$app041_out/input_worktree.txt"
app041_step project_guard bash Scripts/check_xcode_project_guard.sh
app041_step schemes xcodebuild -list -project DiaryOne.xcodeproj
app041_step internal_build xcodebuild build-for-testing -scheme DiaryOneInternal "${app041_args[@]}"
app041_step runner_build xcodebuild build-for-testing -scheme DiaryOne "${app041_args[@]}"
app041_app="$app041_dd/Build/Products/Debug-iphonesimulator/DiaryOneInternal.app"
app041_step launchscreen bash Scripts/check_frontend_launchscreen.sh "$app041_app"
app041_step install xcrun simctl install "$app041_sim" "$app041_app"
app041_installed="$(xcrun simctl get_app_container "$app041_sim" com.nexleap.diaryone.internal app)"
app041_exe="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app041_app/Info.plist")"
printf 'built=%s\ninstalled=%s\n' "$app041_app" "$app041_installed" > "$app041_out/binary_identity.txt"
# Xcode Debug can keep the executable as a loader; the changed Swift code then
# lives in .debug.dylib. Comparing only the loader would be a false assurance.
for app041_file in "$app041_exe" "$app041_exe.debug.dylib" Info.plist; do
    [ -f "$app041_app/$app041_file" ] || continue
    app041_built_hash="$(shasum -a 256 "$app041_app/$app041_file" | awk '{print $1}')"
    app041_installed_hash="$(shasum -a 256 "$app041_installed/$app041_file" | awk '{print $1}')"
    [ "$app041_built_hash" = "$app041_installed_hash" ] || { echo "Installed file differs: $app041_file" >&2; exit 3; }
    printf '%s  %s\n' "$app041_built_hash" "$app041_file" >> "$app041_out/binary_identity.txt"
done
app041_step unit xcodebuild test-without-building -scheme DiaryOneInternal "${app041_args[@]}" -only-testing:DiaryOneTests/APP121IdentityTests -parallel-testing-enabled NO -resultBundlePath "$app041_out/Unit.xcresult"
app041_step ui xcodebuild test-without-building -scheme DiaryOne "${app041_args[@]}" -only-testing:DiaryOneUITests/APP118ImportPresentationUITests -only-testing:DiaryOneUITests/APP118SettingsUITests -only-testing:DiaryOneUITests/APP118TabIconBUITests -only-testing:DiaryOneUITests/APP119PresentationUITests -only-testing:DiaryOneUITests/APP120DemoUITests -only-testing:DiaryOneUITests/APP121FlowUITests -parallel-testing-enabled NO -test-timeouts-enabled YES -default-test-execution-time-allowance 90 -maximum-test-execution-time-allowance 120 -resultBundlePath "$app041_out/UI.xcresult"
app041_installed="$(xcrun simctl get_app_container "$app041_sim" com.nexleap.diaryone.internal app)"
printf 'installed_after_tests=%s\n' "$app041_installed" >> "$app041_out/binary_identity.txt"
for app041_file in "$app041_exe" "$app041_exe.debug.dylib" Info.plist; do
    [ -f "$app041_app/$app041_file" ] || continue
    app041_built_hash="$(shasum -a 256 "$app041_app/$app041_file" | awk '{print $1}')"
    app041_installed_hash="$(shasum -a 256 "$app041_installed/$app041_file" | awk '{print $1}')"
    [ "$app041_built_hash" = "$app041_installed_hash" ] || { echo "App changed during testing: $app041_file" >&2; exit 3; }
    printf 'after_tests %s  %s\n' "$app041_built_hash" "$app041_file" >> "$app041_out/binary_identity.txt"
done
for app041_result in Unit UI; do
    xcrun xcresulttool get test-results summary --path "$app041_out/$app041_result.xcresult" > "$app041_out/$app041_result-summary.json"
    [ "$(/usr/bin/plutil -extract failedTests raw -o - "$app041_out/$app041_result-summary.json")" = 0 ]
    [ "$(/usr/bin/plutil -extract skippedTests raw -o - "$app041_out/$app041_result-summary.json")" = 0 ]
    [ "$(/usr/bin/plutil -extract expectedFailures raw -o - "$app041_out/$app041_result-summary.json")" = 0 ]
    [ "$(/usr/bin/plutil -extract runtimeWarnings json -o - "$app041_out/$app041_result-summary.json" | tr -d '[:space:]')" = '[]' ]
done
[ "$(/usr/bin/plutil -extract passedTests raw -o - "$app041_out/Unit-summary.json")" = 10 ]
[ "$(/usr/bin/plutil -extract passedTests raw -o - "$app041_out/UI-summary.json")" = 27 ]
echo "APP121 frontend gate passed; local evidence: $app041_out"
echo 'Real account, hardware, cloud, Figma player and third-party delivery remain separate acceptance gates.'
