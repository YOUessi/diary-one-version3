#!/usr/bin/env python3
"""Export one selected APP114-A xcresult into an immutable BE007 handoff."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import uuid


ATTACHMENT_NAMES = {"request.multipart", "content_type.txt", "producer_meta.json"}
FINAL_NAMES = {"request.multipart", "content_type.txt", "meta.json", "inventory.json"}
TEST_CASE_NAME = "testExportExactAPP112PayloadUnderBE007Identity()"
TEST_CASE_FRAGMENT = (
    "APP114BE007MultipartExportTests/testExportExactAPP112PayloadUnderBE007Identity"
)
GENERATION_PATH = (
    "STRICT_PARSE_APP112_BYTES_TO_ISOLATED_PACKAGE -> ResearchEvidencePackage.reopen -> "
    "checkedPayload -> JobServiceContext.make -> JobServiceClient.preflight -> "
    "JobServiceClient.submit -> INJECTED_CAPTURE_SENTINEL"
)
PHASE_CLAIM = (
    "APP114-A_HANDOFF_CAPTURE_PASS_BACKEND_202_NOT_PROVEN_APP114_INCOMPLETE"
)

INPUT_COMMIT = "b979cb68efb8012b6ee8e8384d9ba97f88666da3"
INPUT_TREE = "f320c3c932dc131565af27467673a74b7c866375"
INPUT_PARENT = "dd4a6a42b8a6beac6fcd930e6d2e2c4595867001"
INPUT_TAG = "app-be007-handoff-input-20260905"
INPUT_TAG_OBJECT = "2936b17b07c70781ca74529f9c60094e7a77596d"

PROJECT_OUTER_COMMIT = "caf3279a1884141b11447534d6abffcd149eb18b"
PROJECT_OUTER_TREE = "e5b2bb5e01e5ac9235cdd99ff9158ea438b148e3"
PROJECT_OUTER_TAG = "app-eng-113-v02-injected-state-machine-published"
PROJECT_OUTER_TAG_OBJECT = "a7a3d83513891d00f1f2967ec3b4359967228b06"

BE007_PROJECT_COMMIT = "241d2eb7ce7946d0445f1749c3e32c9b7981d2a9"
BE007_PROJECT_TREE = "cda5b54a6b67fa8f488b529d5f040351ce29dcf8"
BE007_PROJECT_TAG = "be-eng-007-app112-synthetic-admission-input"
BE007_PROJECT_TAG_OBJECT = "1dbff482d93e5383a432031263724c02106f96bc"
BE007_SERVICE_PATH = (
    "07_Cloud_Backend/contracts/fixtures/"
    "service_info_be007_admission_v0.2/service_info.valid.json"
)
BE007_SERVICE_BLOB = "51717b660a2017e6ab86060095a86f09c6d31f23"
BE007_SERVICE_BYTES = 703
BE007_SERVICE_SHA256 = (
    "ea509a4c52479704f481a7fc23e0f48aba1ad85268624b7a1ce9fcc1daf530a5"
)
BE007_SERVICE_INVENTORY_PATH = (
    "07_Cloud_Backend/contracts/fixtures/"
    "service_info_be007_admission_v0.2/SHA256SUMS.json"
)
BE007_SERVICE_INVENTORY_BLOB = "619e6fbf46042a16bca25cb08c091805e84af59b"
BE007_SERVICE_INVENTORY_BYTES = 684
BE007_SERVICE_INVENTORY_SHA256 = (
    "11d6c5a5b8dff02ebd80cd34bf9c4d55564180a1be4679d661338f72bf1a6eeb"
)
BE007_PROFILE_PATH = (
    "07_Cloud_Backend/contracts/processing_profiles/"
    "be007_app112_synthetic_admission_v1.input.json"
)
BE007_PROFILE_BLOB = "27be1f62383bd2a2a0871cd8e1f7105414f32f90"
BE007_PROFILE_BYTES = 8_223
BE007_PROFILE_SHA256 = (
    "5f928bbc7a0c27d4d06263e7bc5777ab7d8f10bf656544d915a4be88eab5cc48"
)

APP112_GENERATOR_COMMIT = "811658a70e0aa54ccd3b25807e91b8dbd56bb9ee"
APP112_ACCEPTANCE_COMMIT = "292804ae5142aed69001036168790c16dc24bba9"
APP112_TAG = "app-v02-multipart-parser-gate-20260905"
APP112_TAG_OBJECT = "373064c99a2c78ab974c1a4aae212d7769cce021"
APP112_DIRECTORY = (
    "docs/checkpoints/evidence/APP-ENG-112/"
    "AppSyntheticMultipartHandoffV1-3539a91d-3939-45c2-a32c-f7c6c4954db1"
)
APP112_FILES = {
    "request.multipart": {
        "bytes": 31_456,
        "sha256": "1c5a64f371c560651f1ca64cc02120d47a55efed25465d5c0c07ea3fdf58b47b",
        "blob": "ad21fe40d62dca830514dcffd7b9b58f768929e9",
    },
    "content_type.txt": {
        "bytes": 79,
        "sha256": "21cc315599ae73b0c1d79200fe55bfa9fe64643a73c499657f04131238e242b8",
        "blob": "9920244919cfd005fc0b11451887fbb59a53df94",
    },
    "meta.json": {
        "bytes": 2_886,
        "sha256": "c56d3e67783d77e8dcb18b7028651821d08d60aba7889db7081b224a40597f75",
        "blob": "4b80a80786f279cf64969c120f15373b2c004eb5",
    },
    "inventory.json": {
        "bytes": 574,
        "sha256": "16fe4429489bd35edb71a3ce71aa17c2bdee20dae97f9e062329b97f25854401",
        "blob": "578f8cb162aa395b45037acfd8a7ceca6dc78f07",
    },
}
APP112_REFERENCE_FIXTURES = {
    "request.multipart": "DiaryOneTests/ResearchFixtures/APP114_APP112_reference_request.multipart",
    "content_type.txt": "DiaryOneTests/ResearchFixtures/APP114_APP112_reference_content_type.txt",
}
BE007_SERVICE_FIXTURE = "DiaryOneTests/ResearchFixtures/BE007ServiceInfo_valid.json"

OLD_CONTEXT = {
    "bytes": 920,
    "sha256": "b6c2fcf91762b6f205c08adf8d5de0110598cdd812e94609e1085ce9b07f4283",
}
OLD_ATTEMPT_ID = "3539a91d-3939-45c2-a32c-f7c6c4954db1"
OLD_BOUNDARY = "DiaryOneJobs-5245C0E3-D926-4EF5-A143-01648CE3D01D"
MANIFEST_SESSION_ID = "cc6c5fdf-026b-4af6-8280-3cb320924e7f"
PACKAGE_DIRECTORY_COMPONENT = "CC6C5FDF-026B-4AF6-8280-3CB320924E7F"

PAYLOAD = [
    {
        "relative_path": "bundle.json",
        "bytes": 2_550,
        "sha256": "71afec05970241de7b88cbd80fc8b2d530a4c8258ec8766bc05a71bcf6a555ef",
        "frame_id": None,
    },
    {
        "relative_path": (
            "evidence/asset_b885819d-646f-4639-95b7-7189cc6e4a48/frame_00.jpg"
        ),
        "bytes": 13_581,
        "sha256": "40f1f7187f96a1a16c6bb4c274023d26e5974b59d546f83523e41cecce40adbe",
        "frame_id": "frame_b885819d-646f-4639-95b7-7189cc6e4a48_00",
    },
    {
        "relative_path": (
            "evidence/asset_f704711b-aef8-43bc-bbc9-57a738468bb0/frame_00.jpg"
        ),
        "bytes": 13_581,
        "sha256": "578821aaac4778a3fc56c1ce8ce0faf81ca8fb9f9debea87d7ce421f2faabfcd",
        "frame_id": "frame_f704711b-aef8-43bc-bbc9-57a738468bb0_00",
    },
]
ORIGINALS = [
    {
        "asset_id": "b885819d-646f-4639-95b7-7189cc6e4a48",
        "bytes": 861,
        "sha256": "8a000e0c7b257f26891f83f56b90503a93e7666ca686ba5b61b8257d7acc2f5a",
        "selection_order": 0,
    },
    {
        "asset_id": "f704711b-aef8-43bc-bbc9-57a738468bb0",
        "bytes": 861,
        "sha256": "0474e5db31f548843ae6f50951374fdbbf933976579e176f7007db4635481423",
        "selection_order": 1,
    },
]

EXPECTED_CONTRACT = {
    "contract_id": "diary_one_jobs_draft_v0.2",
    "algorithm_revision": "r2",
    "bundle_version": "DIARY_ONE_APP_LIBRARY_BUNDLE_V04",
    "processing_profile_id": "be007_app112_synthetic_admission_v1",
    "be007_input_profile_sha256": BE007_PROFILE_SHA256,
    "algorithm_source_sha256": "f27855e67c4aca3b010c012a66ea0bf1ec2b4c6018d1b8800c6d26245b9bc138",
    "input_schema_sha256": "217eae77733df52bf50505525a70a9e0cf754f69c59d68055afb471a81d99726",
    "result_schema_sha256": "10f8c36cc0548873cc7a1c88cd8216da167fbb6f05ac9bd83768f61729679b13",
    "profile_max_result_bytes": 1_048_576,
    "principal_id": "be007-app112-synthetic-principal-001",
    "service_scope_id": "be007-app112-admission-scope-001",
    "deployment_id": "be007-app112-offline-admission-001",
    "service_info_bytes": BE007_SERVICE_BYTES,
    "service_info_sha256": BE007_SERVICE_SHA256,
}
EXPECTED_LIMITS = {
    "max_request_bytes": 327_680,
    "max_request_context_bytes": 8_192,
    "max_manifest_bytes": 2_550,
    "max_input_bytes": 29_712,
    "max_result_bytes": 1_048_576,
    "max_assets": 2,
    "max_frames": 2,
    "max_queued_jobs": 1,
    "max_active_attempts": 1,
}

PINNED_APP_FILES = {
    "DiaryOneProductIntegration/JobServiceClient.swift":
        "522c6cfea356c199f8f8d5c4a63e2081ac0a2095c234c1e7e77749694858c996",
    "DiaryOneProductIntegration/JobServiceWire.swift":
        "f6bc3d524be2973cc40455c6e8c2942c40c9bedf475cea6cb57fc182e8eaa089",
    "DiaryOneProductIntegration/ResearchHTTPTransport.swift":
        "cd1d85efed58b3c4f62e7318d4df25df6f92b43b9e84ddddc3a4a9d2468df949",
    "DiaryOneProductIntegration/ResearchEvidencePackageBuilder.swift":
        "6edefc9a0d73c58f8db15c4ff617db8e813ffac8c1bace279b57afe4e7bb461a",
    "DiaryOneProductIntegration/X02V041ResearchAdapter.swift":
        "04b8b1971ff70a2b67c186397d4ea8377988e29bcd904c1aa28ff5c7f5f17f31",
    "DiaryOneProductIntegration/ResearchEvidenceIO.swift":
        "e6ca1e270702a49eeff3f87e74fe0766b0a78b2db836e648ce837922822aaab3",
    "DiaryOneProductIntegration/ResearchEvidenceRenderer.swift":
        "b43688db109517ef919f79d14d6d9d4ebafc345b87fb9af04b1da6fac1152229",
    "DiaryOneProductIntegration/ResearchAlgorithmRevision.swift":
        "d4d9fc457c8842ff1ad9f565bc4858c7cca95dfab1376c3a745751a9fcf62ad6",
    "DiaryOne/Data/FileRawAssetStore.swift":
        "255230ec8af66610e962a045b78c234da13bfa65e038bfd41f5507f6d98f0e7d",
    "DiaryOne/Domain/RawAsset.swift":
        "7bce78192e8e086c66e3487be4cfad9666a579e2842b0543026daff199efa8ec",
    "DiaryOne.xcodeproj/project.pbxproj":
        "1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e",
}

EXPECTED_GENERATOR_DELTA = {
    "DiaryOneTests/APP114BE007MultipartExportTests.swift":
        ("A", "000000", "100644"),
    "DiaryOneTests/ResearchFixtures/.gitattributes":
        ("M", "100644", "100644"),
    "DiaryOneTests/ResearchFixtures/APP114_APP112_reference_content_type.txt":
        ("A", "000000", "100644"),
    "DiaryOneTests/ResearchFixtures/APP114_APP112_reference_request.multipart":
        ("A", "000000", "100644"),
    "DiaryOneTests/ResearchFixtures/BE007ServiceInfo_valid.json":
        ("A", "000000", "100644"),
    "docs/checkpoints/.gitattributes":
        ("M", "100644", "100644"),
    "scripts/export_app114_be007_multipart.py":
        ("A", "000000", "100755"),
    "scripts/test_app114_be007_multipart_handoff_simulator.sh":
        ("A", "000000", "100755"),
}
EXPECTED_RESEARCH_FIXTURE_ATTRIBUTES = b"""\
# Sealed fixtures include exact hashes, raw numeric tokens and significant EOF bytes.
*.json -text
*.multipart -text
*_content_type.txt -text
# These sealed originals intentionally end in a blank line. The SHA gate, not
# a whitespace cleanup, is authoritative; other code whitespace checks remain.
V02ServiceInfo_*.json whitespace=-blank-at-eof
BE005_profile.json whitespace=-blank-at-eof
"""
EXPECTED_CHECKPOINT_ATTRIBUTES = b"""\
# Machine acceptance evidence retains the original serialized bytes.
*.json -text
*.multipart -text
content_type.txt -text
"""

SHA_RE = re.compile(r"^[0-9a-f]{64}$")
COMMIT_RE = re.compile(r"^[0-9a-f]{40}$")
BOUNDARY_RE = re.compile(
    r"^DiaryOneJobs-[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-"
    r"[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$"
)


class ExportError(RuntimeError):
    pass


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ExportError(message)


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def strict_json(data: bytes, label: str) -> object:
    def reject_duplicates(pairs: list[tuple[str, object]]) -> dict:
        result: dict[str, object] = {}
        for key, value in pairs:
            if key in result:
                raise ExportError(f"{label} contains duplicate key {key!r}")
            result[key] = value
        return result

    try:
        return json.loads(
            data.decode("utf-8"),
            object_pairs_hook=reject_duplicates,
            parse_constant=lambda value: (_ for _ in ()).throw(
                ExportError(f"{label} contains non-finite constant {value!r}")),
        )
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        raise ExportError(f"{label} is not strict UTF-8 JSON") from error


def exact_keys(value: object, expected: set[str], label: str) -> dict:
    require(isinstance(value, dict), f"{label} must be an object")
    require(set(value) == expected, f"{label} has missing or extra fields")
    return value


def exact_int(value: object, label: str, minimum: int = 0) -> int:
    require(type(value) is int and value >= minimum, f"{label} must be an integer >= {minimum}")
    return value


def exact_bool(value: object, expected: bool, label: str) -> None:
    require(type(value) is bool and value is expected, f"{label} must be {expected}")


def exact_string(value: object, label: str) -> str:
    require(isinstance(value, str) and value != "", f"{label} must be a nonempty string")
    return value


def canonical_existing_dir(path: Path, label: str) -> Path:
    require(path.is_absolute(), f"{label} must be absolute")
    try:
        info = os.lstat(path)
    except FileNotFoundError as error:
        raise ExportError(f"{label} does not exist") from error
    require(stat.S_ISDIR(info.st_mode) and not stat.S_ISLNK(info.st_mode),
            f"{label} must be a non-symlink directory")
    normalized = Path(os.path.abspath(path))
    resolved = Path(os.path.realpath(path))
    require(normalized == resolved, f"{label} path must not traverse symlinks")
    return resolved


def regular_file(path: Path, label: str) -> None:
    try:
        info = os.lstat(path)
    except FileNotFoundError as error:
        raise ExportError(f"missing {label}") from error
    require(stat.S_ISREG(info.st_mode) and not stat.S_ISLNK(info.st_mode),
            f"{label} must be a regular non-symlink file")
    require(info.st_nlink == 1, f"{label} must have exactly one hard link")


def bounded_read(path: Path, limit: int, label: str) -> bytes:
    flags = os.O_RDONLY
    if hasattr(os, "O_NOFOLLOW"):
        flags |= os.O_NOFOLLOW
    try:
        descriptor = os.open(path, flags)
    except OSError as error:
        raise ExportError(f"cannot securely open {label}") from error
    try:
        info = os.fstat(descriptor)
        require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1,
                f"{label} is not a single-link regular file")
        require(0 <= info.st_size <= limit, f"{label} exceeds its byte limit")
        chunks: list[bytes] = []
        remaining = limit + 1
        while remaining > 0:
            chunk = os.read(descriptor, min(remaining, 64 * 1_024))
            if not chunk:
                break
            chunks.append(chunk)
            remaining -= len(chunk)
        data = b"".join(chunks)
        require(len(data) == info.st_size and len(data) <= limit,
                f"{label} changed or exceeded its byte limit while reading")
        return data
    finally:
        os.close(descriptor)


def subprocess_bytes(arguments: list[str], limit: int, label: str) -> bytes:
    completed = subprocess.run(arguments, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    require(len(completed.stdout) <= limit, f"{label} output exceeds its byte limit")
    return completed.stdout


def repo_output(repo: Path, arguments: list[str]) -> str:
    return subprocess_bytes(["git", "-C", str(repo), *arguments], 1 * 1_024 * 1_024,
                            "git output").decode("utf-8", errors="strict").strip()


def git_blob(repo: Path, commit: str, relative_path: str, limit: int, label: str) -> bytes:
    return subprocess_bytes(
        ["git", "-C", str(repo), "show", f"{commit}:{relative_path}"], limit, label)


def verify_tag(repo: Path, name: str, object_id: str, peeled: str, label: str) -> None:
    require(repo_output(repo, ["rev-parse", f"{name}^{{tag}}"] ) == object_id,
            f"{label} annotated tag object mismatch")
    require(repo_output(repo, ["cat-file", "-t", object_id]) == "tag",
            f"{label} object is not an annotated tag")
    require(repo_output(repo, ["rev-parse", f"{name}^{{}}"] ) == peeled,
            f"{label} peeled commit mismatch")


def raw_commit_delta(repo: Path, base: str, tip: str,
                     label: str) -> dict[str, tuple[str, str, str]]:
    raw = subprocess_bytes([
        "git", "-C", str(repo), "diff-tree", "--no-commit-id", "--raw", "-r",
        "-z", "--no-renames", base, tip,
    ], 1 * 1_024 * 1_024, label)
    fields = raw.split(b"\0")
    require(fields[-1] == b"" and (len(fields) - 1) % 2 == 0,
            f"{label} is not a complete NUL-framed raw diff")
    actual: dict[str, tuple[str, str, str]] = {}
    for index in range(0, len(fields) - 1, 2):
        try:
            header = fields[index].decode("ascii")
            path = fields[index + 1].decode("utf-8")
        except UnicodeDecodeError as error:
            raise ExportError(f"{label} contains a non-UTF-8 path or header") from error
        tokens = header.split()
        require(len(tokens) == 5 and tokens[0].startswith(":"),
                f"{label} raw record is malformed")
        old_mode = tokens[0][1:]
        new_mode = tokens[1]
        status = tokens[4]
        require(path not in actual, f"{label} contains a duplicate path")
        actual[path] = (status, old_mode, new_mode)
    return actual


def verify_generator_delta(repo: Path, generator_commit: str,
                           commits_since_input: list[str]) -> None:
    actual = raw_commit_delta(
        repo, INPUT_COMMIT, generator_commit, "cumulative generator delta")
    require(actual == EXPECTED_GENERATOR_DELTA,
            "generator must be the exact eight-path APP114-A-only delta from b979cb68")

    previous = INPUT_COMMIT
    regular_modes = {"100644", "100755"}
    for commit in commits_since_input:
        historical = raw_commit_delta(
            repo, previous, commit, f"historical generator delta {commit}")
        for path, (status, old_mode, new_mode) in historical.items():
            require(path in EXPECTED_GENERATOR_DELTA,
                    f"historical generator commit {commit} changed out-of-scope path {path}")
            require(status in {"A", "M"},
                    f"historical generator commit {commit} contains rename, deletion, or type change")
            if status == "A":
                require(old_mode == "000000" and new_mode in regular_modes,
                        f"historical generator commit {commit} adds a non-regular file")
            else:
                require(old_mode in regular_modes and new_mode in regular_modes,
                        f"historical generator commit {commit} changes file type")
        previous = commit

    attributes = {
        "DiaryOneTests/ResearchFixtures/.gitattributes":
            EXPECTED_RESEARCH_FIXTURE_ATTRIBUTES,
        "docs/checkpoints/.gitattributes": EXPECTED_CHECKPOINT_ATTRIBUTES,
    }
    for path, expected in attributes.items():
        require(git_blob(repo, generator_commit, path, 16 * 1_024,
                         f"generator {path}") == expected,
                f"generator {path} does not contain only the exact allowed lines")


def verify_repo(repo: Path, generator_commit: str) -> dict[str, object]:
    require(repo_output(repo, ["rev-parse", "HEAD"]) == generator_commit,
            "repository HEAD differs from generator commit")
    require(repo_output(repo, ["status", "--porcelain=v1", "--untracked-files=all"]) == "",
            "repository worktree is not clean")
    require(repo_output(repo, ["rev-parse", f"{INPUT_COMMIT}^{{tree}}"] ) == INPUT_TREE,
            "APP114-A input tree mismatch")
    require(repo_output(repo, ["rev-parse", f"{INPUT_COMMIT}^"]) == INPUT_PARENT,
            "APP114-A input parent mismatch")
    subprocess.run(["git", "-C", str(repo), "merge-base", "--is-ancestor",
                    INPUT_COMMIT, generator_commit], check=True,
                   stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    verify_tag(repo, INPUT_TAG, INPUT_TAG_OBJECT, INPUT_COMMIT, "APP114-A input")
    verify_tag(repo, APP112_TAG, APP112_TAG_OBJECT, APP112_ACCEPTANCE_COMMIT, "APP112")
    for relative_path, expected in PINNED_APP_FILES.items():
        actual = sha256(bounded_read(repo / relative_path, 2 * 1_024 * 1_024,
                                     f"pinned App input {relative_path}"))
        require(actual == expected,
                f"pinned App input drifted: {relative_path}; freeze a new checkpoint first")
    commits_since_input = repo_output(repo, [
        "rev-list", "--reverse", "--ancestry-path", f"{INPUT_COMMIT}..{generator_commit}",
    ]).splitlines()
    require(commits_since_input and commits_since_input[-1] == generator_commit and
            all(COMMIT_RE.fullmatch(commit) is not None for commit in commits_since_input),
            "generator ancestry from b979cb68 is empty or malformed")
    previous = INPUT_COMMIT
    for commit in commits_since_input:
        parents = repo_output(repo, ["show", "-s", "--format=%P", commit]).split()
        require(parents == [previous],
                "generator ancestry from b979cb68 must be linear and contain no merge")
        previous = commit
    generator_parents = repo_output(
        repo, ["show", "-s", "--format=%P", generator_commit]).split()
    require(len(generator_parents) == 1 and
            COMMIT_RE.fullmatch(generator_parents[0]) is not None,
            "generator itself must have exactly one parent")
    tree = repo_output(repo, ["show", "-s", "--format=%T", generator_commit])
    require(COMMIT_RE.fullmatch(tree) is not None, "generator tree is not a full object ID")
    verify_generator_delta(repo, generator_commit, commits_since_input)
    return {
        "commit": generator_commit,
        "tree": tree,
        "parent": generator_parents[0],
        "commits_since_input": commits_since_input,
    }


def verify_project(project: Path) -> dict[str, bytes]:
    require(repo_output(project, ["rev-parse", f"{BE007_PROJECT_COMMIT}^{{tree}}"] ) ==
            BE007_PROJECT_TREE, "BE007 Project tree mismatch")
    verify_tag(project, BE007_PROJECT_TAG, BE007_PROJECT_TAG_OBJECT,
               BE007_PROJECT_COMMIT, "BE007 input")
    verify_tag(project, PROJECT_OUTER_TAG, PROJECT_OUTER_TAG_OBJECT,
               PROJECT_OUTER_COMMIT, "Project APP113")
    require(repo_output(project, ["rev-parse", f"{PROJECT_OUTER_COMMIT}^{{tree}}"] ) ==
            PROJECT_OUTER_TREE, "Project APP113 tree mismatch")
    sources = {
        "service_info": git_blob(project, BE007_PROJECT_COMMIT, BE007_SERVICE_PATH,
                                 64 * 1_024, "BE007 service-info"),
        "service_inventory": git_blob(project, BE007_PROJECT_COMMIT,
                                      BE007_SERVICE_INVENTORY_PATH, 64 * 1_024,
                                      "BE007 service-info inventory"),
        "profile": git_blob(project, BE007_PROJECT_COMMIT, BE007_PROFILE_PATH,
                            64 * 1_024, "BE007 input profile"),
    }
    expected = {
        "service_info": (BE007_SERVICE_PATH, BE007_SERVICE_BLOB,
                         BE007_SERVICE_BYTES, BE007_SERVICE_SHA256),
        "service_inventory": (BE007_SERVICE_INVENTORY_PATH,
                              BE007_SERVICE_INVENTORY_BLOB,
                              BE007_SERVICE_INVENTORY_BYTES,
                              BE007_SERVICE_INVENTORY_SHA256),
        "profile": (BE007_PROFILE_PATH, BE007_PROFILE_BLOB,
                    BE007_PROFILE_BYTES, BE007_PROFILE_SHA256),
    }
    for key, (path, blob, byte_count, digest) in expected.items():
        require(repo_output(project, ["rev-parse", f"{BE007_PROJECT_COMMIT}:{path}"]) == blob,
                f"{key} Project Git blob mismatch")
        require(len(sources[key]) == byte_count and sha256(sources[key]) == digest,
                f"{key} Project source bytes mismatch")
        strict_json(sources[key], f"Project {key}")
    service = exact_keys(strict_json(sources["service_info"], "BE007 service-info"), {
        "contract_id", "principal_id", "service_scope_id", "deployment_id",
        "algorithm_source_sha256", "accepted_profile_ids", "accepting_jobs", "limits"
    }, "BE007 service-info")
    require(service == {
        "contract_id": EXPECTED_CONTRACT["contract_id"],
        "principal_id": EXPECTED_CONTRACT["principal_id"],
        "service_scope_id": EXPECTED_CONTRACT["service_scope_id"],
        "deployment_id": EXPECTED_CONTRACT["deployment_id"],
        "algorithm_source_sha256": EXPECTED_CONTRACT["algorithm_source_sha256"],
        "accepted_profile_ids": [EXPECTED_CONTRACT["processing_profile_id"]],
        "accepting_jobs": True,
        "limits": EXPECTED_LIMITS,
    }, "BE007 service-info semantic contract mismatch")
    return sources


def verify_authoritative_inputs(repo: Path, project_sources: dict[str, bytes]) -> dict[str, bytes]:
    old: dict[str, bytes] = {}
    for name, expected in APP112_FILES.items():
        path = repo / APP112_DIRECTORY / name
        data = bounded_read(path, 1 * 1_024 * 1_024, f"APP112 {name}")
        require(len(data) == expected["bytes"] and sha256(data) == expected["sha256"],
                f"APP112 {name} byte authority mismatch")
        require(repo_output(repo, ["rev-parse", f"{APP112_ACCEPTANCE_COMMIT}:"
                                   f"{APP112_DIRECTORY}/{name}"]) == expected["blob"],
                f"APP112 {name} Git blob mismatch")
        old[name] = data
    for name, fixture_path in APP112_REFERENCE_FIXTURES.items():
        fixture = bounded_read(repo / fixture_path, 1 * 1_024 * 1_024,
                               f"bundled APP112 {name}")
        require(fixture == old[name], f"bundled APP112 {name} is not an exact source copy")
    service_fixture = bounded_read(repo / BE007_SERVICE_FIXTURE, 64 * 1_024,
                                   "bundled BE007 service-info")
    require(service_fixture == project_sources["service_info"],
            "bundled BE007 service-info is not an exact Project source copy")
    return old


def tool_json(arguments: list[str], output_path: Path, label: str) -> object:
    data = subprocess_bytes(arguments, 8 * 1_024 * 1_024, label)
    write_exclusive(output_path, data)
    return strict_json(data, label)


def walk_nodes(nodes: object) -> list[dict]:
    require(isinstance(nodes, list), "testNodes must be an array")
    flattened: list[dict] = []
    for node in nodes:
        require(isinstance(node, dict), "test node must be an object")
        flattened.append(node)
        children = node.get("children", [])
        require(isinstance(children, list), "test node children must be an array")
        flattened.extend(walk_nodes(children))
    return flattened


def activity_attachments(nodes: object) -> list[dict]:
    require(isinstance(nodes, list), "activities must be an array")
    found: list[dict] = []
    for node in nodes:
        require(isinstance(node, dict), "activity node must be an object")
        attachments = node.get("attachments", [])
        require(isinstance(attachments, list), "activity attachments must be an array")
        for attachment in attachments:
            require(isinstance(attachment, dict), "activity attachment must be an object")
            found.append(attachment)
        found.extend(activity_attachments(node.get("childActivities", [])))
    return found


def validate_xcresult(xcresult: Path, run_root: Path) -> tuple[str, dict[str, dict]]:
    summary = tool_json(
        ["xcrun", "xcresulttool", "get", "test-results", "summary", "--path",
         str(xcresult), "--compact"],
        run_root / "xcresult-summary.json", "xcresult summary")
    require(isinstance(summary, dict), "xcresult summary must be an object")
    require(summary.get("result") == "Passed" and summary.get("totalTestCount") == 1 and
            summary.get("passedTests") == 1 and summary.get("failedTests") == 0 and
            summary.get("skippedTests") == 0 and summary.get("expectedFailures") == 0,
            "xcresult is not exactly one clean passed selected test")

    tests = tool_json(
        ["xcrun", "xcresulttool", "get", "test-results", "tests", "--path",
         str(xcresult), "--compact"],
        run_root / "xcresult-tests.json", "xcresult tests")
    tests = exact_keys(tests, {"testPlanConfigurations", "devices", "testNodes"},
                       "xcresult tests")
    cases = [node for node in walk_nodes(tests["testNodes"])
             if node.get("nodeType") == "Test Case"]
    require(len(cases) == 1, "xcresult must contain exactly one Test Case")
    case = cases[0]
    require(case.get("name") == TEST_CASE_NAME and case.get("result") == "Passed",
            "unexpected or non-passing APP114-A Test Case")
    test_id = case.get("nodeIdentifier")
    require(isinstance(test_id, str) and TEST_CASE_FRAGMENT in test_id,
            "APP114-A Test Case identifier mismatch")

    activities = tool_json(
        ["xcrun", "xcresulttool", "get", "test-results", "activities", "--test-id",
         test_id, "--path", str(xcresult), "--compact"],
        run_root / "xcresult-activities.json", "xcresult activities")
    activities = exact_keys(activities, {"testIdentifier", "testName", "testRuns"},
                            "xcresult activities")
    require(activities["testIdentifier"] == test_id,
            "activity Test Case identifier mismatch")
    test_runs = activities["testRuns"]
    if isinstance(test_runs, dict):
        test_runs = [test_runs]
    require(isinstance(test_runs, list) and len(test_runs) == 1,
            "activities must contain exactly one selected test run")
    run_attachments = activity_attachments(test_runs[0].get("activities", []))
    require(len(run_attachments) == 3,
            "selected Test Case must have exactly three attachments")
    by_name: dict[str, dict] = {}
    for attachment in run_attachments:
        decorated_name = attachment.get("name")
        require(isinstance(decorated_name, str), "activity attachment name is missing")
        decorated_path = Path(decorated_name)
        require(decorated_path.name == decorated_name,
                "unsafe decorated activity attachment name")
        matches = [logical for logical in ATTACHMENT_NAMES
                   if decorated_path.suffix == Path(logical).suffix and
                   decorated_path.stem.startswith(Path(logical).stem + "_0_")]
        require(len(matches) == 1 and matches[0] not in by_name,
                "unexpected or duplicate decorated activity attachment")
        logical_name = matches[0]
        lifetime = attachment.get("lifetime")
        require(isinstance(lifetime, str) and
                lifetime.replace(" ", "").lower() == "keepalways",
                "activity attachment is not keepAlways")
        identifier = attachment.get("uuid")
        try:
            canonical_uuid = str(uuid.UUID(exact_string(identifier, "attachment uuid")))
        except ValueError as error:
            raise ExportError("invalid activity attachment UUID") from error
        attachment["canonical_uuid"] = canonical_uuid
        attachment["decorated_name"] = decorated_name
        by_name[logical_name] = attachment
    require(set(by_name) == ATTACHMENT_NAMES,
            "selected activity attachments are incomplete")
    return test_id, by_name


def export_attachments(xcresult: Path, raw_dir: Path, test_id: str,
                       activity_by_name: dict[str, dict]) -> dict[str, Path]:
    subprocess.run(
        ["xcrun", "xcresulttool", "export", "attachments", "--path", str(xcresult),
         "--output-path", str(raw_dir), "--test-id", test_id], check=True)
    manifest_path = raw_dir / "manifest.json"
    regular_file(manifest_path, "xcresult attachment manifest")
    groups = strict_json(bounded_read(manifest_path, 1 * 1_024 * 1_024,
                                      "xcresult attachment manifest"),
                         "xcresult attachment manifest")
    require(isinstance(groups, list), "xcresult attachment manifest must be an array")
    groups = [group for group in groups if isinstance(group, dict) and
              group.get("testIdentifier") == test_id]
    require(len(groups) == 1, "expected one exact selected-test attachment group")
    attachments = groups[0].get("attachments")
    require(isinstance(attachments, list) and len(attachments) == 3,
            "selected test must export exactly three artifacts")
    found: dict[str, Path] = {}
    for item in attachments:
        require(isinstance(item, dict), "xcresult attachment must be an object")
        require(item.get("isAssociatedWithFailure") is False,
                "selected attachment must not be associated with a failure")
        suggested = item.get("suggestedHumanReadableName")
        exported_name = item.get("exportedFileName")
        require(isinstance(suggested, str), "attachment suggested name is missing")
        require(isinstance(exported_name, str) and Path(exported_name).name == exported_name,
                "unsafe exported attachment filename")
        matches = [name for name, activity in activity_by_name.items()
                   if suggested == activity["decorated_name"]]
        require(len(matches) == 1 and matches[0] not in found,
                "decorated attachment name is unexpected or duplicated")
        logical_name = matches[0]
        try:
            exported_uuid = str(uuid.UUID(Path(exported_name).stem))
        except ValueError as error:
            raise ExportError("exported attachment filename stem is not its UUID") from error
        require(exported_uuid == activity_by_name[logical_name]["canonical_uuid"],
                "activity/exported attachment UUID mismatch")
        source = raw_dir / exported_name
        regular_file(source, f"attachment {logical_name}")
        require(source.resolve().parent == raw_dir.resolve(),
                "attachment escaped raw export directory")
        found[logical_name] = source
    require(set(found) == ATTACHMENT_NAMES, "required selected attachments are incomplete")
    require(set(os.listdir(raw_dir)) == {"manifest.json", *(path.name for path in found.values())},
            "raw export directory contains unexpected files")
    return found


def content_type_boundary(data: bytes, label: str) -> str:
    require(b"\r" not in data and b"\n" not in data,
            f"{label} must not contain a newline")
    try:
        value = data.decode("ascii")
    except UnicodeDecodeError as error:
        raise ExportError(f"{label} must be ASCII") from error
    prefix = "multipart/form-data; boundary="
    require(value.startswith(prefix), f"{label} has an invalid media type")
    boundary = value[len(prefix):]
    require(value == prefix + boundary and BOUNDARY_RE.fullmatch(boundary) is not None,
            f"{label} has an invalid boundary")
    return boundary


def parse_multipart(body: bytes, boundary: str, label: str) -> list[dict[str, object]]:
    delimiter = b"--" + boundary.encode("ascii")
    chunks = body.split(delimiter)
    require(len(chunks) == 6 and chunks[0] == b"" and chunks[-1] == b"--\r\n",
            f"{label} must contain exactly four strictly framed parts")
    disposition_re = re.compile(
        rb'^Content-Disposition: form-data; name="([A-Za-z0-9_-]+)"'
        rb'(?:; filename="([A-Za-z0-9_.-]+)")?$')
    parts: list[dict[str, object]] = []
    for chunk in chunks[1:-1]:
        require(chunk.startswith(b"\r\n") and chunk.endswith(b"\r\n"),
                f"{label} part does not use exact CRLF framing")
        framed = chunk[2:-2]
        header_blob, separator, payload = framed.partition(b"\r\n\r\n")
        require(separator == b"\r\n\r\n", f"{label} part lacks a header terminator")
        lines = header_blob.split(b"\r\n")
        require(len(lines) == 2, f"{label} part must have exactly two headers")
        match = disposition_re.fullmatch(lines[0])
        require(match is not None and lines[1].startswith(b"Content-Type: "),
                f"{label} part headers are invalid")
        try:
            name = match.group(1).decode("ascii")
            filename = match.group(2).decode("ascii") if match.group(2) else None
            media_type = lines[1][len(b"Content-Type: "):].decode("ascii")
        except UnicodeDecodeError as error:
            raise ExportError(f"{label} part headers are not ASCII") from error
        parts.append({"name": name, "filename": filename,
                      "content_type": media_type, "data": payload})
    return parts


def expected_source_handoff() -> dict:
    return {
        "directory": APP112_DIRECTORY,
        "generator_commit": APP112_GENERATOR_COMMIT,
        "acceptance_commit": APP112_ACCEPTANCE_COMMIT,
        "acceptance_tag": APP112_TAG,
        "acceptance_tag_object": APP112_TAG_OBJECT,
        "request": {key: APP112_FILES["request.multipart"][key]
                    for key in ("bytes", "sha256")},
        "content_type": {key: APP112_FILES["content_type.txt"][key]
                         for key in ("bytes", "sha256")},
        "meta": {key: APP112_FILES["meta.json"][key]
                 for key in ("bytes", "sha256")},
        "inventory": {key: APP112_FILES["inventory.json"][key]
                      for key in ("bytes", "sha256")},
        "context": OLD_CONTEXT,
        "client_attempt_id": OLD_ATTEMPT_ID,
        "boundary": OLD_BOUNDARY,
        "payload_byte_equal_to_app112": True,
        "old_full_request_reused_or_relabelled": False,
    }


def validate_old_handoff(old: dict[str, bytes]) -> tuple[list[dict[str, object]], dict]:
    boundary = content_type_boundary(old["content_type.txt"], "APP112 content type")
    require(boundary == OLD_BOUNDARY, "APP112 boundary mismatch")
    parts = parse_multipart(old["request.multipart"], boundary, "APP112 multipart")
    context_part = parts[0]
    require(context_part["name"] == "request_context" and
            context_part["filename"] is None and
            context_part["content_type"] == "application/json",
            "APP112 request_context headers mismatch")
    context_data = context_part["data"]
    require(len(context_data) == OLD_CONTEXT["bytes"] and
            sha256(context_data) == OLD_CONTEXT["sha256"],
            "APP112 request_context bytes mismatch")
    context = exact_keys(strict_json(context_data, "APP112 request_context"), {
        "contract_id", "principal_id", "service_scope_id", "client_attempt_id",
        "algorithm_source_sha256", "processing_profile_id", "manifest_sha256", "parts"
    }, "APP112 request_context")
    require(context["contract_id"] == "diary_one_jobs_draft_v0.2" and
            context["principal_id"] == "be005-fixture-principal-001" and
            context["service_scope_id"] == "be005-r2-fixture-scope-001" and
            context["processing_profile_id"] == "be005_r2_v163_fixture_v1" and
            context["algorithm_source_sha256"] == EXPECTED_CONTRACT["algorithm_source_sha256"] and
            context["client_attempt_id"] == OLD_ATTEMPT_ID,
            "APP112 context is not the frozen BE005 negative-control identity")
    validate_payload_parts(parts, context, None, "APP112")
    old_meta = strict_json(old["meta.json"], "APP112 meta")
    old_inventory = exact_keys(strict_json(old["inventory.json"], "APP112 inventory"),
                               {"artifact_kind", "complete", "files", "self_excluding"},
                               "APP112 inventory")
    require(old_inventory["complete"] is True and old_inventory["self_excluding"] is True,
            "APP112 inventory completeness mismatch")
    expected_inventory = [
        {"path": name, "bytes": APP112_FILES[name]["bytes"],
         "sha256": APP112_FILES[name]["sha256"]}
        for name in sorted(["content_type.txt", "meta.json", "request.multipart"],
                           key=lambda value: value.encode("utf-8"))
    ]
    require(old_inventory["files"] == expected_inventory,
            "APP112 inventory does not describe its frozen files")
    require(isinstance(old_meta, dict), "APP112 meta must be an object")
    return parts, context


def validate_payload_parts(parts: list[dict[str, object]], context: dict,
                           old_parts: list[dict[str, object]] | None, label: str) -> dict:
    require(len(parts) == 4, f"{label} must have exactly four multipart parts")
    manifest_wire = parts[1]
    require(manifest_wire["name"] == "manifest" and
            manifest_wire["filename"] == "bundle.json" and
            manifest_wire["content_type"] == "application/json",
            f"{label} manifest headers mismatch")
    manifest_data = manifest_wire["data"]
    require(len(manifest_data) == PAYLOAD[0]["bytes"] and
            sha256(manifest_data) == PAYLOAD[0]["sha256"],
            f"{label} manifest bytes mismatch")
    manifest = exact_keys(strict_json(manifest_data, f"{label} manifest"), {
        "assets", "bundle_version", "device", "normalization", "research_only", "session"
    }, f"{label} manifest")
    require(manifest["bundle_version"] == EXPECTED_CONTRACT["bundle_version"] and
            manifest["research_only"] is True,
            f"{label} manifest version mismatch")
    session = exact_keys(manifest["session"], {"session_id", "exported_at", "timezone"},
                         f"{label} manifest session")
    require(session["session_id"] == MANIFEST_SESSION_ID,
            f"{label} manifest session ID mismatch")
    assets = manifest["assets"]
    require(isinstance(assets, list) and len(assets) == 2,
            f"{label} manifest must contain exactly two assets")
    manifest_frames: list[dict] = []
    for index, (asset, original) in enumerate(zip(assets, ORIGINALS)):
        require(isinstance(asset, dict), f"{label} asset {index} must be an object")
        require(asset.get("asset_id") == "asset_" + original["asset_id"] and
                asset.get("sequence_index") == index and
                asset.get("media_kind") == "PHOTO" and
                asset.get("media_source") == "PHONE_LIBRARY_DAY_TEST" and
                asset.get("original_bytes") == original["bytes"] and
                asset.get("original_sha256") == original["sha256"] and
                asset.get("original_width") == 20 and asset.get("original_height") == 20 and
                asset.get("original_included") is False,
                f"{label} asset {index} source binding mismatch")
        frames = asset.get("frames")
        require(isinstance(frames, list) and len(frames) == 1,
                f"{label} asset {index} must contain exactly one frame")
        manifest_frames.extend(frames)
    expected_inventory = {
        item["relative_path"]: {"sha256": item["sha256"], "byte_count": item["bytes"]}
        for item in PAYLOAD
    }
    for index, (declared, expected, wire) in enumerate(zip(manifest_frames, PAYLOAD[1:], parts[2:])):
        require(isinstance(declared, dict), f"{label} frame {index} must be an object")
        require(declared.get("frame_id") == expected["frame_id"] and
                declared.get("relative_path") == expected["relative_path"] and
                declared.get("sha256") == expected["sha256"],
                f"{label} frame {index} manifest binding mismatch")
        require(wire["name"] == expected["frame_id"] and
                wire["filename"] == expected["frame_id"] + ".jpg" and
                wire["content_type"] == "image/jpeg",
                f"{label} frame {index} wire headers mismatch")
        frame_data = wire["data"]
        require(len(frame_data) == expected["bytes"] and
                sha256(frame_data) == expected["sha256"] and
                frame_data.startswith(b"\xff\xd8") and frame_data.endswith(b"\xff\xd9"),
                f"{label} frame {index} bytes are not the frozen complete JPEG")
    require(context.get("manifest_sha256") == PAYLOAD[0]["sha256"],
            f"{label} context manifest binding mismatch")
    inventory = context.get("parts")
    require(isinstance(inventory, list) and len(inventory) == 3,
            f"{label} context must contain exactly three input parts")
    paths = [item.get("relative_path") for item in inventory if isinstance(item, dict)]
    require(paths == sorted(expected_inventory, key=lambda value: value.encode("utf-8")),
            f"{label} context inventory is not exact UTF-8 path order")
    for item in inventory:
        item = exact_keys(item, {"relative_path", "sha256", "byte_count"},
                          f"{label} context part")
        require(expected_inventory.get(item["relative_path"]) == {
            "sha256": item["sha256"], "byte_count": item["byte_count"]},
            f"{label} context part binding mismatch")
    require(sum(item["bytes"] for item in PAYLOAD) == 29_712,
            "frozen payload constant is internally inconsistent")
    if old_parts is not None:
        for index in range(1, 4):
            require({key: parts[index][key] for key in ("name", "filename", "content_type")} ==
                    {key: old_parts[index][key] for key in ("name", "filename", "content_type")},
                    f"{label} payload part {index} headers differ from APP112")
            require(parts[index]["data"] == old_parts[index]["data"],
                    f"{label} payload part {index} bytes differ from APP112")
    return manifest


def validate_producer(producer: object, body: bytes, content_type_data: bytes,
                      old: dict[str, bytes], old_parts: list[dict[str, object]]) -> tuple[dict, dict]:
    producer = exact_keys(producer, {
        "artifact_kind", "generation_path", "source_handoff", "synthetic_fixture",
        "contract", "request", "context", "manifest", "frames", "counts",
        "receipt_reconstruction", "capture"
    }, "producer_meta")
    require(producer["artifact_kind"] == "AppBE007SyntheticMultipartProducerV1",
            "unexpected producer artifact kind")
    require(producer["generation_path"] == GENERATION_PATH, "generation path mismatch")

    source = exact_keys(producer["source_handoff"], set(expected_source_handoff()),
                        "source_handoff")
    require(source == expected_source_handoff(), "APP112 source handoff metadata mismatch")

    synthetic = exact_keys(producer["synthetic_fixture"], {
        "kind", "source_identity", "width", "height", "originals"
    }, "synthetic_fixture")
    require(synthetic == {
        "kind": "SOLID_COLOR_JPEG",
        "source_identity": "PHOTO_LIBRARY_TEST",
        "width": 20,
        "height": 20,
        "originals": ORIGINALS,
    }, "synthetic source-original contract mismatch")

    contract = exact_keys(producer["contract"], set(EXPECTED_CONTRACT), "contract")
    require(contract == EXPECTED_CONTRACT, "BE007 contract metadata mismatch")

    request = exact_keys(producer["request"], {
        "method", "path", "body_file", "body_sha256", "body_bytes",
        "content_type_file", "content_type_sha256", "content_type_bytes",
        "content_length", "boundary", "client_attempt_id"
    }, "request")
    require(request["method"] == "POST" and request["path"] == "/v1/jobs" and
            request["body_file"] == "request.multipart" and
            request["content_type_file"] == "content_type.txt",
            "request route or filenames mismatch")
    require(request["body_sha256"] == sha256(body) and
            exact_int(request["body_bytes"], "request.body_bytes", 1) == len(body) and
            exact_int(request["content_length"], "request.content_length", 1) == len(body),
            "request body binding mismatch")
    require(request["content_type_sha256"] == sha256(content_type_data) and
            exact_int(request["content_type_bytes"], "request.content_type_bytes", 1) ==
            len(content_type_data), "request Content-Type binding mismatch")
    attempt = exact_string(request["client_attempt_id"], "request.client_attempt_id")
    try:
        require(str(uuid.UUID(attempt)) == attempt,
                "new client attempt ID is not lowercase canonical UUID")
    except ValueError as error:
        raise ExportError("new client attempt ID is invalid") from error
    require(attempt != OLD_ATTEMPT_ID, "new client attempt ID reuses APP112")
    boundary = content_type_boundary(content_type_data, "new content_type.txt")
    require(request["boundary"] == boundary and boundary != OLD_BOUNDARY,
            "new multipart boundary is missing or reuses APP112")
    require(body != old["request.multipart"] and
            sha256(body) != APP112_FILES["request.multipart"]["sha256"],
            "new request body reuses APP112 full request")
    require(content_type_data != old["content_type.txt"] and
            sha256(content_type_data) != APP112_FILES["content_type.txt"]["sha256"],
            "new Content-Type reuses APP112")

    parts = parse_multipart(body, boundary, "new BE007 multipart")
    context_part = parts[0]
    require(context_part["name"] == "request_context" and
            context_part["filename"] is None and
            context_part["content_type"] == "application/json",
            "new request_context headers mismatch")
    context_data = context_part["data"]
    context_meta = exact_keys(producer["context"], {"sha256", "bytes"}, "context")
    require(context_meta["sha256"] == sha256(context_data) and
            exact_int(context_meta["bytes"], "context.bytes", 1) == len(context_data),
            "new request_context metadata mismatch")
    require(context_data != old_parts[0]["data"] and
            sha256(context_data) != OLD_CONTEXT["sha256"] and
            len(context_data) <= EXPECTED_LIMITS["max_request_context_bytes"],
            "new request_context is not fresh or exceeds the BE007 limit")
    context = exact_keys(strict_json(context_data, "new request_context"), {
        "contract_id", "principal_id", "service_scope_id", "client_attempt_id",
        "algorithm_source_sha256", "processing_profile_id", "manifest_sha256", "parts"
    }, "new request_context")
    require(context["contract_id"] == EXPECTED_CONTRACT["contract_id"] and
            context["principal_id"] == EXPECTED_CONTRACT["principal_id"] and
            context["service_scope_id"] == EXPECTED_CONTRACT["service_scope_id"] and
            context["processing_profile_id"] == EXPECTED_CONTRACT["processing_profile_id"] and
            context["algorithm_source_sha256"] == EXPECTED_CONTRACT["algorithm_source_sha256"] and
            context["client_attempt_id"] == attempt,
            "new request_context identity mismatch")
    validate_payload_parts(parts, context, old_parts, "new BE007")
    decoded_parts = [{
        "path": item["relative_path"],
        "bytes": item["byte_count"],
        "sha256": item["sha256"],
    } for item in context["parts"]]
    require([item["path"] for item in decoded_parts] == sorted(
        [item["path"] for item in decoded_parts], key=lambda value: value.encode("utf-8")),
        "decoded context parts are not in exact UTF-8 path order")
    final_context = {
        "bytes": len(context_data),
        "sha256": sha256(context_data),
        "contract_id": context["contract_id"],
        "principal_id": context["principal_id"],
        "service_scope_id": context["service_scope_id"],
        "client_attempt_id": context["client_attempt_id"],
        "prior_attempt_id": None,
        "algorithm_source_sha256": context["algorithm_source_sha256"],
        "processing_profile_id": context["processing_profile_id"],
        "manifest_sha256": context["manifest_sha256"],
        "parts": decoded_parts,
    }

    manifest_meta = exact_keys(producer["manifest"], {
        "relative_path", "sha256", "bytes", "exactly_matches_app112"
    }, "manifest")
    require(manifest_meta == {
        "relative_path": PAYLOAD[0]["relative_path"],
        "sha256": PAYLOAD[0]["sha256"],
        "bytes": PAYLOAD[0]["bytes"],
        "exactly_matches_app112": True,
    }, "manifest producer metadata mismatch")
    frames = producer["frames"]
    require(isinstance(frames, list) and len(frames) == 2,
            "producer frames must contain exactly two entries")
    expected_frames = [{
        "frame_id": item["frame_id"], "relative_path": item["relative_path"],
        "sha256": item["sha256"], "bytes": item["bytes"],
        "exactly_matches_app112": True,
    } for item in PAYLOAD[1:]]
    for index, frame in enumerate(frames):
        exact_keys(frame, {"frame_id", "relative_path", "sha256", "bytes",
                           "exactly_matches_app112"}, f"frames[{index}]")
    require(frames == expected_frames, "frame producer metadata mismatch")

    counts = exact_keys(producer["counts"], {
        "asset_count", "frame_count", "input_part_count", "multipart_part_count"
    }, "counts")
    require(counts == {"asset_count": 2, "frame_count": 2,
                       "input_part_count": 3, "multipart_part_count": 4},
            "APP114-A exact count contract mismatch")

    receipt = exact_keys(producer["receipt_reconstruction"], {
        "method", "session_id", "package_directory_component", "temporary_root_resolved",
        "private_initializer_relaxed", "builder_rerun"
    }, "receipt_reconstruction")
    require(receipt == {
        "method": (
            "TEST_OWNED_MIRROR_CODABLE_SEED_ENCODE_THEN_JSONDECODER_DECODE_"
            "RESEARCH_EVIDENCE_RECEIPT"
        ),
        "session_id": MANIFEST_SESSION_ID,
        "package_directory_component": PACKAGE_DIRECTORY_COMPONENT,
        "temporary_root_resolved": True,
        "private_initializer_relaxed": False,
        "builder_rerun": False,
    }, "receipt reconstruction metadata mismatch")

    capture = exact_keys(producer["capture"], {
        "transport", "request_sequence", "get_count", "post_count", "user_media_used",
        "network_performed", "credentials_exported", "post_response_exists",
        "post_response_fabricated", "backend_response_used", "backend_202_proven",
        "manifest_or_frame_reencoded_or_rerendered", "response_artifact_exported"
    }, "capture")
    require(capture["transport"] == "INJECTED_CAPTURE_THEN_THROW_SENTINEL" and
            capture["request_sequence"] == ["GET /v1/service-info", "POST /v1/jobs"] and
            capture["get_count"] == 1 and capture["post_count"] == 1,
            "capture sequence mismatch")
    for key in ("user_media_used", "network_performed", "credentials_exported",
                "post_response_exists", "post_response_fabricated", "backend_response_used",
                "backend_202_proven", "manifest_or_frame_reencoded_or_rerendered",
                "response_artifact_exported"):
        exact_bool(capture[key], False, f"capture.{key}")

    scan_credentials({
        "request.multipart": body,
        "content_type.txt": content_type_data,
        "producer_meta.json": json_bytes(producer),
    })
    return producer, final_context


def scan_credentials(artifacts: dict[str, bytes]) -> None:
    forbidden = (
        b"authorization", b"bearer ", b"cookie", b"x-api-key", b"app114-local-",
        b"github_pat_", b"ghp_", b"sk-",
    )
    for name, artifact in artifacts.items():
        lowered = artifact.lower()
        require(not any(marker in lowered for marker in forbidden),
                f"{name} contains credential-like material")


def json_bytes(value: object) -> bytes:
    return (json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n").encode("utf-8")


def git_blob_object_id(data: bytes) -> str:
    header = f"blob {len(data)}\0".encode("ascii")
    return hashlib.sha1(header + data).hexdigest()


def contains_exact_json_value(value: object, target: object) -> bool:
    if value == target:
        return True
    if isinstance(value, dict):
        return any(contains_exact_json_value(child, target) for child in value.values())
    if isinstance(value, list):
        return any(contains_exact_json_value(child, target) for child in value)
    return False


def write_exclusive(path: Path, data: bytes) -> None:
    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL
    if hasattr(os, "O_NOFOLLOW"):
        flags |= os.O_NOFOLLOW
    descriptor = os.open(path, flags, 0o600)
    try:
        with os.fdopen(descriptor, "wb") as stream:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
    except Exception:
        try:
            os.close(descriptor)
        except OSError:
            pass
        raise


def final_meta(producer: dict, generator: dict[str, object], context: dict) -> dict:
    source_handoff = dict(producer["source_handoff"])
    source_file_names = {
        "request": "request.multipart",
        "content_type": "content_type.txt",
        "meta": "meta.json",
        "inventory": "inventory.json",
    }
    for key, name in source_file_names.items():
        source_handoff[key] = {
            **source_handoff[key],
            "git_blob": APP112_FILES[name]["blob"],
        }
    return {
        "artifact_kind": "AppBE007SyntheticMultipartHandoffV1",
        "fixture_only": True,
        "phase": "APP114_A_CAPTURE_ONLY",
        "phase_a_claim": PHASE_CLAIM,
        "current_handoff_inventory_referenced": False,
        "repository_binding": {
            "generator": generator,
            "input": {
                "commit": INPUT_COMMIT, "tree": INPUT_TREE, "parent": INPUT_PARENT,
                "tag": INPUT_TAG, "tag_object": INPUT_TAG_OBJECT,
                "tag_peeled_commit": INPUT_COMMIT,
                "provenance_status": "EXTERNALLY_VERIFIED_PRE_IMPLEMENTATION_PROVENANCE",
            },
            "project_outer": {
                "commit": PROJECT_OUTER_COMMIT, "tree": PROJECT_OUTER_TREE,
                "tag": PROJECT_OUTER_TAG, "tag_object": PROJECT_OUTER_TAG_OBJECT,
                "tag_peeled_commit": PROJECT_OUTER_COMMIT,
            },
            "be007_input": {
                "commit": BE007_PROJECT_COMMIT, "tree": BE007_PROJECT_TREE,
                "tag": BE007_PROJECT_TAG, "tag_object": BE007_PROJECT_TAG_OBJECT,
                "tag_peeled_commit": BE007_PROJECT_COMMIT,
                "service_info_path": BE007_SERVICE_PATH,
                "service_info_git_blob": BE007_SERVICE_BLOB,
                "service_info_fixture_exact_project_copy": True,
            },
            "app112": {
                "generator_commit": APP112_GENERATOR_COMMIT,
                "acceptance_commit": APP112_ACCEPTANCE_COMMIT,
                "tag": APP112_TAG, "tag_object": APP112_TAG_OBJECT,
                "tag_peeled_commit": APP112_ACCEPTANCE_COMMIT,
            },
        },
        "canonical_selection": {
            "source": "SELECTED_TEST_XCRESULT_ONLY",
            "selected_test": TEST_CASE_FRAGMENT,
            "canonical_handoff_count": 1,
            "full_suite_capture_artifact_selected": False,
            "automatic_retry_used": False,
            "same_path_overwrite_allowed": False,
        },
        "be007_service_info": {
            "source_path": BE007_SERVICE_PATH,
            "source_git_blob": BE007_SERVICE_BLOB,
            "bytes": BE007_SERVICE_BYTES,
            "sha256": BE007_SERVICE_SHA256,
            "bundled_fixture_path": BE007_SERVICE_FIXTURE,
            "bundled_fixture_exact_project_copy": True,
            "contract_id": EXPECTED_CONTRACT["contract_id"],
            "principal_id": EXPECTED_CONTRACT["principal_id"],
            "service_scope_id": EXPECTED_CONTRACT["service_scope_id"],
            "deployment_id": EXPECTED_CONTRACT["deployment_id"],
            "algorithm_source_sha256": EXPECTED_CONTRACT["algorithm_source_sha256"],
            "accepted_profile_ids": [EXPECTED_CONTRACT["processing_profile_id"]],
            "accepting_jobs": True,
            "limits": EXPECTED_LIMITS,
        },
        "generation_path": producer["generation_path"],
        "source_handoff": source_handoff,
        "synthetic_fixture": producer["synthetic_fixture"],
        "contract": producer["contract"],
        "request": producer["request"],
        "context": context,
        "manifest": producer["manifest"],
        "frames": producer["frames"],
        "counts": producer["counts"],
        "receipt_reconstruction": producer["receipt_reconstruction"],
        "capture": producer["capture"],
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--xcresult", required=True, type=Path)
    parser.add_argument("--run-root", required=True, type=Path)
    parser.add_argument("--generator-commit", required=True)
    parser.add_argument("--project-repo", required=True, type=Path)
    arguments = parser.parse_args()

    require(COMMIT_RE.fullmatch(arguments.generator_commit) is not None,
            "generator commit must be 40 lowercase hexadecimal characters")
    run_root = canonical_existing_dir(arguments.run_root, "run root")
    xcresult = canonical_existing_dir(arguments.xcresult, "xcresult")
    repo = canonical_existing_dir(Path(__file__).resolve().parent.parent, "App repository")
    project = canonical_existing_dir(arguments.project_repo, "Project repository")
    try:
        xcresult.relative_to(run_root)
    except ValueError as error:
        raise ExportError("xcresult must be inside the unique run root") from error

    generator = verify_repo(repo, arguments.generator_commit)
    project_sources = verify_project(project)
    old = verify_authoritative_inputs(repo, project_sources)
    old_parts, _ = validate_old_handoff(old)

    raw_dir = run_root / "xcresult-attachments"
    handoff = run_root / "handoff"
    require(not os.path.lexists(raw_dir), "raw attachment export path already exists")
    require(not os.path.lexists(handoff), "handoff path already exists")
    test_id, activity_by_name = validate_xcresult(xcresult, run_root)
    attachments = export_attachments(xcresult, raw_dir, test_id, activity_by_name)

    body = bounded_read(attachments["request.multipart"], 327_680,
                        "request.multipart attachment")
    content_type_data = bounded_read(attachments["content_type.txt"], 256,
                                     "content_type.txt attachment")
    producer_data = bounded_read(attachments["producer_meta.json"], 1 * 1_024 * 1_024,
                                 "producer_meta.json attachment")
    producer_json = strict_json(producer_data, "producer_meta.json")
    producer, context = validate_producer(
        producer_json, body, content_type_data, old, old_parts)

    meta = final_meta(producer, generator, context)
    require("inventory_sha256" not in meta and "inventory" not in meta,
            "meta.json must not contain an inventory hash or recursive inventory")
    meta_data = json_bytes(meta)
    scan_credentials({"meta.json": meta_data})
    file_data = {
        "content_type.txt": content_type_data,
        "meta.json": meta_data,
        "request.multipart": body,
    }
    inventory_files = [
        {"path": name, "bytes": len(file_data[name]), "sha256": sha256(file_data[name])}
        for name in sorted(file_data, key=lambda value: value.encode("utf-8"))
    ]
    inventory = {
        "artifact_kind": "AppBE007SyntheticMultipartHandoffInventoryV1",
        "complete": True,
        "self_excluding": True,
        "files": inventory_files,
    }
    inventory_data = json_bytes(inventory)
    current_inventory_bindings = {
        "bytes": len(inventory_data),
        "sha256": sha256(inventory_data),
        "git_blob": git_blob_object_id(inventory_data),
        "files": inventory_files,
        "inventory": inventory,
    }
    for label, value in current_inventory_bindings.items():
        require(not contains_exact_json_value(meta, value),
                f"meta.json recursively references current inventory {label}")
    for index, entry in enumerate(inventory_files):
        require(not contains_exact_json_value(meta, entry),
                f"meta.json recursively references current inventory entry {index}")
    require(inventory_data not in meta_data and
            current_inventory_bindings["sha256"].encode("ascii") not in meta_data and
            current_inventory_bindings["git_blob"].encode("ascii") not in meta_data,
            "meta.json byte content references the current self-excluding inventory")

    os.mkdir(handoff, mode=0o700)
    write_exclusive(handoff / "request.multipart", body)
    write_exclusive(handoff / "content_type.txt", content_type_data)
    write_exclusive(handoff / "meta.json", meta_data)
    write_exclusive(handoff / "inventory.json", inventory_data)
    require(set(os.listdir(handoff)) == FINAL_NAMES,
            "handoff must contain exactly four closed-world files")
    for name in FINAL_NAMES:
        regular_file(handoff / name, f"handoff/{name}")
    reread = {
        "content_type.txt": bounded_read(handoff / "content_type.txt", 256,
                                          "written content_type.txt"),
        "meta.json": bounded_read(handoff / "meta.json", 1 * 1_024 * 1_024,
                                  "written meta.json"),
        "request.multipart": bounded_read(handoff / "request.multipart", 327_680,
                                           "written request.multipart"),
    }
    require(reread == file_data,
            "written handoff bytes differ from validated selected-test bytes")
    written_inventory = bounded_read(handoff / "inventory.json", 32 * 1_024,
                                     "written inventory.json")
    require(written_inventory == inventory_data and
            strict_json(written_inventory, "written inventory.json") == inventory,
            "written self-excluding inventory differs from validated bytes")
    directory_fd = os.open(handoff, os.O_RDONLY)
    try:
        os.fsync(directory_fd)
    finally:
        os.close(directory_fd)
    verify_repo(repo, arguments.generator_commit)

    print(f"handoff={handoff}")
    print(f"generator_commit={generator['commit']}")
    print(f"generator_tree={generator['tree']}")
    print(f"generator_parent={generator['parent']}")
    print(f"client_attempt_id={producer['request']['client_attempt_id']}")
    print(f"context_sha256={producer['context']['sha256']}")
    print(f"request_sha256={sha256(body)}")
    print(f"content_type_sha256={sha256(content_type_data)}")
    print(f"meta_sha256={sha256(meta_data)}")
    print(f"inventory_sha256={sha256(inventory_data)}")
    print("canonical_handoff_count=1")
    print("full_suite_capture_artifact_selected=false")
    print(f"phase_a_claim={PHASE_CLAIM}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (ExportError, subprocess.CalledProcessError, OSError) as error:
        print(f"APP114-A EXPORT FAILED: {error}", file=sys.stderr)
        raise SystemExit(1)
