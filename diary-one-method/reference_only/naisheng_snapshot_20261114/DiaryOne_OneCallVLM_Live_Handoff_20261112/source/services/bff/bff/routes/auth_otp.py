"""ACC03 OTP — production BFF (shared logic with Dev Lite)."""
from __future__ import annotations

import os
import shutil
from pathlib import Path
from shared.state_lock import state_lock
from typing import Any

from fastapi import APIRouter, HTTPException, Header
from shared.api_auth import parse_bearer

from shared.config import settings
from shared.otp import OtpMailConfig, OtpRequestBody, OtpService, OtpStore, OtpVerifyBody
from shared.oauth import OAuthBody, exchange_oauth
from shared.sessions import SessionStore
from shared.database_sessions import DatabaseSessionStore
from shared.database_otp import DatabaseOtpStore

router = APIRouter(prefix="/v1/auth")

_SESSIONS_PATH = Path(__file__).resolve().parents[2] / "data" / "sessions.json"
_SESSIONS_PATH = Path(os.environ.get("SESSION_STORE_PATH") or _SESSIONS_PATH)
_legacy_path = Path(__file__).resolve().parents[2] / "data" / "sessions.json"
with state_lock(_SESSIONS_PATH):
    if not _SESSIONS_PATH.exists() and _legacy_path.exists() and _legacy_path != _SESSIONS_PATH:
        _migration = _SESSIONS_PATH.with_suffix(".migration")
        shutil.copyfile(_legacy_path, _migration)
        _migration.replace(_SESSIONS_PATH)
_legacy_sessions = SessionStore(_SESSIONS_PATH)
_sessions = DatabaseSessionStore(legacy=_legacy_sessions)
_legacy_otp = OtpStore(_SESSIONS_PATH.with_name("otp.json"))
_smtp_ready = bool(settings.smtp_host.strip() and settings.smtp_from.strip())
_otp = OtpService(
    OtpMailConfig(
        smtp_host=settings.smtp_host,
        smtp_port=settings.smtp_port,
        smtp_user=settings.smtp_user,
        smtp_password=settings.smtp_password,
        smtp_from=settings.smtp_from,
        smtp_security=settings.smtp_security,
        otp_ttl_seconds=settings.otp_ttl_seconds,
        expose_otp_in_response=settings.expose_otp_in_response,
        # When SMTP is configured, require send success (no silent local-only).
        strict_smtp_required=True,
    ),
    DatabaseOtpStore(legacy=_legacy_otp),
)


def session_store() -> DatabaseSessionStore:
    return _sessions


@router.post("/otp/request")
async def otp_request(body: OtpRequestBody) -> dict[str, Any]:
    try:
        out = await _otp.request(body.email)
    except HTTPException:
        raise
    except Exception as e:  # noqa: BLE001
        raise HTTPException(status_code=502, detail="smtp_send_failed") from e
    if out.get("_error") == "smtp_required":
        raise HTTPException(
            status_code=503,
            detail="smtp_required: set SMTP_HOST/SMTP_FROM or EXPOSE_OTP_IN_RESPONSE=true",
        )
    return out


@router.post("/otp/verify")
async def otp_verify(body: OtpVerifyBody) -> dict[str, Any]:
    result, err = await _otp.verify(body.email, body.code, sessions=_sessions)
    if err:
        status = 429 if err == "too_many_attempts" else 400
        raise HTTPException(status_code=status, detail=err)
    return result or {}


@router.post("/oauth")
async def oauth_login(body: OAuthBody) -> dict[str, Any]:
    return await exchange_oauth(body, _sessions, distributed=True)


def native_session(authorization: str | None) -> tuple[str, str]:
    token = parse_bearer(authorization)
    email = _sessions.resolve_email(token or '')
    if not email:
        raise HTTPException(status_code=401, detail='session_expired')
    return token, email


@router.get('/session')
async def get_session(authorization: str | None = Header(default=None)) -> dict[str, Any]:
    token = parse_bearer(authorization)
    resolve_session = getattr(_sessions, "resolve_session", None)
    if callable(resolve_session):
        resolved = resolve_session(token or "")
        if resolved is None:
            raise HTTPException(status_code=401, detail='session_expired')
        _, scope = resolved
        return {'scope_id': scope, 'mode': 'authenticated'}
    _, email = native_session(authorization)
    return {'scope_id': _sessions.account_scope(email), 'mode': 'authenticated'}


@router.post('/logout')
async def logout(authorization: str | None = Header(default=None)) -> dict[str, Any]:
    token, _ = native_session(authorization)
    _sessions.revoke_token(token)
    return {'ok': True}
