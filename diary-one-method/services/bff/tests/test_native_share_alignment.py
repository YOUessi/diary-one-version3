"""Real route payloads, including malformed requests from native adapters."""
import asyncio
import io
from unittest.mock import AsyncMock

from fastapi import FastAPI
from fastapi.testclient import TestClient
from PIL import Image
import pytest

from bff.routes import share_compose as routes


def image():
    stream = io.BytesIO()
    Image.new('RGB', (32, 40), 'green').save(stream, 'JPEG')
    return stream.getvalue()


@pytest.fixture
def client(tmp_path, monkeypatch):
    monkeypatch.setattr(routes, 'WORK_ROOT', tmp_path / 'shares')
    app = FastAPI()
    app.include_router(routes.router)
    app.dependency_overrides[routes.require_bearer] = lambda: None
    return TestClient(app)


@pytest.mark.parametrize('count', ['0', '5', 'not-a-number'])
def test_collage_never_silently_discards_extra_material(client, count):
    response = client.post('/v1/share/collage/render', data={'image_count': count}, files={'image_0': ('a.jpg', image(), 'image/jpeg')})
    assert response.status_code == 400


def test_valid_collage_returns_real_jpeg(client):
    response = client.post('/v1/share/collage/render', data={'image_count': '1'}, files={'image_0': ('a.jpg', image(), 'image/jpeg')})
    assert response.status_code == 200 and response.headers['content-type'] == 'image/jpeg'
    with Image.open(io.BytesIO(response.content)) as rendered:
        assert rendered.size == (1080, 1350)


def test_corrupt_image_is_request_error_not_server_crash(client):
    response = client.post('/v1/share/collage/render', data={'image_count': '1'}, files={'image_0': ('a.jpg', b'not-an-image', 'image/jpeg')})
    assert response.status_code == 400


def test_unlisted_image_is_not_ignored(client):
    response = client.post('/v1/share/collage/render', data={'image_count': '1'},
        files={'image_0': ('a.jpg', image(), 'image/jpeg'), 'image_1': ('b.jpg', image(), 'image/jpeg')})
    assert response.status_code == 400


@pytest.mark.parametrize('mode', ['bad_style', 'duplicate_style', 'bad_image'])
def test_invalid_illustration_never_calls_provider(client, monkeypatch, mode):
    provider = AsyncMock(return_value=image())
    monkeypatch.setattr(routes, 'generate_illustration', provider)
    parts = [('image_0', ('a.jpg', b'bad' if mode == 'bad_image' else image(), 'image/jpeg')),
        ('style', (None, 'unknown' if mode == 'bad_style' else 'A'))]
    if mode == 'duplicate_style':
        parts.append(('style', (None, 'B')))
    response = client.post('/v1/share/illustrated/render', files=parts)
    assert response.status_code == 400
    provider.assert_not_awaited()


def test_valid_illustration_forwards_explicit_style_and_title(client, monkeypatch):
    provider = AsyncMock(return_value=image())
    monkeypatch.setattr(routes, 'generate_illustration', provider)
    source = image()
    response = client.post('/v1/share/illustrated/render', data={'style': 'C', 'title': '湖边'},
        files={'image_0': ('a.jpg', source, 'image/jpeg')})
    assert response.status_code == 200
    provider.assert_awaited_once_with(source, 'C', title='湖边')


@pytest.mark.parametrize('kind', ['collage', 'illustrated'])
def test_busy_local_image_queue_returns_retryable_429(client, monkeypatch, kind):
    provider = AsyncMock(return_value=image())
    monkeypatch.setattr(routes, '_compose_slots', asyncio.Semaphore(0))
    monkeypatch.setattr(routes, 'COMPOSE_QUEUE_TIMEOUT_SECONDS', 0.001)
    monkeypatch.setattr(routes, 'generate_illustration', provider)
    if kind == 'collage':
        response = client.post('/v1/share/collage/render', data={'image_count': '1'},
            files={'image_0': ('a.jpg', image(), 'image/jpeg')})
    else:
        response = client.post('/v1/share/illustrated/render', data={'style': 'A'},
            files={'image_0': ('a.jpg', image(), 'image/jpeg')})
    assert response.status_code == 429
    assert response.json()['detail'] == 'share_compose_busy'
    assert response.headers['retry-after'] == '5'
    provider.assert_not_awaited()
