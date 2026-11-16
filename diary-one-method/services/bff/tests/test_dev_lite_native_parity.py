"""Native contract parity for the single-node Dev Lite integration server."""
import asyncio
import json
import uuid
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest
from fastapi import HTTPException
from starlette.requests import Request
from algorithm_transport_fakes import StreamableClient

from dev_lite import app as dev
from dev_lite.account_lifecycle import DevDeletionReceiptStore
from shared.native_algorithm_contract import POLICY, PREVIEW_PATH, REVISION, SCHEMA
from shared.otp import OtpStore
from shared.quota import CallerIdentity, DailyQuotaStore
from shared.sessions import SessionStore
from shared.upload_capacity import public_limits


def algorithm_health(**changes):
    value = {
        "modelReady": True,
        "editorPolicy": POLICY,
        "editorRevision": REVISION,
        "previewPath": PREVIEW_PATH,
        "schemaVersion": SCHEMA,
        "uploadCapacity": public_limits(),
    }
    value.update(changes)
    return value


def request(method="POST", path="/", **headers):
    raw = [(name.replace("_", "-").lower().encode("ascii"), value.encode("ascii"))
           for name, value in headers.items()]
    return Request({"type": "http", "method": method, "path": path,
                    "query_string": b"", "headers": raw})


def install_runtime(monkeypatch, tmp_path):
    data = tmp_path / "data"
    jobs = data / "jobs"
    jobs.mkdir(parents=True)
    sessions = SessionStore(data / "sessions.json")
    otp = OtpStore(data / "otp.json")
    quota = DailyQuotaStore(data / "quota.json")
    receipts = DevDeletionReceiptStore(data / "deletion_receipts.json")
    monkeypatch.setattr(dev, "DATA", data)
    monkeypatch.setattr(dev, "JOBS_DIR", jobs)
    monkeypatch.setattr(dev, "_sessions", sessions)
    monkeypatch.setattr(dev, "_otp_service", SimpleNamespace(store=otp))
    monkeypatch.setattr(dev, "_quota", quota)
    monkeypatch.setattr(dev, "_deletion_receipts", receipts)
    monkeypatch.setattr(dev, "_jobs", {})
    monkeypatch.setattr(dev, "_revision_index", {})
    monkeypatch.setattr(dev, "_process_sem", asyncio.Semaphore(2))
    monkeypatch.setattr(dev, "_account_lock", asyncio.Lock())
    return data, jobs, sessions, otp, quota, receipts


def test_health_matches_native_contract_without_nested_algorithm_detail(monkeypatch):
    monkeypatch.setattr(dev, "_x02_health", AsyncMock(return_value=(True, algorithm_health())))
    monkeypatch.setattr(dev, "get_embedder", lambda: None)
    monkeypatch.setattr(dev, "mobileclip_status", lambda: {"ready": True})
    monkeypatch.setattr(dev, "_process_sem", asyncio.Semaphore(2))
    body = asyncio.run(dev.health())
    assert body["x02"]["reachable"] is True
    assert body["x02"]["editorRevision"] == REVISION
    assert "detail" not in body["x02"]
    assert body["upload_capacity"] == public_limits()
    assert body["worker"]["available"] is True
    assert body["recap_capacity"] == {"version": "NATIVE_RECAP_V2", "max_slides": 30}


@pytest.mark.parametrize("detail,expected", [
    (algorithm_health(), (200, "ready", True)),
    (algorithm_health(editorRevision="old"), (503, "not_ready", False)),
    (algorithm_health(uploadCapacity={"version": "NATIVE_SINGLE_JOB_V1"}),
     (503, "not_ready", False)),
])
def test_readiness_requires_exact_algorithm_and_capacity(monkeypatch, tmp_path, detail, expected):
    install_runtime(monkeypatch, tmp_path)
    monkeypatch.setattr(dev, "_x02_health", AsyncMock(return_value=(True, detail)))
    response = asyncio.run(dev.readiness())
    body = json.loads(response.body)
    assert (response.status_code, body["status"], body["checks"]["algorithm"]) == expected
    assert body["checks"]["database"] is True
    assert body["checks"]["storage"] is True
    assert body["checks"]["worker"] is True


def test_session_restore_and_logout_keep_other_device(monkeypatch, tmp_path):
    _, _, sessions, *_ = install_runtime(monkeypatch, tmp_path)
    sessions.register("phone-one", "user@example.com")
    sessions.register("phone-two", "user@example.com")
    first = asyncio.run(dev.get_session("Bearer phone-one"))
    assert first["mode"] == "authenticated" and uuid.UUID(first["scope_id"])
    assert asyncio.run(dev.logout("Bearer phone-one")) == {"ok": True}
    assert sessions.resolve_email("phone-one") is None
    assert asyncio.run(dev.get_session("Bearer phone-two"))["scope_id"] == first["scope_id"]
    with pytest.raises(HTTPException) as error:
        asyncio.run(dev.get_session("Bearer lab-token"))
    assert error.value.status_code == 401


