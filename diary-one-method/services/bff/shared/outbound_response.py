"""Small, dependency-neutral response readers for external providers."""
from __future__ import annotations

import json
from typing import Any


class OutboundResponseError(RuntimeError):
    pass


def is_json_content_type(value: str) -> bool:
    media_type = value.partition(";")[0].strip().lower()
    return media_type == "application/json" or media_type.endswith("+json")


async def bounded_bytes(response: Any, max_bytes: int) -> bytes:
    length = response.headers.get("content-length")
    if length:
        try:
            if int(length) > max_bytes:
                raise OutboundResponseError("response_too_large")
        except ValueError:
            pass
    body = bytearray()
    async for chunk in response.aiter_bytes():
        if len(body) + len(chunk) > max_bytes:
            raise OutboundResponseError("response_too_large")
        body.extend(chunk)
    return bytes(body)


async def bounded_json_object(response: Any, max_bytes: int) -> dict[str, Any]:
    if not is_json_content_type(response.headers.get("content-type", "")):
        raise OutboundResponseError("invalid_content_type")
    body = await bounded_bytes(response, max_bytes)
    try:
        value = json.loads(body)
    except (UnicodeDecodeError, json.JSONDecodeError):
        raise OutboundResponseError("invalid_json") from None
    if not isinstance(value, dict):
        raise OutboundResponseError("expected_json_object")
    return value
