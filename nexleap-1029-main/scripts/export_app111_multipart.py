#!/usr/bin/env python3
"""Export and verify the APP111 xcresult attachments into the frozen handoff."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import uuid


ATTACHMENT_NAMES = {"request.multipart", "content_type.txt", "producer_meta.json"}
FINAL_NAMES = {"request.multipart", "content_type.txt", "meta.json", "inventory.json"}
TEST_CASE_NAME = "testExportActualR2JobMultipart()"
TEST_CASE_FRAGMENT = "APP111MultipartExportTests/testExportActualR2JobMultipart"
GENERATION_PATH = (
    "ResearchEvidencePackageBuilder.r2 -> checkedPayload -> JobServiceContext.make -> "
    "JobServiceClient.preflight -> JobServiceClient.submit"
)
SHA_RE = re.compile(r"^[0-9a-f]{64}$")
COMMIT_RE = re.compile(r"^[0-9a-f]{40}$")
BOUNDARY_RE = re.compile(
    r"^DiaryOneJobs-[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-"
    r"[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$"
)
PINNED_APP_FILES = {
    "DiaryOneProductIntegration/JobServiceClient.swift":
        "e77ce156653526d48d8c52f3cd331df94edb75b019aa7dfe1546788dca0dfd51",
    "DiaryOneProductIntegration/ResearchHTTPTransport.swift":
        "cd1d85efed58b3c4f62e7318d4df25df6f92b43b9e84ddddc3a4a9d2468df949",
    "DiaryOneProductIntegration/ResearchEvidencePackageBuilder.swift":
        "6edefc9a0d73c58f8db15c4ff617db8e813ffac8c1bace279b57afe4e7bb461a",
    "DiaryOne.xcodeproj/project.pbxproj":
        "1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e",
}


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
    require(not stat.S_ISLNK(info.st_mode), f"{label} must not be a symlink")
    require(stat.S_ISDIR(info.st_mode), f"{label} must be a directory")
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
        require(stat.S_ISREG(info.st_mode) and 0 <= info.st_size <= limit,
                f"{label} is not a bounded regular file")
        require(info.st_nlink == 1, f"{label} must have exactly one hard link")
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


def tool_json(arguments: list[str], output_path: Path, label: str) -> object:
    completed = subprocess.run(arguments, check=True, stdout=subprocess.PIPE)
    require(len(completed.stdout) <= 8 * 1_024 * 1_024, f"{label} output is too large")
    write_exclusive(output_path, completed.stdout)
    return strict_json(completed.stdout, label)


def repo_output(repo: Path, arguments: list[str]) -> str:
    completed = subprocess.run(
        ["git", "-C", str(repo), *arguments], check=True,
        stdout=subprocess.PIPE, stderr=subprocess.PIPE,
    )
    return completed.stdout.decode("utf-8", errors="strict").strip()


def verify_repo(repo: Path, generator_commit: str) -> None:
    require(repo_output(repo, ["rev-parse", "HEAD"]) == generator_commit,
            "repository HEAD differs from generator commit")
    require(repo_output(repo, ["status", "--porcelain=v1", "--untracked-files=all"]) == "",
            "repository worktree is not clean")
    for relative_path, expected in PINNED_APP_FILES.items():
        actual = sha256(bounded_read(repo / relative_path, 1 * 1_024 * 1_024,
                                     f"pinned App input {relative_path}"))
        require(actual == expected,
                f"pinned App input drifted: {relative_path}; freeze a new checkpoint first")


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
        ["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(xcresult),
         "--compact"],
        run_root / "xcresult-summary.json", "xcresult summary",
    )
    require(isinstance(summary, dict), "xcresult summary must be an object")
    require(summary.get("result") == "Passed" and summary.get("totalTestCount") == 1 and
            summary.get("passedTests") == 1 and summary.get("failedTests") == 0 and
            summary.get("skippedTests") == 0 and summary.get("expectedFailures") == 0,
            "xcresult summary is not exactly one clean passed test")

    tests = tool_json(
        ["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", str(xcresult),
         "--compact"],
        run_root / "xcresult-tests.json", "xcresult tests",
    )
    tests = exact_keys(tests, {"testPlanConfigurations", "devices", "testNodes"}, "xcresult tests")
    nodes = walk_nodes(tests["testNodes"])
    cases = [node for node in nodes if node.get("nodeType") == "Test Case"]
    require(len(cases) == 1, "xcresult must contain exactly one Test Case")
    case = cases[0]
    require(case.get("name") == TEST_CASE_NAME and case.get("result") == "Passed",
            "unexpected or non-passing Test Case")
    test_id = case.get("nodeIdentifier")
    require(isinstance(test_id, str) and TEST_CASE_FRAGMENT in test_id,
            "Test Case identifier mismatch")

    activities = tool_json(
        ["xcrun", "xcresulttool", "get", "test-results", "activities", "--test-id", test_id,
         "--path", str(xcresult), "--compact"],
        run_root / "xcresult-activities.json", "xcresult activities",
    )
    activities = exact_keys(activities, {"testIdentifier", "testName", "testRuns"},
                            "xcresult activities")
    require(activities["testIdentifier"] == test_id, "activity Test Case identifier mismatch")
    test_runs = activities["testRuns"]
    if isinstance(test_runs, dict):
        test_runs = [test_runs]
    require(isinstance(test_runs, list) and len(test_runs) == 1,
            "activities must contain exactly one test run")
    run_attachments = activity_attachments(test_runs[0].get("activities", []))
    require(len(run_attachments) == 3, "Test Case run must have exactly three attachments")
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
        require(isinstance(lifetime, str) and lifetime.replace(" ", "").lower() == "keepalways",
                "activity attachment is not keepAlways")
        identifier = attachment.get("uuid")
        try:
            canonical_uuid = str(uuid.UUID(exact_string(identifier, "attachment uuid")))
        except ValueError as error:
            raise ExportError("invalid activity attachment UUID") from error
        attachment["canonical_uuid"] = canonical_uuid
        attachment["decorated_name"] = decorated_name
        by_name[logical_name] = attachment
    require(set(by_name) == ATTACHMENT_NAMES, "activity attachments are incomplete")
    return test_id, by_name


def export_attachments(xcresult: Path, raw_dir: Path, test_id: str,
                       activity_by_name: dict[str, dict]) -> dict[str, Path]:
    subprocess.run(
        ["xcrun", "xcresulttool", "export", "attachments", "--path", str(xcresult),
         "--output-path", str(raw_dir), "--test-id", test_id],
        check=True,
    )
    manifest_path = raw_dir / "manifest.json"
    regular_file(manifest_path, "xcresult attachment manifest")
    groups = strict_json(bounded_read(manifest_path, 1 * 1_024 * 1_024,
                                      "xcresult attachment manifest"),
                         "xcresult attachment manifest")
    require(isinstance(groups, list), "xcresult attachment manifest must be an array")
    groups = [group for group in groups if isinstance(group, dict) and
              group.get("testIdentifier") == test_id]
    require(len(groups) == 1, "expected one exact test attachment group")
    attachments = groups[0].get("attachments")
    require(isinstance(attachments, list), "attachment group is invalid")
    require(len(attachments) == 3, "APP111 test must attach exactly three artifacts")

    found: dict[str, Path] = {}
    for item in attachments:
        require(isinstance(item, dict), "xcresult attachment must be an object")
        suggested = item.get("suggestedHumanReadableName")
        exported_name = item.get("exportedFileName")
        require(item.get("isAssociatedWithFailure") is False,
                "APP111 attachment must not be associated with a failure")
        require(isinstance(suggested, str), "attachment suggested name is missing")
        require(isinstance(exported_name, str) and Path(exported_name).name == exported_name,
                "unsafe exported attachment filename")
        matched_name: str | None = None
        for logical_name, activity in activity_by_name.items():
            if suggested == activity["decorated_name"]:
                matched_name = logical_name
                break
        require(matched_name is not None and matched_name not in found,
                "decorated attachment name is unexpected or duplicated")
        activity_uuid = activity_by_name[matched_name]["canonical_uuid"]
        try:
            exported_uuid = str(uuid.UUID(Path(exported_name).stem))
        except ValueError as error:
            raise ExportError("exported attachment filename stem is not its UUID") from error
        require(exported_uuid == activity_uuid, "activity/exported attachment UUID mismatch")
        source = raw_dir / exported_name
        regular_file(source, f"attachment {matched_name}")
        require(source.resolve().parent == raw_dir.resolve(), "attachment escaped raw export directory")
        found[matched_name] = source
    require(set(found) == ATTACHMENT_NAMES, "required APP111 attachments are incomplete")
    require(set(os.listdir(raw_dir)) == {"manifest.json", *(path.name for path in found.values())},
            "raw export directory contains unexpected files")
    return found


def parse_multipart(body: bytes, boundary: str) -> list[dict[str, object]]:
    delimiter = b"--" + boundary.encode("ascii")
    chunks = body.split(delimiter)
    require(len(chunks) >= 4 and chunks[0] == b"" and chunks[-1] == b"--\r\n",
            "multipart framing or closing boundary is invalid")
    parts: list[dict[str, object]] = []
    disposition_re = re.compile(
        rb'^Content-Disposition: form-data; name="([A-Za-z0-9_-]+)"'
        rb'(?:; filename="([A-Za-z0-9_.-]+)")?$'
    )
    for chunk in chunks[1:-1]:
        require(chunk.startswith(b"\r\n") and chunk.endswith(b"\r\n"),
                "multipart part does not use exact CRLF framing")
        framed = chunk[2:-2]
        header_blob, separator, payload = framed.partition(b"\r\n\r\n")
        require(separator == b"\r\n\r\n", "multipart part lacks header terminator")
        lines = header_blob.split(b"\r\n")
        require(len(lines) == 2, "multipart part must have exactly two headers")
        match = disposition_re.fullmatch(lines[0])
        require(match is not None, "invalid multipart Content-Disposition")
        require(lines[1].startswith(b"Content-Type: "), "invalid multipart Content-Type")
        parts.append({
            "name": match.group(1).decode("ascii"),
            "filename": match.group(2).decode("ascii") if match.group(2) else None,
            "content_type": lines[1][len(b"Content-Type: "):].decode("ascii"),
            "data": payload,
        })
    return parts


def validate_producer(producer: object, body: bytes, content_type_data: bytes) -> dict:
    producer = exact_keys(producer, {
        "artifact_kind", "generation_path", "synthetic_fixture", "contract", "request",
        "context", "manifest", "frames", "counts", "capture"
    }, "producer_meta")
    require(producer["artifact_kind"] == "AppSyntheticMultipartProducerV1",
            "unexpected producer artifact kind")
    require(producer["generation_path"] == GENERATION_PATH, "generation path mismatch")

    synthetic = exact_keys(producer["synthetic_fixture"], {
        "kind", "source_identity", "jpeg_count", "width", "height"
    }, "synthetic_fixture")
    require(synthetic == {
        "kind": "SOLID_COLOR_JPEG", "source_identity": "PHOTO_LIBRARY_TEST",
        "jpeg_count": 2, "width": 20, "height": 20
    }, "synthetic fixture contract mismatch")

    contract = exact_keys(producer["contract"], {
        "contract_id", "processing_profile_id", "processing_profile_sha256",
        "algorithm_source_sha256", "result_schema_sha256", "profile_max_result_bytes",
        "principal_id", "service_scope_id"
    }, "contract")
    expected_contract = {
        "contract_id": "diary_one_jobs_draft_v0.2",
        "processing_profile_id": "be005_r2_v163_fixture_v1",
        "processing_profile_sha256": "4c64b0eb3150a0a107a440df607b7be0c13c9bb6eab6ef77091e2233a5c7d7d0",
        "algorithm_source_sha256": "f27855e67c4aca3b010c012a66ea0bf1ec2b4c6018d1b8800c6d26245b9bc138",
        "result_schema_sha256": "10f8c36cc0548873cc7a1c88cd8216da167fbb6f05ac9bd83768f61729679b13",
        "profile_max_result_bytes": 1_048_576,
        "principal_id": "be005-fixture-principal-001",
        "service_scope_id": "be005-r2-fixture-scope-001",
    }
    require(contract == expected_contract, "contract identity mismatch")

    request = exact_keys(producer["request"], {
        "method", "path", "body_file", "body_sha256", "body_bytes",
        "content_type_file", "content_type_sha256", "content_type_bytes",
        "content_length", "boundary", "client_attempt_id"
    }, "request")
    require(request["method"] == "POST" and request["path"] == "/v1/jobs",
            "request route mismatch")
    require(request["body_file"] == "request.multipart" and
            request["content_type_file"] == "content_type.txt", "request filenames mismatch")
    require(SHA_RE.fullmatch(exact_string(request["body_sha256"], "request.body_sha256")) is not None,
            "invalid body SHA-256")
    require(request["body_sha256"] == sha256(body), "request body SHA-256 mismatch")
    require(exact_int(request["body_bytes"], "request.body_bytes", 1) == len(body),
            "request body byte count mismatch")
    require(exact_int(request["content_length"], "request.content_length", 1) == len(body),
            "Content-Length mismatch")
    require(request["content_type_sha256"] == sha256(content_type_data),
            "content type SHA-256 mismatch")
    require(exact_int(request["content_type_bytes"], "request.content_type_bytes", 1) ==
            len(content_type_data), "content type byte count mismatch")
    attempt = exact_string(request["client_attempt_id"], "request.client_attempt_id")
    try:
        require(str(uuid.UUID(attempt)) == attempt, "client attempt ID is not lowercase canonical UUID")
    except ValueError as error:
        raise ExportError("invalid client attempt UUID") from error

    require(b"\r" not in content_type_data and b"\n" not in content_type_data,
            "content_type.txt must not contain a newline")
    try:
        content_type = content_type_data.decode("ascii")
    except UnicodeDecodeError as error:
        raise ExportError("content_type.txt must be ASCII") from error
    prefix = "multipart/form-data; boundary="
    require(content_type.startswith(prefix), "invalid multipart content type")
    boundary = content_type[len(prefix):]
    require(content_type == prefix + boundary and BOUNDARY_RE.fullmatch(boundary) is not None,
            "invalid multipart boundary")
    require(request["boundary"] == boundary, "metadata boundary mismatch")

    context_meta = exact_keys(producer["context"], {"sha256", "bytes"}, "context")
    manifest_meta = exact_keys(producer["manifest"], {"relative_path", "sha256", "bytes"}, "manifest")
    require(manifest_meta["relative_path"] == "bundle.json", "manifest path mismatch")
    frames_meta = producer["frames"]
    require(isinstance(frames_meta, list), "frames must be an array")
    for index, frame in enumerate(frames_meta):
        exact_keys(frame, {"frame_id", "relative_path", "sha256", "bytes"}, f"frames[{index}]")

    parts = parse_multipart(body, boundary)
    require(len(parts) >= 2, "multipart must contain context and manifest")
    context_part, manifest_part = parts[0], parts[1]
    require(context_part["name"] == "request_context" and context_part["filename"] is None and
            context_part["content_type"] == "application/json", "request_context part mismatch")
    require(manifest_part["name"] == "manifest" and manifest_part["filename"] == "bundle.json" and
            manifest_part["content_type"] == "application/json", "manifest part mismatch")
    context_data = context_part["data"]
    manifest_data = manifest_part["data"]
    require(context_meta["sha256"] == sha256(context_data) and
            exact_int(context_meta["bytes"], "context.bytes", 1) == len(context_data),
            "request_context byte binding mismatch")
    require(manifest_meta["sha256"] == sha256(manifest_data) and
            exact_int(manifest_meta["bytes"], "manifest.bytes", 1) == len(manifest_data),
            "manifest byte binding mismatch")

    context_json = strict_json(context_data, "wire request_context")
    manifest_json = strict_json(manifest_data, "wire manifest")
    context_json = exact_keys(context_json, {
        "contract_id", "principal_id", "service_scope_id", "client_attempt_id",
        "algorithm_source_sha256", "processing_profile_id", "manifest_sha256", "parts"
    }, "wire request_context")
    require(context_json["client_attempt_id"] == attempt, "context attempt ID mismatch")
    for key in ("contract_id", "principal_id", "service_scope_id", "algorithm_source_sha256",
                "processing_profile_id"):
        require(context_json[key] == contract[key], f"context {key} mismatch")
    require(context_json["manifest_sha256"] == manifest_meta["sha256"],
            "context manifest SHA-256 mismatch")

    require(isinstance(manifest_json, dict) and isinstance(manifest_json.get("assets"), list),
            "manifest assets missing")
    manifest_frames: list[dict] = []
    for asset in manifest_json["assets"]:
        require(isinstance(asset, dict) and isinstance(asset.get("frames"), list),
                "manifest asset frames missing")
        require(asset.get("original_width") == 20 and asset.get("original_height") == 20 and
                asset.get("original_included") is False, "manifest synthetic original mismatch")
        manifest_frames.extend(asset["frames"])
    require(len(manifest_json["assets"]) == 2 and len(manifest_frames) == 2 and
            len(frames_meta) == 2 and len(parts) == 4,
            "APP111 requires exactly two assets, two frames, and four multipart parts")
    expected_inventory = {
        "bundle.json": {"sha256": sha256(manifest_data), "byte_count": len(manifest_data)}
    }
    frame_ids: set[str] = set()
    frame_paths: set[str] = set()
    for index, (declared, metadata, wire) in enumerate(zip(manifest_frames, frames_meta, parts[2:])):
        require(isinstance(declared, dict), f"manifest frame {index} must be an object")
        frame_id = declared.get("frame_id")
        relative_path = declared.get("relative_path")
        declared_sha = declared.get("sha256")
        require(metadata["frame_id"] == frame_id and metadata["relative_path"] == relative_path and
                metadata["sha256"] == declared_sha, f"frame {index} metadata mismatch")
        require(isinstance(frame_id, str) and frame_id != "" and frame_id not in frame_ids,
                f"frame {index} ID is missing or duplicated")
        require(isinstance(relative_path, str) and relative_path != "bundle.json" and
                relative_path not in frame_paths,
                f"frame {index} path is missing, reserved, or duplicated")
        frame_ids.add(frame_id)
        frame_paths.add(relative_path)
        frame_data = wire["data"]
        require(wire["name"] == frame_id and wire["filename"] == f"{frame_id}.jpg" and
                wire["content_type"] == "image/jpeg", f"frame {index} MIME headers mismatch")
        require(SHA_RE.fullmatch(exact_string(declared_sha, f"frame {index} SHA-256")) is not None and
                sha256(frame_data) == declared_sha, f"frame {index} byte hash mismatch")
        require(exact_int(metadata["bytes"], f"frames[{index}].bytes", 1) == len(frame_data),
                f"frame {index} byte count mismatch")
        require(frame_data.startswith(b"\xff\xd8") and frame_data.endswith(b"\xff\xd9"),
                f"frame {index} is not a complete JPEG")
        expected_inventory[relative_path] = {"sha256": declared_sha, "byte_count": len(frame_data)}

    wire_inventory = context_json["parts"]
    require(isinstance(wire_inventory, list), "context parts must be an array")
    require(len(wire_inventory) == 3, "APP111 requires exactly three input inventory parts")
    require([item.get("relative_path") for item in wire_inventory] ==
            sorted(expected_inventory, key=lambda value: value.encode("utf-8")),
            "context inventory is not UTF-8 path sorted")
    for item in wire_inventory:
        item = exact_keys(item, {"relative_path", "sha256", "byte_count"}, "context part")
        expected = expected_inventory.get(item["relative_path"])
        require(expected is not None and item["sha256"] == expected["sha256"] and
                item["byte_count"] == expected["byte_count"], "context part binding mismatch")

    counts = exact_keys(producer["counts"], {
        "asset_count", "frame_count", "input_part_count", "multipart_part_count"
    }, "counts")
    require(counts == {
        "asset_count": 2,
        "frame_count": 2,
        "input_part_count": 3,
        "multipart_part_count": 4,
    }, "APP111 exact count contract mismatch")

    capture = exact_keys(producer["capture"], {
        "transport", "request_sequence", "get_count", "post_count", "user_media_used",
        "network_performed", "credentials_exported", "post_response_fabricated"
    }, "capture")
    require(capture["transport"] == "INJECTED_CAPTURE_THEN_THROW_SENTINEL" and
            capture["request_sequence"] == ["GET /v1/service-info", "POST /v1/jobs"] and
            capture["get_count"] == 1 and capture["post_count"] == 1,
            "capture sequence mismatch")
    for key in ("user_media_used", "network_performed", "credentials_exported",
                "post_response_fabricated"):
        exact_bool(capture[key], False, f"capture.{key}")

    forbidden = (b"authorization", b"bearer ", b"cookie", b"app111-local-")
    for artifact_name, artifact in (("request.multipart", body),
                                    ("content_type.txt", content_type_data)):
        lowered = artifact.lower()
        require(not any(value in lowered for value in forbidden),
                f"{artifact_name} contains credential material")
    return producer


def json_bytes(value: object) -> bytes:
    return (json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n").encode("utf-8")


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


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--xcresult", required=True, type=Path)
    parser.add_argument("--run-root", required=True, type=Path)
    parser.add_argument("--generator-commit", required=True)
    arguments = parser.parse_args()

    require(COMMIT_RE.fullmatch(arguments.generator_commit) is not None,
            "generator commit must be 40 lowercase hexadecimal characters")
    run_root = canonical_existing_dir(arguments.run_root, "run root")
    xcresult = canonical_existing_dir(arguments.xcresult, "xcresult")
    repo = canonical_existing_dir(Path(__file__).resolve().parent.parent, "repository")
    verify_repo(repo, arguments.generator_commit)
    try:
        xcresult.relative_to(run_root)
    except ValueError as error:
        raise ExportError("xcresult must be inside the unique run root") from error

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
    producer = validate_producer(producer_json, body, content_type_data)

    meta = {
        "artifact_kind": "AppSyntheticMultipartHandoffV1",
        "fixture_only": True,
        "generator_commit": arguments.generator_commit,
        "generation_path": producer["generation_path"],
        "synthetic_fixture": producer["synthetic_fixture"],
        "contract": producer["contract"],
        "request": producer["request"],
        "context": producer["context"],
        "manifest": producer["manifest"],
        "frames": producer["frames"],
        "counts": producer["counts"],
        "capture": producer["capture"],
    }
    exact_keys(meta, {
        "artifact_kind", "fixture_only", "generator_commit", "generation_path",
        "synthetic_fixture", "contract", "request", "context", "manifest", "frames",
        "counts", "capture"
    }, "final meta")
    meta_data = json_bytes(meta)
    lowered_meta = meta_data.lower()
    require(b"authorization" not in lowered_meta and b"bearer " not in lowered_meta and
            b"cookie" not in lowered_meta and b"app111-local-" not in lowered_meta,
            "meta.json contains credential material")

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
        "artifact_kind": "AppSyntheticMultipartHandoffInventoryV1",
        "complete": True,
        "self_excluding": True,
        "files": inventory_files,
    }
    inventory_data = json_bytes(inventory)

    os.mkdir(handoff, mode=0o700)
    try:
        write_exclusive(handoff / "request.multipart", body)
        write_exclusive(handoff / "content_type.txt", content_type_data)
        write_exclusive(handoff / "meta.json", meta_data)
        write_exclusive(handoff / "inventory.json", inventory_data)
        require(set(os.listdir(handoff)) == FINAL_NAMES, "handoff must contain exactly four files")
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
        require(reread == file_data, "written handoff bytes differ from validated input bytes")
        written_inventory = bounded_read(handoff / "inventory.json", 32 * 1_024,
                                         "written inventory.json")
        require(written_inventory == inventory_data,
                "written inventory differs from the validated inventory bytes")
        require(strict_json(written_inventory, "written inventory.json") == inventory,
                "written inventory does not describe the handoff bytes")
        verify_repo(repo, arguments.generator_commit)
    except Exception:
        shutil.rmtree(handoff)
        raise

    print(f"handoff={handoff}")
    print(f"generator_commit={arguments.generator_commit}")
    print(f"inventory_sha256={sha256(inventory_data)}")
    print(f"request_sha256={sha256(body)}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (ExportError, subprocess.CalledProcessError) as error:
        print(f"APP111 EXPORT FAILED: {error}", file=sys.stderr)
        raise SystemExit(1)
