"""Bound the final job result below the native client's 16 MiB response cap."""
from __future__ import annotations

import json
from typing import Any


# Leave one MiB for the polling envelope, JSON response encoding and future
# additive metadata while retaining the client's fixed 16 MiB wire budget.
MAX_PUBLIC_JOB_RESULT_BYTES = 15 * 1024 * 1024


def encoded_public_result(result: dict[str, Any]) -> bytes:
    try:
        return json.dumps(
            result, ensure_ascii=False, allow_nan=False, separators=(",", ":"),
        ).encode("utf-8")
    except (TypeError, ValueError, RecursionError) as exc:
        raise ValueError("PublicJobResultInvalid") from exc


def public_result_is_bounded(result: Any) -> bool:
    if not isinstance(result, dict):
        return False
    try:
        return len(encoded_public_result(result)) <= MAX_PUBLIC_JOB_RESULT_BYTES
    except ValueError:
        return False


def bound_public_result(
    result: dict[str, Any], envelope: dict[str, Any],
) -> tuple[dict[str, Any], dict[str, Any]]:
    """Replace an unreturnable result with a stable, bounded failure receipt."""
    if public_result_is_bounded(result):
        return result, envelope
    safe_envelope = dict(envelope)
    safe_envelope.update(
        publish_admit=False,
        fail_job=True,
        admit_reason="public_result_too_large_or_invalid",
    )
    return {"_publish": safe_envelope}, safe_envelope
