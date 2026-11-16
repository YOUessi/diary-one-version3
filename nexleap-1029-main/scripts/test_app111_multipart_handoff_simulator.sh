#!/bin/bash
# APP111: one synthetic, in-process POST capture. No live transport, retry, phone, or full suite.
set -euo pipefail
umask 077

if [ "$#" -ne 1 ]; then
    echo "Usage: bash scripts/test_app111_multipart_handoff_simulator.sh <already-booted-simulator-UUID>" >&2
    exit 2
fi

app111_simulator="$1"
app111_script_dir="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
app111_repo="$(git -C "$app111_script_dir" rev-parse --show-toplevel)"
cd "$app111_repo"

app111_status="$(git status --porcelain=v1 --untracked-files=all)"
if [ -n "$app111_status" ]; then
    echo "APP111 requires a clean committed worktree." >&2
    exit 3
fi
app111_commit="$(git rev-parse HEAD)"
if [ "${#app111_commit}" -ne 40 ] || [[ "$app111_commit" == *[!0-9a-f]* ]]; then
    echo "APP111 could not bind a lowercase 40-character generator commit." >&2
    exit 4
fi

app111_resolved="$(xcrun simctl getenv "$app111_simulator" SIMULATOR_UDID)"
if [ "$app111_resolved" != "$app111_simulator" ]; then
    echo "An exact already-booted simulator UUID is required." >&2
    exit 5
fi

app111_xcode_version="$(xcodebuild -version)"
app111_xcresulttool_version="$(xcrun xcresulttool version)"
if [ "$app111_xcode_version" != $'Xcode 16.2\nBuild version 16C5032a' ]; then
    echo "APP111 requires Xcode 16.2 build 16C5032a." >&2
    exit 6
fi
if [ "$app111_xcresulttool_version" != "xcresulttool version 23500, format version 3.53 (current)" ]; then
    echo "APP111 requires xcresulttool 23500 / format 3.53." >&2
    exit 7
fi

app111_run="$(mktemp -d /private/tmp/DiaryOneAPP111-Handoff.XXXXXX)"
if [ -L "$app111_run" ] || [ ! -d "$app111_run" ]; then
    echo "Failed to create an exclusive non-symlink run root." >&2
    exit 8
fi
chmod 700 "$app111_run"
echo "$app111_commit" > "$app111_run/input_commit.txt"
printf '%s\n' "$app111_xcode_version" > "$app111_run/xcode-version.txt"
printf '%s\n' "$app111_xcresulttool_version" > "$app111_run/xcresulttool-version.txt"
echo "Evidence root: $app111_run"

app111_result="$app111_run/APP111.xcresult"
app111_derived="$app111_run/DerivedData"
app111_destination="platform=iOS Simulator,id=$app111_simulator"

function app111_step {
    local name="$1"
    shift
    echo "Running $name"
    if ! "$@" > "$app111_run/$name.log" 2>&1; then
        tail -n 50 "$app111_run/$name.log" >&2
        echo "FAILED: $name; evidence retained at $app111_run" >&2
        exit 1
    fi
}

app111_step project_guard bash scripts/check_xcode_project_guard.sh
app111_step schemes xcodebuild -list -project DiaryOne.xcodeproj
app111_step selected_test xcodebuild test -project DiaryOne.xcodeproj -scheme DiaryOneInternal -destination "$app111_destination" -derivedDataPath "$app111_derived" -resultBundlePath "$app111_result" -only-testing:DiaryOneTests/APP111MultipartExportTests/testExportActualR2JobMultipart -parallel-testing-enabled NO -quiet
app111_step handoff python3 scripts/export_app111_multipart.py --xcresult "$app111_result" --run-root "$app111_run" --generator-commit "$app111_commit"
app111_after_commit="$(git rev-parse HEAD)"
app111_after_status="$(git status --porcelain=v1 --untracked-files=all)"
if [ "$app111_after_commit" != "$app111_commit" ] || [ -n "$app111_after_status" ]; then
    echo "Repository changed during APP111 export; handoff is not accepted." >&2
    exit 9
fi
app111_step project_guard_after bash scripts/check_xcode_project_guard.sh
cat "$app111_run/handoff.log"

echo "APP111 SYNTHETIC MULTIPART HANDOFF PASSED: $app111_run/handoff"
echo "Raw xcresult, attachment export, logs, and summary remain at: $app111_run"
echo "App serialization/capture and the four-file handoff passed. Backend WIRE_PARSER_PASS and the expected profile 422 remain pending."
