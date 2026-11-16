#!/bin/bash
# APP114-A: one selected synthetic capture. No Backend response, live transport, retry, or full suite.
set -euo pipefail
umask 077

if [ "$#" -ne 2 ]; then
    echo "Usage: bash scripts/test_app114_be007_multipart_handoff_simulator.sh <already-booted-simulator-UUID> <Project-repo-absolute-path>" >&2
    exit 2
fi

app114_simulator="$1"
app114_script_dir="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)"
app114_repo="$(git -C "$app114_script_dir" rev-parse --show-toplevel)"
app114_project_candidate="$2"

if [ "${app114_project_candidate#/}" = "$app114_project_candidate" ] || [ -L "$app114_project_candidate" ] || [ ! -d "$app114_project_candidate" ]; then
    echo "DIARY_ONE_PROJECT_REPO must name an absolute existing non-symlink directory." >&2
    exit 3
fi
app114_project_repo="$(CDPATH= cd -- "$app114_project_candidate" && pwd -P)"
if [ "$app114_project_repo" != "$app114_project_candidate" ]; then
    echo "Project repo path must already be canonical and must not traverse symlinks." >&2
    exit 3
fi

cd "$app114_repo"
app114_status="$(git status --porcelain=v1 --untracked-files=all)"
if [ -n "$app114_status" ]; then
    echo "APP114-A requires a clean committed App worktree." >&2
    exit 4
fi
app114_commit="$(git rev-parse HEAD)"
if [ "${#app114_commit}" -ne 40 ] || [[ "$app114_commit" == *[!0-9a-f]* ]]; then
    echo "APP114-A could not bind a lowercase 40-character generator commit." >&2
    exit 5
fi

app114_input_commit="b979cb68efb8012b6ee8e8384d9ba97f88666da3"
app114_input_tree="f320c3c932dc131565af27467673a74b7c866375"
app114_input_parent="dd4a6a42b8a6beac6fcd930e6d2e2c4595867001"
app114_input_tag="app-be007-handoff-input-20260905"
app114_input_tag_object="2936b17b07c70781ca74529f9c60094e7a77596d"
if [ "$(git rev-parse "$app114_input_commit^{tree}")" != "$app114_input_tree" ] ||
   [ "$(git rev-parse "$app114_input_commit^")" != "$app114_input_parent" ] ||
   [ "$(git rev-parse "$app114_input_tag^{tag}")" != "$app114_input_tag_object" ] ||
   [ "$(git rev-parse "$app114_input_tag^{}")" != "$app114_input_commit" ]; then
    echo "APP114-A input commit or annotated tag binding drifted." >&2
    exit 6
fi
if ! git merge-base --is-ancestor "$app114_input_commit" "$app114_commit"; then
    echo "APP114-A input commit is not an ancestor of the generator." >&2
    exit 7
fi

function app114_sha256 {
    local path="$1"
    local result
    result="$(shasum -a 256 "$path")"
    echo "${result%% *}"
}

function app114_require_hash {
    local path="$1"
    local expected="$2"
    if [ ! -f "$path" ] || [ -L "$path" ] || [ "$(app114_sha256 "$path")" != "$expected" ]; then
        echo "APP114-A protected input drifted: $path" >&2
        exit 8
    fi
}

app114_require_hash "DiaryOneProductIntegration/JobServiceClient.swift" "522c6cfea356c199f8f8d5c4a63e2081ac0a2095c234c1e7e77749694858c996"
app114_require_hash "DiaryOneProductIntegration/JobServiceWire.swift" "f6bc3d524be2973cc40455c6e8c2942c40c9bedf475cea6cb57fc182e8eaa089"
app114_require_hash "DiaryOneProductIntegration/ResearchHTTPTransport.swift" "cd1d85efed58b3c4f62e7318d4df25df6f92b43b9e84ddddc3a4a9d2468df949"
app114_require_hash "DiaryOneProductIntegration/ResearchEvidencePackageBuilder.swift" "6edefc9a0d73c58f8db15c4ff617db8e813ffac8c1bace279b57afe4e7bb461a"
app114_require_hash "DiaryOneProductIntegration/X02V041ResearchAdapter.swift" "04b8b1971ff70a2b67c186397d4ea8377988e29bcd904c1aa28ff5c7f5f17f31"
app114_require_hash "DiaryOneProductIntegration/ResearchEvidenceIO.swift" "e6ca1e270702a49eeff3f87e74fe0766b0a78b2db836e648ce837922822aaab3"
app114_require_hash "DiaryOneProductIntegration/ResearchEvidenceRenderer.swift" "b43688db109517ef919f79d14d6d9d4ebafc345b87fb9af04b1da6fac1152229"
app114_require_hash "DiaryOneProductIntegration/ResearchAlgorithmRevision.swift" "d4d9fc457c8842ff1ad9f565bc4858c7cca95dfab1376c3a745751a9fcf62ad6"
app114_require_hash "DiaryOne/Data/FileRawAssetStore.swift" "255230ec8af66610e962a045b78c234da13bfa65e038bfd41f5507f6d98f0e7d"
app114_require_hash "DiaryOne/Domain/RawAsset.swift" "7bce78192e8e086c66e3487be4cfad9666a579e2842b0543026daff199efa8ec"
app114_require_hash "DiaryOne.xcodeproj/project.pbxproj" "1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e"

