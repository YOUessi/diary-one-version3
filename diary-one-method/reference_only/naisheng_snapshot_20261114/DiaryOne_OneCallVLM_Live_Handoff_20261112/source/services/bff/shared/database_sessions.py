"""PostgreSQL-backed production sessions with one-way bearer lookup keys."""
from __future__ import annotations

import uuid
from datetime import datetime, timedelta, timezone
from typing import Any

from sqlalchemy import delete, select, text

from shared.models import AccountDeletionReceipt, AccountScope, AuthSession
from shared.sessions import SessionStore


class DatabaseSessionStore:
    def __init__(self, session_factory=None, *, legacy: SessionStore | None = None,
                 ttl_seconds: int = 60 * 60 * 24 * 30) -> None:
        self._session_factory = session_factory
        self._legacy = legacy
        self._ttl = ttl_seconds

    def _factory(self):
        if self._session_factory is not None:
            return self._session_factory
        from shared.db import SyncSessionLocal
        return SyncSessionLocal

    @staticmethod
    def _key(token: str) -> str:
        return SessionStore._token_key(token)

    @staticmethod
    def _owner(email: str) -> str:
        return email.strip().lower()

    @staticmethod
    def _deleted_generation(session: Any, scope: str | None) -> bool:
        if not scope:
            return False
        return session.scalar(
            select(AccountDeletionReceipt.capability_hash)
            .where(
                AccountDeletionReceipt.account_scope == scope,
                AccountDeletionReceipt.expires_at > datetime.now(timezone.utc),
            )
            .limit(1)
        ) is not None

    def register(self, session_token: str, email: str) -> None:
        token, owner = session_token.strip(), self._owner(email)
        if not token or not owner:
            return
        with self._factory()() as session:
            self.lock_account_in_session(session, owner)
            self.register_in_session(session, token, owner)
            session.commit()

    def lock_account_in_session(self, session: Any, email: str) -> None:
        """Match account deletion's transaction lock before auth state writes."""
        bind = getattr(session, "bind", None)
        dialect = getattr(getattr(bind, "dialect", None), "name", None)
        if dialect == "postgresql":
            session.execute(
                text("SELECT pg_advisory_xact_lock(hashtextextended(:owner, 0))"),
                {"owner": self._owner(email)},
            )

    def register_in_session(self, session: Any, session_token: str, email: str) -> None:
        """Stage a session in the caller's transaction without committing it."""
        token, owner = session_token.strip(), self._owner(email)
        if not token or not owner:
            return
        session.merge(AuthSession(
            token_hash=self._key(token), email=owner,
            expires_at=datetime.now(timezone.utc) + timedelta(seconds=self._ttl),
        ))

    def resolve_email(self, session_token: str) -> str | None:
        token = session_token.strip()
        if not token:
            return None
        with self._factory()() as session:
            row = session.get(AuthSession, self._key(token))
            if row is not None:
                expires = row.expires_at
                if expires.tzinfo is None:
                    expires = expires.replace(tzinfo=timezone.utc)
                if expires > datetime.now(timezone.utc):
                    return self._owner(row.email)
                session.delete(row)
                session.commit()
                return None
        # One-way rolling migration: only a valid old token is copied. Database
        # failures above are never hidden by a split-brain file fallback.
        owner = self._legacy.resolve_email(token) if self._legacy else None
        if owner:
            legacy_scope = self._legacy.lookup_account_scope(owner) if self._legacy else None
            with self._factory()() as session:
                self.lock_account_in_session(session, owner)
                if self._deleted_generation(session, legacy_scope):
                    return None
                self.register_in_session(session, token, owner)
                session.commit()
        return owner

    def _account_scope_in_session(self, session: Any, owner: str) -> str:
        row = session.get(AccountScope, owner)
        if row is not None:
            return str(uuid.UUID(row.scope))
        legacy = self._legacy.lookup_account_scope(owner) if self._legacy else None
        if self._deleted_generation(session, legacy):
            legacy = None
        candidate = legacy or str(uuid.uuid4())
        session.execute(text("""
            INSERT INTO account_scopes (email, scope) VALUES (:email, :scope)
            ON CONFLICT (email) DO NOTHING
        """), {"email": owner, "scope": candidate})
        row = session.get(AccountScope, owner, populate_existing=True)
        if row is None:
            raise RuntimeError('account_scope_not_persisted')
        return str(uuid.UUID(row.scope))

    def resolve_session(self, session_token: str) -> tuple[str, str] | None:
        """Revalidate token and read its scope under the account lock."""
        token = session_token.strip()
        if not token:
            return None
        key = self._key(token)
        with self._factory()() as session:
            row = session.get(AuthSession, key)
            if row is not None:
                owner = self._owner(row.email)
                self.lock_account_in_session(session, owner)
                row = session.get(AuthSession, key, populate_existing=True)
                if row is None:
                    return None
                expires = row.expires_at
                if expires.tzinfo is None:
                    expires = expires.replace(tzinfo=timezone.utc)
                if expires <= datetime.now(timezone.utc):
                    session.delete(row)
                    session.commit()
                    return None
                scope = self._account_scope_in_session(session, owner)
                session.commit()
                return owner, scope
        # Preserve one-way rolling migration, then re-enter the locked path.
        if self.resolve_email(token) is None:
            return None
        return self.resolve_session(token)

    def revoke_token(self, session_token: str) -> None:
        token = session_token.strip()
        if not token:
            return
        with self._factory()() as session:
            session.execute(delete(AuthSession).where(AuthSession.token_hash == self._key(token)))
            session.commit()
        if self._legacy:
            self._legacy.revoke_token(token)

    def revoke_email(self, email: str) -> None:
        owner = self._owner(email)
        with self._factory()() as session:
            session.execute(delete(AuthSession).where(AuthSession.email == owner))
            session.execute(delete(AccountScope).where(AccountScope.email == owner))
            session.commit()
        self.forget_legacy_email(owner)

    def forget_legacy_email(self, email: str) -> None:
        """Remove only the rolling-migration source for an account.

        Account deletion uses this after its PostgreSQL transaction commits.
        Keeping the file cleanup separate prevents an independent database
        transaction from revoking sessions before the account deletion is
        durable.
        """
        owner = self._owner(email)
        if self._legacy:
            self._legacy.revoke_email(owner)

    def account_scope(self, email: str) -> str:
        owner = self._owner(email)
        if not owner:
            raise ValueError('Empty account identity')
        with self._factory()() as session:
            self.lock_account_in_session(session, owner)
            scope = self._account_scope_in_session(session, owner)
            session.commit()
            return scope
