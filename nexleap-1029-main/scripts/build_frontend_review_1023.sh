#!/bin/bash
set -euo pipefail
app1023_team="${1:?Pass the local development team ID}"
app1023_output="${2:?Pass an absolute DerivedData output path}"
app1023_build="${3:-1023.41}"
case "$app1023_output" in /*) ;; *) echo 'Absolute DerivedData path required.' >&2; exit 2;; esac
[[ "$app1023_build" =~ ^[0-9]+([.][0-9]+){0,2}$ ]] || { echo 'Invalid build number.' >&2; exit 2; }
app1023_repo="$(cd "$(dirname "$0")/.." && pwd)"
cd "$app1023_repo"
bash scripts/check_xcode_project_guard.sh
xcodebuild -list -project DiaryOne.xcodeproj
xcodebuild build -project DiaryOne.xcodeproj -scheme DiaryOneInternal -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$app1023_output" -allowProvisioningUpdates DEVELOPMENT_TEAM="$app1023_team" CODE_SIGN_STYLE=Automatic MARKETING_VERSION=1.1 CURRENT_PROJECT_VERSION="$app1023_build" INFOPLIST_KEY_CFBundleDisplayName=Nexleap 'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) DIARY_ONE_INTERNAL NEXLEAP_FRONTEND_REVIEW'
bash scripts/check_frontend_launchscreen.sh "$app1023_output/Build/Products/Release-iphoneos/DiaryOneInternal.app"
bash scripts/check_xcode_project_guard.sh
