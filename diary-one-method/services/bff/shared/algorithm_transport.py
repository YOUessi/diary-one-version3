"""Bounded HTTP transport for the trusted X02 algorithm contract.

httpx convenience methods buffer the complete response before returning.  X02
is a separately deployed service, so even an authenticated deployment must be
treated as an untrusted network boundary and read incrementally.
"""
from __future__ import annotations

import json
from typing import Any

import httpx

from shared.upload_capacity import MAX_CHECKPOINT_BYTES


MAX_ALGORITHM_HEALTH_BYTES = 64 * 1024
MAX_ALGORITHM_RESULT_BYTES = MAX_CHECKPOINT_BYTES

ALGORITHM_HEALTH_TIMEOUT = httpx.Timeout(
    connect=5.0, read=5.0, write=5.0, pool=5.0,
)
ALGORITHM_PREVIEW_TIMEOUT = httpx.Timeout(
    connect=10.0, read=900.0, write=300.0, pool=10.0,
)


def algorithm_client() -> httpx.AsyncClient:
    return httpx.AsyncClient(
        timeout=ALGORITHM_PREVIEW_TIMEOUT,
        follow_redirects=False,
    )


def _is_json_content_type(value: str) -> bool:
    media_type = value.partition(";")[0].strip().lower()
    return media_type == "application/json" or media_type.endswith("+json")


async def bounded_json_request(
    client: httpx.AsyncClient,
    method: str,
    url: str,
    *,
    max_bytes: int,
    error_prefix: str,
    timeout: httpx.Timeout,
    **request_kwargs: Any,
) -> dict[str, Any]:
    """Stream one JSON object and reject redirects, excess bytes, and HTML.

    Upstream error bodies are deliberately not read.  They can contain vendor
    details or secrets and are not needed for the stable operational error.
    """
    async with client.stream(
        method,
        url,
        timeout=timeout,
        **request_kwargs,
    ) as response:
        status = response.status_code
        if 300 <= status < 400:
            raise RuntimeError(f"{error_prefix}RedirectRejected: status={status}")
        if status < 200 or status >= 300:
            raise RuntimeError(f"{error_prefix}UpstreamError: status={status}")

        content_type = response.headers.get("content-type", "")
        if not _is_json_content_type(content_type):
            raise RuntimeError(f"{error_prefix}InvalidContentType")

        content_length = response.headers.get("content-length")
        if content_length:
            try:
                if int(content_length) > max_bytes:
                    raise RuntimeError(f"{error_prefix}TooLarge")
            except ValueError:
                # An invalid Content-Length is not trusted; the streaming cap
                # below remains authoritative.
                pass

        body = bytearray()
        async for chunk in response.aiter_bytes():
            if len(body) + len(chunk) > max_bytes:
                raise RuntimeError(f"{error_prefix}TooLarge")
            body.extend(chunk)

    try:
        value = json.loads(bytes(body))
    except (UnicodeDecodeError, json.JSONDecodeError):
        raise RuntimeError(f"{error_prefix}InvalidJson") from None
    if not isinstance(value, dict):
        raise RuntimeError(f"{error_prefix}Invalid: expected an object")
    return value
