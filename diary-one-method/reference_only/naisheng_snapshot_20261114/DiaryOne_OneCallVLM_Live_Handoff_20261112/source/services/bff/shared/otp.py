"""ACC03 OTP — shared by Dev Lite and production BFF."""
from __future__ import annotations

import asyncio
import json
import re
import hashlib
import hmac
import secrets
import smtplib
import ssl
import time
from copy import deepcopy
from dataclasses import dataclass
from email.message import EmailMessage
from pathlib import Path
from typing import Any, Protocol

from pydantic import BaseModel, Field, field_validator
from fastapi import HTTPException
from shared.state_lock import state_lock
from shared.atomic_file import atomic_write_text

OTP_GLOBAL_WINDOW_SECONDS = 15 * 60
OTP_GLOBAL_REQUEST_LIMIT = 300
OTP_STATE_RETENTION_SECONDS = 24 * 60 * 60

class OtpRequestBody(BaseModel):
    email: str = Field(min_length=3, max_length=320)

    @field_validator("email")
    @classmethod
    def valid_email(cls, value: str) -> str:
        value = value.strip().lower()
        if not re.fullmatch(r"[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+", value):
            raise ValueError("Invalid email address")
        return value


class OtpVerifyBody(OtpRequestBody):
    code: str = Field(pattern=r"^[0-9]{6}$")


@dataclass(frozen=True)
class OtpMailConfig:
    smtp_host: str = ""
    smtp_port: int = 465
    smtp_user: str = ""
    smtp_password: str = ""
    smtp_from: str = ""
    smtp_security: str = "ssl"
    otp_ttl_seconds: int = 600
    expose_otp_in_response: bool = True
    strict_smtp_required: bool = False  # Dev Lite: 503 when no SMTP and expose=false

    def smtp_configured(self) -> bool:
        return bool(self.smtp_host.strip() and self.smtp_from.strip())


def normalize_email(email: str) -> str:
    return email.strip().lower()


def normalize_code_digits(code: str) -> str:
    return "".join(c for c in code if c.isdigit())


def generate_otp_code() -> str:
    return f"{secrets.randbelow(1000000):06d}"


def issue_session_token(email: str) -> dict[str, Any]:
    nickname = email.split("@")[0] or "Guest"
    return {
        "ok": True,
        "email": email,
        "session_token": secrets.token_urlsafe(24),
        "profile": {"email": email, "nickname": nickname},
    }


def send_otp_email_blocking(cfg: OtpMailConfig, to_email: str, code: str) -> None:
    if not cfg.smtp_configured():
        raise RuntimeError("smtp_not_configured")
    msg = EmailMessage()
    msg["Subject"] = "Diary One verification code"
    msg["From"] = cfg.smtp_from.strip()
    msg["To"] = to_email
    msg.set_content(
        f"Your Diary One code is: {code}\n\n"
        f"It expires in {cfg.otp_ttl_seconds // 60} minutes.\n"
        "If you did not request this, ignore this email.\n"
    )
    host = cfg.smtp_host.strip()
    port = int(cfg.smtp_port)
    user = cfg.smtp_user.strip()
    password = cfg.smtp_password
    security = (cfg.smtp_security or "ssl").lower()
    if security == "ssl":
        context = ssl.create_default_context()
        with smtplib.SMTP_SSL(host, port, context=context, timeout=30) as smtp:
            if user:
                smtp.login(user, password)
            smtp.send_message(msg)
    elif security == "starttls":
        context = ssl.create_default_context()
        with smtplib.SMTP(host, port, timeout=30) as smtp:
            smtp.ehlo()
            smtp.starttls(context=context)
            smtp.ehlo()
            if user:
                smtp.login(user, password)
            smtp.send_message(msg)
    else:
        with smtplib.SMTP(host, port, timeout=30) as smtp:
            if user:
                smtp.login(user, password)
            smtp.send_message(msg)


class SessionRegistrar(Protocol):
    def register(self, session_token: str, email: str) -> None: ...


