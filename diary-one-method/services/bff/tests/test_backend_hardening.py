"""Real local payloads and failure/concurrency regression cases; no cloud calls."""
import asyncio
from concurrent.futures import ThreadPoolExecutor
import hashlib
import io
import json
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

from fastapi import FastAPI, HTTPException, Request
from fastapi.testclient import TestClient
from PIL import Image
import pytest
from starlette.datastructures import FormData, UploadFile

from bff.routes import day_revisions, health
from shared.api_auth import require_api_bearer
from shared.otp import OtpMailConfig, OtpRequestBody, OtpService, OtpStore, OtpVerifyBody
from shared.quota import CallerIdentity, DailyQuotaStore, resolve_caller
from shared.sessions import SessionStore
from shared.upload_limit import UploadLimitMiddleware
from shared.upload_validation import validate_upload


def run(coro):
    return asyncio.run(coro)


def evidence_form(*, transform=None):
    buffer = io.BytesIO()
    Image.new('RGB', (16, 20), (25, 50, 75)).save(buffer, format='JPEG')
    raw = buffer.getvalue()
    manifest = {'bundle_version': 'DIARY_ONE_APP_LIBRARY_BUNDLE_V04', 'assets': [
        {'asset_id': 'asset1', 'frames': [{'frame_id': 'frame1',
            'relative_path': 'frames/asset1_0.jpg', 'sha256': hashlib.sha256(raw).hexdigest(),
            'width': 16, 'height': 20}]}]}
    if transform:
        transform(manifest)
    return FormData([('manifest', json.dumps(manifest)), ('day_revision_id', 'revision1'),
                     ('frame1', UploadFile(io.BytesIO(raw), filename='evidence.jpg'))])


@pytest.mark.parametrize('header,token', [(None, ''), ('Bearer dev-token', 'dev-token'), ('Basic abc', '')])
def test_default_auth_rejects_anonymous_and_shared_tokens(header, token):
    for operation in (require_api_bearer, resolve_caller):
        with pytest.raises(HTTPException) as error:
            operation(header, token, None)
        assert error.value.status_code == 401


def test_bearer_scheme_case_insensitive_and_revocation_visible(tmp_path):
    first, second = SessionStore(tmp_path / 's.json'), SessionStore(tmp_path / 's.json')
    first.register('token1', 'a@example.com')
    second.register('token2', 'b@example.com')
    require_api_bearer('bearer token1', '', second)
    second.revoke_email('a@example.com')
    assert first.resolve_email('token1') is None
    assert first.resolve_email('token2') == 'b@example.com'


def test_concurrent_session_writes_do_not_overwrite(tmp_path):
    path = tmp_path / 'sessions.json'
    def register(i):
        SessionStore(path).register(f'token{i}', f'user{i}@example.com')
    with ThreadPoolExecutor(max_workers=8) as pool:
        list(pool.map(register, range(40)))
    restored = SessionStore(path)
    assert all(restored.resolve_email(f'token{i}') == f'user{i}@example.com' for i in range(40))


def test_concurrent_quota_cannot_exceed_limit(tmp_path):
    path = tmp_path / 'quota.json'
    def consume(_):
        try:
            DailyQuotaStore(path).consume('owner', limit=5)
            return True
        except HTTPException as error:
            assert error.status_code == 429
            return False
    with ThreadPoolExecutor(max_workers=8) as pool:
        assert sum(pool.map(consume, range(25))) == 5
    assert DailyQuotaStore(path).count_today('owner') == 5


def test_otp_cross_instance_single_use_and_no_plaintext(tmp_path):
    path = tmp_path / 'otp.json'
    first, second = OtpStore(path), OtpStore(path)
    import time
    run(first.put('a@example.com', '123456', time.time() + 600))
    assert '123456' not in path.read_text(encoding='utf-8')
    assert run(second.verify('a@example.com', '123456')) == ()
    assert run(first.verify('a@example.com', '123456')) == ('no_otp_requested',)


