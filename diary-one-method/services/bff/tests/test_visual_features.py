import asyncio
import hashlib
import json
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest
from algorithm_transport_fakes import StreamableClient
from fastapi import HTTPException
from shared.visual_features import validate_features, contained_file, FEATURE_SPACE
from bff.routes import day_revisions
from shared.quota import CallerIdentity


def sample():
    manifest = json.dumps({'assets': [{'asset_id': 'a1', 'frames': [{'frame_id': 'f1', 'sha256': 'a' * 64}]}]}).encode()
    packet = dict(schema_version='DIARY_ONE_MOBILECLIP_FEATURES_V1', manifest_sha256=hashlib.sha256(manifest).hexdigest(),
                  space=dict(FEATURE_SPACE),
                  frames=[dict(asset_id='a1', frame_id='f1', evidence_sha256='a' * 64,
                               embedding_source='NORMALIZED_PHOTO', input_sha256='a' * 64,
                               vector=[1] + [0] * 511)])
    return manifest, packet


def test_optional_features_bind_the_uploaded_manifest_and_frames():
    manifest, packet = sample()
    raw = json.dumps(packet).encode()
    assert validate_features(raw, manifest) == raw
    with pytest.raises(ValueError):
        validate_features(raw, manifest + b' ')
    packet['frames'][0]['frame_id'] = 'someone-elses-frame'
    with pytest.raises(ValueError):
        validate_features(json.dumps(packet).encode(), manifest)


@pytest.mark.parametrize('name', ['../escaped', 'frames/../../escape', '/absolute', 'C:/escape', 'frames\\escape'])
def test_storage_paths_cannot_escape_bundle(tmp_path, name):
    with pytest.raises(ValueError):
        contained_file(tmp_path, name)


def test_unknown_upload_field_is_rejected_before_storage_or_quota(monkeypatch):
    manifest, _ = sample()
    form = {'manifest': manifest.decode(), '../escaped': SimpleNamespace(read=AsyncMock(return_value=b'image'))}
    request = SimpleNamespace(form=AsyncMock(return_value=form))
    consume = Mock()
    monkeypatch.setattr(day_revisions, 'assert_quota', consume)
    # CallerIdentity shape is independent of session/database for rejected input.
    caller = SimpleNamespace(email=None)
    with pytest.raises(HTTPException) as failure:
        asyncio.run(day_revisions.create_day_revision(request, SimpleNamespace(), caller))
    assert failure.value.status_code == 422
    assert failure.value.detail["code"] == "EVIDENCE_INPUT_INVALID"
    consume.assert_not_called()


def test_worker_forwards_feature_sidecar_without_reencoding(monkeypatch, tmp_path):
    from worker import x02_proxy
    (tmp_path / 'bundle.json').write_text(json.dumps({'assets': [{'asset_id': 'a1', 'frames': [
        {'frame_id': 'f1', 'relative_path': 'query.jpg'}]}]}))
    (tmp_path / 'query.jpg').write_bytes(b'image')
    (tmp_path / 'mobileclip_features.json').write_bytes(b'{"frozen":"features"}')
    (tmp_path / 'app_client_profile.json').write_bytes(b'{"frozen":"profile"}')
    sent = []
    class Client(StreamableClient):
        async def __aenter__(self):
            return self
        async def __aexit__(self, *args):
            pass
        async def get(self, *args, **kwargs):
            from shared.native_algorithm_contract import POLICY, SCHEMA, REVISION, PREVIEW_PATH
            return SimpleNamespace(raise_for_status=lambda: None, json=lambda: {
                'modelReady': True, 'editorPolicy': POLICY, 'schemaVersion': SCHEMA,
                'editorRevision': REVISION, 'previewPath': PREVIEW_PATH})
        async def post(self, *args, **kwargs):
            sent.extend(kwargs['files'])
            return SimpleNamespace(is_error=False, json=lambda: {'ok': True})
    monkeypatch.setattr(x02_proxy.httpx, 'AsyncClient', lambda **kwargs: Client())
    result = asyncio.run(x02_proxy.run_x02_preview(tmp_path, tmp_path / 'bundle.json'))
    assert result == {'ok': True}
    feature = next(part for part in sent if part[0] == 'mobileclip_features')
    assert feature[1] == ('mobileclip_features.json', b'{"frozen":"features"}', 'application/json')
    assert next(p for p in sent if p[0] == 'f1')[1][1] == b'image'
    assert next(p for p in sent if p[0] == 'app_client_profile')[1][1] == b'{"frozen":"profile"}'
    assert next(p for p in sent if p[0] == 'manifest')[1][1] == (tmp_path / 'bundle.json').read_bytes()


@pytest.mark.parametrize('body', [{}, {'modelReady': False}, {'modelReady': 'true'}, [], None])
def test_worker_does_not_submit_to_unready_or_invalid_algorithm_health(monkeypatch, tmp_path, body):
    from worker import x02_proxy
    manifest = tmp_path / 'bundle.json'
    manifest.write_text('{"assets": []}')
    post = AsyncMock()
    class Client(StreamableClient):
        async def __aenter__(self): return self
        async def __aexit__(self, *args): pass
        async def get(self, url, **kwargs):
            from shared.algorithm_transport import ALGORITHM_HEALTH_TIMEOUT
            assert kwargs['timeout'] == ALGORITHM_HEALTH_TIMEOUT
            return SimpleNamespace(raise_for_status=lambda: None, json=lambda: body)
    client = Client()
    client.post = post
    monkeypatch.setattr(x02_proxy.httpx, 'AsyncClient', lambda **kwargs: client)
    expected = 'X02ModelNotReady' if isinstance(body, dict) else 'X02HealthInvalid'
    with pytest.raises(RuntimeError, match=expected):
        asyncio.run(x02_proxy.run_x02_preview(tmp_path, manifest))
    post.assert_not_called()
