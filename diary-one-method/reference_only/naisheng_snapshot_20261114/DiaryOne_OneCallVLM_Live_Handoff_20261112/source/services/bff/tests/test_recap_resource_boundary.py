"""Recap rendering has a bounded queue and cancellation-safe temp ownership."""
import asyncio
import subprocess
import threading
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock

import pytest
from fastapi import HTTPException

from bff.routes import share_recap
from dev_lite import share_recap as dev_share_recap
from shared import recap_render


def test_saturated_render_slot_times_out_without_starting_ffmpeg(monkeypatch, tmp_path):
    monkeypatch.setattr(share_recap, "_render_slot", asyncio.Semaphore(0))
    monkeypatch.setattr(share_recap, "RECAP_QUEUE_TIMEOUT_SECONDS", 0.001)
    render = lambda *args, **kwargs: pytest.fail("render must not start")
    monkeypatch.setattr(share_recap, "render_slideshow_mp4", render)
    with pytest.raises(share_recap.RecapBusyError, match="recap_render_busy"):
        asyncio.run(share_recap._render_with_audio(
            [], tmp_path / "out.mp4", [], fps=24, slide_duration=2.5, slide_count=1,
        ))


@pytest.mark.parametrize("route_module", [share_recap, dev_share_recap])
def test_busy_route_rejects_before_multipart_parsing(monkeypatch, route_module):
    monkeypatch.setattr(share_recap, "_render_slot", asyncio.Semaphore(0))
    monkeypatch.setattr(share_recap, "RECAP_QUEUE_TIMEOUT_SECONDS", 0.001)
    monkeypatch.setattr(route_module, "ffmpeg_available", lambda: True)
    request = Mock()
    request.form = Mock(side_effect=AssertionError("multipart parser must not run"))
    with pytest.raises(HTTPException) as failure:
        asyncio.run(route_module.render_daily_recap(request, Mock()))
    assert failure.value.status_code == 429
    assert failure.value.detail == "recap_render_busy"
    request.form.assert_not_called()


@pytest.mark.parametrize("route_module", [share_recap, dev_share_recap])
def test_multipart_failure_releases_render_slot(monkeypatch, route_module):
    slot = asyncio.Semaphore(1)
    monkeypatch.setattr(share_recap, "_render_slot", slot)
    monkeypatch.setattr(route_module, "_render_slot", slot)
    monkeypatch.setattr(route_module, "ffmpeg_available", lambda: True)
    request = Mock()
    request.form = Mock(side_effect=RuntimeError("malformed multipart"))
    with pytest.raises(RuntimeError, match="malformed multipart"):
        asyncio.run(route_module.render_daily_recap(request, Mock()))
    assert not slot.locked()


def test_request_cancellation_drains_render_before_releasing_slot(monkeypatch, tmp_path):
    started, finish = threading.Event(), threading.Event()
    slot = asyncio.Semaphore(1)
    monkeypatch.setattr(share_recap, "_render_slot", slot)
    def render(*_args, **_kwargs):
        started.set()
        assert finish.wait(timeout=5)
    monkeypatch.setattr(share_recap, "render_slideshow_mp4", render)
    monkeypatch.setattr(share_recap, "mux_original_audio", lambda *_args, **_kwargs: False)

    async def scenario():
        task = asyncio.create_task(share_recap._render_with_audio(
            [], tmp_path / "out.mp4", [], fps=24, slide_duration=2.5, slide_count=1,
        ))
        await asyncio.to_thread(started.wait, 2)
        task.cancel()
        await asyncio.sleep(0.02)
        assert not task.done() and slot.locked()
        finish.set()
        with pytest.raises(asyncio.CancelledError):
            await task
        assert not slot.locked()
    asyncio.run(scenario())


def test_ffmpeg_errors_are_stable_and_do_not_capture_private_stderr(monkeypatch, tmp_path):
    source, output = tmp_path / "slide.jpg", tmp_path / "out.mp4"
    source.write_bytes(b"jpeg-fixture")
    calls = []
    monkeypatch.setattr(recap_render.shutil, "which", lambda _: "ffmpeg")
    def failed(command, **kwargs):
        calls.append((command, kwargs))
        return SimpleNamespace(returncode=1, stderr="private-path-and-provider-detail")
    monkeypatch.setattr(recap_render.subprocess, "run", failed)
    with pytest.raises(RuntimeError) as failure:
        recap_render.render_slideshow_mp4([source], output)
    assert str(failure.value) == "ffmpeg_failed"
    assert len(calls) == 2  # primary path and bounded simple fallback
    assert all(call[1]["stderr"] == subprocess.DEVNULL for call in calls)


def test_ffmpeg_command_has_explicit_bitrate_ceiling(monkeypatch, tmp_path):
    source, output = tmp_path / "slide.jpg", tmp_path / "out.mp4"
    source.write_bytes(b"jpeg-fixture")
    commands = []
    monkeypatch.setattr(recap_render.shutil, "which", lambda _: "ffmpeg")
    monkeypatch.setattr(recap_render.subprocess, "run", lambda command, **_kwargs:
                        commands.append(command) or SimpleNamespace(returncode=0))
    recap_render.render_slideshow_mp4([source], output)
    command = commands[0]
    assert command[command.index("-maxrate") + 1] == recap_render.VIDEO_MAXRATE
    assert command[command.index("-bufsize") + 1] == recap_render.VIDEO_BUFSIZE
