"""Production MobileCLIP global admission boundaries."""
import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest
from fastapi import HTTPException

from bff.routes import evidence
from dev_lite import semantic_routes as semantic


def run(coro):
    return asyncio.run(coro)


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


def test_production_semantic_global_lease_wraps_multipart(monkeypatch):
    lease = FakeLease()
    admission = FakeAdmission(lease)
    request = Mock()
    request.form = Mock(side_effect=RuntimeError("parse failed"))
    monkeypatch.setattr(semantic, "_SEMANTIC_ADMISSION", admission)
    monkeypatch.setattr(semantic, "_ANALYZE_LOCK", asyncio.Semaphore(1))
    with pytest.raises(RuntimeError, match="parse failed"):
        run(semantic.semantic_analyze_form(request, distributed=True))
    assert admission.calls == [("semantic_analyzer", 1)]
    assert request.form.call_count == 1
    assert lease.released == 1


@pytest.mark.parametrize("outcome, detail, status", [
    (None, "semantic_analyzer_busy", 429),
    (RuntimeError("database down"), "semantic_admission_unavailable", 503),
])
def test_production_semantic_global_gate_fails_before_multipart(
    monkeypatch, outcome, detail, status,
):
    request = Mock()
    request.form = Mock()
    monkeypatch.setattr(semantic, "_SEMANTIC_ADMISSION", FakeAdmission(outcome))
    monkeypatch.setattr(semantic, "_ANALYZE_LOCK", asyncio.Semaphore(1))
    with pytest.raises(HTTPException) as error:
        run(semantic.semantic_analyze_form(request, distributed=True))
    assert error.value.status_code == status
    assert error.value.detail == detail
    request.form.assert_not_called()


def test_dev_lite_semantic_does_not_acquire_database_lease(monkeypatch):
    admission = FakeAdmission(RuntimeError("must not be called"))
    request = Mock()
    request.form = Mock(side_effect=RuntimeError("parse failed"))
    monkeypatch.setattr(semantic, "_SEMANTIC_ADMISSION", admission)
    monkeypatch.setattr(semantic, "_ANALYZE_LOCK", asyncio.Semaphore(1))
    with pytest.raises(RuntimeError, match="parse failed"):
        run(semantic.semantic_analyze_form(request))
    assert admission.calls == []


def test_production_semantic_route_explicitly_enables_distributed_gate(monkeypatch):
    analyze = AsyncMock(return_value={"ok": True})
    request = SimpleNamespace(
        app=SimpleNamespace(state=SimpleNamespace(production_bff=True)),
    )
    monkeypatch.setattr(evidence.settings, "app_environment", "production")
    monkeypatch.setattr(evidence, "semantic_analyze_form", analyze)
    assert run(evidence.semantic_analyze_multipart(request)) == {"ok": True}
    analyze.assert_awaited_once_with(request, distributed=True)


def test_production_semantic_routes_are_explicit_and_unique():
    paths = [getattr(route, "path", None) for route in evidence.router.routes]
    assert paths.count("/v1/evidence/semantic-analyze") == 1
    assert paths.count("/v1/evidence/semantic-route") == 1
