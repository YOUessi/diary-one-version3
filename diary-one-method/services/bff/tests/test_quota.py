"""Unit tests for daily day-revision quota."""
from __future__ import annotations

import pytest
from fastapi import HTTPException

from shared.quota import DailyQuotaStore, assert_inflight, resolve_caller
from shared.sessions import SessionStore


def test_daily_quota_blocks_over_limit(tmp_path) -> None:  # type: ignore[no-untyped-def]
    store = DailyQuotaStore(tmp_path / "q.json")
    key = "email:a@b.com"
    assert store.consume(key, limit=2) == 1
    assert store.consume(key, limit=2) == 2
    with pytest.raises(HTTPException) as ei:
        store.consume(key, limit=2)
    assert ei.value.status_code == 429
    detail = ei.value.detail
    assert isinstance(detail, dict)
    assert detail["error"] == "day_revision_quota_exceeded"
    assert 1 <= int(ei.value.headers["Retry-After"]) <= 86400
    assert store.count_today(key) == 2


def test_quota_unlimited_when_limit_zero(tmp_path) -> None:  # type: ignore[no-untyped-def]
    store = DailyQuotaStore(tmp_path / "q.json")
    assert store.consume("lab:api_token", limit=0) == 0


def test_assert_inflight() -> None:
    assert_inflight(1, limit=2)
    with pytest.raises(HTTPException) as ei:
        assert_inflight(2, limit=2)
    assert ei.value.status_code == 429
    assert ei.value.headers["Retry-After"] == "3"


def test_daily_retry_after_tracks_utc_reset(tmp_path, monkeypatch) -> None:
    from datetime import datetime, timezone
    import shared.quota as quota

    class FixedDateTime(datetime):
        @classmethod
        def now(cls, tz=None):
            return cls(2026, 11, 9, 23, 59, 30, tzinfo=timezone.utc)

    monkeypatch.setattr(quota, "datetime", FixedDateTime)
    store = DailyQuotaStore(tmp_path / "reset.json")
    assert store.consume("email:a@b.com", limit=1) == 1
    with pytest.raises(HTTPException) as caught:
        store.consume("email:a@b.com", limit=1)
    assert int(caught.value.headers["Retry-After"]) == 31
    assert store.consume("email:other@b.com", limit=1) == 1
    assert store.count_today("email:a@b.com") == 1


def test_resolve_caller_session(tmp_path) -> None:  # type: ignore[no-untyped-def]
    sessions = SessionStore(tmp_path / "s.json")
    sessions.register("tok", "User@Example.com")
    ident = resolve_caller("Bearer tok", "lab", sessions)
    assert ident.email == "user@example.com"
    assert ident.key == "email:user@example.com"
    assert ident.kind == "session"


def test_resolve_caller_api_token() -> None:
    ident = resolve_caller("Bearer lab", "lab", None, allow_lab_auth=True)
    assert ident.key == "lab:api_token"
    assert ident.email is None
