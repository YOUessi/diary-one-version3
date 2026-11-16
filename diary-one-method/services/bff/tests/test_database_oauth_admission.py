"""Production OAuth external verification admission boundaries."""
import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest
from fastapi import HTTPException

from bff.routes import auth_otp
from shared import oauth


def run(coro):
    return asyncio.run(coro)


def body():
    return oauth.OAuthBody(provider="google", identity_token="x" * 20)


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


def test_production_oauth_global_lease_wraps_provider_and_releases(monkeypatch):
    lease = FakeLease()
    admission = FakeAdmission(lease)
    sessions = SimpleNamespace(register=Mock())
    provider = AsyncMock(return_value="user@example.com")
    monkeypatch.setattr(oauth, "_oauth_admission", admission)
    monkeypatch.setattr(oauth, "_google_email", provider)
    monkeypatch.setattr(oauth, "_oauth_slots", asyncio.Semaphore(oauth.OAUTH_MAX_CONCURRENT))
    result = run(oauth.exchange_oauth(body(), sessions, distributed=True))
    assert result["email"] == "user@example.com"
    assert result["provider"] == "google"
    assert admission.calls == [("oauth_external_verify", oauth.OAUTH_MAX_CONCURRENT)]
    provider.assert_awaited_once()
    sessions.register.assert_called_once()
    assert lease.released == 1


@pytest.mark.parametrize("outcome, detail, status", [
    (None, "oauth_service_busy", 429),
    (RuntimeError("database down"), "oauth_admission_unavailable", 503),
])
def test_production_oauth_global_gate_fails_before_provider(
    monkeypatch, outcome, detail, status,
):
    provider = AsyncMock()
    sessions = SimpleNamespace(register=Mock())
    monkeypatch.setattr(oauth, "_oauth_admission", FakeAdmission(outcome))
    monkeypatch.setattr(oauth, "_google_email", provider)
    monkeypatch.setattr(oauth, "_oauth_slots", asyncio.Semaphore(oauth.OAUTH_MAX_CONCURRENT))
    with pytest.raises(HTTPException) as error:
        run(oauth.exchange_oauth(body(), sessions, distributed=True))
    assert error.value.status_code == status
    assert error.value.detail == detail
    provider.assert_not_awaited()
    sessions.register.assert_not_called()


def test_oauth_provider_rejection_releases_global_lease(monkeypatch):
    lease = FakeLease()
    sessions = SimpleNamespace(register=Mock())
    monkeypatch.setattr(oauth, "_oauth_admission", FakeAdmission(lease))
    monkeypatch.setattr(
        oauth, "_google_email",
        AsyncMock(side_effect=HTTPException(401, "google_token_rejected")),
    )
    monkeypatch.setattr(oauth, "_oauth_slots", asyncio.Semaphore(oauth.OAUTH_MAX_CONCURRENT))
    with pytest.raises(HTTPException) as error:
        run(oauth.exchange_oauth(body(), sessions, distributed=True))
    assert error.value.detail == "google_token_rejected"
    assert lease.released == 1
    sessions.register.assert_not_called()


def test_dev_lite_oauth_does_not_acquire_database_lease(monkeypatch):
    admission = FakeAdmission(RuntimeError("must not be called"))
    sessions = SimpleNamespace(register=Mock())
    monkeypatch.setattr(oauth, "_oauth_admission", admission)
    monkeypatch.setattr(oauth, "_google_email", AsyncMock(return_value="user@example.com"))
    monkeypatch.setattr(oauth, "_oauth_slots", asyncio.Semaphore(oauth.OAUTH_MAX_CONCURRENT))
    assert run(oauth.exchange_oauth(body(), sessions))["email"] == "user@example.com"
    assert admission.calls == []


def test_production_route_explicitly_enables_distributed_oauth(monkeypatch):
    exchange = AsyncMock(return_value={"ok": True})
    monkeypatch.setattr(auth_otp, "exchange_oauth", exchange)
    assert run(auth_otp.oauth_login(body())) == {"ok": True}
    exchange.assert_awaited_once_with(body(), auth_otp._sessions, distributed=True)