class OtpStoreProtocol(Protocol):
    async def put(self, email: str, code: str, expires_at: float) -> str: ...
    async def forget(self, email: str) -> None: ...
    async def invalidate(self, email: str, *, expected_salt: str | None = None) -> None: ...
    async def verify(self, email: str, digits: str, on_success=None) -> tuple[str, ...]: ...


class OtpStore:
    def __init__(self, persist_path: Path | None = None) -> None:
        self._data: dict[str, dict[str, Any]] = {}
        self._path = persist_path
        with state_lock(self._path):
            self._load()
            if self._prune_stale(time.time()):
                self._save()

    def _load(self) -> None:
        if self._path and not self._path.exists():
            self._data = {}
            return
        if self._path and self._path.exists():
            data = json.loads(self._path.read_text(encoding="utf-8"))
            if not isinstance(data, dict):
                raise ValueError("Invalid OTP state")
            self._data = data

    def _save(self) -> None:
        if not self._path:
            return
        self._path.parent.mkdir(parents=True, exist_ok=True)
        atomic_write_text(self._path, json.dumps(self._data, ensure_ascii=False, indent=2))

    @staticmethod
    def _number(value: Any) -> float:
        try:
            return float(value)
        except (TypeError, ValueError):
            return 0.0

    def _prune_stale(self, now: float) -> bool:
        dead = []
        for email, entry in self._data.items():
            if not isinstance(entry, dict):
                dead.append(email)
                continue
            activity = max(self._number(entry.get("sent_at")),
                           self._number(entry.get("expires_at")),
                           self._number(entry.get("window_start")))
            if activity <= 0 or now - activity > OTP_STATE_RETENTION_SECONDS:
                dead.append(email)
        for email in dead:
            self._data.pop(email, None)
        return bool(dead)

    def _recent_request_count(self, now: float) -> int:
        count = 0
        for entry in self._data.values():
            if not isinstance(entry, dict):
                continue
            if now - self._number(entry.get("window_start")) < OTP_GLOBAL_WINDOW_SECONDS:
                try:
                    count += max(0, int(entry.get("requests", 0)))
                except (TypeError, ValueError):
                    continue
        return count

    def snapshot_all(self) -> dict[str, dict[str, Any]]:
        """Return a locked copy for one-way production database migration."""
        with state_lock(self._path):
            self._load()
            if self._prune_stale(time.time()):
                self._save()
            return deepcopy(self._data)

    async def put(self, email: str, code: str, expires_at: float) -> str:
        with state_lock(self._path):
            self._load()
            now = time.time()
            pruned = self._prune_stale(now)
            if self._recent_request_count(now) >= OTP_GLOBAL_REQUEST_LIMIT:
                if pruned:
                    self._save()
                raise HTTPException(
                    status_code=429,
                    detail="otp_service_busy",
                    headers={"Retry-After": str(OTP_GLOBAL_WINDOW_SECONDS)},
                )
            old = self._data.get(email, {})
            sent_at = float(old.get("sent_at", 0))
            if now - sent_at < 60:
                raise HTTPException(status_code=429, detail="otp_request_too_frequent", headers={"Retry-After": "60"})
            in_window = now - float(old.get("window_start", 0)) < 900
            requests = int(old.get("requests", 0)) if in_window else 0
            attempts = int(old.get("attempts", 0)) if in_window else 0
            if requests >= 5 or attempts >= 8:
                raise HTTPException(status_code=429, detail="too_many_attempts", headers={"Retry-After": "900"})
            salt = secrets.token_hex(16)
            self._data[email] = {"code_hash": hashlib.sha256((salt + code).encode()).hexdigest(),
                "salt": salt, "expires_at": expires_at, "attempts": attempts,
                "sent_at": now, "window_start": old.get("window_start", now) if in_window else now,
                "requests": requests + 1}
            self._save()
            # Bind delivery cleanup to this issuance, even if two generated
            # codes happen to contain the same six digits.
            return salt

    async def forget(self, email: str) -> None:
        with state_lock(self._path):
            self._load()
            self._data.pop(normalize_email(email), None)
            self._save()

    async def invalidate(self, email: str, *, expected_salt: str | None = None) -> None:
        """Remove the code after delivery failure but preserve rate limits."""
        with state_lock(self._path):
            self._load()
            entry = self._data.get(email)
            if entry:
                if expected_salt is not None and entry.get('salt') != expected_salt:
                    return
                entry.pop("code_hash", None)
                entry.pop("code", None)
                self._save()

    async def verify(
        self,
        email: str,
        digits: str,
        on_success=None,
    ) -> tuple[str, ...]:
        """Return () on success, or error detail string."""
        with state_lock(self._path):
            self._load()
            entry = self._data.get(email)
            if not entry or not (entry.get("code_hash") or entry.get("code")):
                return ("no_otp_requested",)
            if time.time() > float(entry["expires_at"]):
                return ("otp_expired",)
            entry["attempts"] = int(entry.get("attempts", 0)) + 1
            if entry["attempts"] > 8:
                self._save()
                return ("too_many_attempts",)
            digest = hashlib.sha256((entry.get("salt", "") + digits).encode()).hexdigest()
            expected = entry.get("code_hash")
            matches = hmac.compare_digest(digest, expected) if expected else hmac.compare_digest(digits, str(entry.get("code", "")))
            if not matches:
                self._save()
                return ("invalid_code",)
            if on_success is not None:
                on_success()
            entry.pop("code_hash", None)
            entry.pop("code", None)
            self._save()
            return ()