app114_source_directory="docs/checkpoints/evidence/APP-ENG-112/AppSyntheticMultipartHandoffV1-3539a91d-3939-45c2-a32c-f7c6c4954db1"
app114_require_hash "$app114_source_directory/request.multipart" "1c5a64f371c560651f1ca64cc02120d47a55efed25465d5c0c07ea3fdf58b47b"
app114_require_hash "$app114_source_directory/content_type.txt" "21cc315599ae73b0c1d79200fe55bfa9fe64643a73c499657f04131238e242b8"
app114_require_hash "$app114_source_directory/meta.json" "c56d3e67783d77e8dcb18b7028651821d08d60aba7889db7081b224a40597f75"
app114_require_hash "$app114_source_directory/inventory.json" "16fe4429489bd35edb71a3ce71aa17c2bdee20dae97f9e062329b97f25854401"
app114_require_hash "DiaryOneTests/ResearchFixtures/APP114_APP112_reference_request.multipart" "1c5a64f371c560651f1ca64cc02120d47a55efed25465d5c0c07ea3fdf58b47b"
app114_require_hash "DiaryOneTests/ResearchFixtures/APP114_APP112_reference_content_type.txt" "21cc315599ae73b0c1d79200fe55bfa9fe64643a73c499657f04131238e242b8"
app114_require_hash "DiaryOneTests/ResearchFixtures/BE007ServiceInfo_valid.json" "ea509a4c52479704f481a7fc23e0f48aba1ad85268624b7a1ce9fcc1daf530a5"
if ! cmp -s "$app114_source_directory/request.multipart" "DiaryOneTests/ResearchFixtures/APP114_APP112_reference_request.multipart" ||
   ! cmp -s "$app114_source_directory/content_type.txt" "DiaryOneTests/ResearchFixtures/APP114_APP112_reference_content_type.txt"; then
    echo "Bundled APP112 fixtures are not byte-identical to the committed authority." >&2
    exit 9
fi

app114_resolved="$(xcrun simctl getenv "$app114_simulator" SIMULATOR_UDID)"
if [ "$app114_resolved" != "$app114_simulator" ]; then
    echo "An exact already-booted simulator UUID is required." >&2
    exit 10
fi

app114_run="$(mktemp -d /private/tmp/DiaryOneAPP114A-Handoff.XXXXXX)"
if [ -L "$app114_run" ] || [ ! -d "$app114_run" ]; then
    echo "Failed to create an exclusive non-symlink APP114-A run root." >&2
    exit 13
fi
chmod 700 "$app114_run"
echo "$app114_commit" > "$app114_run/input_commit.txt"
echo "Evidence root: $app114_run"

app114_project_commit="241d2eb7ce7946d0445f1749c3e32c9b7981d2a9"
app114_project_tag="be-eng-007-app112-synthetic-admission-input"
app114_project_tag_object="1dbff482d93e5383a432031263724c02106f96bc"
app114_project_service_path="07_Cloud_Backend/contracts/fixtures/service_info_be007_admission_v0.2/service_info.valid.json"
app114_project_inventory_path="07_Cloud_Backend/contracts/fixtures/service_info_be007_admission_v0.2/SHA256SUMS.json"
app114_project_profile_path="07_Cloud_Backend/contracts/processing_profiles/be007_app112_synthetic_admission_v1.input.json"
if [ "$(git -C "$app114_project_repo" rev-parse "$app114_project_tag^{tag}")" != "$app114_project_tag_object" ] ||
   [ "$(git -C "$app114_project_repo" rev-parse "$app114_project_tag^{}")" != "$app114_project_commit" ]; then
    echo "BE007 Project input annotated tag binding drifted." >&2
    exit 14
