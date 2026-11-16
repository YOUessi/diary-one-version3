#!/bin/sh

set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
repo_root=$(git -C "$script_dir" rev-parse --show-toplevel)
protected_rel="DiaryOne.xcodeproj/project.pbxproj"
manifest="$repo_root/ProjectGuard/accepted_project_state.sha256"
protected_file="$repo_root/$protected_rel"

if [ ! -f "$manifest" ]; then
  echo "PROJECT_GUARD_BLOCKED: missing checksum manifest: $manifest" >&2
  exit 41
fi

if [ ! -f "$protected_file" ]; then
  echo "PROJECT_GUARD_BLOCKED: missing protected Xcode project file: $protected_rel" >&2
  exit 42
fi

expected_sha=$(awk -v protected="$protected_rel" '$2 == protected { print $1 }' "$manifest")
if [ -z "$expected_sha" ]; then
  echo "PROJECT_GUARD_BLOCKED: manifest has no entry for $protected_rel" >&2
  exit 43
fi

if command -v shasum >/dev/null 2>&1; then
  actual_sha=$(shasum -a 256 "$protected_file" | awk '{ print $1 }')
elif command -v sha256sum >/dev/null 2>&1; then
  actual_sha=$(sha256sum "$protected_file" | awk '{ print $1 }')
else
  echo "PROJECT_GUARD_BLOCKED: no SHA-256 tool is available." >&2
  exit 47
fi
if [ "$actual_sha" != "$expected_sha" ]; then
  echo "PROJECT_GUARD_BLOCKED: Xcode project structure differs from the accepted authority." >&2
  echo "expected_sha256=$expected_sha" >&2
  echo "actual_sha256=$actual_sha" >&2
  git -C "$repo_root" status --short -- "$protected_rel" >&2 || true
  echo "Stop and create an owner-approved numbered checkpoint before restoring or accepting this change." >&2
  exit 44
fi

tracked_user_data=$(git -C "$repo_root" ls-files | awk '/(^|\/)xcuserdata\// { print }')
if [ -n "$tracked_user_data" ]; then
  echo "PROJECT_GUARD_BLOCKED: per-user Xcode state is tracked by Git:" >&2
  echo "$tracked_user_data" >&2
  exit 45
fi

if [ ! -f "$repo_root/DiaryOne.xcodeproj/xcshareddata/xcschemes/DiaryOneInternal.xcscheme" ]; then
  echo "PROJECT_GUARD_BLOCKED: shared DiaryOneInternal scheme is missing." >&2
  exit 46
fi

echo "PROJECT_GUARD_PASS: accepted Xcode project structure is intact."
echo "protected_file=$protected_rel"
echo "sha256=$actual_sha"
