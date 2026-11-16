"""Production-wide recap and share-image admission boundaries."""
import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest
from fastapi import HTTPException

from bff.routes import share_compose, share_recap


def run(coro):
    return asyncio.run(coro)


def production_request(**kwargs):
    return SimpleNamespace(
        app=SimpleNamespace(state=SimpleNamespace(production_bff=True)),
        **kwargs,
    )


class FakeLease:
    def __init__(self):
        self.released = 0

    async def release(self):
        self.released += 1


class FakeAdmission:
    def __init__(self, outcome):
        self.outcome = outcome
        self.calls = []

    async def acquire(self, resource, *, limit):
        self.calls.append((resource, limit))
        if isinstance(self.outcome, Exception):
            raise self.outcome
        return self.outcome


def test_production_recap_global_lease_wraps_multipart(monkeypatch):
    lease = FakeLease()
    admission = FakeAdmission(lease)
    request = production_request(form=Mock(side_effect=RuntimeError("parse failed")))
    monkeypatch.setattr(share_recap.settings, "app_environment", "production")
    monkeypatch.setattr(share_recap, "ffmpeg_available", lambda: True)
    monkeypatch.setattr(share_recap, "_render_admission", admission)
    monkeypatch.setattr(share_recap, "_render_slot", asyncio.Semaphore(1))
    with pytest.raises(RuntimeError, match="parse failed"):
        run(share_recap.render_daily_recap(request, Mock()))
    assert admission.calls == [("daily_recap_render", 1)]
    assert request.form.call_count == 1
    assert lease.released == 1


@pytest.mark.parametrize("outcome, detail, status", [
    (None, "recap_render_busy", 429),
    (RuntimeError("database down"), "recap_render_admission_unavailable", 503),
])
def test_production_recap_global_gate_fails_before_multipart(
    monkeypatch, outcome, detail, status,
):
    request = production_request(form=Mock())
    monkeypatch.setattr(share_recap.settings, "app_environment", "production")
    monkeypatch.setattr(share_recap, "ffmpeg_available", lambda: True)
    monkeypatch.setattr(share_recap, "_render_admission", FakeAdmission(outcome))
    monkeypatch.setattr(share_recap, "_render_slot", asyncio.Semaphore(1))
    with pytest.raises(HTTPException) as error:
        run(share_recap.render_daily_recap(request, Mock()))
    assert error.value.status_code == status
    assert error.value.detail == detail
    request.form.assert_not_called()


@pytest.mark.parametrize("route", [share_compose.render_collage, share_compose.render_illustrated])
def test_production_share_global_lease_wraps_multipart(monkeypatch, route):
    lease = FakeLease()
    admission = FakeAdmission(lease)
    request = production_request(form=Mock(side_effect=RuntimeError("parse failed")))
    monkeypatch.setattr(share_compose.settings, "app_environment", "production")
    monkeypatch.setattr(share_compose, "_compose_admission", admission)
    monkeypatch.setattr(share_compose, "_compose_slots", asyncio.Semaphore(1))
    with pytest.raises(RuntimeError, match="parse failed"):
        run(route(request, Mock()))
    assert admission.calls == [("share_image_compose", 2)]
    assert request.form.call_count == 1
    assert lease.released == 1


@pytest.mark.parametrize("route", [share_compose.render_collage, share_compose.render_illustrated])
@pytest.mark.parametrize("outcome, detail, status", [
    (None, "share_compose_busy", 429),
    (RuntimeError("database down"), "share_compose_admission_unavailable", 503),
])
def test_production_share_global_gate_fails_before_multipart(
    monkeypatch, route, outcome, detail, status,
):
    request = production_request(form=Mock())
    monkeypatch.setattr(share_compose.settings, "app_environment", "production")
    monkeypatch.setattr(share_compose, "_compose_admission", FakeAdmission(outcome))
    monkeypatch.setattr(share_compose, "_compose_slots", asyncio.Semaphore(1))
    with pytest.raises(HTTPException) as error:
        run(route(request, Mock()))
    assert error.value.status_code == status
    assert error.value.detail == detail
    request.form.assert_not_called()


def test_dev_lite_app_marker_never_acquires_database_render_leases(monkeypatch):
    request = SimpleNamespace(app=SimpleNamespace(state=SimpleNamespace(production_bff=False)))
    monkeypatch.setattr(share_recap.settings, "app_environment", "production")
    monkeypatch.setattr(share_compose.settings, "app_environment", "production")
    assert run(share_recap._acquire_global_render_slot(request)) is None
    assert run(share_compose._acquire_global_compose_slot(request)) is None
