import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock, Mock

import pytest
import redis

from bff.routes import day_revisions
from shared import queue
from shared.models import JobStatus
from shared.quota import CallerIdentity, DailyQuotaStore
from test_backend_hardening import evidence_form


def connection(monkeypatch):
    client, pipe = MagicMock(), MagicMock()
    client.__enter__.return_value = client
    client.pipeline.return_value.__enter__.return_value = pipe
    factory = Mock(return_value=client)
    monkeypatch.setattr(queue.redis, 'from_url', factory)
    return client, pipe, factory


def test_notification_has_deadline_and_releases_connection_on_timeout(monkeypatch):
    client, pipe, factory = connection(monkeypatch)
    pipe.execute.side_effect = redis.TimeoutError('notification reply lost')
    with pytest.raises(redis.TimeoutError):
        queue.enqueue_job('one')
    kwargs = factory.call_args.kwargs
    assert 0 < kwargs['socket_connect_timeout'] <= 2
    assert 0 < kwargs['socket_timeout'] <= 3
    assert kwargs['retry_on_timeout'] is False
    pipe.lpush.assert_called_once_with(queue.settings.queue_key, 'one')
    pipe.ltrim.assert_called_once_with(queue.settings.queue_key, 0, 999)
    client.__exit__.assert_called_once()
    client.pipeline.return_value.__exit__.assert_called_once()


@pytest.mark.parametrize('wait', [1, 5, 60])
@pytest.mark.parametrize('result', [None, ('queue', 'job-id')])
def test_normal_queue_wait_outlasts_server_wait_but_remains_bounded(monkeypatch, wait, result):
    client, _, factory = connection(monkeypatch)
    client.brpop.return_value = result
    assert queue.blocking_pop_job(wait) == (result[1] if result else None)
    assert wait < factory.call_args.kwargs['socket_timeout'] <= wait + 2
    client.brpop.assert_called_once_with(queue.settings.queue_key, timeout=wait)
    client.__exit__.assert_called_once()


def test_lost_queue_reply_raises_instead_of_hiding_recovery_scan(monkeypatch):
    client, _, _ = connection(monkeypatch)
    client.brpop.side_effect = redis.TimeoutError('server accepted BRPOP but lost reply')
    with pytest.raises(redis.TimeoutError):
        queue.blocking_pop_job(1)
    client.__exit__.assert_called_once()


@pytest.mark.parametrize('wait', [0, -1, True, 1.5, None, 61])
def test_unbounded_or_invalid_queue_wait_never_opens_connection(monkeypatch, wait):
    _, _, factory = connection(monkeypatch)
    with pytest.raises(ValueError):
        queue.blocking_pop_job(wait)
    factory.assert_not_called()


def test_notification_timeout_keeps_committed_upload_and_quota_for_durable_worker(monkeypatch, tmp_path):
    client, pipe, _ = connection(monkeypatch)
    pipe.execute.side_effect = redis.TimeoutError('reply lost')
    # The endpoint uses the real notification wrapper and bounded queue code.
    monkeypatch.setattr(day_revisions, 'enqueue_job', queue.enqueue_job)
    monkeypatch.setattr(day_revisions, 'minio_client', Mock())
    monkeypatch.setattr(day_revisions, 'upload_bytes', Mock())
    cleanup = Mock()
    monkeypatch.setattr(day_revisions, 'delete_prefix', cleanup)
    store = DailyQuotaStore(tmp_path / 'quota.json')
    monkeypatch.setattr(day_revisions, 'quota_store', lambda: store)
    session = SimpleNamespace(execute=AsyncMock(), scalar=AsyncMock(return_value=None),
        add=Mock(), commit=AsyncMock())
    caller = CallerIdentity('lab:api_token', None, 'api_token')
    result = asyncio.run(day_revisions.create_day_revision(
        SimpleNamespace(form=AsyncMock(return_value=evidence_form())), session, caller))
    assert result['status'] == 'pending'
    assert str(session.add.call_args.args[0].id) == result['job_id']
    assert session.add.call_args.args[0].status == JobStatus.pending
    session.commit.assert_awaited_once()
    assert store.count_today(caller.key) == 1
    cleanup.assert_not_called()
    client.__exit__.assert_called_once()
