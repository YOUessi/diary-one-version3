"""Exercise native admission against stale model hosts before any paid POST."""
import ast
import asyncio
import json
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock

import pytest
from algorithm_transport_fakes import StreamableClient

from shared.native_algorithm_contract import POLICY, SCHEMA, REVISION, PREVIEW_PATH
from shared.upload_capacity import public_limits


def healthy():
    return {'modelReady': True, 'editorPolicy': POLICY, 'schemaVersion': SCHEMA,
            'editorRevision': REVISION, 'previewPath': PREVIEW_PATH,
            'uploadCapacity': public_limits()}


CASES = [('editorPolicy', 'LEGACY_V04_1'), ('schemaVersion', 'old'),
         ('editorRevision', 'REGION_ACTIVITY_THEME_GROUPS_V08_R6_02'),
         ('editorRevision', None), ('previewPath', '/x02/v0.3/preview'),
         ('previewPath', '/x02/v0.4.1/run-sidecar'), ('previewPath', None),
         ('previewPath', '//other-host/preview')]


def install_client(monkeypatch, module, body, post=None):
    class Client(StreamableClient):
        async def __aenter__(self): return self
        async def __aexit__(self, *args): pass
        async def get(self, *args, **kwargs):
            return SimpleNamespace(is_success=True, raise_for_status=lambda: None, json=lambda: body)
    client = Client()
    client.post = post or AsyncMock(return_value=SimpleNamespace(is_error=False, json=lambda: {'ok': True}))
    monkeypatch.setattr(module.httpx, 'AsyncClient', lambda **kwargs: client)
    return client.post


@pytest.mark.parametrize('field,value', CASES)
def test_worker_refuses_stale_or_wrong_entry_before_sending_evidence(monkeypatch, tmp_path, field, value):
    from worker import x02_proxy
    body = healthy()
    body[field] = value
    manifest = tmp_path / 'bundle.json'
    manifest.write_text('{"assets": []}', encoding='utf-8')
    post = install_client(monkeypatch, x02_proxy, body)
    with pytest.raises(RuntimeError, match='X02ContractMismatch'):
        asyncio.run(x02_proxy.run_x02_preview(tmp_path, manifest))
    post.assert_not_awaited()


@pytest.mark.parametrize('fault', [None, *range(len(CASES))])
def test_ready_checks_algorithm_revision_with_healthy_other_dependencies(monkeypatch, fault):
    import shared.db
    import shared.storage
    from bff.routes import health
    body = healthy()
    if fault is not None:
        field, value = CASES[fault]
        body[field] = value
    class Database:
        async def __aenter__(self): return SimpleNamespace(execute=AsyncMock())
        async def __aexit__(self, *args): pass
    monkeypatch.setattr(shared.db, 'AsyncSessionLocal', Database)
    monkeypatch.setattr(shared.storage, 'minio_client', lambda: SimpleNamespace(bucket_exists=lambda _: True))
    monkeypatch.setattr(health.worker_health, 'status', lambda: {'available': True})
    install_client(monkeypatch, health, body)
    response = asyncio.run(health.readiness())
    assert response.status_code == (200 if fault is None else 503)
    assert json.loads(response.body)['checks'] == dict(database=True, storage=True,
        algorithm=fault is None, worker=True)


def test_health_preserves_revision_and_entry_for_native_and_deployment_checks(monkeypatch):
    from bff.routes import health
    install_client(monkeypatch, health, healthy())
    monkeypatch.setattr(health.worker_health, 'status', lambda: {'available': True})
    body = asyncio.run(health.health())
    assert body['x02']['editorRevision'] == REVISION
    assert body['x02']['previewPath'] == PREVIEW_PATH


def test_worker_posts_only_to_current_entry_and_preserves_bytes(monkeypatch, tmp_path):
    from worker import x02_proxy
    manifest = tmp_path / 'bundle.json'
    manifest.write_bytes(b'{"assets":[{"frames":[{"frame_id":"f1","relative_path":"frames/f1.jpg"}]}]}')
    (tmp_path / 'frames').mkdir()
    (tmp_path / 'frames/f1.jpg').write_bytes(b'original-evidence')
    post = install_client(monkeypatch, x02_proxy, healthy())
    assert asyncio.run(x02_proxy.run_x02_preview(tmp_path, manifest)) == {'ok': True}
    url = post.call_args.args[0]
    assert url.endswith(PREVIEW_PATH)
    parts = dict(post.call_args.kwargs['files'])
    assert parts['manifest'][1] == manifest.read_bytes()
    assert parts['f1'][1] == b'original-evidence'


def test_deployment_requirement_matches_actual_algorithm_source():
    # Avoid importing a model server or loading model credentials just to check
    # that its checked-in revision agrees with the worker admission contract.
    source = Path(__file__).resolve().parents[2] / 'algorithm/algorithm/src/diary_one_ci/product_editor.py'
    tree = ast.parse(source.read_text(encoding='utf-8-sig'))
    constants = {target.id: node.value.value for node in tree.body if isinstance(node, ast.Assign)
        and isinstance(node.value, ast.Constant) for target in node.targets if isinstance(target, ast.Name)}
    assert (constants['POLICY_VERSION'], constants['SCHEMA_VERSION'], constants['EDITOR_REVISION']) == (POLICY, SCHEMA, REVISION)
