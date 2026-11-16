"""Cancellation and compensation without a real database or object store."""
import asyncio
import threading
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest
from fastapi import HTTPException

from bff.routes import day_revisions
from shared.quota import CallerIdentity, DailyQuotaStore
from test_backend_hardening import evidence_form


def submission(monkeypatch, tmp_path):
    session = SimpleNamespace(execute=AsyncMock(), scalar=AsyncMock(return_value=None),
        add=Mock(), commit=AsyncMock(), rollback=AsyncMock())
    caller = CallerIdentity('lab:api_token', None, 'api_token')
    store = DailyQuotaStore(tmp_path / 'quota.json')
    monkeypatch.setattr(day_revisions, 'quota_store', lambda: store)
    monkeypatch.setattr(day_revisions, 'minio_client', Mock(return_value=object()))
    cleanup, notify = Mock(), Mock()
    monkeypatch.setattr(day_revisions, 'delete_prefix', cleanup)
    monkeypatch.setattr(day_revisions, 'notify_worker', notify)
    request = SimpleNamespace(form=AsyncMock(return_value=evidence_form()))
    return request, session, caller, store, cleanup, notify


@pytest.mark.parametrize('stage', ['upload', 'known_uncommitted'])
@pytest.mark.parametrize('failure', ['refund', 'cleanup', 'both'])
def test_cleanup_steps_are_independent_and_primary_failure_stays_retryable(monkeypatch, tmp_path, stage, failure):
    request, session, caller, store, cleanup, notify = submission(monkeypatch, tmp_path)
    upload = Mock(side_effect=OSError('storage failed') if stage == 'upload' else None)
    monkeypatch.setattr(day_revisions, 'upload_bytes', upload)
    refund = Mock(wraps=store.refund, side_effect=OSError('quota disk failed') if failure in ('refund', 'both') else None)
    monkeypatch.setattr(store, 'refund', refund)
    cleanup.side_effect = OSError('cleanup unavailable') if failure in ('cleanup', 'both') else None
    if stage == 'known_uncommitted':
        session.commit.side_effect = OSError('commit failed')
        monkeypatch.setattr(day_revisions, 'submission_committed', AsyncMock(return_value=False))
    with pytest.raises(HTTPException) as error:
        asyncio.run(day_revisions.create_day_revision(request, session, caller))
    assert error.value.status_code == 503
    assert error.value.detail == ('Evidence storage unavailable; retry upload' if stage == 'upload'
                                 else 'Submission not saved; retry upload')
    refund.assert_called_once()
    cleanup.assert_called_once()
    notify.assert_not_called()
    assert store.count_today(caller.key) == (1 if failure in ('refund', 'both') else 0)


@pytest.mark.parametrize('scenario', ['cancel', 'cancel_twice', 'late_write_error'])
def test_cancelled_upload_drains_write_then_cleans_without_creating_job(monkeypatch, tmp_path, scenario):
    request, session, caller, store, cleanup, notify = submission(monkeypatch, tmp_path)
    started, release = threading.Event(), threading.Event()
    writes, order = [], []

    def upload(client, name, data, content_type):
        started.set()
        assert release.wait(5), 'test did not release storage write'
        order.append('write_finished')
        if scenario == 'late_write_error':
            raise OSError('write failed after cancellation')
        writes.append(name)

    cleanup.side_effect = lambda *args: order.append('cleanup')
    monkeypatch.setattr(day_revisions, 'upload_bytes', upload)

    async def run():
        task = asyncio.create_task(day_revisions.create_day_revision(request, session, caller))
        try:
            assert await asyncio.to_thread(started.wait, 3)
            task.cancel()
            await asyncio.sleep(0.01)
            if scenario == 'cancel_twice':
                task.cancel()
                await asyncio.sleep(0.01)
            cleanup.assert_not_called()
            assert not task.done()
            release.set()
            with pytest.raises(asyncio.CancelledError):
                await task
        finally:
            release.set()
            await asyncio.gather(task, return_exceptions=True)

    asyncio.run(run())
    assert order == ['write_finished', 'cleanup']
    assert len(writes) == (0 if scenario == 'late_write_error' else 1)
    assert store.count_today(caller.key) == 0
    cleanup.assert_called_once()
    session.add.assert_not_called()
    session.commit.assert_not_awaited()
    notify.assert_not_called()


def test_cancellation_during_refund_still_attempts_storage_cleanup(monkeypatch):
    started, release = threading.Event(), threading.Event()
    order = []
    def refund(*args, **kwargs):
        started.set()
        assert release.wait(5)
        order.append('refund_finished')
    cleanup = Mock(side_effect=lambda *args: order.append('cleanup'))
    monkeypatch.setattr(day_revisions, 'delete_prefix', cleanup)
    async def run():
        task = asyncio.create_task(day_revisions.compensate_uncommitted_upload(
            SimpleNamespace(refund=refund), SimpleNamespace(key='owner'), 1, '2026-11-10', object(), 'jobs/test/'))
        try:
            assert await asyncio.to_thread(started.wait, 3)
            task.cancel()
            await asyncio.sleep(0.01)
            cleanup.assert_not_called()
            release.set()
            with pytest.raises(asyncio.CancelledError):
                await task
        finally:
            release.set()
            await asyncio.gather(task, return_exceptions=True)
    asyncio.run(run())
    assert order == ['refund_finished', 'cleanup']


@pytest.mark.parametrize('outcome', ['committed', 'not_committed', 'unknown'])
def test_commit_cancellation_resolves_database_outcome_before_deleting_evidence(monkeypatch, tmp_path, outcome):
    request, session, caller, store, cleanup, notify = submission(monkeypatch, tmp_path)
    monkeypatch.setattr(day_revisions, 'upload_bytes', Mock())
    probe = AsyncMock(return_value=outcome == 'committed',
        side_effect=OSError('database unavailable') if outcome == 'unknown' else None)
    monkeypatch.setattr(day_revisions, 'submission_committed', probe)

    async def run():
        entered, release = asyncio.Event(), asyncio.Event()
        async def commit():
            entered.set()
            await release.wait()
            if outcome == 'not_committed':
                raise OSError('commit rejected after lost connection')
        session.commit.side_effect = commit
        task = asyncio.create_task(day_revisions.create_day_revision(request, session, caller))
        try:
            await asyncio.wait_for(entered.wait(), 3)
            task.cancel()
            await asyncio.sleep(0.01)
            assert not task.done()
            cleanup.assert_not_called()
            probe.assert_not_awaited()
            release.set()
            with pytest.raises(asyncio.CancelledError):
                await task
        finally:
            release.set()
            await asyncio.gather(task, return_exceptions=True)

    asyncio.run(run())
    session.rollback.assert_awaited_once()
    probe.assert_awaited_once()
    assert cleanup.call_count == (1 if outcome == 'not_committed' else 0)
    assert notify.call_count == (1 if outcome == 'committed' else 0)
    assert store.count_today(caller.key) == (0 if outcome == 'not_committed' else 1)
