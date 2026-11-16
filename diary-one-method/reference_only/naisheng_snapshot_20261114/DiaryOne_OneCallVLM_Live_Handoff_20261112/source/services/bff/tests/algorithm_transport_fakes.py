"""Adapters for legacy unit-test clients after production moved to streaming."""
from __future__ import annotations

import json


class _StreamedResponse:
    def __init__(self, response):
        self.status_code = getattr(
            response, "status_code", 200 if getattr(response, "is_success", True) else 503,
        )
        self.headers = dict(getattr(response, "headers", {}) or {})
        self.headers.setdefault("content-type", "application/json")
        self._body = json.dumps(response.json()).encode("utf-8")

    async def aiter_bytes(self):
        yield self._body


class _StreamContext:
    def __init__(self, client, method, url, kwargs):
        self.client, self.method, self.url, self.kwargs = client, method, url, kwargs

    async def __aenter__(self):
        operation = getattr(self.client, self.method.lower())
        response = await operation(self.url, **self.kwargs)
        return _StreamedResponse(response)

    async def __aexit__(self, *_):
        return None


class StreamableClient:
    """Make existing get/post fakes implement the httpx streaming surface."""

    def stream(self, method, url, **kwargs):
        return _StreamContext(self, method, url, kwargs)