def test_otp_resend_preserves_attempt_budget_and_cooldown(monkeypatch, tmp_path):
    clock = [10000.0]
    monkeypatch.setattr('shared.otp.time.time', lambda: clock[0])
    store = OtpStore(tmp_path / 'otp.json')
    run(store.put('a@example.com', '123456', 10600))
    with pytest.raises(HTTPException) as error:
        run(store.put('a@example.com', '234567', 10600))
    assert error.value.status_code == 429
    for _ in range(7):
        assert run(store.verify('a@example.com', '000000')) == ('invalid_code',)
    clock[0] += 61
    run(store.put('a@example.com', '234567', 10600))
    assert run(store.verify('a@example.com', '000000')) == ('invalid_code',)
    assert run(store.verify('a@example.com', '234567')) == ('too_many_attempts',)


def test_otp_global_limit_blocks_unique_address_smtp_abuse(monkeypatch, tmp_path):
    monkeypatch.setattr('shared.otp.OTP_GLOBAL_REQUEST_LIMIT', 2)
    monkeypatch.setattr('shared.otp.time.time', lambda: 10000.0)
    store = OtpStore(tmp_path / 'otp.json')
    run(store.put('one@example.com', '123456', 10600))
    run(store.put('two@example.com', '123456', 10600))
    with pytest.raises(HTTPException) as error:
        run(store.put('three@example.com', '123456', 10600))
    assert error.value.status_code == 429
    assert error.value.detail == 'otp_service_busy'
    assert error.value.headers == {'Retry-After': '900'}


def test_otp_store_prunes_expired_address_history(monkeypatch, tmp_path):
    clock = [10000.0]
    monkeypatch.setattr('shared.otp.time.time', lambda: clock[0])
    path = tmp_path / 'otp.json'
    store = OtpStore(path)
    run(store.put('old@example.com', '123456', 10600))
    clock[0] += 24 * 60 * 60 + 601
    restored = OtpStore(path)
    assert 'old@example.com' not in restored._data
    assert 'old@example.com' not in path.read_text(encoding='utf-8')


def test_mail_failure_invalidates_code_but_keeps_rate_limit(monkeypatch, tmp_path):
    store = OtpStore(tmp_path / 'otp.json')
    service = OtpService(OtpMailConfig(smtp_host='mail', smtp_from='a@example.com'), store)
    monkeypatch.setattr('shared.otp.generate_otp_code', lambda: '123456')
    monkeypatch.setattr('shared.otp.send_otp_email_blocking', Mock(side_effect=OSError('secret SMTP detail')))
    with pytest.raises(OSError):
        run(service.request('a@example.com'))
    assert run(store.verify('a@example.com', '123456')) == ('no_otp_requested',)
    with pytest.raises(HTTPException) as error:
        run(service.request('a@example.com'))
    assert error.value.status_code == 429


def test_unconfigured_mail_does_not_create_usable_code(tmp_path):
    store = OtpStore(tmp_path / 'otp.json')
    service = OtpService(OtpMailConfig(expose_otp_in_response=False), store)
    assert run(service.request('a@example.com'))['_error'] == 'smtp_required'
    assert not store._data


def test_session_write_failure_does_not_consume_otp(tmp_path):
    store = OtpStore(tmp_path / 'otp.json')
    service = OtpService(OtpMailConfig(), store)
    body = run(service.request('a@example.com'))
    sessions = SimpleNamespace(register=Mock(side_effect=OSError('disk full')))
    with pytest.raises(OSError):
        run(service.verify('a@example.com', body['dev_code'], sessions))
    sessions.register.side_effect = None
    assert run(service.verify('a@example.com', body['dev_code'], sessions))[1] is None


@pytest.mark.parametrize('email', ['abc', 'a\n@example.com', 'x <a@b.com>', 'a@b.com\r\nBcc: x@y.com'])
def test_otp_email_validation(email):
    with pytest.raises(ValueError):
        OtpRequestBody(email=email)


@pytest.mark.parametrize('code', ['123-456', '１２３４５６', '123456x', '1234'])
def test_otp_code_validation(code):
    with pytest.raises(ValueError):
        OtpVerifyBody(email='a@example.com', code=code)


def test_upload_preserves_actual_manifest_path():
    result = run(validate_upload(evidence_form()))
    assert set(result[4]) == {'frames/asset1_0.jpg'}
    assert len(result[6]) == 64


