"""Replica-safe PostgreSQL quota SQL and stable exhaustion response."""
import asyncio
from datetime import date
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest
from fastapi import HTTPException

from shared.database_quota import consume_database_quota
from shared.quota import CallerIdentity


def test_database_quota_uses_atomic_upsert_with_limit_predicate():
    session = SimpleNamespace(scalar=AsyncMock(return_value=3))
    used = asyncio.run(consume_database_quota(
        session, "email:user@example.com", limit=8, quota_day=date(2026, 11, 13),
    ))
    assert used == 3
    statement = str(session.scalar.call_args.args[0]).lower()
    assert "insert into daily_quota_usage" in statement
    assert "on conflict (quota_day, caller_key) do update" in statement
    assert "daily_quota_usage.used < :limit" in statement
    assert "returning used" in statement


def test_database_quota_exhaustion_reads_current_count_and_returns_retry_after():
    session = SimpleNamespace(scalar=AsyncMock(side_effect=[None, 8]))
    with pytest.raises(HTTPException) as failure:
        asyncio.run(consume_database_quota(
            session, "email:user@example.com", limit=8, quota_day=date(2026, 11, 13),
        ))
    assert failure.value.status_code == 429
    assert int(failure.value.headers["Retry-After"]) > 0
    assert failure.value.detail["error"] == "day_revision_quota_exceeded"
    assert failure.value.detail["used"] == 8


def test_disabled_database_quota_does_not_touch_database():
    session = SimpleNamespace(scalar=AsyncMock())
    assert asyncio.run(consume_database_quota(
        session, "owner", limit=0, quota_day=date(2026, 11, 13),
    )) == 0
    session.scalar.assert_not_awaited()


def test_production_submission_uses_database_quota_not_local_store(monkeypatch):
    from bff.routes import day_revisions

    class ProductionSession:
        def __init__(self):
            self.execute = AsyncMock()
            self.scalar = AsyncMock(return_value=None)
            self.commit = AsyncMock()
            self.rollback = AsyncMock()
            self.add = Mock()

    class Form:
        close = AsyncMock()

    session = ProductionSession()
    caller = CallerIdentity("lab:api_token", None, "api_token")
    request = SimpleNamespace(form=AsyncMock(return_value=Form()))
    monkeypatch.setattr(day_revisions, "AsyncSession", ProductionSession)
    monkeypatch.setattr(day_revisions, "validate_upload", AsyncMock(return_value=(
        b"{}", {"bundle_version": "test"}, None, None, {}, "revision-db-quota", "a" * 64,
    )))
    database_quota = AsyncMock(return_value=1)
    monkeypatch.setattr(day_revisions, "consume_database_quota", database_quota)
    local_quota = Mock()
    monkeypatch.setattr(day_revisions, "quota_store", local_quota)
    monkeypatch.setattr(day_revisions, "minio_client", Mock(return_value=object()))
    monkeypatch.setattr(day_revisions, "upload_bytes", Mock())
    monkeypatch.setattr(day_revisions, "notify_worker", Mock())

    result = asyncio.run(day_revisions._create_day_revision(request, session, caller))

    assert result["quota_used"] == 1
    database_quota.assert_awaited_once()
    assert database_quota.call_args.args[:2] == (session, caller.key)
    local_quota.assert_not_called()
    session.commit.assert_awaited_once()


def test_production_account_deletion_removes_database_quota(monkeypatch):
    from bff.routes import account

    class ProductionSession:
        def __init__(self):
            self.scalars = AsyncMock(return_value=SimpleNamespace(all=lambda: []))
            self.execute = AsyncMock()
            self.commit = AsyncMock()
            self.delete = AsyncMock()
            self.get = AsyncMock(return_value=None)
            self.add = Mock()

    session = ProductionSession()
    caller = CallerIdentity("email:user@example.com", "user@example.com", "session")
    monkeypatch.setattr(account, "AsyncSession", ProductionSession)
    monkeypatch.setattr(account, "lock_account", AsyncMock())
    monkeypatch.setattr(account, "delete_job_evidence", Mock())
    monkeypatch.setattr(account, "session_store", lambda: SimpleNamespace(revoke_email=Mock()))
    monkeypatch.setattr(account, "_otp", SimpleNamespace(store=SimpleNamespace(forget=AsyncMock())))
    local_quota = Mock()
    monkeypatch.setattr(account, "quota_store", local_quota)

    result = asyncio.run(account.delete_account(SimpleNamespace(headers={}), caller, session))

    assert result == {"deleted": True}
    quota_delete = next(
        call.args[0] for call in session.execute.call_args_list
        if call.args[0].table.name == "daily_quota_usage"
    )
    assert quota_delete.table.name == "daily_quota_usage"
    assert caller.key in quota_delete.compile().params.values()
    local_quota.assert_not_called()
    session.commit.assert_awaited_once()
