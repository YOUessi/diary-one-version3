from __future__ import annotations

import asyncio
import base64
from io import BytesIO
from unittest.mock import patch

import httpx
from PIL import Image
import pytest

from shared.illustration_provider import generate_illustration, illustration_status, IllustrationError


def picture():
    out = BytesIO()
    Image.new('RGB', (384, 384), 'green').save(out, 'JPEG')
    return out.getvalue()


def test_unconfigured_service_never_returns_a_filter(monkeypatch):
    monkeypatch.delenv('ILLUSTRATION_API_KEY', raising=False)
    with pytest.raises(IllustrationError, match='not_configured'):
        asyncio.run(generate_illustration(picture(), 'A'))


@pytest.mark.parametrize('mode', ['ok', 'denied', 'bad_url', 'empty', 'bad_content', 'bad_item'])
def test_provider_contract_and_safe_failure(monkeypatch, mode):
    monkeypatch.setenv('ILLUSTRATION_API_KEY', 'test-only-secret')
    monkeypatch.setenv('ILLUSTRATION_API_URL', 'https://workspace.cn-beijing.maas.aliyuncs.com/api/v1/services/aigc/multimodal-generation/generation')
    calls = []
    image = picture()
    def handle(request):
        calls.append(request)
        if request.method == 'POST':
            import json
            payload = json.loads(request.content)
            content = payload['input']['messages'][0]['content']
            assert base64.b64decode(content[0]['image'].split(',')[1]).startswith(b'\xff\xd8')
            assert payload['parameters']['n'] == 1
            if mode == 'denied':
                return httpx.Response(403, text='sensitive upstream error')
            if mode in ('bad_content', 'bad_item'):
                return httpx.Response(200, json={'output': {'choices': [{'message': {
                    'content': {'image': 'bad'} if mode == 'bad_content' else ['bad']}}]}})
            url = 'http://127.0.0.1/private' if mode == 'bad_url' else 'https://dashscope-result-hz.oss-cn-hangzhou.aliyuncs.com/result.png'
            return httpx.Response(200, json={'output': {'choices': [{'message': {'content': [] if mode == 'empty' else [{'image': url}]}}]}})
        assert request.headers.get('authorization') is None
        return httpx.Response(200, content=image, headers={'content-type': 'image/jpeg'})
    real_client = httpx.AsyncClient
    with patch('shared.illustration_provider.httpx.AsyncClient', side_effect=lambda **kw: real_client(transport=httpx.MockTransport(handle), **kw)):
        if mode == 'ok':
            assert asyncio.run(generate_illustration(image, 'B')).startswith(b'\xff\xd8')
            assert len(calls) == 2
        else:
            with pytest.raises(IllustrationError) as exc:
                asyncio.run(generate_illustration(image, 'B'))
            assert 'secret' not in str(exc.value) and 'sensitive' not in str(exc.value)
            assert len(calls) == 1


def test_health_does_not_claim_generation_success_or_expose_key(monkeypatch):
    monkeypatch.setenv('ILLUSTRATION_API_KEY', 'private-test-secret')
    monkeypatch.setenv('ILLUSTRATION_API_URL', 'https://workspace.cn-beijing.maas.aliyuncs.com/generation')
    status = illustration_status()
    assert status['configured'] is True and status['generation_verified'] is False
    assert 'secret' not in str(status) and 'workspace' not in str(status)
    monkeypatch.setenv('ILLUSTRATION_API_URL', 'http://localhost/generation')
    assert illustration_status()['configured'] is False
