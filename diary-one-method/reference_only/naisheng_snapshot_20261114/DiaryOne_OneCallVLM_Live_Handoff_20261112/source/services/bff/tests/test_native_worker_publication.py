"""Actual worker publication and polling with synthetic evidence.

Database/storage/model transport are doubles, not a live infrastructure test.
The worker, result admission and GET-job serialization are the production code.
"""
import asyncio
import copy
import shutil
import uuid
from types import SimpleNamespace
from unittest.mock import Mock, AsyncMock

import pytest

from bff.routes.jobs import get_job
from shared.models import JobStatus
from shared.quota import CallerIdentity
from worker import processor
from test_v08_theme_contract import grouped_fixture


@pytest.mark.parametrize('scenario', ['valid', 'theme', 'primary', 'hero_frame', 'partial'])
def test_worker_admits_v08_or_preserves_failure_then_returns_bound_polling_payload(tmp_path, monkeypatch, scenario):
    source = tmp_path / 'input'
    source.mkdir()
    result, manifest, raw = grouped_fixture(source)
    (source / 'bundle.json').write_bytes(raw)
    invalid = scenario in ('theme', 'primary', 'hero_frame')
    if scenario == 'theme':
        result['chapters'][0]['theme_groups'][0]['asset_ids'] = [str(uuid.uuid4())]
    elif scenario == 'primary':
        result['chapters'][0]['selected_media'][0]['selection_role'] = 'SUPPORT'
    elif scenario == 'hero_frame':
        result['chapters'][0]['hero_frame_id'] = 'wrong-cover-frame'
    elif scenario == 'partial':
        result['delivery_state'] = 'READY_WITH_ITEM_BLOCKS'
        result['decision_trace']['chapter_organization'] = {'held_highlight_ids': ['held-highlight']}
    job = SimpleNamespace(id=uuid.uuid4(), owner_email='native@example.com',
        day_revision_id=str(uuid.uuid4()), bundle_version=manifest['bundle_version'],
        object_prefix='jobs/test/', status=JobStatus.pending, updated_at=None, message=None,
        error=None, result=None)
    session = Mock()
    session.scalar.return_value = job
    monkeypatch.setattr(processor, 'SyncSessionLocal', lambda: session)
    monkeypatch.setattr(processor, 'minio_client', lambda: object())
    monkeypatch.setattr(processor, 'download_to_dir', lambda client, prefix, dest: shutil.copytree(source, dest, dirs_exist_ok=True))
    model = AsyncMock(return_value=copy.deepcopy(result))
    monkeypatch.setattr(processor, 'run_x02_preview', model)
    monkeypatch.setattr(processor, 'settings', SimpleNamespace(allow_mock_preview=False, worker_recovery_grace_seconds=120))
    processor.process_job_sync(str(job.id))
    model.assert_awaited_once()
    session.close.assert_called_once()
    assert session.commit.call_count == 2
    assert job.status == (JobStatus.failed if invalid else JobStatus.succeeded)
    polling_session = SimpleNamespace(get=AsyncMock(return_value=job))
    payload = asyncio.run(get_job(str(job.id), polling_session,
        CallerIdentity(key='email:native@example.com', email='native@example.com', kind='session')))
    assert payload['job_id'] == str(job.id)
    assert payload['day_revision_id'] == job.day_revision_id
    assert payload['result']['session_id'] == manifest['session']['session_id']
    assert payload['publish']['publish_admit'] is (not invalid)
    if not invalid:
        assert payload['result']['editor_policy'] == 'EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08'
        assert payload['publish']['input_bound'] is True
        assert not payload['publish']['is_mock_fallback']
        if scenario == 'partial':
            assert payload['result']['delivery_state'] == 'READY_WITH_ITEM_BLOCKS'
            assert payload['result']['decision_trace']['chapter_organization']['held_highlight_ids'] == ['held-highlight']
    else:
        assert payload['status'] == 'failed'
        assert payload['publish']['fail_job']
