"""Authentication inputs stay small without reducing evidence upload capacity."""
import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest
from fastapi import FastAPI, HTTPException, Request
from fastapi.testclient import TestClient
from pydantic import ValidationError

from shared.api_auth import MAX_BEARER_TOKEN_LENGTH, parse_bearer, require_api_bearer
from shared.oauth import OAuthBody
from shared.upload_limit import AUTH_REQUEST_MAX_BYTES, UploadLimitMiddleware


def bounded_app():
    app = FastAPI()
    app.add_middleware(UploadLimitMiddleware)

    @app.post("/v1/auth/oauth")
    async def auth(request: Request):
        return {"bytes": len(await request.body())}

    @app.post("/v1/day-revisions")
    async def evidence(request: Request):
        return {"bytes": len(await request.body())}

    return app


def test_auth_content_length_is_rejected_before_endpoint():
    with TestClient(bounded_app()) as client:
        response = client.post("/v1/auth/oauth", content=b"x" * (AUTH_REQUEST_MAX_BYTES + 1))
    assert response.status_code == 413
    assert response.json()["detail"] == "Authentication request exceeds 32 KiB limit"


def test_chunked_auth_body_is_stopped_at_same_limit():
    chunks = iter([b"x" * 20_000, b"y" * 20_000])
    with TestClient(bounded_app()) as client:
        response = client.post("/v1/auth/oauth", content=chunks)
    assert response.status_code == 413


def test_evidence_route_keeps_large_upload_budget():
    body = b"x" * (AUTH_REQUEST_MAX_BYTES + 1)
    with TestClient(bounded_app()) as client:
        response = client.post("/v1/day-revisions", content=body)
    assert response.status_code == 200 and response.json()["bytes"] == len(body)


@pytest.mark.parametrize("provider,token", [
    ("g" * 17, "x" * 20),
    ("google", "x" * (16 * 1024 + 1)),
])
def test_oauth_model_rejects_excess_fields(provider, token):
    with pytest.raises(ValidationError):
        OAuthBody(provider=provider, identity_token=token)


def test_oauth_model_preserves_realistic_maximum_token():
    body = OAuthBody(provider="google", identity_token="x" * (16 * 1024))
    assert len(body.identity_token) == 16 * 1024


def test_oversized_bearer_is_rejected_without_session_lookup():
    sessions = Mock()
    authorization = "Bearer " + "x" * (MAX_BEARER_TOKEN_LENGTH + 1)
    assert parse_bearer(authorization) is None
    with pytest.raises(HTTPException) as failure:
        require_api_bearer(authorization, "", sessions)
    assert getattr(failure.value, "status_code", None) == 401
    sessions.resolve_email.assert_not_called()


def test_negative_content_length_is_invalid():
    with TestClient(bounded_app()) as client:
        response = client.post(
            "/v1/auth/oauth", content=b"", headers={"Content-Length": "-1"},
        )
    assert response.status_code == 400


def test_oauth_concurrency_saturation_fails_before_provider_or_session(monkeypatch):
    from shared import oauth
    monkeypatch.setattr(oauth, "_oauth_slots", asyncio.Semaphore(0))
    monkeypatch.setattr(oauth, "OAUTH_QUEUE_TIMEOUT_SECONDS", 0.001)
    provider = AsyncMock()
    sessions = SimpleNamespace(register=Mock())
    monkeypatch.setattr(oauth, "_google_email", provider)
    with pytest.raises(HTTPException) as failure:
        asyncio.run(oauth.exchange_oauth(
            OAuthBody(provider="google", identity_token="x" * 20), sessions,
        ))
    assert failure.value.status_code == 429
    assert failure.value.detail == "oauth_service_busy"
    provider.assert_not_awaited()
    sessions.register.assert_not_called()
