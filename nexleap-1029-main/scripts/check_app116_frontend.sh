#!/bin/bash
# Simulator-only acceptance recipe; no phone installation, network or Git push.
# The consumer scheme does not rebuild/install the Internal app that UI tests
# launch by bundle ID. Always prepare that app explicitly before UI testing.
set -euo pipefail
app116_repo="$(cd "$(dirname "$0")/.." && pwd)"
app116_simulator="${1:-5533BC47-F129-4D4B-9187-8301DF2AEC4D}"
app116_output="$(mktemp -d /private/tmp/NexleapAPP116-check.XXXXXX)"
cd "$app116_repo"
echo "Evidence directory: $app116_output"
bash scripts/check_xcode_project_guard.sh
xcrun simctl bootstatus "$app116_simulator" -b
xcodebuild test -project DiaryOne.xcodeproj -scheme DiaryOneInternal \
  -destination "platform=iOS Simulator,id=$app116_simulator" \
  -derivedDataPath "$app116_output/DerivedData" \
  -resultBundlePath "$app116_output/Unit.xcresult" \
  -only-testing:DiaryOneTests -parallel-testing-enabled NO \
  -collect-test-diagnostics never -quiet > "$app116_output/unit.log" 2>&1
xcrun simctl install "$app116_simulator" \
  "$app116_output/DerivedData/Build/Products/Debug-iphonesimulator/DiaryOneInternal.app"
xcodebuild test -project DiaryOne.xcodeproj -scheme DiaryOne \
  -destination "platform=iOS Simulator,id=$app116_simulator" \
  -derivedDataPath "$app116_output/DerivedData" \
  -resultBundlePath "$app116_output/UI.xcresult" \
  -only-testing:DiaryOneUITests/APP116ImportUITests \
  -only-testing:DiaryOneUITests/APP116AccountDisplayUITests \
  -only-testing:DiaryOneUITests/Device1023UITests \
  -only-testing:DiaryOneUITests/DiaryOneUITests \
  -parallel-testing-enabled NO -collect-test-diagnostics never -quiet \
  > "$app116_output/ui.log" 2>&1
xcrun xcresulttool get test-results summary --path "$app116_output/Unit.xcresult" --format json \
  > "$app116_output/unit-summary.json"
xcrun xcresulttool get test-results summary --path "$app116_output/UI.xcresult" --format json \
  > "$app116_output/ui-summary.json"
echo "Simulator checks completed. Inspect summaries and screenshots before release."
