#!/bin/bash
# Reproducible local-only gate. Never selects, reads, backs up or installs a phone.
set -euo pipefail

if [ "$#" -ne 1 ]; then
    echo "Usage: bash scripts/test_build2b_simulator.sh <already-booted-simulator-UUID>" >&2
    exit 2
fi
build2b_simulator="$1"
build2b_script_dir="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
build2b_repo="$(git -C "$build2b_script_dir" rev-parse --show-toplevel)"
cd "$build2b_repo"
bash scripts/check_xcode_project_guard.sh
# simctl only resolves simulators. Requiring an already booted explicit UUID
# avoids changing someone else's device selection or simulator power state.
build2b_resolved="$(xcrun simctl getenv "$build2b_simulator" SIMULATOR_UDID)"
if [ "$build2b_resolved" != "$build2b_simulator" ]; then
    echo "Expected the exact UUID of an already booted simulator." >&2
    exit 3
fi
build2b_original_size="$(xcrun simctl ui "$build2b_simulator" content_size)"
build2b_run="$(mktemp -d /private/tmp/DiaryOneBuild2B-Gate.XXXXXX)"
echo "Evidence directory: $build2b_run"
printf '%s\n' "$build2b_original_size" > "$build2b_run/original_content_size.txt"
git rev-parse HEAD > "$build2b_run/input_commit.txt"
git status --short > "$build2b_run/input_worktree.txt"
function restore_size {
    xcrun simctl ui "$build2b_simulator" content_size "$build2b_original_size" || {
        echo "RESTORE REQUIRED: simulator content_size $build2b_original_size" >&2
        return 1
    }
}
trap restore_size EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
build2b_dd="$build2b_run/DerivedData"
build2b_destination="platform=iOS Simulator,id=$build2b_simulator"
function run_step {
    local name="$1"
    shift
    echo "Running $name"
    if ! "$@" > "$build2b_run/$name.log" 2>&1; then
        echo "FAILED: $name. Evidence retained at $build2b_run/$name.log" >&2
        tail -n 35 "$build2b_run/$name.log" >&2
        exit 1
    fi
}
run_step unit xcodebuild test -project DiaryOne.xcodeproj -scheme DiaryOneInternal \
    -destination "$build2b_destination" -derivedDataPath "$build2b_dd" \
    -resultBundlePath "$build2b_run/Unit.xcresult" \
    -only-testing:DiaryOneTests -parallel-testing-enabled NO -quiet
run_step internal_build xcodebuild build -project DiaryOne.xcodeproj -scheme DiaryOneInternal \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath "$build2b_dd" -quiet
xcrun simctl install "$build2b_simulator" "$build2b_dd/Build/Products/Debug-iphonesimulator/DiaryOneInternal.app"

xcrun simctl ui "$build2b_simulator" content_size extra-extra-extra-large
run_step ui_xxxl xcodebuild test -project DiaryOne.xcodeproj -scheme DiaryOne \
    -destination "$build2b_destination" -derivedDataPath "$build2b_dd" \
    -resultBundlePath "$build2b_run/UI-XXXL.xcresult" \
    -only-testing:DiaryOneUITests/Build2BUITests -parallel-testing-enabled NO -quiet
xcrun simctl ui "$build2b_simulator" content_size large
run_step ui_standard_and_regression xcodebuild test -project DiaryOne.xcodeproj -scheme DiaryOne \
    -destination "$build2b_destination" -derivedDataPath "$build2b_dd" \
    -resultBundlePath "$build2b_run/UI-Standard.xcresult" \
    -only-testing:DiaryOneUITests -parallel-testing-enabled NO -quiet
for result in Unit UI-XXXL UI-Standard; do
    xcrun xcresulttool get test-results summary --path "$build2b_run/$result.xcresult" \
        > "$build2b_run/$result-summary.json"
done
bash scripts/check_xcode_project_guard.sh > "$build2b_run/project_guard.txt"
echo "SIMULATOR GATE PASSED: $build2b_run"
echo "Physical audio/routes/interruptions, performance and owner acceptance remain separate gates."