def test_account_deletion_clears_owned_jobs_and_supports_lost_reply_recovery(monkeypatch, tmp_path):
    data, jobs, sessions, otp, quota, receipts = install_runtime(monkeypatch, tmp_path)
    token, email, secret = "phone-one", "user@example.com", "ab" * 32
    sessions.register(token, email)
    job_id = str(uuid.uuid4())
    job_dir = jobs / job_id
    job_dir.mkdir()
    (job_dir / "result.json").write_text("{}", encoding="utf-8")
    dev._jobs[job_id] = {"job_id": job_id, "day_revision_id": "revision-one",
                         "owner_email": email, "status": "succeeded"}
    dev._revision_index["revision-one"] = job_id
    quota.consume("email:" + email)

    async def scenario():
        await otp.put(email, "123456", 9_999_999_999)
        caller = CallerIdentity("email:" + email, email, "session")
        deletion = request("DELETE", "/v1/account", authorization="Bearer " + token,
                           x_deletion_receipt=secret)
        assert await dev.delete_account(deletion, caller) == {"deleted": True}
        status = await dev.deletion_status(request(path="/v1/account/deletion-status",
                                                   x_deletion_receipt=secret))
        return json.loads(status.body), status.headers

    recovered, headers = asyncio.run(scenario())
    assert recovered == {"deleted": True}
    assert headers["cache-control"] == "no-store"
    assert not job_dir.exists() and job_id not in dev._jobs and "revision-one" not in dev._revision_index
    assert quota.count_today("email:" + email) == 0
    assert sessions.resolve_email(token) is None
    assert asyncio.run(otp.verify(email, "123456")) == ("no_otp_requested",)
    assert receipts.confirmed(secret) is True


def test_account_deletion_refuses_inflight_without_touching_data(monkeypatch, tmp_path):
    _, jobs, sessions, *_ = install_runtime(monkeypatch, tmp_path)
    token, email = "phone-one", "user@example.com"
    sessions.register(token, email)
    job_id = str(uuid.uuid4())
    job_dir = jobs / job_id
    job_dir.mkdir()
    dev._jobs[job_id] = {"job_id": job_id, "day_revision_id": "revision-one",
                         "owner_email": email, "status": "processing"}
    caller = CallerIdentity("email:" + email, email, "session")
    with pytest.raises(HTTPException) as error:
        asyncio.run(dev.delete_account(
            request("DELETE", "/v1/account", authorization="Bearer " + token), caller))
    assert error.value.status_code == 409
    assert job_dir.exists() and sessions.resolve_email(token) == email


class FakeResponse:
    def __init__(self, body, status=200):
        self.body, self.status_code = body, status
        self.is_success = 200 <= status < 300
        self.is_error = not self.is_success
        self.text = json.dumps(body)

    def json(self):
        return self.body

    def raise_for_status(self):
        if self.is_error:
            raise RuntimeError("http error")


class FakeAlgorithmClient(StreamableClient):
    def __init__(self, health):
        self.health = health
        self.gets = []
        self.posts = []

    async def __aenter__(self):
        return self

    async def __aexit__(self, *_):
        return None

    async def get(self, url, **kwargs):
        self.gets.append((url, kwargs.get("timeout")))
        return FakeResponse(self.health)

    async def post(self, url, **_kwargs):
        self.posts.append(url)
        return FakeResponse({"ok": True})


@pytest.mark.parametrize("health,error", [
    (algorithm_health(editorRevision="old"), "X02ContractMismatch"),
    (algorithm_health(uploadCapacity={"version": "NATIVE_SINGLE_JOB_V1"}), "X02CapacityMismatch"),
])
def test_algorithm_mismatch_is_rejected_before_model_post(monkeypatch, tmp_path, health, error):
    client = FakeAlgorithmClient(health)
    monkeypatch.setattr(dev.httpx, "AsyncClient", lambda *args, **kwargs: client)
    (tmp_path / "bundle.json").write_text(json.dumps({"assets": []}), encoding="utf-8")
    with pytest.raises(RuntimeError, match=error):
        asyncio.run(dev._call_x02(tmp_path))
    assert client.posts == []


def test_alternate_advertised_algorithm_path_is_rejected(monkeypatch, tmp_path):
    client = FakeAlgorithmClient(algorithm_health(previewPath="/attacker-or-legacy-path"))
    # A different advertised path fails the exact contract before any model call.
    monkeypatch.setattr(dev.httpx, "AsyncClient", lambda *args, **kwargs: client)
    (tmp_path / "bundle.json").write_text(json.dumps({"assets": []}), encoding="utf-8")
    with pytest.raises(RuntimeError, match="X02ContractMismatch"):
        asyncio.run(dev._call_x02(tmp_path))
    assert client.posts == []


