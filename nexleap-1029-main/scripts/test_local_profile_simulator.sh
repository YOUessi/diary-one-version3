#!/bin/bash
# APP095: isolated local profile + root navigation gate. Never targets a physical device.
set -euo pipefail
if [ "$#" -ne 1 ]; then
    echo "Usage: bash scripts/test_local_profile_simulator.sh <already-booted-simulator-UUID>" >&2
    exit 2
fi
profile_simulator="$1"
profile_script_dir="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
profile_repo="$(git -C "$profile_script_dir" rev-parse --show-toplevel)"
cd "$profile_repo"
bash scripts/check_xcode_project_guard.sh
profile_resolved="$(xcrun simctl getenv "$profile_simulator" SIMULATOR_UDID)"
if [ "$profile_resolved" != "$profile_simulator" ]; then
    echo "An exact already-booted simulator UUID is required." >&2
    exit 3
fi
profile_run="$(mktemp -d /private/tmp/DiaryOneProfile-Gate.XXXXXX)"
profile_original_size="$(xcrun simctl ui "$profile_simulator" content_size)"
echo "Evidence directory: $profile_run"
printf '%s\n' "$profile_original_size" > "$profile_run/original_content_size.txt"
git rev-parse HEAD > "$profile_run/input_commit.txt"
git status --short > "$profile_run/input_worktree.txt"
function restore_profile_size {
    xcrun simctl ui "$profile_simulator" content_size "$profile_original_size"
}
trap restore_profile_size EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
profile_dd="$profile_run/DerivedData"
profile_destination="platform=iOS Simulator,id=$profile_simulator"
function profile_step {
    local name="$1"
    shift
    echo "Running $name"
    if ! "$@" > "$profile_run/$name.log" 2>&1; then
        tail -n 40 "$profile_run/$name.log" >&2
        echo "FAILED: $name; evidence retained at $profile_run" >&2
        exit 1
    fi
}
profile_step schemes xcodebuild -list -project DiaryOne.xcodeproj
profile_step unit xcodebuild test -project DiaryOne.xcodeproj -scheme DiaryOneInternal -destination "$profile_destination" -derivedDataPath "$profile_dd" -resultBundlePath "$profile_run/Unit.xcresult" -only-testing:DiaryOneTests -parallel-testing-enabled NO -quiet
xcrun simctl install "$profile_simulator" "$profile_dd/Build/Products/Debug-iphonesimulator/DiaryOneInternal.app"
xcrun simctl ui "$profile_simulator" content_size large
profile_step ui_standard xcodebuild test -project DiaryOne.xcodeproj -scheme DiaryOne -destination "$profile_destination" -derivedDataPath "$profile_dd" -resultBundlePath "$profile_run/UI-Standard.xcresult" -only-testing:DiaryOneUITests/LocalProfileUITests -only-testing:DiaryOneUITests/DiaryOneUITests -parallel-testing-enabled NO -quiet
xcrun simctl ui "$profile_simulator" content_size extra-extra-extra-large
profile_step ui_xxxl xcodebuild test -project DiaryOne.xcodeproj -scheme DiaryOne -destination "$profile_destination" -derivedDataPath "$profile_dd" -resultBundlePath "$profile_run/UI-XXXL.xcresult" -only-testing:DiaryOneUITests/LocalProfileUITests -parallel-testing-enabled NO -quiet
for profile_result in Unit UI-Standard UI-XXXL; do
    xcrun xcresulttool get test-results summary --path "$profile_run/$profile_result.xcresult" > "$profile_run/$profile_result-summary.json"
done
bash scripts/check_xcode_project_guard.sh > "$profile_run/project_guard.txt"
echo "LOCAL PROFILE SIMULATOR GATE PASSED: $profile_run"
echo "Real-device photo delivery, large accessibility sizes, memory use, signing and owner acceptance remain separate gates."
