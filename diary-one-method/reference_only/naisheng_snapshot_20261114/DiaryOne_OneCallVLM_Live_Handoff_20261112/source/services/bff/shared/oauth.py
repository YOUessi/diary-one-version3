"""Apple / Google identity token → Diary One session (same shape as OTP verify)."""
from __future__ import annotations

from typing import Any
import asyncio
import logging
import math

import httpx
from fastapi import HTTPException
from pydantic import BaseModel, Field

from shared.otp import issue_session_token
from shared.sessions import SessionStore
from shared.config import settings
from shared.outbound_response import OutboundResponseError, bounded_json_object
from shared.database_admission import DatabaseAdmissionLease, DatabaseAdmissionStore

OAUTH_JSON_MAX_BYTES = 64 * 1024
OAUTH_TIMEOUT = httpx.Timeout(connect=5.0, read=10.0, write=10.0, pool=5.0)
OAUTH_MAX_CONCURRENT = 16
OAUTH_QUEUE_TIMEOUT_SECONDS = 2.0
_oauth_slots = asyncio.Semaphore(OAUTH_MAX_CONCURRENT)
_oauth_admission = DatabaseAdmissionStore()
logger = logging.getLogger(__name__)

class OAuthBody(BaseModel):
    provider: str = Field(min_length=3, max_length=16)
    identity_token: str = Field(min_length=20, max_length=16 * 1024)


async def exchange_oauth(
    body: OAuthBody,
    sessions: SessionStore,
    *,
    distributed: bool = False,
) -> dict[str, Any]:
    provider = body.provider.strip().lower()
    token = body.identity_token.strip()
    try:
        try:
            await asyncio.wait_for(_oauth_slots.acquire(), timeout=OAUTH_QUEUE_TIMEOUT_SECONDS)
        except TimeoutError as exc:
            raise HTTPException(
                status_code=429, detail="oauth_service_busy", headers={"Retry-After": "2"},
            ) from exc
        lease: DatabaseAdmissionLease | None = None
        try:
            if distributed:
                lease = await _acquire_global_oauth_slot()
            if provider == "google":
                email = await _google_email(token)
            elif provider == "apple":
                email = await _apple_email(token)
            else:
                raise HTTPException(status_code=400, detail="unsupported_provider")
        finally:
            if lease is not None:
                try:
                    await lease.release()
                except Exception:
                    logger.exception("Global OAuth admission lease release failed")
            _oauth_slots.release()
    except HTTPException:
        raise
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status_code=401, detail="oauth_verify_failed") from exc
    issued = issue_session_token(email)
    sessions.register(str(issued["session_token"]), email)
    issued["provider"] = provider
    return issued


async def _acquire_global_oauth_slot() -> DatabaseAdmissionLease:
    try:
        lease = await _oauth_admission.acquire(
            "oauth_external_verify", limit=OAUTH_MAX_CONCURRENT,
        )
    except Exception as exc:
        raise HTTPException(status_code=503, detail="oauth_admission_unavailable") from exc
    if lease is None:
        raise HTTPException(
            status_code=429, detail="oauth_service_busy", headers={"Retry-After": "2"},
        )
    return lease


async def _google_email(id_token: str) -> str:
    audiences = {value.strip() for value in settings.google_client_ids.split(',') if value.strip()}
    if not audiences:
        raise HTTPException(status_code=503, detail="google_sign_in_not_configured")
    try:
        async with httpx.AsyncClient(timeout=OAUTH_TIMEOUT, follow_redirects=False) as client:
            async with client.stream(
                "GET", "https://oauth2.googleapis.com/tokeninfo",
                params={"id_token": id_token},
            ) as response:
                if response.status_code != 200:
                    raise HTTPException(status_code=401, detail="google_token_rejected")
                data = await bounded_json_object(response, OAUTH_JSON_MAX_BYTES)
    except OutboundResponseError as exc:
        raise HTTPException(status_code=401, detail="google_token_rejected") from exc
    validate_google_claims(data, audiences)
    email = str(data.get("email") or "").strip().lower()
    verified = str(data.get("email_verified")).lower() in ("true", "1")
    if not email or not verified:
        raise HTTPException(status_code=401, detail="google_email_unverified")
    return email


def validate_google_claims(data: dict[str, Any], audiences: set[str]) -> None:
    """tokeninfo verifies the signature; the relying party still must verify its audience."""
    import time

    try:
        expires_at = float(data.get("exp", 0))
    except (TypeError, ValueError):
        expires_at = 0
    if (data.get("aud") not in audiences
            or data.get("iss") not in ("accounts.google.com", "https://accounts.google.com")
            or not math.isfinite(expires_at) or expires_at <= time.time()
            or not isinstance(data.get("sub"), str) or not data["sub"].strip()):
        raise HTTPException(status_code=401, detail="google_token_claims_rejected")


async def _apple_email(identity_token: str) -> str:
    jwks = await _apple_jwks()
    # Signature verification is CPU work; do not block all async API requests.
    return await asyncio.to_thread(_verified_apple_email, identity_token, jwks)


async def _apple_jwks() -> dict[str, Any]:
    try:
        async with httpx.AsyncClient(timeout=OAUTH_TIMEOUT, follow_redirects=False) as client:
            async with client.stream("GET", "https://appleid.apple.com/auth/keys") as response:
                if response.status_code != 200:
                    raise HTTPException(status_code=401, detail="apple_token_rejected")
                return await bounded_json_object(response, OAUTH_JSON_MAX_BYTES)
    except OutboundResponseError as exc:
        raise HTTPException(status_code=401, detail="apple_token_rejected") from exc


def _verified_apple_email(identity_token: str, jwks_data: dict[str, Any] | None = None) -> str:
    audiences = [value.strip() for value in settings.apple_client_ids.split(',') if value.strip()]
    if not audiences:
        raise HTTPException(status_code=503, detail="apple_sign_in_not_configured")
    import jwt
    from jwt import PyJWKClient

    if jwks_data is None:
        # Retained for direct/offline callers. Production fetches the same keys
        # through the bounded async transport above.
        jwks = PyJWKClient("https://appleid.apple.com/auth/keys", timeout=5)
        signing_key = jwks.get_signing_key_from_jwt(identity_token)
    else:
        header = jwt.get_unverified_header(identity_token)
        kid = header.get("kid")
        if header.get("alg") != "RS256" or not isinstance(kid, str) or not kid:
            raise HTTPException(status_code=401, detail="apple_token_rejected")
        keys = [key for key in jwt.PyJWKSet.from_dict(jwks_data).keys if key.key_id == kid]
        if len(keys) != 1:
            raise HTTPException(status_code=401, detail="apple_token_rejected")
        signing_key = keys[0]
    claims = jwt.decode(
        identity_token,
        signing_key.key,
        algorithms=["RS256"],
        audience=audiences,
        issuer="https://appleid.apple.com",
        options={"verify_aud": True, "require": ["exp", "iat", "sub"]},
    )
    email_claim, subject = claims.get('email'), claims.get('sub')
    if (not isinstance(email_claim, str) or not email_claim.strip()
            or not isinstance(subject, str) or not subject.strip()
            or str(claims.get('email_verified')).lower() not in ('true', '1')):
        # Never fabricate a relay email from a truncated subject or merge an
        # account using an email which Apple did not mark as verified.
        raise HTTPException(status_code=401, detail="apple_verified_email_required")
    return email_claim.strip().lower()
