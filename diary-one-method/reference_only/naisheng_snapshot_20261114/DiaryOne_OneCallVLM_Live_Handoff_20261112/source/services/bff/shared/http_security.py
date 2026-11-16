"""Fail-closed HTTP boundary helpers shared by production BFF and Dev Lite."""
from __future__ import annotations

from urllib.parse import urlsplit


def cors_origins(raw: str) -> list[str]:
    origins: list[str] = []
    for item in str(raw or "").split(","):
        value = item.strip()
        if not value:
            continue
        parsed = urlsplit(value)
        if (parsed.scheme not in {"http", "https"} or not parsed.netloc or parsed.username
                or parsed.password or parsed.path not in {"", "/"} or parsed.query or parsed.fragment
                or value == "*"):
            raise ValueError("CORS_ALLOWED_ORIGINS must contain explicit HTTP(S) origins")
        normalized = f"{parsed.scheme}://{parsed.netloc.lower()}"
        if normalized not in origins:
            origins.append(normalized)
    return origins


def secure_api_response(path: str, response):
    response.headers.setdefault("X-Content-Type-Options", "nosniff")
    response.headers.setdefault("Referrer-Policy", "no-referrer")
    response.headers.setdefault("X-Frame-Options", "DENY")
    if path in {"/health", "/ready", "/v1/account"} or path.startswith("/v1/"):
        response.headers.setdefault("Cache-Control", "no-store")
        response.headers.setdefault("Pragma", "no-cache")
    return response


PUBLIC_JOB_FAILURE = "Cloud processing failed"
