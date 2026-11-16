#!/bin/bash
# APP072: exact, already-booted simulator only; no physical device or cloud path.
set -euo pipefail
if [ "$#" -ne 1 ]; then
    echo "Usage: bash scripts/test_basic_search_simulator.sh <already-booted-simulator-UUID>" >&2
    exit 2
fi
search_simulator="$1"
search_script_dir="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
search_repo="$(git -C "$search_script_dir" rev-parse --show-toplevel)"
cd "$search_repo"
bash scripts/check_xcode_project_guard.sh
if [ "$(xcrun simctl getenv "$search_simulator" SIMULATOR_UDID)" != "$search_simulator" ]; then
    echo "Expected exact already-booted simulator UUID." >&2
    exit 3
fi
search_run="$(mktemp -d /private/tmp/DiaryOneBasicSearch-Gate.XXXXXX)"
search_original_size="$(xcrun simctl ui "$search_simulator" content_size)"
function search_restore_size { xcrun simctl ui "$search_simulator" content_size "$search_original_size"; }
trap search_restore_size EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
echo "Evidence directory: $search_run"
function search_step {
    local step="$1"
    shift
    if ! "$@" > "$search_run/$step.log" 2>&1; then
        echo "FAILED: $step. Retained evidence: $search_run/$step.log" >&2
        tail -n 25 "$search_run/$step.log" >&2
        exit 1
    fi
}
search_step schemes xcodebuild -list -project DiaryOne.xcodeproj
git rev-parse HEAD > "$search_run/input_commit.txt"
git status --short > "$search_run/input_worktree.txt"
search_destination="platform=iOS Simulator,id=$search_simulator"
search_dd="$search_run/DerivedData"
search_step unit xcodebuild test -project DiaryOne.xcodeproj -scheme DiaryOneInternal -destination "$search_destination" -derivedDataPath "$search_dd" -resultBundlePath "$search_run/Unit.xcresult" -only-testing:DiaryOneTests -parallel-testing-enabled NO -quiet
search_step internal_build xcodebuild build -project DiaryOne.xcodeproj -scheme DiaryOneInternal -destination "$search_destination" -derivedDataPath "$search_dd" -quiet
xcrun simctl install "$search_simulator" "$search_dd/Build/Products/Debug-iphonesimulator/DiaryOneInternal.app"
# UI test target belongs to DiaryOne. Build2B/MemorySearch tests explicitly launch
# the installed Internal test bundle; do not edit project/scheme to redirect them.
xcrun simctl ui "$search_simulator" content_size large
search_step ui xcodebuild test -project DiaryOne.xcodeproj -scheme DiaryOne -destination "$search_destination" -derivedDataPath "$search_dd" -resultBundlePath "$search_run/UI.xcresult" -only-testing:DiaryOneUITests -parallel-testing-enabled NO -quiet
for search_result in Unit UI; do
    xcrun xcresulttool get test-results summary --path "$search_run/$search_result.xcresult" > "$search_run/$search_result-summary.json"
done
xcrun xcresulttool export attachments --test-id MemorySearchUITests --path "$search_run/UI.xcresult" --output-path "$search_run/search-screenshots"
bash scripts/check_xcode_project_guard.sh > "$search_run/project_guard.txt"
echo "BASIC SEARCH SIMULATOR GATE PASSED: $search_run"
echo "Physical installation/owner acceptance, long-library performance and production remain separate gates."
