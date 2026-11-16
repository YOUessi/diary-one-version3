#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
command -v xcodebuild >/dev/null
command -v python3 >/dev/null
python3 scripts/native_package_preflight.py --require-pods
if [[ ! -f Podfile.lock || ! -d DiaryOne.xcworkspace ]]; then
  echo 'Run pod install in this integration directory, then open DiaryOne.xcworkspace.' >&2
  exit 1
fi
if ! grep -Fq 'GoogleSignIn (8.0.0)' Podfile.lock; then
  echo 'Run pod install again: this integration requires GoogleSignIn 8.0.0.' >&2
  exit 1
fi
destination=${DIARY_ONE_TEST_DESTINATION:-'platform=iOS Simulator,name=iPhone 16'}
xcodebuild -workspace DiaryOne.xcworkspace -scheme DiaryOneNativeIntegrated \
  -xcconfig Configurations/NativeIntegratedDebug.xcconfig \
  -destination "$destination" -derivedDataPath /tmp/DiaryOneNativeIntegrated \
  -resultBundlePath "/tmp/DiaryOneNativeIntegrated-$(date +%Y%m%d%H%M%S).xcresult" \
  test CODE_SIGNING_ALLOWED=NO
