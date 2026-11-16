"""Real multipart parsing and image/feature validation, without cloud services."""
import asyncio
import hashlib
import io
import json
import math
from types import SimpleNamespace
from unittest.mock import AsyncMock

import pytest
from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient
from PIL import Image
from algorithm_transport_fakes import StreamableClient
from starlette.datastructures import FormData, UploadFile

from bff.routes import day_revisions
from shared.upload_validation import validate_upload
from shared.visual_features import validate_features, FEATURE_SPACE
from shared.upload_capacity import MAX_ASSETS, MAX_FRAMES, MAX_FEATURE_BYTES


def payload(assets=240, frames=None, features=False):
    frames = assets if frames is None else frames
    output = io.BytesIO()
    Image.new('RGB', (8, 10), 'green').save(output, 'JPEG')
    jpeg = output.getvalue()
    digest = hashlib.sha256(jpeg).hexdigest()
    rows = [dict(asset_id=f'a{i}', frames=[]) for i in range(assets)]
    for i in range(frames):
        rows[i % assets]['frames'].append(dict(frame_id=f'f{i}', relative_path=f'frames/f{i}.jpg',
            sha256=digest, width=8, height=10))
    manifest = json.dumps(dict(bundle_version='DIARY_ONE_APP_LIBRARY_BUNDLE_V04', assets=rows)).encode()
    parts = [('manifest', ('bundle.json', manifest, 'application/json'))]
    parts += [(f'f{i}', (f'f{i}.jpg', jpeg, 'image/jpeg')) for i in range(frames)]
    if features:
        packet = dict(schema_version='DIARY_ONE_MOBILECLIP_FEATURES_V1',
            manifest_sha256=hashlib.sha256(manifest).hexdigest(),
            space=dict(FEATURE_SPACE),
            frames=[dict(asset_id=f'a{i % assets}', frame_id=f'f{i}', evidence_sha256=digest,
                         embedding_source='NORMALIZED_PHOTO', input_sha256=digest,
                         vector=[1 / math.sqrt(512)] * 512) for i in range(frames)])
        raw = json.dumps(packet).encode()
        parts.append(('mobileclip_features', ('features.json', raw, 'application/json')))
    return manifest, parts


def form_for(parts):
    return FormData([(name, UploadFile(io.BytesIO(data), filename=filename))
                     for name, (filename, data, _) in parts])


@pytest.mark.parametrize('assets,frames', [(129, 129), (240, 240), (240, 512)])
def test_larger_single_job_preserves_every_input_and_feature(assets, frames):
    manifest, parts = payload(assets, frames, features=True)
    result = asyncio.run(validate_upload(form_for(parts)))
    assert result[0] == manifest
    assert len(result[1]['assets']) == assets
    assert len(result[4]) == frames
    feature_bytes = next(data for name, (_, data, _) in parts if name == 'mobileclip_features')
    assert result[2] == feature_bytes
    assert validate_features(feature_bytes, manifest) == feature_bytes
    if frames == 512:
        assert 2 * 1024 * 1024 < len(feature_bytes) <= MAX_FEATURE_BYTES


@pytest.mark.parametrize('assets,frames', [(241, 241), (240, 513)])
def test_expanded_capacity_still_rejects_excess_input(assets, frames):
    _, parts = payload(assets, frames)
    with pytest.raises(HTTPException) as failure:
        asyncio.run(validate_upload(form_for(parts)))
    assert failure.value.status_code == 422
    assert failure.value.detail['code'] == 'EVIDENCE_INPUT_INVALID'


def test_actual_http_parser_accepts_512_frame_files_before_database_work():
    app = FastAPI()
    app.include_router(day_revisions.router)
    app.dependency_overrides[day_revisions.require_bearer] = lambda: SimpleNamespace(email=None)
    async def session():
        # Stop immediately after real parser/validator, before infrastructure.
        yield SimpleNamespace(execute=AsyncMock(side_effect=HTTPException(418, 'validated-all-evidence')))
    app.dependency_overrides[day_revisions.get_async_session] = session
    _, parts = payload(MAX_ASSETS, MAX_FRAMES, features=True)
    with TestClient(app) as client:
        response = client.post('/v1/day-revisions', files=parts)
    assert response.status_code == 418, response.text
    assert response.json()['detail'] == 'validated-all-evidence'


