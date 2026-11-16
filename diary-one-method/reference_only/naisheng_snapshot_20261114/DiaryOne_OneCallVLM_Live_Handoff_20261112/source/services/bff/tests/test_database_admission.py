"""Production-wide bounded-work admission leases."""
import asyncio
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import AsyncMock

import pytest
from fastapi import HTTPException
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from bff.routes import day_revisions
from shared.database_admission import DatabaseAdmissionStore
from shared.models import ServiceAdmissionGate, ServiceAdmissionLease


def run(coro):
    return asyncio.run(coro)


def factory():
    engine = create_engine(
        "sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool,
    )
    ServiceAdmissionGate.__table__.create(engine)
    ServiceAdmissionLease.__table__.create(engine)
    return sessionmaker(engine, expire_on_commit=False)


def test_database_admission_limit_is_shared_and_release_is_idempotent():
    sessions = factory()
    first = DatabaseAdmissionStore(sessions, heartbeat_seconds=0)
    second = DatabaseAdmissionStore(sessions, heartbeat_seconds=0)
    one = run(first.acquire("day_revision_submission", limit=1))
    assert one is not None
    assert run(second.acquire("day_revision_submission", limit=1)) is None
    run(one.release())
    run(one.release())
    two = run(second.acquire("day_revision_submission", limit=1))
    assert two is not None
    run(two.release())


def test_database_admission_reclaims_expired_crash_lease():
    sessions = factory()
    store = DatabaseAdmissionStore(sessions, heartbeat_seconds=0)
    abandoned = run(store.acquire("day_revision_submission", limit=1))
    assert abandoned is not None
    with sessions.begin() as db:
        row = db.get(ServiceAdmissionLease, abandoned.lease_id)
        row.expires_at = datetime.now(timezone.utc) - timedelta(seconds=1)
    replacement = run(store.acquire("day_revision_submission", limit=1))
    assert replacement is not None
    assert replacement.lease_id != abandoned.lease_id
    run(replacement.release())


def test_database_admission_renewal_extends_existing_lease_only():
    sessions = factory()
    store = DatabaseAdmissionStore(sessions, heartbeat_seconds=0)
    lease = run(store.acquire("day_revision_submission", limit=1))
    assert lease is not None
    with sessions.begin() as db:
        row = db.get(ServiceAdmissionLease, lease.lease_id)
        row.expires_at = datetime.now(timezone.utc) + timedelta(seconds=1)
    assert store._renew_sync(lease.lease_id) is True
    with sessions() as db:
        renewed = db.get(ServiceAdmissionLease, lease.lease_id)
        assert renewed.expires_at.replace(tzinfo=timezone.utc) > datetime.now(timezone.utc) + timedelta(minutes=10)
    run(lease.release())
    assert store._renew_sync(lease.lease_id) is False


class FakeLease:
    def __init__(self):
        self.released = 0

    async def release(self):
        self.released += 1


class FakeAdmission:
    def __init__(self, outcome):
        self.outcome = outcome
        self.calls = []

    async def acquire(self, resource, *, limit):
        self.calls.append((resource, limit))
        if isinstance(self.outcome, Exception):
            raise self.outcome
        return self.outcome


def test_production_submission_acquires_global_lease_before_multipart_and_releases(monkeypatch):
    lease = FakeLease()
    admission = FakeAdmission(lease)
    request = SimpleNamespace(form=AsyncMock(side_effect=RuntimeError("parse failed")))
    monkeypatch.setattr(day_revisions.settings, "app_environment", "production")
    monkeypatch.setattr(day_revisions, "_submission_admission", admission)
    monkeypatch.setattr(day_revisions, "_submission_slots", asyncio.Semaphore(1))
    with pytest.raises(RuntimeError, match="parse failed"):
        run(day_revisions.create_day_revision(request, SimpleNamespace(), SimpleNamespace(email=None)))
    assert admission.calls == [("day_revision_submission", 2)]
    assert request.form.await_count == 1
    assert lease.released == 1


@pytest.mark.parametrize("outcome, detail, status", [
    (None, "day_revision_submission_busy", 429),
    (RuntimeError("database down"), "day_revision_submission_admission_unavailable", 503),
])
def test_production_submission_global_gate_fails_before_multipart(
    monkeypatch, outcome, detail, status,
):
    admission = FakeAdmission(outcome)
    request = SimpleNamespace(form=AsyncMock())
    monkeypatch.setattr(day_revisions.settings, "app_environment", "production")
    monkeypatch.setattr(day_revisions, "_submission_admission", admission)
    monkeypatch.setattr(day_revisions, "_submission_slots", asyncio.Semaphore(1))
    with pytest.raises(HTTPException) as error:
        run(day_revisions.create_day_revision(request, SimpleNamespace(), SimpleNamespace(email=None)))
    assert error.value.status_code == status
    assert error.value.detail == detail
    request.form.assert_not_awaited()
