"""Production session persistence without a live PostgreSQL dependency."""
import json
import uuid
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import Mock

from sqlalchemy import create_engine, select
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from shared.database_sessions import DatabaseSessionStore
from shared.models import AccountDeletionReceipt, AccountScope, AuthSession
from shared.sessions import SessionStore


def factory():
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    AuthSession.__table__.create(engine)
    AccountScope.__table__.create(engine)
    AccountDeletionReceipt.__table__.create(engine)
    return sessionmaker(engine, expire_on_commit=False)


def test_database_sessions_store_only_hash_and_logout_one_device():
    sessions = factory()
    store = DatabaseSessionStore(sessions)
    store.register("phone-one-secret", "User@Example.com")
    store.register("phone-two-secret", "user@example.com")
    assert store.resolve_email("phone-one-secret") == "user@example.com"
    with sessions() as db:
        rows = list(db.scalars(select(AuthSession)).all())
    assert len(rows) == 2
    assert all("phone" not in row.token_hash and row.token_hash.startswith("sha256:") for row in rows)
    store.revoke_token("phone-one-secret")
    assert store.resolve_email("phone-one-secret") is None
    assert store.resolve_email("phone-two-secret") == "user@example.com"


def test_session_restore_revalidates_token_and_scope_in_one_locked_transaction():
    sessions = factory()
    store = DatabaseSessionStore(sessions)
    store.register("phone-secret", "User@Example.com")

    owner, scope = store.resolve_session("phone-secret")

    assert owner == "user@example.com"
    assert str(uuid.UUID(scope)) == scope
    assert store.resolve_session("missing-secret") is None


def test_database_scope_is_stable_and_account_deletion_rotates_it():
    sessions = factory()
    first = DatabaseSessionStore(sessions)
    scope = first.account_scope("User@Example.com")
    assert str(uuid.UUID(scope)) == scope
    assert DatabaseSessionStore(sessions).account_scope("user@example.com") == scope
    first.register("phone", "user@example.com")
    first.revoke_email("user@example.com")
    assert first.resolve_email("phone") is None
    assert first.account_scope("user@example.com") != scope


def test_valid_legacy_session_and_scope_migrate_on_first_use(tmp_path):
    legacy = SessionStore(tmp_path / "sessions.json")
    old_scope = legacy.account_scope("user@example.com")
    legacy.register("old-phone", "user@example.com")
    sessions = factory()
    store = DatabaseSessionStore(sessions, legacy=legacy)
    assert store.resolve_email("old-phone") == "user@example.com"
    assert store.account_scope("user@example.com") == old_scope
    with sessions() as db:
        assert db.get(AuthSession, SessionStore._token_key("old-phone")) is not None
        assert db.get(AccountScope, "user@example.com").scope == old_scope


def test_deleted_generation_blocks_legacy_session_and_scope_resurrection(tmp_path):
    legacy = SessionStore(tmp_path / "sessions.json")
    old_scope = legacy.account_scope("user@example.com")
    legacy.register("old-phone", "user@example.com")
    sessions = factory()
    with sessions.begin() as db:
        db.add(AccountDeletionReceipt(
            capability_hash="f" * 64,
            account_scope=old_scope,
            expires_at=datetime.now(timezone.utc) + timedelta(days=30),
        ))

    store = DatabaseSessionStore(sessions, legacy=legacy)
    assert store.resolve_email("old-phone") is None
    assert store.account_scope("user@example.com") != old_scope
    with sessions() as db:
        assert db.get(AuthSession, SessionStore._token_key("old-phone")) is None


def test_postgresql_session_registration_uses_account_transaction_lock():
    store = DatabaseSessionStore()
    session = SimpleNamespace(
        bind=SimpleNamespace(dialect=SimpleNamespace(name="postgresql")),
        execute=Mock(),
    )

    store.lock_account_in_session(session, " User@Example.com ")

    statement, params = session.execute.call_args.args
    assert "pg_advisory_xact_lock" in str(statement)
    assert params == {"owner": "user@example.com"}


def test_session_restore_rejects_token_revoked_while_waiting_for_account_lock():
    row = SimpleNamespace(
        email="user@example.com",
        expires_at=datetime.now(timezone.utc) + timedelta(hours=1),
    )
    session = SimpleNamespace(
        bind=SimpleNamespace(dialect=SimpleNamespace(name="postgresql")),
        get=Mock(side_effect=[row, None]),
        execute=Mock(),
        commit=Mock(),
    )

    class Context:
        def __enter__(self):
            return session

        def __exit__(self, *_args):
            return None

    store = DatabaseSessionStore(lambda: Context())
    assert store.resolve_session("revoked-during-lock-wait") is None
    assert session.get.call_count == 2
    assert "pg_advisory_xact_lock" in str(session.execute.call_args.args[0])
    session.commit.assert_not_called()
