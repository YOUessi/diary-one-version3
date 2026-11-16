"""Bounded transient-state retention without a live PostgreSQL dependency."""
import asyncio
from datetime import datetime, timezone
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest

from shared.database_maintenance import (
    database_maintenance_loop,
    prune_expired_database_state,
    run_database_maintenance_once,
)


def test_expired_state_prunes_only_bounded_transient_tables_in_one_commit():
    session = SimpleNamespace(
        execute=AsyncMock(side_effect=[SimpleNamespace(rowcount=value) for value in (2, 3, 4, 5, 6)]),
        commit=AsyncMock(),
    )
    now = datetime(2026, 11, 13, 12, 0, tzinfo=timezone.utc)

    removed = asyncio.run(prune_expired_database_state(session, now=now))

    assert removed == {
        "auth_sessions": 2,
        "account_deletion_receipts": 3,
        "daily_quota_usage": 4,
        "otp_challenges": 5,
        "service_admission_leases": 6,
    }
    assert [call.args[0].table.name for call in session.execute.call_args_list] == list(removed)
    quota_sql = str(session.execute.call_args_list[2].args[0].compile())
    assert "daily_quota_usage.quota_day <" in quota_sql
    otp_sql = str(session.execute.call_args_list[3].args[0].compile())
    assert "otp_challenges.window_start <" in otp_sql
    assert "otp_challenges.sent_at IS NULL" in otp_sql
    session.commit.assert_awaited_once()


def test_maintenance_factory_closes_session_after_commit():
    session = SimpleNamespace(
        execute=AsyncMock(return_value=SimpleNamespace(rowcount=0)),
        commit=AsyncMock(),
    )
    entered = []

    class Context:
        async def __aenter__(self):
            entered.append("enter")
            return session

        async def __aexit__(self, *_args):
            entered.append("exit")

    assert asyncio.run(run_database_maintenance_once(lambda: Context())) == {
        "auth_sessions": 0,
        "account_deletion_receipts": 0,
        "daily_quota_usage": 0,
        "otp_challenges": 0,
        "service_admission_leases": 0,
    }
    assert entered == ["enter", "exit"]


def test_periodic_maintenance_cancellation_is_not_swallowed(monkeypatch):
    from shared import database_maintenance

    monkeypatch.setattr(database_maintenance.asyncio, "sleep", AsyncMock(side_effect=asyncio.CancelledError))
    with pytest.raises(asyncio.CancelledError):
        asyncio.run(database_maintenance_loop(interval_seconds=60))


def test_bff_lifespan_runs_strict_cleanup_and_stops_background_task(monkeypatch):
    from bff import main

    events = []
    monkeypatch.setattr(main, "require_safe_runtime", Mock())
    monkeypatch.setattr(main, "init_db_async", AsyncMock(side_effect=lambda: events.append("schema")))
    monkeypatch.setattr(
        main, "run_database_maintenance_once",
        AsyncMock(side_effect=lambda: events.append("initial_cleanup")),
    )
    monkeypatch.setattr(main, "minio_client", Mock(return_value=object()))
    monkeypatch.setattr(main, "ensure_bucket", Mock(side_effect=lambda _client: events.append("bucket")))

    async def maintenance_loop():
        events.append("loop_started")
        try:
            await asyncio.Event().wait()
        finally:
            events.append("loop_stopped")

    monkeypatch.setattr(main, "database_maintenance_loop", maintenance_loop)

    async def scenario():
        async with main.lifespan(SimpleNamespace()):
            await asyncio.sleep(0)
            events.append("serving")

    asyncio.run(scenario())
    assert events == [
        "schema", "initial_cleanup", "bucket", "loop_started", "serving", "loop_stopped",
    ]
