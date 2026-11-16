"""Day-revision multipart admission must precede parsing and always release."""
import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest
from fastapi import HTTPException

from bff.routes import day_revisions
from dev_lite import app as dev


def caller():
    return SimpleNamespace(email="user@example.com", key="session:user@example.com")


def test_production_busy_rejects_before_multipart_parse(monkeypatch):
    monkeypatch.setattr(day_revisions, "_submission_slots", asyncio.Semaphore(0))
    monkeypatch.setattr(day_revisions, "SUBMISSION_QUEUE_TIMEOUT_SECONDS", 0.001)
    request = Mock()
    request.form = Mock(side_effect=AssertionError("multipart parser must not run"))
    with pytest.raises(HTTPException) as failure:
        asyncio.run(day_revisions.create_day_revision(request, Mock(), caller()))
    assert failure.value.status_code == 429
    assert failure.value.detail == "day_revision_submission_busy"
    assert failure.value.headers == {"Retry-After": "5"}
    request.form.assert_not_called()


def test_production_parse_failure_releases_submission_slot(monkeypatch):
    slots = asyncio.Semaphore(1)
    monkeypatch.setattr(day_revisions, "_submission_slots", slots)
    request = Mock()
    request.form = AsyncMock(side_effect=RuntimeError("malformed multipart"))
    with pytest.raises(RuntimeError, match="malformed multipart"):
        asyncio.run(day_revisions.create_day_revision(request, Mock(), caller()))
    assert not slots.locked()


def test_dev_lite_busy_rejects_before_multipart_parse(monkeypatch):
    monkeypatch.setattr(dev, "_submission_lock", asyncio.Semaphore(0))
    monkeypatch.setattr(dev, "SUBMISSION_QUEUE_TIMEOUT_SECONDS", 0.001)
    request = Mock()
    request.form = Mock(side_effect=AssertionError("multipart parser must not run"))
    with pytest.raises(HTTPException) as failure:
        asyncio.run(dev.create_day_revision(request, caller()))
    assert failure.value.status_code == 429
    assert failure.value.detail == "day_revision_submission_busy"
    assert failure.value.headers == {"Retry-After": "5"}
    request.form.assert_not_called()


def test_dev_lite_parse_failure_releases_submission_slot(monkeypatch):
    lock = asyncio.Semaphore(1)
    monkeypatch.setattr(dev, "_submission_lock", lock)
    request = Mock()
    request.form = AsyncMock(side_effect=RuntimeError("malformed multipart"))
    with pytest.raises(RuntimeError, match="malformed multipart"):
        asyncio.run(dev.create_day_revision(request, caller()))
    assert not lock.locked()
