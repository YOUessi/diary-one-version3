#!/usr/bin/env python3
"""Pinned Cloud 005 -> App fixtures. No listener, worker, model, or real secrets.

Default: verify bundled original bytes, no Cloud checkout required.
--cloud-repo PATH: also reproduce through exact committed Cloud service code.
--export DIRECTORY: generate synthetic fixtures there (requires --cloud-repo).
Use Python 3.12+ with cryptography for reproduction; never import a live checkout.
"""

import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile

CLOUD_COMMIT = "56d941fdc9fe58bf9973ff811c87fa6743e27ef7"
ARCHIVE_SHA256 = "66032751d79cd292970440cc8852a9178b63621870cb09ba83c0b7baf4e6ed19"
MANIFEST_SHA256 = "05f2b8188fe599c53a04a1dc54478ca9b3bd59a188c7c8c6866466817bfa5d01"
NAMES = {"Cloud005_service_info.json", "Cloud005_service_info_occupied.json", "Cloud005_identity.json"}

# This runs inside the verified archive, with isolated synthetic state. The POST
# is process-local, used only to obtain the real non-accepting service-info state.
# No request body, snapshot, token, UUID or model result is exported.
PRODUCER = r'''
import json
import socket
from unittest.mock import patch
from diary_one_cloud import config
from diary_one_cloud.json_codec import canonical_bytes
from diary_one_cloud.service import JobService
from diary_one_cloud.snapshot import EncryptedSnapshot
from diary_one_cloud.store import JobStore
from tests.helpers import Fixture, headers, multipart

def forbidden(*args, **kwargs):
    raise AssertionError("network forbidden in Cloud005 fixture export")

with patch.object(socket, "socket", forbidden), patch.object(socket, "create_connection", forbidden):
    fixture = Fixture.make()
    try:
        store = JobStore(EncryptedSnapshot(fixture.config.snapshot_path, fixture.config.snapshot_key))
        service = JobService(fixture.config, store)
        fresh = service.handle("GET", "/v1/service-info", headers())
        assert fresh.status == 200 and not fixture.config.snapshot_path.exists()
        body, content_type = multipart()
        admission = service.handle("POST", "/v1/jobs", headers(content_type), body)
        assert admission.status == 202
        occupied = service.handle("GET", "/v1/service-info", headers())
        assert occupied.status == 200 and not json.loads(occupied.body)["accepting_jobs"]
        identity = {name: getattr(config, name) for name in (
            "CONTRACT_ID", "PRINCIPAL_ID", "SERVICE_SCOPE_ID", "PROCESSING_PROFILE_ID",
            "QWEN_COMPATIBILITY_PROFILE_ID", "DEPLOYMENT_ID", "ALGORITHM_SOURCE_SHA256",
            "RESULT_SCHEMA_SHA256", "PROVIDER", "MODEL", "MAX_RESULT_BYTES")}
        print(json.dumps({
            "Cloud005_service_info.json": fresh.body.decode("utf-8"),
            "Cloud005_service_info_occupied.json": occupied.body.decode("utf-8"),
            "Cloud005_identity.json": canonical_bytes(identity).decode("utf-8"),
        }, sort_keys=True))
    finally:
        fixture.close()
'''


def digest(data):
    return hashlib.sha256(data).hexdigest()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def produce(repo):
    raw = subprocess.check_output(["git", "-C", str(repo), "archive", "--format=tar",
                                   "--prefix=" + CLOUD_COMMIT + "/", CLOUD_COMMIT])
    require(digest(raw) == ARCHIVE_SHA256, "Pinned Cloud archive changed")
    with tempfile.TemporaryDirectory(prefix="DiaryOneCloud005Contract-") as temporary:
        root = Path(temporary)
        archive = root / "source.tar"
        archive.write_bytes(raw)
        with tarfile.open(archive) as source:
            source.extractall(root / "source", filter="data")
        source_root = root / "source" / CLOUD_COMMIT
        # -I ignores user Python paths; only this verified archive is added.
        bootstrap = "import sys;sys.path[:0]=" + repr([str(source_root / "src"), str(source_root)]) + ";" + PRODUCER
        output = subprocess.check_output([sys.executable, "-I", "-B", "-c", bootstrap], cwd=source_root)
    resources = {name: data.encode("utf-8") for name, data in json.loads(output).items()}
    require(set(resources) == NAMES, "Unexpected producer output")
    manifest = {
        "kind": "APP_CLOUD_005_ORIGINAL_SERVICE_INFO_AND_EXECUTION_IDENTITY",
        "cloud_commit": CLOUD_COMMIT,
        "cloud_archive_sha256": ARCHIVE_SHA256,
        "scope": "OFFLINE_CONTRACT_ONLY_NOT_LIVE_HTTP_OR_RESULT_ACCEPTANCE",
        "files": [{"name": name, "bytes": len(resources[name]), "sha256": digest(resources[name])}
                  for name in sorted(resources)],
    }
    resources["Cloud005_manifest.json"] = (json.dumps(manifest, indent=2, sort_keys=True) + "\n").encode()
    return resources


def verify(root):
    manifest_raw = (root / "Cloud005_manifest.json").read_bytes()
    require(digest(manifest_raw) == MANIFEST_SHA256, "Pinned manifest changed")
    manifest = json.loads(manifest_raw)
    require(manifest["cloud_commit"] == CLOUD_COMMIT and manifest["cloud_archive_sha256"] == ARCHIVE_SHA256,
            "Wrong source pin")
    require(len(manifest["files"]) == 3 and {item["name"] for item in manifest["files"]} == NAMES,
            "Wrong resource inventory")
    resources = {"Cloud005_manifest.json": manifest_raw}
    for item in manifest["files"]:
        path = root / item["name"]
        require(path.is_file() and not path.is_symlink(), "Missing or linked resource")
        raw = path.read_bytes()
        require(len(raw) == item["bytes"] and digest(raw) == item["sha256"], "Changed resource: " + item["name"])
        resources[item["name"]] = raw
    require({p.name for p in root.glob("Cloud005_*.json")} == set(resources), "Unexpected Cloud005 resource")
    return resources


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cloud-repo", type=Path)
    parser.add_argument("--export", type=Path)
    args = parser.parse_args()
    if args.export:
        require(args.cloud_repo is not None, "Export requires a pinned source repository")
        resources = produce(args.cloud_repo)
        args.export.mkdir(parents=True, exist_ok=True)
        for name, raw in resources.items():
            # Never overwrite an accepted fixture silently.
            with (args.export / name).open("xb") as destination:
                destination.write(raw)
        print("Exported four synthetic contract resources; manifest_sha256=" + digest(resources["Cloud005_manifest.json"]))
        return
    root = Path(__file__).resolve().parent.parent / "DiaryOneTests" / "ResearchFixtures"
    resources = verify(root)
    if args.cloud_repo:
        require(resources == produce(args.cloud_repo), "Cloud reproduction differs from App fixtures")
    print(json.dumps({"status": "PASS", "cloud_commit": CLOUD_COMMIT,
                      "resource_count": len(resources), "cloud_reproduced": args.cloud_repo is not None,
                      "manifest_sha256": MANIFEST_SHA256}, sort_keys=True))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        print("Cloud005 contract gate failed: " + str(error), file=sys.stderr)
        sys.exit(1)