@pytest.mark.parametrize('mutation', [
    lambda m: m['assets'][0]['frames'][0].update(sha256='a' * 64),
    lambda m: m['assets'][0]['frames'][0].update(relative_path='../escape.jpg'),
    lambda m: m['assets'][0]['frames'][0].update(width=17),
    lambda m: m['assets'][0]['frames'].append(m['assets'][0]['frames'][0].copy()),
])
def test_invalid_frame_is_rejected(mutation):
    with pytest.raises(HTTPException) as error:
        run(validate_upload(evidence_form(transform=mutation)))
    assert error.value.status_code == 422
    assert error.value.detail["code"] == "EVIDENCE_INPUT_INVALID"


@pytest.mark.parametrize('fields', [[('manifest', '[]')], [('manifest', b'\xff')],
                                  [('manifest', '{}')], [('manifest', '{}'), ('manifest', '{}')]])
def test_malformed_manifest_is_client_error(fields):
    with pytest.raises(HTTPException) as error:
        run(validate_upload(FormData(fields)))
    assert error.value.status_code == 422
    assert error.value.detail["code"] == "EVIDENCE_INPUT_INVALID"


def test_missing_frame_is_rejected():
    form = evidence_form()
    with pytest.raises(HTTPException) as error:
        run(validate_upload(FormData([(key, value) for key, value in form.items() if key != 'frame1'])))
    assert error.value.status_code == 422
    assert error.value.detail["code"] == "EVIDENCE_INPUT_INVALID"


def test_storage_failure_refunds_and_compensates(monkeypatch, tmp_path):
    form = evidence_form()
    session = SimpleNamespace(execute=AsyncMock(), scalar=AsyncMock(return_value=None),
                              add=Mock(), commit=AsyncMock())
    caller = CallerIdentity('lab:api_token', None, 'api_token')
    store = DailyQuotaStore(tmp_path / 'quota.json')
    monkeypatch.setattr(day_revisions, 'quota_store', lambda: store)
    monkeypatch.setattr(day_revisions, 'minio_client', Mock())
    monkeypatch.setattr(day_revisions, 'upload_bytes', Mock(side_effect=OSError('store down')))
    cleanup = Mock()
    monkeypatch.setattr(day_revisions, 'delete_prefix', cleanup)
    with pytest.raises(HTTPException) as error:
        run(day_revisions.create_day_revision(SimpleNamespace(form=AsyncMock(return_value=form)), session, caller))
    assert error.value.status_code == 503
    assert store.count_today(caller.key) == 0
    cleanup.assert_called_once()
    session.commit.assert_not_called()


@pytest.mark.parametrize('status', ['pending', 'failed'])
def test_failed_revisions_cannot_be_taken_over(monkeypatch, status):
    from shared.models import JobStatus
    session = SimpleNamespace(execute=AsyncMock(), scalar=AsyncMock(return_value=SimpleNamespace(
        owner_email='other@example.com', status=JobStatus(status))))
    caller = CallerIdentity('email:owner@example.com', 'owner@example.com', 'session')
    monkeypatch.setattr(day_revisions, 'lock_account', AsyncMock())
    with pytest.raises(HTTPException) as error:
        run(day_revisions.create_day_revision(SimpleNamespace(form=AsyncMock(return_value=evidence_form())), session, caller))
    assert error.value.status_code == 409


def test_changed_input_cannot_reuse_result():
    from shared.models import JobStatus
    session = SimpleNamespace(execute=AsyncMock(), scalar=AsyncMock(return_value=SimpleNamespace(
        owner_email=None, status=JobStatus.succeeded, input_fingerprint='old-input')))
    with pytest.raises(HTTPException) as error:
        run(day_revisions.create_day_revision(SimpleNamespace(form=AsyncMock(return_value=evidence_form())),
            session, CallerIdentity('lab:api_token', None, 'api_token')))
    assert error.value.status_code == 409


def test_streaming_upload_limit_without_content_length():
    app = FastAPI()
    app.add_middleware(UploadLimitMiddleware, max_bytes=8)
    @app.post('/upload')
    async def upload(request: Request):
        return {'bytes': len(await request.body())}
    with TestClient(app) as client:
        assert client.post('/upload', content=iter([b'12345', b'67890'])).status_code == 413
        assert client.post('/upload', content=b'12345').status_code == 200


