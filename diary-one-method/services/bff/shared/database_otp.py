"""PostgreSQL-backed OTP challenges and replica-wide abuse limits."""
from __future__ import annotations

import asyncio
import hashlib
import hmac
import secrets
import threading
from datetime import datetime, timedelta, timezone
from typing import Any, Callable

from fastapi import HTTPException
from sqlalchemy import and_, delete, or_, select, text

from shared.models import OtpChallenge, OtpGlobalLimit
from shared.otp import (
    OTP_GLOBAL_REQUEST_LIMIT,
    OTP_GLOBAL_WINDOW_SECONDS,
    OTP_STATE_RETENTION_SECONDS,
    OtpStore,
    normalize_email,
)


class DatabaseOtpStore:
    """Keep OTP state transactional and visible to every production replica.

    The legacy file is read only as a one-way rolling-deploy migration source.
    A database failure is never hidden by falling back to that file.
    """

    _GLOBAL_KEY = "otp_requests"

    def __init__(
        self,
        session_factory=None,
        *,
        legacy: OtpStore | None = None,
        global_request_limit: int = OTP_GLOBAL_REQUEST_LIMIT,
        global_window_seconds: int = OTP_GLOBAL_WINDOW_SECONDS,
        retention_seconds: int = OTP_STATE_RETENTION_SECONDS,
        per_email_request_limit: int = 5,
        per_email_attempt_limit: int = 8,
        per_email_window_seconds: int = 15 * 60,
        resend_cooldown_seconds: int = 60,
    ) -> None:
        self._session_factory = session_factory
        self._legacy = legacy
        self._global_request_limit = global_request_limit
        self._global_window_seconds = global_window_seconds
        self._retention_seconds = retention_seconds
        self._per_email_request_limit = per_email_request_limit
        self._per_email_attempt_limit = per_email_attempt_limit
        self._per_email_window_seconds = per_email_window_seconds
        self._resend_cooldown_seconds = resend_cooldown_seconds
        self._legacy_checked = legacy is None
        self._legacy_lock = threading.Lock()

    def _factory(self):
        if self._session_factory is not None:
            return self._session_factory
        from shared.db import SyncSessionLocal
        return SyncSessionLocal

    @staticmethod
    def _utc(value: datetime | None) -> datetime | None:
        if value is None:
            return None
        return value if value.tzinfo is not None else value.replace(tzinfo=timezone.utc)

    @staticmethod
    def _timestamp(value: Any) -> float:
        try:
            return float(value)
        except (TypeError, ValueError):
            return 0.0

    @staticmethod
    def _integer(value: Any) -> int:
        try:
            return max(0, int(value))
        except (TypeError, ValueError):
            return 0

    @staticmethod
    def _from_epoch(value: Any) -> datetime | None:
        stamp = DatabaseOtpStore._timestamp(value)
        return datetime.fromtimestamp(stamp, timezone.utc) if stamp > 0 else None

    def _ensure_global_row(self, session, now: datetime) -> OtpGlobalLimit:
        session.execute(text("""
            INSERT INTO otp_global_limits (key, window_start, requests)
            VALUES (:key, :window_start, 0)
            ON CONFLICT (key) DO NOTHING
        """), {"key": self._GLOBAL_KEY, "window_start": now})
        row = session.scalar(
            select(OtpGlobalLimit)
            .where(OtpGlobalLimit.key == self._GLOBAL_KEY)
            .with_for_update()
        )
        if row is None:
            raise RuntimeError("otp_global_limit_not_persisted")
        return row

    def _legacy_values(self, email: str, entry: dict[str, Any], now: datetime) -> dict[str, Any] | None:
        window_start = self._from_epoch(entry.get("window_start"))
        sent_at = self._from_epoch(entry.get("sent_at"))
        expires_at = self._from_epoch(entry.get("expires_at"))
        activity = max(value for value in (window_start, sent_at, expires_at, now - timedelta(days=36500)) if value)
        if now - activity > timedelta(seconds=self._retention_seconds):
            return None

        salt = str(entry.get("salt") or "")
        code_hash = str(entry.get("code_hash") or "")
        if not (len(salt) == 32 and len(code_hash) == 64):
            plaintext = str(entry.get("code") or "")
            if plaintext:
                salt = secrets.token_hex(16)
                code_hash = hashlib.sha256((salt + plaintext).encode()).hexdigest()
            else:
                salt, code_hash = "", ""
        return {
            "email": email,
            "code_hash": code_hash or None,
            "salt": salt or None,
            "expires_at": expires_at,
            "attempts": self._integer(entry.get("attempts")),
            "sent_at": sent_at,
            "window_start": window_start or now,
            "requests": self._integer(entry.get("requests")),
            "updated_at": now,
        }

    def _migrate_legacy_sync(self) -> None:
        if self._legacy_checked:
            return
        with self._legacy_lock:
            if self._legacy_checked:
                return
            snapshot = self._legacy.snapshot_all() if self._legacy else {}
            now = datetime.now(timezone.utc)
            candidates: list[dict[str, Any]] = []
            for raw_email, entry in snapshot.items():
                if not isinstance(entry, dict):
                    continue
                email = normalize_email(str(raw_email))
                if not email:
                    continue
                values = self._legacy_values(email, entry, now)
                if values is not None:
                    candidates.append(values)
            with self._factory()() as session, session.begin():
                for values in candidates:
                    session.execute(text("""
                        INSERT INTO otp_challenges
                            (email, code_hash, salt, expires_at, attempts, sent_at,
                             window_start, requests, updated_at)
                        VALUES
                            (:email, :code_hash, :salt, :expires_at, :attempts, :sent_at,
                             :window_start, :requests, :updated_at)
                        ON CONFLICT (email) DO NOTHING
                    """), values)
                global_row = self._ensure_global_row(session, now)
                active_legacy_requests = sum(
                    value["requests"] for value in candidates
                    if now - value["window_start"] < timedelta(seconds=self._global_window_seconds)
                )
                global_row.requests = max(int(global_row.requests), active_legacy_requests)
            self._legacy_checked = True

    def _prune(self, session, now: datetime) -> None:
        cutoff = now - timedelta(seconds=self._retention_seconds)
        session.execute(delete(OtpChallenge).where(and_(
            OtpChallenge.window_start < cutoff,
            or_(OtpChallenge.sent_at.is_(None), OtpChallenge.sent_at < cutoff),
            or_(OtpChallenge.expires_at.is_(None), OtpChallenge.expires_at < cutoff),
        )))

    def _put_sync(self, email: str, code: str, expires_at: float) -> str:
        self._migrate_legacy_sync()
        owner = normalize_email(email)
        now = datetime.now(timezone.utc)
        expires = datetime.fromtimestamp(expires_at, timezone.utc)
        salt = secrets.token_hex(16)
        code_hash = hashlib.sha256((salt + code).encode()).hexdigest()
        with self._factory()() as session, session.begin():
            self._prune(session, now)
            global_row = self._ensure_global_row(session, now)
            global_start = self._utc(global_row.window_start) or now
            if now - global_start >= timedelta(seconds=self._global_window_seconds):
                global_row.window_start = now
                global_row.requests = 0
                global_start = now
            if int(global_row.requests) >= self._global_request_limit:
                retry = max(1, int((global_start + timedelta(seconds=self._global_window_seconds) - now).total_seconds()) + 1)
                raise HTTPException(
                    status_code=429,
                    detail="otp_service_busy",
                    headers={"Retry-After": str(retry)},
                )

            challenge = session.scalar(
                select(OtpChallenge)
                .where(OtpChallenge.email == owner)
                .with_for_update()
            )
            if challenge is None:
                challenge = OtpChallenge(
                    email=owner, attempts=0, window_start=now, requests=0,
                )
                session.add(challenge)
            sent_at = self._utc(challenge.sent_at)
            if sent_at is not None and now - sent_at < timedelta(seconds=self._resend_cooldown_seconds):
                retry = max(1, int((sent_at + timedelta(seconds=self._resend_cooldown_seconds) - now).total_seconds()) + 1)
                raise HTTPException(
                    status_code=429,
                    detail="otp_request_too_frequent",
                    headers={"Retry-After": str(retry)},
                )
            per_email_start = self._utc(challenge.window_start) or now
            in_window = now - per_email_start < timedelta(seconds=self._per_email_window_seconds)
            requests = int(challenge.requests) if in_window else 0
            attempts = int(challenge.attempts) if in_window else 0
            if requests >= self._per_email_request_limit or attempts >= self._per_email_attempt_limit:
                retry = max(1, int((per_email_start + timedelta(seconds=self._per_email_window_seconds) - now).total_seconds()) + 1) if in_window else self._per_email_window_seconds
                raise HTTPException(
                    status_code=429,
                    detail="too_many_attempts",
                    headers={"Retry-After": str(retry)},
                )
            challenge.code_hash = code_hash
            challenge.salt = salt
            challenge.expires_at = expires
            challenge.attempts = attempts
            challenge.sent_at = now
            challenge.window_start = per_email_start if in_window else now
            challenge.requests = requests + 1
            challenge.updated_at = now
            global_row.requests = int(global_row.requests) + 1
        return salt

    async def put(self, email: str, code: str, expires_at: float) -> str:
        return await asyncio.to_thread(self._put_sync, email, code, expires_at)

    def _invalidate_sync(self, email: str, expected_salt: str | None) -> None:
        self._migrate_legacy_sync()
        owner = normalize_email(email)
        with self._factory()() as session, session.begin():
            challenge = session.scalar(
                select(OtpChallenge)
                .where(OtpChallenge.email == owner)
                .with_for_update()
            )
            if challenge is None:
                return
            if expected_salt is not None and challenge.salt != expected_salt:
                return
            challenge.code_hash = None

    async def invalidate(self, email: str, *, expected_salt: str | None = None) -> None:
        await asyncio.to_thread(self._invalidate_sync, email, expected_salt)

    def _verify_sync(
        self,
        email: str,
        digits: str,
        on_success: Callable[[], None] | None,
        before_challenge: Callable[[Any], None] | None = None,
        on_success_in_session: Callable[[Any], None] | None = None,
    ) -> tuple[str, ...]:
        self._migrate_legacy_sync()
        owner = normalize_email(email)
        now = datetime.now(timezone.utc)
        result: tuple[str, ...] = ()
        with self._factory()() as session, session.begin():
            if before_challenge is not None:
                before_challenge(session)
            challenge = session.scalar(
                select(OtpChallenge)
                .where(OtpChallenge.email == owner)
                .with_for_update()
            )
            if challenge is None or not challenge.code_hash or not challenge.salt:
                return ("no_otp_requested",)
            expires_at = self._utc(challenge.expires_at)
            if expires_at is None or now > expires_at:
                return ("otp_expired",)
            challenge.attempts = int(challenge.attempts) + 1
            if int(challenge.attempts) > self._per_email_attempt_limit:
                result = ("too_many_attempts",)
            else:
                digest = hashlib.sha256((challenge.salt + digits).encode()).hexdigest()
                if not hmac.compare_digest(digest, challenge.code_hash):
                    result = ("invalid_code",)
                else:
                    if on_success_in_session is not None:
                        on_success_in_session(session)
                    elif on_success is not None:
                        on_success()
                    challenge.code_hash = None
        return result

    async def verify(
        self,
        email: str,
        digits: str,
        on_success: Callable[[], None] | None = None,
    ) -> tuple[str, ...]:
        return await asyncio.to_thread(self._verify_sync, email, digits, on_success)

    async def verify_and_register(
        self,
        email: str,
        digits: str,
        session_token: str,
        sessions: Any,
    ) -> tuple[str, ...]:
        """Consume an OTP and stage its bearer session in one DB transaction."""
        return await asyncio.to_thread(
            self._verify_sync,
            email,
            digits,
            None,
            lambda session: sessions.lock_account_in_session(session, email),
            lambda session: sessions.register_in_session(
                session, session_token, email,
            ),
        )

    def _forget_sync(self, email: str) -> None:
        self._migrate_legacy_sync()
        owner = normalize_email(email)
        with self._factory()() as session, session.begin():
            session.execute(delete(OtpChallenge).where(OtpChallenge.email == owner))

    async def forget(self, email: str) -> None:
        # Remove the rolling-migration source first so a later process cannot
        # resurrect a deleted account's old challenge.
        await self.forget_legacy(email)
        await asyncio.to_thread(self._forget_sync, email)

    async def forget_legacy(self, email: str) -> None:
        """Remove only the old file-backed migration source."""
        if self._legacy is not None:
            await self._legacy.forget(email)
