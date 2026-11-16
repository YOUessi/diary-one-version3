"""Unit tests for Daily Recap render (no real ffmpeg required)."""
from __future__ import annotations

import asyncio
from pathlib import Path
from io import BytesIO
from PIL import Image
from unittest.mock import patch

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from bff.routes import share_recap as share_recap_mod
from bff.routes.share_recap import router as bff_router


def jpeg():
    output = BytesIO()
    Image.new("RGB", (16, 24), "blue").save(output, "JPEG")
    return output.getvalue()


@pytest.fixture()
def client(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> TestClient:
    monkeypatch.setattr(share_recap_mod, "DATA", tmp_path / "recap_videos")
    app = FastAPI()
    app.include_router(bff_router)
    # Bypass auth dependency for route body tests
    app.dependency_overrides[share_recap_mod.require_bearer] = lambda: None
    return TestClient(app)


def test_missing_slide_count_returns_400(client: TestClient) -> None:
    with patch.object(share_recap_mod, "ffmpeg_available", return_value=True):
        res = client.post("/v1/share/daily-recap/render", data={})
    assert res.status_code == 400
    assert "slide_count" in res.json()["detail"]


def test_no_ffmpeg_returns_503(client: TestClient) -> None:
    with patch.object(share_recap_mod, "ffmpeg_available", return_value=False):
        res = client.post(
            "/v1/share/daily-recap/render",
            data={"slide_count": "1"},
            files={"slide_0": ("a.jpg", jpeg(), "image/jpeg")},
        )
    assert res.status_code == 503


def test_success_returns_mp4(client: TestClient, tmp_path: Path) -> None:
    def fake_render(paths, out, **_kwargs):  # type: ignore[no-untyped-def]
        Path(out).write_bytes(b"fake-mp4-bytes")

    with (
        patch.object(share_recap_mod, "ffmpeg_available", return_value=True),
        patch.object(share_recap_mod, "render_slideshow_mp4", side_effect=fake_render),
    ):
        res = client.post(
            "/v1/share/daily-recap/render",
            data={"slide_count": "1", "fps": "24", "slide_duration_sec": "2.5"},
            files={"slide_0": ("a.jpg", jpeg(), "image/jpeg")},
        )
    assert res.status_code == 200
    assert res.headers["content-type"].startswith("video/mp4")
    assert res.content == b"fake-mp4-bytes"
    assert res.headers['X-Recap-Has-Audio'] == 'false'


def test_audio_inputs_are_passed_with_their_slide_and_time(client: TestClient):
    def fake_render(paths, out, **kwargs):
        assert kwargs['crossfade_sec'] == 0
        Path(out).write_bytes(b'fake-mp4')
    def fake_mux(out, clips, **kwargs):
        assert len(clips) == 1 and clips[0][0] == 1 and clips[0][2] == 12.5
        assert clips[0][1].read_bytes() == b'original-video'
        assert kwargs == {'count': 2, 'duration': 2.5}
        return True
    with patch.object(share_recap_mod, 'ffmpeg_available', return_value=True), patch.object(share_recap_mod, 'render_slideshow_mp4', side_effect=fake_render), patch.object(share_recap_mod, 'mux_original_audio', side_effect=fake_mux):
        res = client.post('/v1/share/daily-recap/render', data={'slide_count': '2', 'audio_start_1': '12.5'},
            files={'slide_0': ('a.jpg', jpeg()), 'slide_1': ('b.jpg', jpeg()), 'audio_1': ('b.mp4', b'original-video')})
    assert res.status_code == 200 and res.headers['X-Recap-Has-Audio'] == 'true'


@pytest.mark.parametrize('data', [{'slide_count': '31'}, {'slide_count': '30', 'slide_duration_sec': '3'}, {'slide_count': '1', 'slide_duration_sec': 'nan'}, {'slide_count': '1', 'audio_start_0': 'inf'}])
def test_invalid_timeline_is_rejected(client: TestClient, data):
    with patch.object(share_recap_mod, 'ffmpeg_available', return_value=True):
        res = client.post('/v1/share/daily-recap/render', data=data,
            files={'slide_0': ('a.jpg', jpeg()), 'audio_0': ('a.mp4', b'video')})
    assert res.status_code == 400


def test_unauthorized_without_override() -> None:
    app = FastAPI()
    app.include_router(bff_router)
    client = TestClient(app)
    with patch.object(share_recap_mod, "ffmpeg_available", return_value=True):
        res = client.post(
            "/v1/share/daily-recap/render",
            data={"slide_count": "1"},
            files={"slide_0": ("a.jpg", b"abc", "image/jpeg")},
        )
    assert res.status_code == 401


@pytest.mark.parametrize('count', [9, 16, 30])
def test_expanded_recap_preserves_all_slides_and_last_original_audio(client, count):
    def render(paths, out, **kwargs):
        assert len(paths) == count
        assert kwargs['slide_duration_sec'] == 30 / count
        assert all(path.read_bytes() == jpeg() for path in paths)
        Path(out).write_bytes(b'fake-mp4')

    def mux(out, clips, **kwargs):
        assert [clip[0] for clip in clips] == [count - 1]
        assert clips[0][1].read_bytes() == b'original-sound'
        assert kwargs == {'count': count, 'duration': 30 / count}
        return True

    files = [(f'slide_{i}', (f'{i}.jpg', jpeg(), 'image/jpeg')) for i in range(count)]
    files.append((f'audio_{count - 1}', ('last.mp4', b'original-sound', 'video/mp4')))
    with patch.object(share_recap_mod, 'ffmpeg_available', return_value=True), \
         patch.object(share_recap_mod, 'render_slideshow_mp4', side_effect=render), \
         patch.object(share_recap_mod, 'mux_original_audio', side_effect=mux):
        response = client.post('/v1/share/daily-recap/render',
            data={'slide_count': str(count), 'slide_duration_sec': str(30 / count),
                  f'audio_start_{count - 1}': '0'}, files=files)
    assert response.status_code == 200
    assert response.headers['X-Recap-Has-Audio'] == 'true'


def test_expanded_recap_bounds_total_images_before_render(client):
    from unittest.mock import AsyncMock
    # Exercise the aggregate bound without submitting large HTTP fixtures.
    uploads = AsyncMock(return_value=b'x' * (12 * 1024 * 1024))
    with patch.object(share_recap_mod, 'ffmpeg_available', return_value=True), \
         patch.object(share_recap_mod, 'image_upload', uploads), \
         patch.object(share_recap_mod, 'validate_image'), \
         patch.object(share_recap_mod, 'render_slideshow_mp4') as render:
        response = client.post('/v1/share/daily-recap/render', data={'slide_count': '9', 'slide_duration_sec': '1'},
            files={'slide_0': ('0.jpg', jpeg(), 'image/jpeg')})
    assert response.status_code == 413
    assert response.json()['detail'] == 'recap_images_too_large'
    assert uploads.await_count == 3
    render.assert_not_called()


@pytest.mark.parametrize('extra', [{'slide_1': 'extra'}, {'audio_start_0': '2'}])
def test_unbound_recap_parts_are_rejected(client, extra):
    with patch.object(share_recap_mod, 'ffmpeg_available', return_value=True):
        response = client.post('/v1/share/daily-recap/render', data={'slide_count': '1', **extra},
            files={'slide_0': ('a.jpg', jpeg(), 'image/jpeg')})
    assert response.status_code == 400


def test_rendering_is_serialized_per_api_process(monkeypatch, tmp_path):
    import asyncio
    import threading
    import time
    lock = threading.Lock()
    active, maximum = [0], [0]
    def tracked_render(*args, **kwargs):
        with lock:
            active[0] += 1
            maximum[0] = max(maximum[0], active[0])
        time.sleep(0.02)
        with lock:
            active[0] -= 1
    monkeypatch.setattr(share_recap_mod, 'render_slideshow_mp4', tracked_render)
    monkeypatch.setattr(share_recap_mod, 'mux_original_audio', lambda *args, **kwargs: False)
    monkeypatch.setattr(share_recap_mod, '_render_slot', asyncio.Semaphore(1))
    async def exercise():
        await asyncio.gather(*[share_recap_mod._render_with_audio([], tmp_path / f'{i}.mp4', [],
            fps=24, slide_duration=10, slide_count=3) for i in range(3)])
    asyncio.run(exercise())
    assert maximum[0] == 1


def test_invalid_images_never_start_rendering(client, tmp_path):
    with patch.object(share_recap_mod, 'ffmpeg_available', return_value=True), \
         patch.object(share_recap_mod, 'render_slideshow_mp4') as render:
        response = client.post('/v1/share/daily-recap/render', data={'slide_count': '1'},
            files={'slide_0': ('bad.jpg', b'not-an-image', 'image/jpeg')})
    assert response.status_code == 400
    render.assert_not_called()
    assert not (tmp_path / 'recap_videos').exists()


def test_busy_render_queue_returns_retryable_429_and_cleans_material(client, tmp_path):
    with patch.object(share_recap_mod, 'ffmpeg_available', return_value=True), \
         patch.object(share_recap_mod, '_render_slot', asyncio.Semaphore(0)), \
         patch.object(share_recap_mod, 'RECAP_QUEUE_TIMEOUT_SECONDS', 0.001):
        response = client.post('/v1/share/daily-recap/render', data={'slide_count': '1'},
            files={'slide_0': ('real.jpg', jpeg(), 'image/jpeg')})
    assert response.status_code == 429
    assert response.json()['detail'] == 'recap_render_busy'
    assert response.headers['retry-after'] == '5'
    work_root = tmp_path / 'recap_videos'
    assert not work_root.exists() or list(work_root.iterdir()) == []


@pytest.mark.parametrize('failure', [RuntimeError('private-server-path'), OSError('disk-failed')])
def test_failed_render_cleans_material_and_hides_internal_error(client, tmp_path, failure):
    with patch.object(share_recap_mod, 'ffmpeg_available', return_value=True), \
         patch.object(share_recap_mod, 'render_slideshow_mp4', side_effect=failure):
        response = client.post('/v1/share/daily-recap/render', data={'slide_count': '1'},
            files={'slide_0': ('real.jpg', jpeg(), 'image/jpeg')})
    assert response.status_code == 503
    assert response.json()['detail'] == 'recap_render_failed_retry'
    assert list((tmp_path / 'recap_videos').iterdir()) == []


def test_invalid_audio_start_cleans_already_staged_images(client, tmp_path):
    with patch.object(share_recap_mod, 'ffmpeg_available', return_value=True):
        response = client.post('/v1/share/daily-recap/render',
            data={'slide_count': '1', 'audio_start_0': 'nan'},
            files={'slide_0': ('real.jpg', jpeg(), 'image/jpeg'), 'audio_0': ('a.mp4', b'source')})
    assert response.status_code == 400
    assert list((tmp_path / 'recap_videos').iterdir()) == []


def test_success_response_owns_bytes_before_transient_material_is_removed(client, tmp_path):
    def render(paths, out, **kwargs):
        assert all(path.is_file() for path in paths)
        out.write_bytes(b'encoded-test-mp4')
    with patch.object(share_recap_mod, 'ffmpeg_available', return_value=True), \
         patch.object(share_recap_mod, 'render_slideshow_mp4', side_effect=render):
        response = client.post('/v1/share/daily-recap/render', data={'slide_count': '1'},
            files={'slide_0': ('real.jpg', jpeg(), 'image/jpeg')})
    assert response.status_code == 200 and response.content == b'encoded-test-mp4'
    assert response.headers['cache-control'] == 'no-store'
    assert list((tmp_path / 'recap_videos').iterdir()) == []
