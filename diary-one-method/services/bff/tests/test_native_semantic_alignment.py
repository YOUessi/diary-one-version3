import asyncio
import io
import threading
import time

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from starlette.datastructures import UploadFile
from PIL import Image

from bff.routes import evidence
from dev_lite import semantic_routes as semantic


def jpeg(color=0):
    stream = io.BytesIO()
    Image.new('RGB', (8, 10), (color, 50, 90)).save(stream, 'JPEG')
    return stream.getvalue()


@pytest.fixture
def client(monkeypatch):
    app = FastAPI()
    app.include_router(evidence.router)
    app.dependency_overrides[evidence.require_bearer] = lambda: None
    monkeypatch.setattr(semantic, '_ANALYZE_LOCK', asyncio.Semaphore(1))
    monkeypatch.setattr(semantic, 'get_embedder', lambda: object())
    return TestClient(app)


def test_twelve_probe_positions_are_numeric_and_inference_runs_off_request_thread(client, monkeypatch):
    inputs = [jpeg(i * 15) for i in range(12)]
    observed = []
    threads = []
    request_threads = []
    original = semantic._semantic_analyze_locked
    async def track(files):
        request_threads.append(threading.get_ident())
        return await original(files)
    def analyze(blobs):
        observed.extend(blobs)
        threads.append(threading.get_ident())
        return {'modelId': 'test-model', 'degraded': False,
                'results': [{'vector': [1.0] * 512, 'classifications': []} for _ in blobs]}
    monkeypatch.setattr(semantic, '_semantic_analyze_locked', track)
    monkeypatch.setattr(semantic, 'analyze_jpeg_bytes', analyze)
    response = client.post('/v1/evidence/semantic-analyze', files=[
        (f'probe_{i}', (f'{i}.jpg', data, 'image/jpeg')) for i, data in enumerate(inputs)])
    assert response.status_code == 200
    assert observed == inputs
    assert threads[0] != request_threads[0]


@pytest.mark.parametrize('parts', [
    [('probe_1', ('x.jpg', jpeg(), 'image/jpeg'))],
    [('probe_0', ('x.jpg', jpeg(), 'image/jpeg')), ('other', ('x.jpg', jpeg(), 'image/jpeg'))],
    [('probe_0', ('a.jpg', jpeg(), 'image/jpeg')), ('probe_0', ('b.jpg', jpeg(), 'image/jpeg'))],
    [('probe_0', ('x.jpg', b'bad', 'image/jpeg'))],
    [('probe_0', (None, 'text'))],
])
def test_invalid_semantic_inputs_do_not_initialize_model(client, monkeypatch, parts):
    initialized = []
    monkeypatch.setattr(semantic, 'get_embedder', lambda: initialized.append(True))
    response = client.post('/v1/evidence/semantic-analyze', files=parts)
    assert response.status_code == 400
    assert initialized == []


def test_probe_size_limit_before_model_loading(client, monkeypatch):
    monkeypatch.setattr(semantic, 'MAX_PROBE_BYTES', 20)
    initialized = []
    monkeypatch.setattr(semantic, 'get_embedder', lambda: initialized.append(True))
    response = client.post('/v1/evidence/semantic-analyze', files={'probe_0': ('x.jpg', jpeg(), 'image/jpeg')})
    assert response.status_code == 413
    assert not initialized


def test_unconfigured_remote_analyzer_is_explicit_not_fake_success(client, monkeypatch):
    monkeypatch.setattr(semantic, 'get_embedder', lambda: None)
    response = client.post('/v1/evidence/semantic-analyze', files={'probe_0': ('x.jpg', jpeg(), 'image/jpeg')})
    assert response.status_code == 501
    assert response.json()['detail'] == 'semantic_analyzer_unavailable'


def test_internal_model_error_does_not_expose_server_path_or_key(client, monkeypatch):
    def fail(blobs):
        raise RuntimeError('private-server-key-and-checkpoint-path')
    monkeypatch.setattr(semantic, 'analyze_jpeg_bytes', fail)
    response = client.post('/v1/evidence/semantic-analyze', files={'probe_0': ('x.jpg', jpeg(), 'image/jpeg')})
    assert response.status_code == 500
    assert response.json()['detail'] == 'semantic_analysis_failed'


@pytest.mark.parametrize('probes', [[], [{'vector': []}], [{'vector': [1.0]}] * 129])
def test_audit_route_rejects_empty_or_unbounded_probes(client, probes):
    response = client.post('/v1/evidence/semantic-route', json={'duration_ms': 9000, 'probes': probes})
    assert response.status_code == 422


def test_model_inference_is_serialized_per_process(monkeypatch):
    active, peak = 0, 0
    def analyze(blobs):
        nonlocal active, peak
        active += 1
        peak = max(peak, active)
        time.sleep(.02)
        active -= 1
        return {'modelId': 'test-model', 'degraded': False,
                'results': [{'vector': [1.0] * 512, 'classifications': []} for _ in blobs]}
    monkeypatch.setattr(semantic, 'get_embedder', lambda: object())
    monkeypatch.setattr(semantic, 'analyze_jpeg_bytes', analyze)
    async def run():
        monkeypatch.setattr(semantic, '_ANALYZE_LOCK', asyncio.Semaphore(1))
        return await asyncio.gather(*(semantic.semantic_analyze_batch([
            UploadFile(io.BytesIO(jpeg()), filename='probe.jpg')]) for _ in range(3)))
    assert len(asyncio.run(run())) == 3
    assert peak == 1