def test_unavailable_dependencies_do_not_report_ready(monkeypatch):
    import shared.db
    import shared.storage
    monkeypatch.setattr(shared.db, 'AsyncSessionLocal', Mock(side_effect=OSError('offline')))
    monkeypatch.setattr(shared.storage, 'minio_client', Mock(side_effect=OSError('offline')))
    monkeypatch.setattr(health.httpx, 'AsyncClient', Mock(side_effect=OSError('offline')))
    monkeypatch.setattr(health.worker_health, 'status', lambda: {'available': False})
    response = run(health.readiness())
    assert response.status_code == 503
    assert json.loads(response.body)['checks'] == {'database': False, 'storage': False, 'algorithm': False, 'worker': False}


def _process_write_state(directory, worker):
    from pathlib import Path
    path = Path(directory)
    sessions = SessionStore(path / 'sessions.json')
    quotas = DailyQuotaStore(path / 'quota.json')
    for index in range(10):
        sessions.register(f'{worker}-{index}', f'user{worker}@example.com')
        quotas.consume('owner', limit=100)


def test_separate_processes_share_sessions_and_quota(tmp_path):
    import multiprocessing
    context = multiprocessing.get_context('spawn')
    processes = [context.Process(target=_process_write_state, args=(str(tmp_path), worker)) for worker in range(3)]
    try:
        for process in processes:
            process.start()
        for process in processes:
            process.join(timeout=30)
            assert process.exitcode == 0
        sessions = SessionStore(tmp_path / 'sessions.json')
        assert all(sessions.resolve_email(f'{worker}-{index}') == f'user{worker}@example.com'
                   for worker in range(3) for index in range(10))
        assert DailyQuotaStore(tmp_path / 'quota.json').count_today('owner') == 30
    finally:
        for process in processes:
            if process.is_alive():
                process.terminate()
                process.join(timeout=5)


@pytest.mark.parametrize('committed', [True, False, None])
def test_commit_failure_does_not_delete_possibly_committed_evidence(monkeypatch, tmp_path, committed):
    form = evidence_form()
    session = SimpleNamespace(execute=AsyncMock(), scalar=AsyncMock(return_value=None), add=Mock(),
        commit=AsyncMock(side_effect=OSError('lost commit response')), rollback=AsyncMock())
    store = DailyQuotaStore(tmp_path / 'quota.json')
    monkeypatch.setattr(day_revisions, 'quota_store', lambda: store)
    monkeypatch.setattr(day_revisions, 'minio_client', Mock())
    monkeypatch.setattr(day_revisions, 'upload_bytes', Mock())
    monkeypatch.setattr(day_revisions, 'notify_worker', Mock())
    cleanup = Mock()
    monkeypatch.setattr(day_revisions, 'delete_prefix', cleanup)
    probe = AsyncMock(return_value=committed, side_effect=OSError('database down') if committed is None else None)
    monkeypatch.setattr(day_revisions, 'submission_committed', probe)
    caller = CallerIdentity('lab:api_token', None, 'api_token')
    operation = day_revisions.create_day_revision(SimpleNamespace(form=AsyncMock(return_value=form)), session, caller)
    if committed is True:
        assert run(operation)['status'] == 'pending'
    else:
        with pytest.raises(HTTPException) as error:
            run(operation)
        assert error.value.status_code == 503
    assert store.count_today(caller.key) == (0 if committed is False else 1)
    assert cleanup.call_count == (1 if committed is False else 0)


def test_real_multipart_route_validates_before_quota(monkeypatch):
    app = FastAPI()
    app.include_router(day_revisions.router)
    app.dependency_overrides[day_revisions.require_bearer] = lambda: CallerIdentity('test', None, 'api_token')
    app.dependency_overrides[day_revisions.get_async_session] = lambda: SimpleNamespace()
    quota = Mock()
    monkeypatch.setattr(day_revisions, 'quota_store', quota)
    with TestClient(app) as client:
        response = client.post('/v1/day-revisions', files={'manifest': ('manifest.json', b'\xff')})
    assert response.status_code == 422
    assert response.json()["detail"]["code"] == "EVIDENCE_INPUT_INVALID"
    quota.assert_not_called()


