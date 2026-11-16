"""Worker persistence checks; SQLite does not validate PostgreSQL row locks."""
import uuid
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest
from sqlalchemy import JSON, MetaData, create_engine, delete, select, update
from sqlalchemy.orm import Session

from shared.models import CloudJob, JobStatus
from worker import processor


@pytest.mark.parametrize('outcome', ['succeeded', 'failed', 'deleted'])
def test_reacquired_job_uses_database_state_instead_of_cached_claim(monkeypatch, outcome):
    engine = create_engine('sqlite://')
    metadata = MetaData()
    table = CloudJob.__table__.to_metadata(metadata)
    table.c.result.type = JSON()
    metadata.create_all(engine)
    job_id = uuid.uuid4()
    with engine.begin() as connection:
        connection.execute(table.insert().values(id=job_id, day_revision_id='test-revision',
            object_prefix='jobs/test/', status=JobStatus.pending))

    class InterruptedClaimSession(Session):
        def commit(self):
            super().commit()
            # Simulate another worker finishing (or deletion) while this worker
            # was descheduled after commit, before reacquiring the job row.
            with engine.begin() as connection:
                if outcome == 'deleted':
                    connection.execute(delete(table).where(table.c.id == job_id))
                else:
                    connection.execute(update(table).where(table.c.id == job_id).values(
                        status=JobStatus(outcome), result={'published_by_other_worker': True}))

    session = InterruptedClaimSession(engine, expire_on_commit=False)
    cloud = AsyncMock()
    storage = Mock()
    monkeypatch.setattr(processor, 'SyncSessionLocal', lambda: session)
    monkeypatch.setattr(processor, 'run_x02_preview', cloud)
    monkeypatch.setattr(processor, 'download_to_dir', storage)
    try:
        processor.process_job_sync(str(job_id))
        cloud.assert_not_called()
        storage.assert_not_called()
        with engine.connect() as connection:
            row = connection.execute(select(table).where(table.c.id == job_id)).mappings().first()
        if outcome == 'deleted':
            assert row is None
        else:
            assert row['status'] == JobStatus(outcome)
            assert row['result'] == {'published_by_other_worker': True}
    finally:
        session.close()
        engine.dispose()


@pytest.mark.parametrize('allow_mock', [False, True])
def test_workspace_creation_failure_is_saved_as_terminal_failure(monkeypatch, allow_mock):
    job = SimpleNamespace(id=uuid.uuid4(), status=JobStatus.pending, updated_at=None,
                          result=None, error=None, message=None)
    session = Mock()
    session.scalar.return_value = job
    monkeypatch.setattr(processor, 'SyncSessionLocal', lambda: session)
    monkeypatch.setattr(processor, 'settings', SimpleNamespace(
        allow_mock_preview=allow_mock, worker_recovery_grace_seconds=120))
    monkeypatch.setattr(processor.tempfile, 'mkdtemp', Mock(side_effect=OSError('workspace unavailable')))
    cleanup = Mock()
    cloud = AsyncMock()
    monkeypatch.setattr(processor.shutil, 'rmtree', cleanup)
    monkeypatch.setattr(processor, 'run_x02_preview', cloud)
    processor.process_job_sync(str(job.id))
    assert job.status == JobStatus.failed
    assert job.error == 'workspace unavailable'
    assert job.message == 'Cloud processing failed'
    assert session.commit.call_count == 2
    session.close.assert_called_once()
    cloud.assert_not_called()
    cleanup.assert_not_called()


@pytest.mark.parametrize("owner,expected_status,expects_mock", [
    ("user@example.com", JobStatus.failed, False),
    (None, JobStatus.succeeded, True),
])
def test_mock_fallback_is_limited_to_unowned_lab_jobs(
    monkeypatch, owner, expected_status, expects_mock,
):
    job = SimpleNamespace(id=uuid.uuid4(), owner_email=owner,
        object_prefix="jobs/test/", bundle_version="DIARY_ONE_APP_LIBRARY_BUNDLE_V04",
        status=JobStatus.pending, updated_at=None, result=None, error=None, message=None)
    session = Mock()
    session.scalar.return_value = job
    monkeypatch.setattr(processor, "SyncSessionLocal", lambda: session)
    monkeypatch.setattr(processor, "settings", SimpleNamespace(
        allow_mock_preview=True, worker_recovery_grace_seconds=120))
    monkeypatch.setattr(processor, "minio_client", lambda: object())

    def download(_client, _prefix, destination):
        (destination / "bundle.json").write_text('{"assets": []}', encoding="utf-8")

    monkeypatch.setattr(processor, "download_to_dir", download)
    monkeypatch.setattr(processor, "load_checkpoint", lambda *_: None)
    monkeypatch.setattr(processor, "run_x02_preview",
                        AsyncMock(side_effect=RuntimeError("algorithm unavailable")))
    monkeypatch.setattr(processor, "validate_stored_bundle", lambda _path: None)
    processor.process_job_sync(str(job.id))

    assert job.status == expected_status
    assert bool((job.result or {}).get("dev_lite_fallback")) is expects_mock
    if owner:
        assert job.error == "algorithm unavailable"
