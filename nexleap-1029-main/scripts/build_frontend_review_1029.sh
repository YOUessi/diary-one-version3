#!/bin/bash
set -euo pipefail
nex29_team="${1:?Pass the local development team ID}"
nex29_output="${2:?Pass an absolute DerivedData output path}"
nex29_build="${3:-1029.1}"
case "$nex29_output" in /*) ;; *) echo 'Absolute DerivedData path required.' >&2; exit 2;; esac
[[ "$nex29_build" =~ ^[0-9]+([.][0-9]+){0,2}$ ]] || { echo 'Invalid build number.' >&2; exit 2; }
nex29_repo="$(cd "$(dirname "$0")/.." && pwd)"
cd "$nex29_repo"
bash scripts/check_xcode_project_guard.sh
xcodebuild -list -project DiaryOne.xcodeproj
xcodebuild build -project DiaryOne.xcodeproj -scheme DiaryOneInternal -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$nex29_output" -allowProvisioningUpdates DEVELOPMENT_TEAM="$nex29_team" CODE_SIGN_STYLE=Automatic MARKETING_VERSION=1.1 CURRENT_PROJECT_VERSION="$nex29_build" INFOPLIST_KEY_CFBundleDisplayName=Nexleap 'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) DIARY_ONE_INTERNAL NEXLEAP_FRONTEND_REVIEW'
bash scripts/check_frontend_launchscreen.sh "$nex29_output/Build/Products/Release-iphoneos/DiaryOneInternal.app"
bash scripts/check_xcode_project_guard.sh
