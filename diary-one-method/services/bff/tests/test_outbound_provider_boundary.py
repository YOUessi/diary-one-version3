"""Bounded external OAuth and illustration provider transports."""
import asyncio
import json
import time
from io import BytesIO
from types import SimpleNamespace

import httpx
import pytest
from fastapi import HTTPException
from PIL import Image

from shared import oauth
from shared import illustration_provider as illustration


class TrackingStream(httpx.AsyncByteStream):
    def __init__(self, *chunks):
        self.chunks = chunks
        self.consumed = False

    async def __aiter__(self):
        self.consumed = True
        for chunk in self.chunks:
            yield chunk


def install_client(monkeypatch, module, handler):
    real_client = httpx.AsyncClient
    monkeypatch.setattr(
        module.httpx, "AsyncClient",
        lambda **kwargs: real_client(transport=httpx.MockTransport(handler), **kwargs),
    )


def image_bytes():
    out = BytesIO()
    Image.new("RGB", (64, 64), "blue").save(out, "JPEG")
    return out.getvalue()


def google_claims():
    return {
        "aud": "our-google-client",
        "iss": "https://accounts.google.com",
        "exp": str(time.time() + 600),
        "sub": "stable-google-subject",
        "email": "user@example.com",
        "email_verified": "true",
    }


def test_google_valid_bounded_json_still_passes(monkeypatch):
    monkeypatch.setattr(oauth, "settings", SimpleNamespace(google_client_ids="our-google-client"))
    calls = []
    def handler(request):
        calls.append(request)
        return httpx.Response(200, json=google_claims(), request=request)
    install_client(monkeypatch, oauth, handler)
    assert asyncio.run(oauth._google_email("identity-token")) == "user@example.com"
    assert len(calls) == 1 and calls[0].url.host == "oauth2.googleapis.com"


@pytest.mark.parametrize("kind", ["oversized", "html", "redirect", "array"])
def test_google_rejects_unbounded_or_invalid_provider_responses(monkeypatch, kind):
    monkeypatch.setattr(oauth, "settings", SimpleNamespace(google_client_ids="our-google-client"))
    calls = []
    unread = TrackingStream(b"provider-private-body")
    def handler(request):
        calls.append(request)
        if kind == "oversized":
            return httpx.Response(200, headers={"content-type": "application/json",
                "content-length": str(oauth.OAUTH_JSON_MAX_BYTES + 1)}, stream=unread, request=request)
        if kind == "html":
            return httpx.Response(200, headers={"content-type": "text/html"}, stream=unread, request=request)
        if kind == "redirect":
            return httpx.Response(302, headers={"location": "https://attacker.invalid/"},
                                  stream=unread, request=request)
        return httpx.Response(200, json=[], request=request)
    install_client(monkeypatch, oauth, handler)
    with pytest.raises(HTTPException) as failure:
        asyncio.run(oauth._google_email("identity-token"))
    assert failure.value.status_code == 401
    assert len(calls) == 1
    if kind != "array":
        assert unread.consumed is False


@pytest.mark.parametrize("kind", ["oversized", "html", "redirect", "array"])
def test_apple_jwks_rejects_unbounded_or_invalid_provider_responses(monkeypatch, kind):
    calls = []
    unread = TrackingStream(b"provider-private-body")
    def handler(request):
        calls.append(request)
        if kind == "oversized":
            return httpx.Response(200, headers={"content-type": "application/json",
                "content-length": str(oauth.OAUTH_JSON_MAX_BYTES + 1)}, stream=unread, request=request)
        if kind == "html":
            return httpx.Response(200, headers={"content-type": "text/html"}, stream=unread, request=request)
        if kind == "redirect":
            return httpx.Response(307, headers={"location": "https://attacker.invalid/"},
                                  stream=unread, request=request)
        return httpx.Response(200, json=[], request=request)
    install_client(monkeypatch, oauth, handler)
    with pytest.raises(HTTPException) as failure:
        asyncio.run(oauth._apple_jwks())
    assert failure.value.status_code == 401 and len(calls) == 1
    if kind != "array":
        assert unread.consumed is False


def provider_body(url="https://dashscope-result-hz.oss-cn-hangzhou.aliyuncs.com/result.png"):
    return {"output": {"choices": [{"message": {"content": [{"image": url}]}}]}}


@pytest.mark.parametrize("kind,code", [
    ("oversized_json", "illustration_invalid_provider_response"),
    ("html_json", "illustration_invalid_provider_response"),
    ("redirect", "illustration_generation_failed"),
    ("output_html", "illustration_invalid_output_type"),
    ("oversized_output", "illustration_output_too_large"),
    ("corrupt_output", "illustration_invalid_provider_output"),
])
def test_illustration_provider_and_download_boundaries(monkeypatch, kind, code):
    endpoint = "https://workspace.cn-beijing.maas.aliyuncs.com/api/v1/generation"
    monkeypatch.setenv("ILLUSTRATION_API_KEY", "test-secret")
    monkeypatch.setenv("ILLUSTRATION_API_URL", endpoint)
    calls = []
    unread = TrackingStream(b"private-provider-response")
    def handler(request):
        calls.append(request)
        if request.method == "POST":
            if kind == "oversized_json":
                return httpx.Response(200, headers={"content-type": "application/json",
                    "content-length": str(illustration.MAX_PROVIDER_JSON_BYTES + 1)},
                    stream=unread, request=request)
            if kind == "html_json":
                return httpx.Response(200, headers={"content-type": "text/html"},
                                      stream=unread, request=request)
            if kind == "redirect":
                return httpx.Response(307, headers={"location": endpoint + "/other"},
                                      stream=unread, request=request)
            return httpx.Response(200, json=provider_body(), request=request)
        if kind == "output_html":
            return httpx.Response(200, headers={"content-type": "text/html"},
                                  stream=unread, request=request)
        if kind == "corrupt_output":
            return httpx.Response(200, headers={"content-type": "image/png"},
                                  content=b"not-a-real-image", request=request)
        return httpx.Response(200, headers={"content-type": "image/png",
            "content-length": str(illustration.MAX_IMAGE_BYTES + 1)}, stream=unread, request=request)
    install_client(monkeypatch, illustration, handler)
    with pytest.raises(illustration.IllustrationError, match=code):
        asyncio.run(illustration.generate_illustration(image_bytes(), "A"))
    assert len(calls) == (1 if kind in {"oversized_json", "html_json", "redirect"} else 2)
    if kind != "corrupt_output":
        assert unread.consumed is False


def test_nonstandard_aliyun_port_is_not_trusted(monkeypatch):
    monkeypatch.setenv("ILLUSTRATION_API_KEY", "test-secret")
    monkeypatch.setenv("ILLUSTRATION_API_URL", "https://workspace.aliyuncs.com:444/generation")
    assert illustration.illustration_status()["configured"] is False
    with pytest.raises(illustration.IllustrationError, match="invalid_endpoint"):
        asyncio.run(illustration.generate_illustration(image_bytes(), "A"))