@pytest.mark.parametrize('status', ['pending', 'processing', 'succeeded', 'failed'])
def test_exact_retry_reuses_job_without_second_quota_charge(monkeypatch, tmp_path, status):
    import uuid
    from shared.models import JobStatus
    fingerprint = run(validate_upload(evidence_form()))[-1]
    existing = SimpleNamespace(owner_email=None, status=JobStatus(status),
        input_fingerprint=fingerprint, id=uuid.uuid4())
    session = SimpleNamespace(execute=AsyncMock(), scalar=AsyncMock(return_value=existing))
    store = DailyQuotaStore(tmp_path / 'quota.json')
    store.consume('lab:api_token', limit=8)
    monkeypatch.setattr(day_revisions, 'quota_store', lambda: store)
    notify = Mock()
    monkeypatch.setattr(day_revisions, 'notify_worker', notify)
    response = run(day_revisions.create_day_revision(SimpleNamespace(form=AsyncMock(return_value=evidence_form())),
        session, CallerIdentity('lab:api_token', None, 'api_token')))
    assert response['idempotent'] is True
    assert response['job_id'] == str(existing.id)
    assert response['status'] == status
    assert notify.call_count == (1 if status == 'pending' else 0)
    assert store.count_today('lab:api_token') == 1


@pytest.mark.parametrize('fingerprint', [None, 'changed-input'])
def test_failed_revision_cannot_reuse_id_for_changed_or_unverified_input(monkeypatch, fingerprint):
    import uuid
    from shared.models import JobStatus
    existing = SimpleNamespace(owner_email=None, status=JobStatus.failed,
        input_fingerprint=fingerprint, id=uuid.uuid4())
    session = SimpleNamespace(execute=AsyncMock(), scalar=AsyncMock(return_value=existing))
    consume, upload, notify = Mock(), Mock(), Mock()
    monkeypatch.setattr(day_revisions, 'quota_store', consume)
    monkeypatch.setattr(day_revisions, 'upload_bytes', upload)
    monkeypatch.setattr(day_revisions, 'notify_worker', notify)
    with pytest.raises(HTTPException) as failure:
        run(day_revisions.create_day_revision(SimpleNamespace(form=AsyncMock(return_value=evidence_form())),
            session, CallerIdentity('lab:api_token', None, 'api_token')))
    assert failure.value.status_code == 409
    consume.assert_not_called()
    upload.assert_not_called()
    notify.assert_not_called()


@pytest.mark.parametrize('model_ready', [True, False])
@pytest.mark.parametrize('worker_ready', [True, False])
def test_readiness_requires_real_model_not_just_http_success(monkeypatch, model_ready, worker_ready):
    import shared.db
    import shared.storage
    session = SimpleNamespace(execute=AsyncMock())
    # Special methods must be on a class, not a SimpleNamespace instance.
    class DatabaseContext:
        async def __aenter__(self):
            return session
        async def __aexit__(self, *args):
            pass
    from algorithm_transport_fakes import StreamableClient
    class HttpContext(StreamableClient):
        async def __aenter__(self):
            return self
        async def __aexit__(self, *args):
            pass
        async def get(self, *args, **kwargs):
            from shared.upload_capacity import public_limits
            from shared.native_algorithm_contract import POLICY, SCHEMA, REVISION, PREVIEW_PATH
            return SimpleNamespace(is_success=True, json=lambda: {
                'modelReady': model_ready, 'uploadCapacity': public_limits(),
                'editorPolicy': POLICY, 'schemaVersion': SCHEMA,
                'editorRevision': REVISION, 'previewPath': PREVIEW_PATH})
    monkeypatch.setattr(shared.db, 'AsyncSessionLocal', DatabaseContext)
    monkeypatch.setattr(shared.storage, 'minio_client', lambda: SimpleNamespace(bucket_exists=lambda _: True))
    monkeypatch.setattr(health.httpx, 'AsyncClient', lambda **kwargs: HttpContext())
    monkeypatch.setattr(health.worker_health, 'status', lambda: {'available': worker_ready})
    response = run(health.readiness())
    assert response.status_code == (200 if model_ready and worker_ready else 503)
    assert json.loads(response.body)['checks']['worker'] is worker_ready