def test_byte_limit_still_applies_to_feature_transport():
    manifest, _ = payload(1)
    with pytest.raises(ValueError, match='byte capacity'):
        validate_features(b' ' * (MAX_FEATURE_BYTES + 1), manifest)


def test_window_limit_is_checked_before_decoding_or_persisting():
    manifest, parts = payload(1)
    value = json.loads(manifest)
    value['assets'][0]['evidence_window_count'] = 321
    parts[0] = ('manifest', ('bundle.json', json.dumps(value).encode(), 'application/json'))
    with pytest.raises(HTTPException) as failure:
        asyncio.run(validate_upload(form_for(parts)))
    assert failure.value.status_code == 422
    assert failure.value.detail['code'] == 'EVIDENCE_INPUT_INVALID'


def test_expanded_upload_never_reaches_old_algorithm(monkeypatch, tmp_path):
    from worker import x02_proxy
    manifest, _ = payload(129)
    (tmp_path / 'bundle.json').write_bytes(manifest)
    post = AsyncMock()
    class Client(StreamableClient):
        async def __aenter__(self): return self
        async def __aexit__(self, *args): pass
        async def get(self, *args, **kwargs):
            return SimpleNamespace(raise_for_status=lambda: None, json=lambda: {'modelReady': True})
    client = Client()
    client.post = post
    monkeypatch.setattr(x02_proxy.httpx, 'AsyncClient', lambda **kwargs: client)
    with pytest.raises(RuntimeError, match='X02CapacityMismatch'):
        asyncio.run(x02_proxy.run_x02_preview(tmp_path, tmp_path / 'bundle.json'))
    post.assert_not_called()


def test_worker_forwards_all_240_assets_and_512_frames_without_reencoding(monkeypatch, tmp_path):
    from worker import x02_proxy
    from shared.upload_capacity import public_limits
    manifest, parts = payload(240, 512, features=True)
    (tmp_path / 'bundle.json').write_bytes(manifest)
    (tmp_path / 'frames').mkdir()
    for name, (_, data, _) in parts:
        if name.startswith('f'):
            (tmp_path / 'frames' / f'{name}.jpg').write_bytes(data)
        elif name == 'mobileclip_features':
            (tmp_path / 'mobileclip_features.json').write_bytes(data)
    sent = []
    class Client(StreamableClient):
        async def __aenter__(self): return self
        async def __aexit__(self, *args): pass
        async def get(self, *args, **kwargs):
            from shared.native_algorithm_contract import POLICY, SCHEMA, REVISION, PREVIEW_PATH
            return SimpleNamespace(raise_for_status=lambda: None,
                json=lambda: {'modelReady': True, 'uploadCapacity': public_limits(),
                    'editorPolicy': POLICY, 'schemaVersion': SCHEMA,
                    'editorRevision': REVISION, 'previewPath': PREVIEW_PATH})
        async def post(self, url, **kwargs):
            sent.extend(kwargs['files'])
            return SimpleNamespace(is_error=False, json=lambda: {'synthetic_transport': True})
    monkeypatch.setattr(x02_proxy.httpx, 'AsyncClient', lambda **kwargs: Client())
    asyncio.run(x02_proxy.run_x02_preview(tmp_path, tmp_path / 'bundle.json'))
    assert len(sent) == 514
    assert next(row for row in sent if row[0] == 'manifest')[1][1] == manifest
    assert [row[0] for row in sent if row[0].startswith('f')] == [
        frame['frame_id'] for asset in json.loads(manifest)['assets'] for frame in asset['frames']]
    assert next(row for row in sent if row[0] == 'mobileclip_features')[1][1] == (
        tmp_path / 'mobileclip_features.json').read_bytes()


