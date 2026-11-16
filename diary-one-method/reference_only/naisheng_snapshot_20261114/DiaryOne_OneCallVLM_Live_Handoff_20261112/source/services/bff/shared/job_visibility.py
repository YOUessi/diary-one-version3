"""Job read visibility and persisted mock classification shared by both BFF modes."""
from __future__ import annotations

from typing import Any


def _identity(value: Any) -> str:
    return str(value or "").strip().lower()


def caller_can_read_job(owner_email: Any, caller: Any) -> bool:
    """Account sessions read only their jobs; lab callers read only unowned jobs."""
    owner = _identity(owner_email)
    if getattr(caller, "kind", None) == "session":
        email = _identity(getattr(caller, "email", None))
        return bool(email) and owner == email
    return not owner


def is_mock_result(result: Any) -> bool:
    """Recognize current and already-persisted mock result markers."""
    if not isinstance(result, dict):
        return False
    if result.get("dev_lite_fallback"):
        return True
    publish = result.get("_publish")
    return isinstance(publish, dict) and bool(publish.get("is_mock_fallback"))