fi
git -C "$app114_project_repo" show "$app114_project_commit:$app114_project_service_path" > "$app114_run/project-service-info.json"
git -C "$app114_project_repo" show "$app114_project_commit:$app114_project_inventory_path" > "$app114_run/project-service-inventory.json"
git -C "$app114_project_repo" show "$app114_project_commit:$app114_project_profile_path" > "$app114_run/project-profile.json"
app114_require_hash "$app114_run/project-service-info.json" "ea509a4c52479704f481a7fc23e0f48aba1ad85268624b7a1ce9fcc1daf530a5"
app114_require_hash "$app114_run/project-service-inventory.json" "11d6c5a5b8dff02ebd80cd34bf9c4d55564180a1be4679d661338f72bf1a6eeb"
app114_require_hash "$app114_run/project-profile.json" "5f928bbc7a0c27d4d06263e7bc5777ab7d8f10bf656544d915a4be88eab5cc48"
if [ "$(wc -c < "$app114_run/project-service-info.json" | tr -d ' ')" != "703" ] ||
   [ "$(wc -c < "$app114_run/project-service-inventory.json" | tr -d ' ')" != "684" ] ||
   [ "$(wc -c < "$app114_run/project-profile.json" | tr -d ' ')" != "8223" ] ||
   ! cmp -s "$app114_run/project-service-info.json" "DiaryOneTests/ResearchFixtures/BE007ServiceInfo_valid.json"; then
    echo "Bundled BE007 service-info is not the exact frozen Project source." >&2
    exit 15
fi

app114_result="$app114_run/APP114A-selected.xcresult"
app114_derived="$app114_run/DerivedData"
app114_destination="platform=iOS Simulator,id=$app114_simulator"

function app114_step {
    local name="$1"
    shift
    echo "Running $name"
    if ! "$@" > "$app114_run/$name.log" 2>&1; then
        tail -n 50 "$app114_run/$name.log" >&2
        echo "FAILED: $name; evidence retained without retry at $app114_run" >&2
        exit 1
    fi
}

# This is deliberately the first xcodebuild invocation.
app114_step schemes xcodebuild -list -project DiaryOne.xcodeproj
app114_xcode_version="$(xcodebuild -version)"
app114_xcresulttool_version="$(xcrun xcresulttool version)"
printf '%s\n' "$app114_xcode_version" > "$app114_run/xcode-version.txt"
printf '%s\n' "$app114_xcresulttool_version" > "$app114_run/xcresulttool-version.txt"
if [ "$app114_xcode_version" != $'Xcode 16.2\nBuild version 16C5032a' ]; then
    echo "APP114-A requires Xcode 16.2 build 16C5032a." >&2
    exit 11
fi
if [ "$app114_xcresulttool_version" != "xcresulttool version 23500, format version 3.53 (current)" ]; then
    echo "APP114-A requires xcresulttool 23500 / format 3.53." >&2
    exit 12
fi
app114_step project_guard bash scripts/check_xcode_project_guard.sh
app114_step selected_test xcodebuild test -project DiaryOne.xcodeproj -scheme DiaryOneInternal -destination "$app114_destination" -derivedDataPath "$app114_derived" -resultBundlePath "$app114_result" -only-testing:DiaryOneTests/APP114BE007MultipartExportTests/testExportExactAPP112PayloadUnderBE007Identity -parallel-testing-enabled NO -quiet
app114_step handoff python3 scripts/export_app114_be007_multipart.py --xcresult "$app114_result" --run-root "$app114_run" --generator-commit "$app114_commit" --project-repo "$app114_project_repo"

app114_after_commit="$(git rev-parse HEAD)"
app114_after_status="$(git status --porcelain=v1 --untracked-files=all)"
if [ "$app114_after_commit" != "$app114_commit" ] || [ -n "$app114_after_status" ]; then
    echo "App repository changed during APP114-A capture; candidate remains retained but is not accepted." >&2
    exit 16
fi
app114_step project_guard_after bash scripts/check_xcode_project_guard.sh
cat "$app114_run/handoff.log"

echo "APP114-A SELECTED HANDOFF CAPTURE PASSED: $app114_run/handoff"
echo "Canonical source: exactly one selected-test xcresult; canonical_handoff_count=1."
echo "Full-suite capture artifact selected: false. No full suite or automatic retry ran here."
echo "If a later full gate fails, rerun only that gate. If implementation changes, retain this candidate and create a new commit/run root."
echo "Raw xcresult, attachment export, logs, and any failure evidence remain at: $app114_run"
echo "BACKEND 202 NOT PROVEN; APP114 remains incomplete."