def test_health_reports_both_bff_and_algorithm_limits(monkeypatch):
    from bff.routes import health
    from shared.upload_capacity import public_limits
    class Client(StreamableClient):
        async def __aenter__(self): return self
        async def __aexit__(self, *args): pass
        async def get(self, *args, **kwargs):
            return SimpleNamespace(is_success=True,
                json=lambda: {'modelReady': True, 'uploadCapacity': public_limits()})
    monkeypatch.setattr(health.httpx, 'AsyncClient', lambda **kwargs: Client())
    monkeypatch.setattr(health.worker_health, 'status', lambda: {'available': True})
    result = asyncio.run(health.health())
    assert result['upload_capacity'] == public_limits()
    assert result['x02']['uploadCapacity'] == public_limits()


@pytest.mark.parametrize('broken', [None, 'version', 'max_assets', 'max_frames', 'max_windows',
                                   'max_feature_bytes', 'max_request_bytes', 'boolean', 'string'])
def test_readiness_rejects_incompatible_algorithm_capacity(monkeypatch, broken):
    import shared.db
    import shared.storage
    from bff.routes import health
    from shared.upload_capacity import public_limits
    limits = public_limits()
    if broken is None:
        limits = None
    elif broken == 'version':
        limits['version'] = 'OLD_UPLOAD'
    elif broken == 'boolean':
        limits['max_assets'] = True
    elif broken == 'string':
        limits['max_frames'] = '512'
    else:
        limits[broken] -= 1
    class Database:
        async def __aenter__(self): return SimpleNamespace(execute=AsyncMock())
        async def __aexit__(self, *args): pass
    class Client(StreamableClient):
        async def __aenter__(self): return self
        async def __aexit__(self, *args): pass
        async def get(self, *args, **kwargs):
            from shared.native_algorithm_contract import POLICY, SCHEMA, REVISION, PREVIEW_PATH
            return SimpleNamespace(is_success=True, json=lambda: {
                'modelReady': True, 'uploadCapacity': limits,
                'editorPolicy': POLICY, 'schemaVersion': SCHEMA,
                'editorRevision': REVISION, 'previewPath': PREVIEW_PATH})
    monkeypatch.setattr(shared.db, 'AsyncSessionLocal', Database)
    monkeypatch.setattr(shared.storage, 'minio_client', lambda: SimpleNamespace(bucket_exists=lambda _: True))
    monkeypatch.setattr(health.worker_health, 'status', lambda: {'available': True})
    monkeypatch.setattr(health.httpx, 'AsyncClient', lambda **kwargs: Client())
    response = asyncio.run(health.readiness())
    assert response.status_code == 503
    assert json.loads(response.body)['checks'] == dict(database=True, storage=True, algorithm=False, worker=True)


@pytest.mark.parametrize('broken', ['missing_windows', 'low_windows', 'boolean_windows', 'large_features'])
def test_worker_rejects_incompatible_capacity_before_posting_pixels(monkeypatch, tmp_path, broken):
    from worker import x02_proxy
    from shared.upload_capacity import public_limits
    limits = public_limits()
    manifest, _ = payload(1 if broken == 'large_features' else 129)
    (tmp_path / 'bundle.json').write_bytes(manifest)
    if broken == 'missing_windows':
        limits.pop('max_windows')
    elif broken == 'low_windows':
        limits['max_windows'] = 128
    elif broken == 'boolean_windows':
        limits['max_windows'] = True
    else:
        # Byte count alone requires the new feature transport contract, even
        # when asset/frame counts are small. No feature decoding is needed here.
        (tmp_path / 'mobileclip_features.json').write_bytes(b' ' * (2 * 1024 * 1024 + 1))
        limits = None
    post = AsyncMock()
    class Client(StreamableClient):
        async def __aenter__(self): return self
        async def __aexit__(self, *args): pass
        async def get(self, *args, **kwargs):
            return SimpleNamespace(raise_for_status=lambda: None, json=lambda: {
                'modelReady': True, 'uploadCapacity': limits})
    client = Client()
    client.post = post
    monkeypatch.setattr(x02_proxy.httpx, 'AsyncClient', lambda **kwargs: client)
    with pytest.raises(RuntimeError, match='X02CapacityMismatch'):
        asyncio.run(x02_proxy.run_x02_preview(tmp_path, tmp_path / 'bundle.json'))
    post.assert_not_called()
