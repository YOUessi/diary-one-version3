"""Final polling payload stays below the native 16 MiB decoder boundary."""
import asyncio
import uuid
from types import SimpleNamespace
from unittest.mock import AsyncMock

from bff.routes.jobs import get_job
from dev_lite import app as dev
from shared.models import JobStatus
from shared.quota import CallerIdentity
from shared import result_size


def identity():
    return CallerIdentity("email:user@example.com", "user@example.com", "session")


def test_oversized_admitted_result_becomes_bounded_failure(monkeypatch):
    monkeypatch.setattr(result_size, "MAX_PUBLIC_JOB_RESULT_BYTES", 512)
    result = {"delivery_state": "READY_PRIMARY_COPY", "payload": "x" * 1024}
    envelope = {"publish_admit": True, "fail_job": False, "admit_reason": "ok"}
    bounded, receipt = result_size.bound_public_result(result, envelope)
    assert bounded == {"_publish": receipt}
    assert receipt["publish_admit"] is False
    assert receipt["fail_job"] is True
    assert receipt["admit_reason"] == "public_result_too_large_or_invalid"
    assert result_size.public_result_is_bounded(bounded)


def test_production_polling_quarantines_legacy_oversized_result(monkeypatch):
    monkeypatch.setattr(result_size, "MAX_PUBLIC_JOB_RESULT_BYTES", 512)
    job = SimpleNamespace(
        id=uuid.uuid4(), owner_email="user@example.com", status=JobStatus.succeeded,
        message="complete", day_revision_id="revision", bundle_version="v4",
        result={"payload": "x" * 1024},
    )
    session = SimpleNamespace(get=AsyncMock(return_value=job))
    body = asyncio.run(get_job(str(job.id), session, identity()))
    assert body["status"] == "failed"
    assert "result" not in body and "publish" not in body
    assert "response boundary" in body["message"]


def test_dev_lite_polling_quarantines_legacy_oversized_result(monkeypatch):
    monkeypatch.setattr(result_size, "MAX_PUBLIC_JOB_RESULT_BYTES", 512)
    job_id = str(uuid.uuid4())
    monkeypatch.setattr(dev, "_hydrate_job_from_disk", lambda _job_id: {
        "job_id": job_id, "owner_email": "user@example.com", "status": "succeeded",
        "message": "complete", "day_revision_id": "revision",
        "result": {"payload": "x" * 1024},
    })
    body = asyncio.run(dev.get_job(job_id, identity()))
    assert body["status"] == "failed"
    assert "result" not in body and "publish" not in body
    assert "response boundary" in body["message"]
