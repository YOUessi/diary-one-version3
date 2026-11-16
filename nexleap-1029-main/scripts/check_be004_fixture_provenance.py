#!/usr/bin/env python3
"""Read-only APP103 gate: verify the archived BE004 JSON subset without backend access.

Resource filenames are flattened for Xcode; every body must remain byte-identical.
This checks 38 JSON resources, not the omitted JPEGs, HTTP delivery or model quality.
No source artifact is re-encoded, changed, executed or sent over a network.
"""

import hashlib
import json
from pathlib import Path
import sys


MANIFEST_SHA256 = "630c36b6679317a7eee3c1e50a7cbf299b1edce663e69d0a1edec49bf3e05069"
PROFILE_SHA256 = "6a31b385ce10eb5eb682039e14d06aea7f98437a9b924389f03ce821a91c23e7"
SCENARIOS = {
    "visible", "partial_delivery", "all_copy_blocked", "partial_perception_blocked",
    "all_perception_blocked", "empty", "highlight", "fallback", "soft_length_retained",
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify():
    root = Path(__file__).resolve().parent.parent / "DiaryOneTests" / "ResearchFixtures"
    receipts = []

    def read(name, expected_hash, expected_bytes=None, original_path=None):
        path = root / name
        require(path.is_file() and not path.is_symlink(), "Missing or linked resource: " + name)
        data = path.read_bytes()
        digest = hashlib.sha256(data).hexdigest()
        require(digest == expected_hash, "Changed original bytes: " + name)
        require(expected_bytes is None or len(data) == expected_bytes, "Wrong byte count: " + name)
        receipts.append({"resource": name, "original_path": original_path,
                         "bytes": len(data), "sha256": digest})
        return data

    manifest = json.loads(read("BE004_manifest.json", MANIFEST_SHA256, original_path="manifest.json"))
    read("BE004_profile.json", PROFILE_SHA256,
         original_path="07_Cloud_Backend/contracts/processing_profiles/be004_r2_v163_fixture_v1.json")
    scenarios = [entry["scenario"] for entry in manifest["scenarios"]]
    require(len(scenarios) == 9 and set(scenarios) == SCENARIOS, "Unexpected scenario inventory")
    files = {entry["path"]: entry for entry in manifest["files"]}
    require(len(files) == len(manifest["files"]), "Repeated original manifest path")
    for scenario in sorted(SCENARIOS):
        for kind in ("bundle", "context", "result", "exchange"):
            source = scenario + "/" + kind + ".json"
            entry = files[source]
            read("BE004_" + scenario + "_" + kind + ".json", entry["sha256"], entry["bytes"], source)
    expected = {entry["resource"] for entry in receipts}
    actual = {path.name for path in root.glob("BE004_*.json")}
    require(expected == actual and len(receipts) == 38, "Unexpected bundled JSON inventory")
    return {"artifact_kind": "APP103_BE004_ORIGINAL_JSON_PROVENANCE", "status": "PASS",
            "scope": "38_ORIGINAL_JSON_RESOURCES_ONLY_NOT_HTTP_OR_UPLOAD_ACCEPTANCE",
            "manifest_sha256": MANIFEST_SHA256, "profile_sha256": PROFILE_SHA256,
            "resource_count": len(receipts), "files": receipts}


if __name__ == "__main__":
    try:
        print(json.dumps(verify(), indent=2, ensure_ascii=False))
    except (ValueError, KeyError, OSError, TypeError) as error:
        print("BE004 provenance gate failed: " + str(error), file=sys.stderr)
        sys.exit(1)