class OtpService:
    def __init__(self, mail: OtpMailConfig, store: OtpStoreProtocol) -> None:
        self.mail = mail
        self.store = store

    async def request(self, email: str) -> dict[str, Any]:
        email = normalize_email(email)
        if not self.mail.smtp_configured() and not self.mail.expose_otp_in_response:
            return {"_error": "smtp_required", "ok": False}
        code = generate_otp_code()
        expires = time.time() + self.mail.otp_ttl_seconds
        issuance = await self.store.put(email, code, expires)

        out: dict[str, Any] = {
            "ok": True,
            "email": email,
            "ttl_seconds": self.mail.otp_ttl_seconds,
        }

        if self.mail.smtp_configured():
            try:
                await asyncio.to_thread(send_otp_email_blocking, self.mail, email, code)
            except Exception:
                await self.store.invalidate(email, expected_salt=issuance)
                raise
            out["message"] = "OTP sent by email."
            out["delivery"] = "smtp"
            if self.mail.expose_otp_in_response:
                out["dev_code"] = code
            return out

        out["message"] = "OTP issued. Configure SMTP_* for real email delivery."
        if self.mail.expose_otp_in_response:
            out["dev_code"] = code
            out["delivery"] = "response_only"
            return out

        out["delivery"] = "email_not_configured"
        if self.mail.strict_smtp_required:
            return {"_error": "smtp_required", **out}
        return out

    async def verify(
        self,
        email: str,
        code: str,
        sessions: SessionRegistrar | None = None,
    ) -> tuple[dict[str, Any] | None, str | None]:
        email = normalize_email(email)
        digits = code
        if not re.fullmatch(r"[0-9]{6}", digits):
            return None, "invalid_code"
        body = issue_session_token(email)
        atomic_verify = getattr(self.store, "verify_and_register", None)
        register_in_session = getattr(sessions, "register_in_session", None) if sessions else None
        if callable(atomic_verify) and callable(register_in_session):
            err = await atomic_verify(
                email, digits, str(body["session_token"]), sessions,
            )
            if err:
                return None, err[0]
            return body, None

        def register():
            if sessions:
                sessions.register(str(body["session_token"]), email)
        err = await self.store.verify(email, digits, on_success=register)
        if err:
            return None, err[0]
        return body, None
