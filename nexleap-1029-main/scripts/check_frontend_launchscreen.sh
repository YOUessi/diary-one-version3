#!/bin/bash
# Validate the compiled launch contract. Never modify an app after code signing.
set -euo pipefail
app118_bundle="${1:?Pass the absolute built app bundle path}"
app118_repo="$(cd "$(dirname "$0")/.." && pwd)"
app118_plist="$app118_bundle/Info.plist"
app118_color="$app118_repo/DiaryOneProductUI/Resources/D1ProductAssets.xcassets/NexleapLaunchBackground.colorset/Contents.json"
app118_name=$(/usr/libexec/PlistBuddy -c 'Print :UILaunchScreen:UIColorName' "$app118_plist")
if [[ "$app118_name" != NexleapLaunchBackground ]]; then
  echo 'LAUNCH_SCREEN_BLOCKED: built Info.plist does not select the approved black launch background.' >&2
  exit 1
fi
for app118_channel in red green blue; do
  app118_value=$(plutil -extract "colors.0.color.components.$app118_channel" raw -o - "$app118_color")
  [[ "$app118_value" == 0.000 ]] || { echo 'LAUNCH_SCREEN_BLOCKED: launch color is not black.' >&2; exit 1; }
done
[[ "$(plutil -extract colors.0.color.components.alpha raw -o - "$app118_color")" == 1.000 ]] || exit 1
[[ -f "$app118_bundle/Assets.car" ]] || { echo 'LAUNCH_SCREEN_BLOCKED: compiled assets are missing.' >&2; exit 1; }
echo 'LAUNCH_SCREEN_PASS: system launch background is configured as opaque black; app-managed logo cover follows.'