def test_matching_algorithm_uses_frozen_product_preview_path(monkeypatch, tmp_path):
    client = FakeAlgorithmClient(algorithm_health())
    monkeypatch.setattr(dev.httpx, "AsyncClient", lambda *args, **kwargs: client)
    frames = tmp_path / "frames"
    frames.mkdir()
    (frames / "frame-one.jpg").write_bytes(b"test-frame")
    manifest = {"assets": [{"frames": [{"frame_id": "frame-one",
                                          "relative_path": "frames/frame-one.jpg"}]}]}
    (tmp_path / "bundle.json").write_text(json.dumps(manifest), encoding="utf-8")
    assert asyncio.run(dev._call_x02(tmp_path)) == {"ok": True}
    from shared.algorithm_transport import ALGORITHM_HEALTH_TIMEOUT
    assert client.gets == [(dev.settings.x02_base_url.rstrip("/") + "/health",
                            ALGORITHM_HEALTH_TIMEOUT)]
    assert client.posts == [dev.settings.x02_base_url.rstrip("/") + PREVIEW_PATH]


@pytest.mark.parametrize("owner,expected_status,expects_mock", [
    ("user@example.com", "failed", False),
    (None, "succeeded", True),
])
def test_mock_fallback_is_limited_to_unowned_lab_jobs(
    monkeypatch, tmp_path, owner, expected_status, expects_mock,
):
    job_id = str(uuid.uuid4())
    (tmp_path / "bundle.json").write_text(json.dumps({"assets": []}), encoding="utf-8")
    job = {"job_id": job_id, "owner_email": owner, "status": "pending",
           "message": None, "bundle_version": "DIARY_ONE_APP_LIBRARY_BUNDLE_V04",
           "result": None, "error": None}
    monkeypatch.setattr(dev, "_jobs", {job_id: job})
    monkeypatch.setattr(
        dev,
        "settings",
        SimpleNamespace(allow_mock_preview=True, algorithm_contract_mode="native_v08"),
    )
    monkeypatch.setattr(dev, "_call_x02", AsyncMock(side_effect=RuntimeError("algorithm unavailable")))
    monkeypatch.setattr(dev, "validate_stored_bundle", lambda _path: None)
    monkeypatch.setattr(dev, "_persist_job", Mock())

    asyncio.run(dev._process_job_inner(job_id, tmp_path))

    assert job["status"] == expected_status
    assert bool((job.get("result") or {}).get("dev_lite_fallback")) is expects_mock
    if owner:
        assert job["error"] == "algorithm unavailable"


def test_dev_lite_account_polling_quarantines_persisted_mock(monkeypatch, tmp_path):
    _, _, sessions, *_ = install_runtime(monkeypatch, tmp_path)
    token, email, job_id = "phone-one", "user@example.com", str(uuid.uuid4())
    sessions.register(token, email)
    dev._jobs[job_id] = {
        "job_id": job_id, "day_revision_id": "revision-one", "owner_email": email,
        "status": "succeeded", "message": "Mock preview",
        "result": {"dev_lite_fallback": True, "_publish": {"is_mock_fallback": True}},
    }
    body = asyncio.run(dev.get_job(
        job_id, CallerIdentity("email:" + email, email, "session")
    ))
    assert body["status"] == "failed"
    assert body["message"] == "Stored mock preview rejected; regenerate this day"
    assert "result" not in body


def test_dev_lite_lab_polling_cannot_read_account_job(monkeypatch, tmp_path):
    install_runtime(monkeypatch, tmp_path)
    job_id = str(uuid.uuid4())
    dev._jobs[job_id] = {
        "job_id": job_id, "day_revision_id": "revision-one",
        "owner_email": "user@example.com", "status": "succeeded",
        "message": "complete", "result": {"delivery_state": "READY_PRIMARY_COPY"},
    }
    with pytest.raises(HTTPException) as error:
        asyncio.run(dev.get_job(
            job_id, CallerIdentity("lab:api_token", None, "api_token")
        ))
    assert error.value.status_code == 404


def test_dev_lite_lab_polling_retains_unowned_mock(monkeypatch, tmp_path):
    install_runtime(monkeypatch, tmp_path)
    job_id = str(uuid.uuid4())
    dev._jobs[job_id] = {
        "job_id": job_id, "day_revision_id": "revision-one", "owner_email": None,
        "status": "succeeded", "message": "Mock preview",
        "result": {"dev_lite_fallback": True, "_publish": {"is_mock_fallback": True}},
    }
    body = asyncio.run(dev.get_job(
        job_id, CallerIdentity("lab:api_token", None, "api_token")
    ))
    assert body["status"] == "succeeded" and body["result"]["dev_lite_fallback"] is True
