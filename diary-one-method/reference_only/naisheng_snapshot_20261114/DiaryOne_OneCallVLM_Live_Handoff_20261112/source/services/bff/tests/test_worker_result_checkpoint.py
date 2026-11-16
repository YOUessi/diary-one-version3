"""Real admission with synthetic evidence, storage and database substitutes."""
import copy
import json
import shutil
import uuid
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest

from shared.models import JobStatus
from test_v08_theme_contract import grouped_fixture
from worker import processor
from worker.result_checkpoint import CHECKPOINT_FILE, encode_checkpoint


def setup_worker(tmp_path, monkeypatch):
    source = tmp_path / 'input'
    source.mkdir()
    result, manifest, raw = grouped_fixture(source)
    (source / 'bundle.json').write_bytes(raw)
    job = SimpleNamespace(id=uuid.uuid4(), owner_email='native@example.com',
        day_revision_id=str(uuid.uuid4()), bundle_version=manifest['bundle_version'],
        object_prefix='jobs/test/', status=JobStatus.pending, updated_at=None,
        result=None, error=None, message=None)
    session = Mock()
    session.scalar.return_value = job
    monkeypatch.setattr(processor, 'SyncSessionLocal', lambda: session)
    monkeypatch.setattr(processor, 'settings', SimpleNamespace(
        allow_mock_preview=False, worker_recovery_grace_seconds=120,
        algorithm_contract_mode='native_v08'))
    monkeypatch.setattr(processor, 'minio_client', lambda: object())
    monkeypatch.setattr(processor, 'download_to_dir', lambda client, prefix, dest:
        shutil.copytree(source, dest, dirs_exist_ok=True))
    saved = []
    def upload(client, name, data, content_type):
        assert name == job.object_prefix + CHECKPOINT_FILE
        assert content_type == 'application/json'
        saved.append(data)
        (source / CHECKPOINT_FILE).write_bytes(data)
    monkeypatch.setattr(processor, 'upload_bytes', upload)
    model = AsyncMock(return_value=copy.deepcopy(result))
    monkeypatch.setattr(processor, 'run_x02_preview', model)
    return source, job, session, model, result, raw, saved


def test_lost_database_completion_reuses_checkpoint_without_second_model_call(tmp_path, monkeypatch):
    source, job, session, model, result, raw, saved = setup_worker(tmp_path, monkeypatch)
    session.commit.side_effect = [None, OSError('completion commit lost')]
    with pytest.raises(OSError, match='completion commit lost'):
        processor.process_job_sync(str(job.id))
    assert len(saved) == 1
    assert json.loads(saved[0])['result']['_publish']['input_bound'] is True
    # Model a new worker session reading the last persisted processing state.
    job.status, job.result = JobStatus.processing, None
    job.updated_at = datetime.now(timezone.utc) - timedelta(minutes=10)
    session.commit.side_effect = None
    processor.process_job_sync(str(job.id))
    model.assert_awaited_once()
    assert len(saved) == 1
    assert job.status == JobStatus.succeeded
    assert job.result['chapters'] == result['chapters']
    assert job.result['_publish']['publish_admit'] is True


@pytest.mark.parametrize('invalid', ['broken_json', 'version', 'manifest', 'shape'])
def test_invalid_checkpoint_does_not_start_another_model_attempt(tmp_path, monkeypatch, invalid):
    source, job, session, model, result, raw, saved = setup_worker(tmp_path, monkeypatch)
    checkpoint = json.loads(encode_checkpoint(result, raw))
    if invalid == 'version':
        checkpoint['version'] = 'unsupported'
    elif invalid == 'manifest':
        checkpoint['manifest_sha256'] = '0' * 64
    elif invalid == 'shape':
        checkpoint['result'] = []
    (source / CHECKPOINT_FILE).write_bytes(b'{' if invalid == 'broken_json' else json.dumps(checkpoint).encode())
    processor.process_job_sync(str(job.id))
    model.assert_not_called()
    assert job.status == JobStatus.failed
    assert job.error == 'WorkerResultCheckpointInvalid'
    assert saved == []


def test_checkpoint_is_readmitted_instead_of_trusting_saved_publish_flag(tmp_path, monkeypatch):
    source, job, session, model, result, raw, saved = setup_worker(tmp_path, monkeypatch)
    result['chapters'][0]['theme_groups'][0]['asset_ids'] = [str(uuid.uuid4())]
    result['_publish'] = {'publish_admit': True, 'input_bound': True}
    (source / CHECKPOINT_FILE).write_bytes(encode_checkpoint(result, raw))
    processor.process_job_sync(str(job.id))
    model.assert_not_called()
    assert job.status == JobStatus.failed
    assert job.result['_publish']['publish_admit'] is False
    assert saved == []


def test_checkpoint_write_failure_does_not_discard_committable_result(tmp_path, monkeypatch):
    source, job, session, model, result, raw, saved = setup_worker(tmp_path, monkeypatch)
    monkeypatch.setattr(processor, 'upload_bytes', Mock(side_effect=OSError('storage unavailable')))
    processor.process_job_sync(str(job.id))
    model.assert_awaited_once()
    assert job.status == JobStatus.succeeded
    assert job.result['_publish']['publish_admit'] is True
    assert session.commit.call_count == 2
