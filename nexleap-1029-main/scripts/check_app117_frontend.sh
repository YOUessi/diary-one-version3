#!/bin/bash
# Repeatable simulator-only acceptance. Never installs on a physical phone.
set -euo pipefail
app117_repo="$(cd "$(dirname "$0")/.." && pwd)"
app117_simulator="${1:-5533BC47-F129-4D4B-9187-8301DF2AEC4D}"
app117_output="$(mktemp -d /private/tmp/NexleapAPP117-check.XXXXXX)"
cd "$app117_repo"
echo "Evidence directory: $app117_output"
bash scripts/check_xcode_project_guard.sh
xcrun simctl bootstatus "$app117_simulator" -b
xcodebuild test -project DiaryOne.xcodeproj -scheme DiaryOneInternal -destination "platform=iOS Simulator,id=$app117_simulator" -derivedDataPath "$app117_output/DerivedData" -resultBundlePath "$app117_output/Unit.xcresult" -only-testing:DiaryOneTests -parallel-testing-enabled NO -collect-test-diagnostics never -quiet > "$app117_output/unit.log" 2>&1
xcrun simctl install "$app117_simulator" "$app117_output/DerivedData/Build/Products/Debug-iphonesimulator/DiaryOneInternal.app"
xcodebuild test -project DiaryOne.xcodeproj -scheme DiaryOne -destination "platform=iOS Simulator,id=$app117_simulator" -derivedDataPath "$app117_output/DerivedData" -resultBundlePath "$app117_output/UI.xcresult" -only-testing:DiaryOneUITests/APP117PresentationUITests -only-testing:DiaryOneUITests/Device1023UITests -only-testing:DiaryOneUITests/APP116AccountDisplayUITests -parallel-testing-enabled NO -collect-test-diagnostics never -quiet > "$app117_output/ui.log" 2>&1
for app117_scheme in DiaryOneInternal DiaryOne; do
  xcodebuild build -project DiaryOne.xcodeproj -scheme "$app117_scheme" -configuration Release -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath "$app117_output/Release" -quiet > "$app117_output/release-$app117_scheme.log" 2>&1
  app117_binary="$app117_output/Release/Build/Products/Release-iphonesimulator/$app117_scheme.app/$app117_scheme"
  if strings "$app117_binary" | rg 'APP117_DEVICE_PREVIEW_SESSION|DevicePreviewController|APP117DevicePreviewHost'; then
    echo "FAIL: preview entry or controller leaked into $app117_scheme Release."
    exit 1
  fi
done
xcrun xcresulttool get test-results summary --path "$app117_output/Unit.xcresult" --format json > "$app117_output/unit-summary.json"
xcrun xcresulttool get test-results summary --path "$app117_output/UI.xcresult" --format json > "$app117_output/ui-summary.json"
xcrun xcresulttool export attachments --path "$app117_output/UI.xcresult" --output-path "$app117_output/screenshots"
echo "Checks complete; inspect screenshots and summaries before accepting the revision."
