"""Atomic production account deletion; no live database or user data used."""
import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest

from bff.routes import account
from shared.models import AccountDeletionReceipt, AccountScope
from shared.quota import CallerIdentity


SECRET = "ef" * 32


class ProductionSession:
    def __init__(self, *, commit_error=None, events=None):
        self.events = events if events is not None else []
        self.scalars = AsyncMock(return_value=SimpleNamespace(all=lambda: []))
        self.execute = AsyncMock()
        self.delete = AsyncMock()
        self.added = []
        self.add = self.added.append
        self.get = AsyncMock(side_effect=self._get)
        self.commit = AsyncMock(side_effect=self._commit)
        self.commit_error = commit_error

    async def _get(self, model, key):
        if model is AccountScope:
            return SimpleNamespace(scope="99999999-9999-4999-8999-999999999999")
        if model is AccountDeletionReceipt:
            return None
        raise AssertionError(f"unexpected model lookup: {model}")

    async def _commit(self):
        self.events.append("commit")
        if self.commit_error is not None:
            raise self.commit_error


def production_fixture(monkeypatch, *, commit_error=None):
    events = []
    session = ProductionSession(commit_error=commit_error, events=events)
    otp_legacy = AsyncMock(side_effect=lambda email: events.append("otp_legacy"))
    session_legacy = Mock(side_effect=lambda email: events.append("session_legacy"))
    monkeypatch.setattr(account, "AsyncSession", ProductionSession)
    monkeypatch.setattr(account, "lock_account", AsyncMock())
    monkeypatch.setattr(account, "delete_job_evidence", Mock())
    monkeypatch.setattr(account, "_otp", SimpleNamespace(
        store=SimpleNamespace(forget_legacy=otp_legacy),
    ))
    monkeypatch.setattr(account, "session_store", lambda: SimpleNamespace(
        forget_legacy_email=session_legacy,
    ))
    return session, events, otp_legacy, session_legacy


def delete_request():
    return SimpleNamespace(headers={"X-Deletion-Receipt": SECRET})


def caller():
    return CallerIdentity("email:user@example.com", "user@example.com", "session")


def test_production_account_state_and_receipt_share_one_transaction(monkeypatch):
    session, events, otp_legacy, session_legacy = production_fixture(monkeypatch)

    assert asyncio.run(account.delete_account(delete_request(), caller(), session)) == {"deleted": True}

    deleted_tables = {call.args[0].table.name for call in session.execute.call_args_list}
    assert deleted_tables == {
        "daily_quota_usage", "otp_challenges", "auth_sessions", "account_scopes",
    }
    assert "otp_global_limits" not in deleted_tables
    assert len(session.added) == 1
    assert isinstance(session.added[0], AccountDeletionReceipt)
    assert session.added[0].account_scope == "99999999-9999-4999-8999-999999999999"
    assert events == ["commit", "otp_legacy", "session_legacy"]
    otp_legacy.assert_awaited_once_with("user@example.com")
    session_legacy.assert_called_once_with("user@example.com")


def test_commit_failure_does_not_revoke_sessions_or_clear_otp_sources(monkeypatch):
    session, events, otp_legacy, session_legacy = production_fixture(
        monkeypatch, commit_error=OSError("simulated database commit failure"),
    )

    with pytest.raises(OSError, match="database commit failure"):
        asyncio.run(account.delete_account(delete_request(), caller(), session))

    assert events == ["commit"]
    otp_legacy.assert_not_awaited()
    session_legacy.assert_not_called()


def test_legacy_client_deletion_still_writes_generation_barrier(monkeypatch):
    session, events, _, _ = production_fixture(monkeypatch)

    assert asyncio.run(account.delete_account(
        SimpleNamespace(headers={}), caller(), session,
    )) == {"deleted": True}

    assert events[0] == "commit"
    assert len(session.added) == 1
    barrier = session.added[0]
    assert isinstance(barrier, AccountDeletionReceipt)
    assert len(barrier.capability_hash) == 64
    assert barrier.account_scope == "99999999-9999-4999-8999-999999999999"
