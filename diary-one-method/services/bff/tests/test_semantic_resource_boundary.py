"""MobileCLIP queue, cancellation and output contract boundaries."""
import asyncio
import io
import math
import threading
from unittest.mock import AsyncMock, Mock

import pytest
from fastapi import HTTPException
from pydantic import ValidationError
from starlette.datastructures import UploadFile

from bff.routes import evidence
from dev_lite import app as dev_app
from dev_lite import semantic_routes as semantic


def upload(data=b'\xff\xd8probe'):
    return UploadFile(io.BytesIO(data), filename='probe.jpg')


def valid_result(count=1):
    return {'modelId': 'mobileclip-test', 'degraded': False,
            'results': [{'vector': [1.0] * 512, 'classifications': []} for _ in range(count)]}


def test_busy_analyzer_rejects_before_reading_or_model_loading(monkeypatch):
    monkeypatch.setattr(semantic, '_ANALYZE_LOCK', asyncio.Semaphore(0))
    monkeypatch.setattr(semantic, 'ANALYZE_QUEUE_TIMEOUT_SECONDS', 0.001)
    part = Mock()
    part.read = AsyncMock()
    model = Mock()
    monkeypatch.setattr(semantic, 'get_embedder', model)
    with pytest.raises(HTTPException) as failure:
        asyncio.run(semantic.semantic_analyze_batch([part]))
    assert failure.value.status_code == 429
    assert failure.value.detail == 'semantic_analyzer_busy'
    part.read.assert_not_awaited()
    model.assert_not_called()


def test_busy_http_route_rejects_before_multipart_parsing(monkeypatch):
    monkeypatch.setattr(semantic, '_ANALYZE_LOCK', asyncio.Semaphore(0))
    monkeypatch.setattr(semantic, 'ANALYZE_QUEUE_TIMEOUT_SECONDS', 0.001)
    request = Mock()
    request.form = Mock(side_effect=AssertionError('multipart parser must not run'))
    with pytest.raises(HTTPException) as failure:
        asyncio.run(semantic.semantic_analyze_form(request))
    assert failure.value.status_code == 429
    assert failure.value.detail == 'semantic_analyzer_busy'
    request.form.assert_not_called()


def test_multipart_parser_failure_releases_analyzer_slot(monkeypatch):
    lock = asyncio.Semaphore(1)
    monkeypatch.setattr(semantic, '_ANALYZE_LOCK', lock)
    request = Mock()
    request.form = Mock(side_effect=RuntimeError('malformed multipart'))
    with pytest.raises(RuntimeError, match='malformed multipart'):
        asyncio.run(semantic.semantic_analyze_form(request))
    assert not lock.locked()


def test_cancelled_inference_drains_thread_before_lock_release(monkeypatch):
    started, finish = threading.Event(), threading.Event()
    lock = asyncio.Semaphore(1)
    monkeypatch.setattr(semantic, '_ANALYZE_LOCK', lock)
    monkeypatch.setattr(semantic, 'validate_image', lambda _raw: None)
    monkeypatch.setattr(semantic, 'get_embedder', lambda: object())
    def analyze(_blobs):
        started.set()
        assert finish.wait(timeout=5)
        return valid_result()
    monkeypatch.setattr(semantic, 'analyze_jpeg_bytes', analyze)

    async def scenario():
        task = asyncio.create_task(semantic.semantic_analyze_batch([upload()]))
        await asyncio.to_thread(started.wait, 2)
        task.cancel()
        await asyncio.sleep(0.02)
        assert not task.done() and lock.locked()
        finish.set()
        with pytest.raises(asyncio.CancelledError):
            await task
        assert not lock.locked()
    asyncio.run(scenario())


@pytest.mark.parametrize('result', [
    None,
    {'modelId': 'm', 'degraded': False, 'results': []},
    {'modelId': 'm', 'degraded': False,
     'results': [{'vector': [math.nan], 'classifications': []}]},
    {'modelId': 'm', 'degraded': False,
     'results': [{'vector': [1.0] * 511, 'classifications': []}]},
    {'modelId': 'm', 'degraded': False,
     'results': [{'vector': [0.0] * 512, 'classifications': []}]},
    {'modelId': 'm', 'degraded': False,
     'results': [{'vector': [1.0], 'classifications': [{'identifier': 'x', 'confidence': 2.0}]}]},
])
def test_malformed_model_output_is_stable_server_error(monkeypatch, result):
    monkeypatch.setattr(semantic, '_ANALYZE_LOCK', asyncio.Semaphore(1))
    monkeypatch.setattr(semantic, 'validate_image', lambda _raw: None)
    monkeypatch.setattr(semantic, 'get_embedder', lambda: object())
    monkeypatch.setattr(semantic, 'analyze_jpeg_bytes', lambda _blobs: result)
    with pytest.raises(HTTPException) as failure:
        asyncio.run(semantic.semantic_analyze_batch([upload()]))
    assert failure.value.status_code == 500
    assert failure.value.detail == 'semantic_analysis_failed'


def test_unexpected_model_initialization_failure_is_sanitized(monkeypatch):
    monkeypatch.setattr(semantic, '_ANALYZE_LOCK', asyncio.Semaphore(1))
    monkeypatch.setattr(semantic, 'validate_image', lambda _raw: None)
    monkeypatch.setattr(semantic, 'get_embedder', Mock(side_effect=RuntimeError('private-checkpoint-path')))
    with pytest.raises(HTTPException) as failure:
        asyncio.run(semantic.semantic_analyze_batch([upload()]))
    assert failure.value.status_code == 503
    assert failure.value.detail == 'semantic_analyzer_unavailable'


def test_semantic_analyze_route_is_registered_once_per_app():
    target = '/v1/evidence/semantic-analyze'
    assert sum(getattr(route, 'path', None) == target for route in evidence.router.routes) == 1
    assert sum(getattr(route, 'path', None) == target for route in dev_app.app.routes) == 1


@pytest.mark.parametrize('changes', [
    {'duration_ms': 86_400_001},
    {'profile_id': 'p' * 129},
    {'model_id': 'm' * 129},
    {'probes': [{'vector': [1.0], 'quality_reason_codes': ['x'] * 33}]},
    {'probes': [{'vector': [1.0], 'mean_luma': math.nan}]},
])
def test_semantic_audit_metadata_is_bounded_and_finite(changes):
    payload = {'duration_ms': 1000, 'probes': [{'vector': [1.0]}], **changes}
    with pytest.raises(ValidationError):
        semantic.SemanticRouteRequest(**payload)
