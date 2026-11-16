#!/usr/bin/env python3
"""APP105 read-only gate for the exact BE005 and shared V0.2 JSON subset.

Does not read JPEGs, multipart bodies, credentials, source media or a backend checkout.
Invalid JSON examples are hashed as bytes, never decoded and regenerated.
"""

import hashlib
import json
from pathlib import Path
import sys


MANIFEST_SHA256 = "6b7fc4e6c31bf348d00edc7031cdc18eb62bb22977c14e6882e8067268e1afe9"
PROFILE_SHA256 = "4c64b0eb3150a0a107a440df607b7be0c13c9bb6eab6ef77091e2233a5c7d7d0"
SHARED_SHA256 = "c052d1f1bee86ba86ff81a6b2a1c8495a8e3a62671e4ff562d74a7f171a1ac6b"
SCENARIOS = {
    "visible", "partial_delivery", "all_copy_blocked", "partial_perception_blocked",
    "all_perception_blocked", "empty", "highlight", "fallback", "soft_length_retained",
}
RESPONSES = {"service_info", "post_202", "attempt", "queued_job", "result_not_ready",
             "completed_job", "replay_200"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify():
    root = Path(__file__).resolve().parent.parent / "DiaryOneTests" / "ResearchFixtures"
    receipts = []

    def read(name, digest, length=None, original_path=None):
        path = root / name
        require(path.is_file() and not path.is_symlink(), "Missing or linked resource: " + name)
        data = path.read_bytes()
        require(hashlib.sha256(data).hexdigest() == digest, "Changed original bytes: " + name)
        require(length is None or len(data) == length, "Wrong byte count: " + name)
        receipts.append({"resource": name, "original_path": original_path,
                         "bytes": len(data), "sha256": digest})
        return data

    manifest = json.loads(read("BE005_manifest.json", MANIFEST_SHA256, original_path="BE005/exchange/manifest.json"))
    read("BE005_profile.json", PROFILE_SHA256,
         original_path="07_Cloud_Backend/contracts/processing_profiles/be005_r2_v163_fixture_v1.json")
    shared = json.loads(read("V02ServiceInfo_manifest.json", SHARED_SHA256,
                            original_path="07_Cloud_Backend/contracts/fixtures/service_info_v0.2/SHA256SUMS.json"))
    scenarios = [entry["scenario"] for entry in manifest["scenarios"]]
    require(len(scenarios) == 9 and set(scenarios) == SCENARIOS, "Unexpected scenario inventory")
    files = {entry["path"]: entry for entry in manifest["files"]}
    require(len(files) == len(manifest["files"]) == 132, "Unexpected original manifest inventory")
    for scenario in sorted(SCENARIOS):
        names = [kind + ".json" for kind in ("bundle", "context", "result", "exchange")]
        names += ["responses/" + response + ".json" for response in sorted(RESPONSES)]
        for name in names:
            source = scenario + "/" + name
            entry = files[source]
            read("BE005_" + source.replace("/", "_"), entry["sha256"], entry["bytes"], source)
    require(len(shared["files"]) == 24, "Unexpected shared case inventory")
    for entry in shared["files"]:
        source = entry["path"]
        name = "valid.json" if source == "service_info.valid.json" else source.replace("/", "_")
        read("V02ServiceInfo_" + name, entry["sha256"], entry["bytes"], "service_info_v0.2/" + source)
    expected = {entry["resource"] for entry in receipts}
    actual = {path.name for prefix in ("BE005_", "V02ServiceInfo_") for path in root.glob(prefix + "*.json")}
    require(expected == actual and len(receipts) == 126, "Unexpected bundled JSON inventory")
    return {"artifact_kind": "APP105_BE005_SHARED_AND_ORIGINAL_JSON_PROVENANCE", "status": "PASS",
            "scope": "126_ORIGINAL_JSON_RESOURCES_ONLY_NOT_HTTP_OR_UPLOAD_ACCEPTANCE",
            "backend_commit": "4cb36e713a3caec476c8ced15e88a0794099abd1",
            "manifest_sha256": MANIFEST_SHA256, "profile_sha256": PROFILE_SHA256,
            "shared_fixture_manifest_sha256": SHARED_SHA256,
            "resource_count": len(receipts), "files": receipts}


if __name__ == "__main__":
    try:
        print(json.dumps(verify(), indent=2, ensure_ascii=False))
    except (ValueError, KeyError, OSError, TypeError) as error:
        print("BE005 provenance gate failed: " + str(error), file=sys.stderr)
        sys.exit(1)
