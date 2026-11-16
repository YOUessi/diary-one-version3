#!/bin/bash
# APP099: offline job-recovery regression and consumer Release compile. No device/cloud calls.
set -euo pipefail
if [ "$#" -ne 1 ]; then
    echo "Usage: bash scripts/test_job_recovery_simulator.sh <already-booted-simulator-UUID>" >&2
    exit 2
fi
recovery_simulator="$1"
recovery_script_dir="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
recovery_repo="$(git -C "$recovery_script_dir" rev-parse --show-toplevel)"
cd "$recovery_repo"
bash scripts/check_xcode_project_guard.sh
recovery_resolved="$(xcrun simctl getenv "$recovery_simulator" SIMULATOR_UDID)"
if [ "$recovery_resolved" != "$recovery_simulator" ]; then
    echo "An exact already-booted simulator UUID is required." >&2
    exit 3
fi
recovery_run="$(mktemp -d /private/tmp/DiaryOneJobRecovery-Gate.XXXXXX)"
echo "Evidence directory: $recovery_run"
git rev-parse HEAD > "$recovery_run/input_commit.txt"
git status --short > "$recovery_run/input_worktree.txt"
recovery_destination="platform=iOS Simulator,id=$recovery_simulator"
recovery_dd="$recovery_run/DerivedData"
function recovery_step {
    local name="$1"
    shift
    echo "Running $name"
    if ! "$@" > "$recovery_run/$name.log" 2>&1; then
        tail -n 45 "$recovery_run/$name.log" >&2
        echo "FAILED: $name; evidence retained at $recovery_run" >&2
        exit 1
    fi
}
recovery_step be004_provenance python3 scripts/check_be004_fixture_provenance.py
recovery_step be005_provenance python3 scripts/check_be005_fixture_provenance.py
recovery_step cloud005_contract python3 scripts/check_cloud005_contract.py
recovery_step schemes xcodebuild -list -project DiaryOne.xcodeproj
recovery_step unit xcodebuild test -project DiaryOne.xcodeproj -scheme DiaryOneInternal -destination "$recovery_destination" -derivedDataPath "$recovery_dd" -resultBundlePath "$recovery_run/Unit.xcresult" -only-testing:DiaryOneTests -parallel-testing-enabled NO -quiet
recovery_step release xcodebuild build -project DiaryOne.xcodeproj -scheme DiaryOne -configuration Release -destination "$recovery_destination" -derivedDataPath "$recovery_dd" -quiet
xcrun xcresulttool get test-results summary --path "$recovery_run/Unit.xcresult" > "$recovery_run/Unit-summary.json"
bash scripts/check_xcode_project_guard.sh > "$recovery_run/project_guard.txt"
echo "OFFLINE JOB RECOVERY GATE PASSED: $recovery_run"
echo "Not UI integration, device/power-loss validation, live service acceptance, or algorithm-quality certification."
