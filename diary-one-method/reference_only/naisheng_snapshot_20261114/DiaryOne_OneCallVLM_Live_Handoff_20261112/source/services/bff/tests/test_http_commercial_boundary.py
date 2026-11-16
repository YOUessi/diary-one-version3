from types import SimpleNamespace

import pytest

from shared.http_security import PUBLIC_JOB_FAILURE, cors_origins, secure_api_response
from bff.routes import health as production_health
from dev_lite import app as dev
from dev_lite import share_compose as dev_compose, share_recap as dev_recap
from bff.routes import share_compose as production_compose, share_recap as production_recap
from unittest.mock import AsyncMock
import asyncio
from algorithm_transport_fakes import StreamableClient


def test_cors_is_disabled_by_default_and_requires_explicit_origins():
    assert cors_origins("") == []
    assert cors_origins("https://app.example.com, http://localhost:8081,https://APP.example.com/") == [
        "https://app.example.com", "http://localhost:8081"
    ]
    for invalid in ("*", "app.example.com", "https://user:pass@app.example.com", "https://app.example.com/path"):
        with pytest.raises(ValueError):
            cors_origins(invalid)


def test_sensitive_api_responses_are_non_cacheable_and_hardened():
    response = SimpleNamespace(headers={})
    secure_api_response("/v1/jobs/id", response)
    assert response.headers["Cache-Control"] == "no-store"
    assert response.headers["Pragma"] == "no-cache"
    assert response.headers["X-Content-Type-Options"] == "nosniff"
    assert response.headers["Referrer-Policy"] == "no-referrer"
    assert response.headers["X-Frame-Options"] == "DENY"


def test_public_job_failure_is_stable_and_contains_no_internal_detail():
    assert PUBLIC_JOB_FAILURE == "Cloud processing failed"
    assert "path" not in PUBLIC_JOB_FAILURE.lower()


def test_production_health_does_not_disclose_internal_url_or_security_switches(monkeypatch):
    class Response:
        is_success = False
    class Client(StreamableClient):
        async def __aenter__(self): return self
        async def __aexit__(self, *_): return None
        async def get(self, *_args, **_kwargs): return Response()
    monkeypatch.setattr(production_health.httpx, "AsyncClient", lambda **_kwargs: Client())
    monkeypatch.setattr(production_health.worker_health, "status", lambda: {"available": False})
    body = asyncio.run(production_health.health())
    assert "base_url" not in body["x02"]
    assert not {"expose_otp_in_response", "allow_mock_preview", "smtp_configured"} & set(body)


def test_dev_lite_health_does_not_disclose_internal_url_or_security_switches(monkeypatch):
    monkeypatch.setattr(dev, "_x02_health", AsyncMock(return_value=(False, {})))
    monkeypatch.setattr(dev, "get_embedder", lambda: None)
    monkeypatch.setattr(dev, "mobileclip_status", lambda: {"ready": False})
    body = asyncio.run(dev.health())
    assert "base_url" not in body["x02"]
    assert not {"api_token_required", "expose_otp_in_response", "allow_mock_preview", "smtp_configured"} & set(body)


def test_dev_lite_share_routes_use_the_production_validation_contract():
    assert dev_compose.production_render_collage is production_compose.render_collage
    assert dev_compose.production_render_illustrated is production_compose.render_illustrated
    assert dev_recap._validated_plan is production_recap._validated_plan
    assert dev_recap._render_with_audio is production_recap._render_with_audio
