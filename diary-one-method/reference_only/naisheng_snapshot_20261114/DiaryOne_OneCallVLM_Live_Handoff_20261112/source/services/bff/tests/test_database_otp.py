"""Replica-safe production OTP persistence without a live PostgreSQL service."""
import asyncio
import json
import time
from datetime import datetime, timedelta, timezone

import pytest
from fastapi import HTTPException
from sqlalchemy import create_engine, event, select
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from shared.database_otp import DatabaseOtpStore
from shared.database_sessions import DatabaseSessionStore
from shared.models import AuthSession, OtpChallenge, OtpGlobalLimit
from shared.otp import OtpStore


def run(coro):
    return asyncio.run(coro)


def factory():
    engine = create_engine(
        "sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool,
    )
    OtpChallenge.__table__.create(engine)
    OtpGlobalLimit.__table__.create(engine)
    AuthSession.__table__.create(engine)
    return sessionmaker(engine, expire_on_commit=False)


def expire_cooldown(sessions, email: str) -> None:
    with sessions.begin() as db:
        row = db.get(OtpChallenge, email)
        row.sent_at = datetime.now(timezone.utc) - timedelta(seconds=61)


def test_database_otp_is_shared_single_use_and_never_stores_plaintext():
    sessions = factory()
    first = DatabaseOtpStore(sessions)
    second = DatabaseOtpStore(sessions)
    run(first.put("User@Example.com", "123456", time.time() + 600))
    with sessions() as db:
        row = db.get(OtpChallenge, "user@example.com")
        assert row.code_hash != "123456"
        assert "123456" not in row.code_hash
        assert len(row.code_hash) == 64
        assert len(row.salt) == 32
    assert run(second.verify("user@example.com", "123456")) == ()
    assert run(first.verify("user@example.com", "123456")) == ("no_otp_requested",)


def test_database_otp_shares_cooldown_attempts_and_global_limit():
    sessions = factory()
    first = DatabaseOtpStore(sessions, global_request_limit=2)
    second = DatabaseOtpStore(sessions, global_request_limit=2)
    run(first.put("a@example.com", "123456", time.time() + 600))
    with pytest.raises(HTTPException) as cooldown:
        run(second.put("a@example.com", "234567", time.time() + 600))
    assert cooldown.value.detail == "otp_request_too_frequent"
    for _ in range(8):
        assert run(second.verify("a@example.com", "000000")) == ("invalid_code",)
    assert run(first.verify("a@example.com", "000000")) == ("too_many_attempts",)
    run(second.put("b@example.com", "345678", time.time() + 600))
    with pytest.raises(HTTPException) as global_limit:
        run(first.put("c@example.com", "456789", time.time() + 600))
    assert global_limit.value.detail == "otp_service_busy"


def test_database_otp_old_delivery_failure_cannot_erase_newer_issuance():
    sessions = factory()
    first = DatabaseOtpStore(sessions)
    second = DatabaseOtpStore(sessions)
    old_issuance = run(first.put("a@example.com", "111111", time.time() + 600))
    expire_cooldown(sessions, "a@example.com")
    new_issuance = run(second.put("a@example.com", "222222", time.time() + 600))
    assert new_issuance != old_issuance
    run(first.invalidate("a@example.com", expected_salt=old_issuance))
    assert run(second.verify("a@example.com", "222222")) == ()


def test_database_otp_session_failure_does_not_consume_challenge():
    sessions = factory()
    store = DatabaseOtpStore(sessions)
    run(store.put("a@example.com", "123456", time.time() + 600))

    def fail_registration():
        raise RuntimeError("session write failed")

    with pytest.raises(RuntimeError, match="session write failed"):
        run(store.verify("a@example.com", "123456", on_success=fail_registration))
    assert run(store.verify("a@example.com", "123456")) == ()


def test_database_otp_and_session_issue_commit_atomically():
    sessions = factory()
    store = DatabaseOtpStore(sessions)
    registrar = DatabaseSessionStore(sessions)
    run(store.put("a@example.com", "123456", time.time() + 600))

    assert run(store.verify_and_register(
        "a@example.com", "123456", "new-phone-secret", registrar,
    )) == ()

    with sessions() as db:
        challenge = db.get(OtpChallenge, "a@example.com")
        bearer = db.get(AuthSession, registrar._key("new-phone-secret"))
        assert challenge.code_hash is None
        assert bearer.email == "a@example.com"


def test_database_commit_failure_rolls_back_session_and_otp_consumption():
    sessions = factory()
    store = DatabaseOtpStore(sessions)
    registrar = DatabaseSessionStore(sessions)
    run(store.put("a@example.com", "123456", time.time() + 600))

    def fail_commit(_session):
        raise OSError("simulated joint transaction failure")

    event.listen(sessions.class_, "before_commit", fail_commit)
    try:
        with pytest.raises(OSError, match="joint transaction failure"):
            run(store.verify_and_register(
                "a@example.com", "123456", "uncommitted-phone", registrar,
            ))
    finally:
        event.remove(sessions.class_, "before_commit", fail_commit)

    with sessions() as db:
        challenge = db.get(OtpChallenge, "a@example.com")
        bearer = db.get(AuthSession, registrar._key("uncommitted-phone"))
        assert challenge.code_hash is not None
        assert bearer is None


def test_atomic_otp_session_path_locks_account_before_challenge_row():
    sessions = factory()
    store = DatabaseOtpStore(sessions)
    registrar = DatabaseSessionStore(sessions)
    run(store.put("a@example.com", "123456", time.time() + 600))
    order = []

    def capture_sql(_conn, _cursor, statement, _parameters, _context, _many):
        if "FROM otp_challenges" in statement:
            order.append("challenge_row")

    original_register = registrar.register_in_session
    registrar.lock_account_in_session = lambda _session, _email: order.append("account_lock")

    def register(session, token, email):
        order.append("session_write")
        original_register(session, token, email)

    registrar.register_in_session = register
    engine = sessions.kw["bind"]
    event.listen(engine, "before_cursor_execute", capture_sql)
    try:
        assert run(store.verify_and_register(
            "a@example.com", "123456", "ordered-phone", registrar,
        )) == ()
    finally:
        event.remove(engine, "before_cursor_execute", capture_sql)

    assert order == ["account_lock", "challenge_row", "session_write"]


def test_database_otp_forget_does_not_refund_global_abuse_budget():
    sessions = factory()
    store = DatabaseOtpStore(sessions, global_request_limit=1)
    run(store.put("a@example.com", "123456", time.time() + 600))
    run(store.forget("a@example.com"))
    assert run(store.verify("a@example.com", "123456")) == ("no_otp_requested",)
    with pytest.raises(HTTPException) as limited:
        run(store.put("b@example.com", "234567", time.time() + 600))
    assert limited.value.detail == "otp_service_busy"


def test_valid_legacy_otp_migrates_once_as_hash(tmp_path):
    path = tmp_path / "otp.json"
    legacy = OtpStore(path)
    run(legacy.put("a@example.com", "123456", time.time() + 600))
    sessions = factory()
    store = DatabaseOtpStore(sessions, legacy=legacy)
    assert run(store.verify("a@example.com", "123456")) == ()
    raw = json.loads(path.read_text(encoding="utf-8"))
    assert raw["a@example.com"]["code_hash"] != "123456"
    with sessions() as db:
        rows = list(db.scalars(select(OtpChallenge)).all())
        assert len(rows) == 1
        assert rows[0].code_hash is None
