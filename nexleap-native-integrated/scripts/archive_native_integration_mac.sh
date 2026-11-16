#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
command -v xcodebuild >/dev/null
command -v python3 >/dev/null
build_number=${DIARY_ONE_BUILD_NUMBER:?Set DIARY_ONE_BUILD_NUMBER to an unused App Store Connect build number}
if [[ ! "$build_number" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
  echo 'DIARY_ONE_BUILD_NUMBER must have one to three numeric components.' >&2
  exit 1
fi
bundle_id=${DIARY_ONE_BUNDLE_ID:-com.nexleap.diaryone.internal}
python3 scripts/native_package_preflight.py --require-pods
if [[ ! -f Podfile.lock || ! -d DiaryOne.xcworkspace ]]; then
  echo 'Run pod install in this integration directory first.' >&2
  exit 1
fi
if ! grep -Fq 'GoogleSignIn (8.0.0)' Podfile.lock; then
  echo 'Run pod install again to resolve the current native dependencies.' >&2
  exit 1
fi
archive_path=${DIARY_ONE_ARCHIVE_PATH:-"$PWD/artifacts/DiaryOneNativeIntegrated-$(date +%Y%m%d%H%M%S).xcarchive"}
mkdir -p "$(dirname "$archive_path")"
# Uses the project's actual signing setup. This does not create an Apple App ID,
# distribution certificate, profile, export IPA, or upload to TestFlight.
xcodebuild -workspace DiaryOne.xcworkspace -scheme DiaryOneNativeIntegrated \
  -configuration Release -destination 'generic/platform=iOS' \
  -xcconfig Configurations/NativeIntegratedRelease.xcconfig \
  -archivePath "$archive_path" CURRENT_PROJECT_VERSION="$build_number" \
  PRODUCT_BUNDLE_IDENTIFIER="$bundle_id" archive "$@"
python3 scripts/native_package_preflight.py --require-pods --archive "$archive_path" \
  --bundle-id "$bundle_id" --build-number "$build_number" \
  --output "${archive_path}.content-check.json"
