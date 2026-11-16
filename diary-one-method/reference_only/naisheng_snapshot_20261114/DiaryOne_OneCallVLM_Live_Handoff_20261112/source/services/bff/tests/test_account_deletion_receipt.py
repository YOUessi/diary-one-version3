"""Recovery capability tests; no production account, database or network used."""
import asyncio
import hashlib
import json
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest
from fastapi import HTTPException

from bff.routes import account
from shared.models import AccountDeletionReceipt
from shared.quota import CallerIdentity

SECRET = "ab" * 32


def request(secret=SECRET):
    return SimpleNamespace(headers={} if secret is None else {"X-Deletion-Receipt": secret})


def fixture(monkeypatch, *, commit_fails=False):
    committed, pending = {}, []

    async def get(model, key):
        assert model is AccountDeletionReceipt
        return committed.get(key)

    async def commit():
        if commit_fails:
            raise OSError("simulated transaction failure")
        committed.update({item.capability_hash: item for item in pending})

    session = SimpleNamespace(get=AsyncMock(side_effect=get), add=pending.append,
        scalars=AsyncMock(return_value=SimpleNamespace(all=lambda: [])),
        delete=AsyncMock(), commit=AsyncMock(side_effect=commit))
    monkeypatch.setattr(account, "lock_account", AsyncMock())
    monkeypatch.setattr(account, "delete_job_evidence", Mock())
    monkeypatch.setattr(account, "session_store", lambda: SimpleNamespace(
        account_scope=lambda email: "99999999-9999-4999-8999-999999999999", revoke_email=Mock()))
    monkeypatch.setattr(account, "quota_store", lambda: SimpleNamespace(delete_caller=Mock()))
    monkeypatch.setattr(account, "_otp", SimpleNamespace(store=SimpleNamespace(forget=AsyncMock())))
    return session, committed


def status(session, secret=SECRET):
    response = asyncio.run(account.deletion_status(request(secret), session))
    assert response.headers["cache-control"] == "no-store"
    return json.loads(response.body)


def test_lost_reply_can_be_confirmed_after_session_revocation(monkeypatch):
    session, committed = fixture(monkeypatch)
    caller = CallerIdentity("email:a@example.com", "a@example.com", "session")
    assert asyncio.run(account.delete_account(request(), caller, session)) == {"deleted": True}
    assert status(session) == {"deleted": True}
    assert status(session, "cd" * 32) == {"deleted": False}
    receipt = next(iter(committed.values()))
    assert receipt.capability_hash == hashlib.sha256(SECRET.encode()).hexdigest()
    assert not hasattr(receipt, "email") and SECRET not in repr(receipt.__dict__)


def test_uncommitted_delete_is_never_reported_as_success(monkeypatch):
    session, committed = fixture(monkeypatch, commit_fails=True)
    caller = CallerIdentity("email:a@example.com", "a@example.com", "session")
    with pytest.raises(OSError):
        asyncio.run(account.delete_account(request(), caller, session))
    assert committed == {}
    assert status(session) == {"deleted": False}


def test_used_receipt_cannot_delete_a_new_registration(monkeypatch):
    session, committed = fixture(monkeypatch)
    caller = CallerIdentity("email:a@example.com", "a@example.com", "session")
    asyncio.run(account.delete_account(request(), caller, session))
    session.delete.reset_mock()
    account.delete_job_evidence.reset_mock()
    with pytest.raises(HTTPException) as caught:
        asyncio.run(account.delete_account(request(), caller, session))
    assert caught.value.status_code == 409
    session.delete.assert_not_called()
    account.delete_job_evidence.assert_not_called()


def test_absent_or_expired_receipt_is_not_proof(monkeypatch):
    session, committed = fixture(monkeypatch)
    assert status(session) == {"deleted": False}
    key = hashlib.sha256(SECRET.encode()).hexdigest()
    committed[key] = AccountDeletionReceipt(capability_hash=key, account_scope="test",
        expires_at=datetime.now(timezone.utc) - timedelta(seconds=1))
    assert status(session) == {"deleted": False}


@pytest.mark.parametrize("secret", [None, "", "a" * 63, "g" * 64, "AB" * 32, "../secret"])
def test_invalid_recovery_capability_is_rejected_before_lookup(secret, monkeypatch):
    session, _ = fixture(monkeypatch)
    with pytest.raises(HTTPException) as caught:
        status(session, secret)
    assert caught.value.status_code == 400
    session.get.assert_not_called()
