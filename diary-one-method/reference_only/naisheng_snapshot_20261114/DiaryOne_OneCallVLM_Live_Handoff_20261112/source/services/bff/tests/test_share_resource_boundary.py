"""Pillow share work is bounded and owns temporary output safely."""
import asyncio
import threading
from pathlib import Path
from unittest.mock import AsyncMock, Mock

import pytest
from fastapi import BackgroundTasks, HTTPException

from bff.routes import share_compose
from shared import illustration_provider


def test_collage_slot_saturation_fails_before_decode(monkeypatch):
    monkeypatch.setattr(share_compose, "_compose_slots", asyncio.Semaphore(0))
    monkeypatch.setattr(share_compose, "COMPOSE_QUEUE_TIMEOUT_SECONDS", 0.001)
    decode = Mock()
    monkeypatch.setattr(share_compose, "_validated_collage", decode)
    with pytest.raises(share_compose.ShareComposeBusyError, match="share_compose_busy"):
        asyncio.run(share_compose._local_image_work(decode, [b"image"]))
    decode.assert_not_called()


@pytest.mark.parametrize("endpoint", [
    share_compose.render_collage,
    share_compose.render_illustrated,
])
def test_busy_share_route_rejects_before_multipart_parsing(monkeypatch, endpoint):
    monkeypatch.setattr(share_compose, "_compose_slots", asyncio.Semaphore(0))
    monkeypatch.setattr(share_compose, "COMPOSE_QUEUE_TIMEOUT_SECONDS", 0.001)
    request = Mock()
    request.form = Mock(side_effect=AssertionError("multipart parser must not run"))
    with pytest.raises(HTTPException) as failure:
        asyncio.run(endpoint(request, BackgroundTasks()))
    assert failure.value.status_code == 429
    assert failure.value.detail == "share_compose_busy"
    request.form.assert_not_called()


@pytest.mark.parametrize("endpoint", [
    share_compose.render_collage,
    share_compose.render_illustrated,
])
def test_share_multipart_failure_releases_compose_slot(monkeypatch, endpoint):
    slot = asyncio.Semaphore(1)
    monkeypatch.setattr(share_compose, "_compose_slots", slot)
    request = Mock()
    request.form = Mock(side_effect=RuntimeError("malformed multipart"))
    with pytest.raises(RuntimeError, match="malformed multipart"):
        asyncio.run(endpoint(request, BackgroundTasks()))
    assert not slot.locked()


def test_cancelled_local_compose_drains_thread_before_slot_release(monkeypatch):
    started, finish = threading.Event(), threading.Event()
    slot = asyncio.Semaphore(1)
    monkeypatch.setattr(share_compose, "_compose_slots", slot)
    def work():
        started.set()
        assert finish.wait(timeout=5)

    async def scenario():
        task = asyncio.create_task(share_compose._local_image_work(work))
        await asyncio.to_thread(started.wait, 2)
        task.cancel()
        await asyncio.sleep(0.02)
        assert not task.done() and slot.locked()
        finish.set()
        with pytest.raises(asyncio.CancelledError):
            await task
        assert not slot.locked()
    asyncio.run(scenario())


def test_output_stage_failure_removes_partial_directory(monkeypatch, tmp_path):
    monkeypatch.setattr(share_compose, "WORK_ROOT", tmp_path / "shares")
    monkeypatch.setattr(Path, "write_bytes", Mock(side_effect=OSError("disk full")))
    with pytest.raises(HTTPException) as failure:
        share_compose._stage_output(b"jpeg", BackgroundTasks())
    assert failure.value.status_code == 503
    assert failure.value.detail == "share_output_stage_failed"
    assert not (tmp_path / "shares").exists() or list((tmp_path / "shares").iterdir()) == []


def test_illustration_slot_is_acquired_before_pillow_decode(monkeypatch):
    monkeypatch.setenv("ILLUSTRATION_API_KEY", "test-secret")
    monkeypatch.setenv("ILLUSTRATION_API_URL", "https://workspace.aliyuncs.com/generation")
    monkeypatch.setattr(illustration_provider, "_slots", asyncio.Semaphore(0))
    decode = Mock()
    monkeypatch.setattr(illustration_provider, "_jpeg", decode)
    with pytest.raises(illustration_provider.IllustrationError, match="illustration_busy"):
        asyncio.run(illustration_provider.generate_illustration(b"image", "A"))
    decode.assert_not_called()


def test_cancelled_illustration_preprocess_holds_provider_slot(monkeypatch):
    started, finish = threading.Event(), threading.Event()
    slot = asyncio.Semaphore(1)
    monkeypatch.setenv("ILLUSTRATION_API_KEY", "test-secret")
    monkeypatch.setenv("ILLUSTRATION_API_URL", "https://workspace.aliyuncs.com/generation")
    monkeypatch.setattr(illustration_provider, "_slots", slot)
    def decode(_data):
        started.set()
        assert finish.wait(timeout=5)
        return b"jpeg"
    monkeypatch.setattr(illustration_provider, "_jpeg", decode)
    client = AsyncMock()
    monkeypatch.setattr(illustration_provider.httpx, "AsyncClient", client)

    async def scenario():
        task = asyncio.create_task(illustration_provider.generate_illustration(b"image", "A"))
        await asyncio.to_thread(started.wait, 2)
        task.cancel()
        await asyncio.sleep(0.02)
        assert not task.done() and slot.locked()
        finish.set()
        with pytest.raises(asyncio.CancelledError):
            await task
        assert not slot.locked()
    asyncio.run(scenario())
