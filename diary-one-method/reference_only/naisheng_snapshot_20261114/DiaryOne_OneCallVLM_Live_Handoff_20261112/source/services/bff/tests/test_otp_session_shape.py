"""ACC03 — OTP verify must return session_token for App fail-closed path."""
from __future__ import annotations

import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

from shared.otp import OtpMailConfig, OtpService, issue_session_token


def test_issue_session_token_shape():
    body = issue_session_token("tester@example.com")
    assert body.get("ok") is True
    assert body.get("email") == "tester@example.com"
    assert isinstance(body.get("session_token"), str)
    assert len(str(body["session_token"])) >= 16
    assert (body.get("profile") or {}).get("email") == "tester@example.com"


def test_production_capabilities_select_atomic_otp_session_transaction():
    atomic = AsyncMock(return_value=())
    fallback_verify = AsyncMock()
    store = SimpleNamespace(verify_and_register=atomic, verify=fallback_verify)
    sessions = SimpleNamespace(register_in_session=Mock(), register=Mock())
    service = OtpService(OtpMailConfig(), store)

    body, error = asyncio.run(service.verify(
        "User@Example.com", "123456", sessions=sessions,
    ))

    assert error is None and body["email"] == "user@example.com"
    assert atomic.await_args.args[0:2] == ("user@example.com", "123456")
    assert atomic.await_args.args[2] == body["session_token"]
    assert atomic.await_args.args[3] is sessions
    fallback_verify.assert_not_awaited()
    sessions.register.assert_not_called()
