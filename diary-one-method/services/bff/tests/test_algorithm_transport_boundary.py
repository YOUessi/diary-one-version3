"""Commercial boundary checks for worker-to-algorithm HTTP traffic."""
import asyncio
import json

import httpx
import pytest

from shared.algorithm_transport import (
    ALGORITHM_HEALTH_TIMEOUT,
    MAX_ALGORITHM_HEALTH_BYTES,
    bounded_json_request,
)
from shared.native_algorithm_contract import POLICY, PREVIEW_PATH, REVISION, SCHEMA
from shared.upload_capacity import public_limits


class ChunkStream(httpx.AsyncByteStream):
    def __init__(self, *chunks):
        self.chunks = chunks
        self.consumed = False

    async def __aiter__(self):
        self.consumed = True
        for chunk in self.chunks:
            yield chunk


def response(request, body=b"{}", *, status=200, content_type="application/json", headers=None):
    values = {"content-type": content_type, **(headers or {})}
    stream = body if isinstance(body, ChunkStream) else ChunkStream(body)
    return httpx.Response(status, headers=values, stream=stream, request=request)


def request_json(handler, *, max_bytes=MAX_ALGORITHM_HEALTH_BYTES, prefix="X02Health"):
    async def operation():
        async with httpx.AsyncClient(
            transport=httpx.MockTransport(handler), follow_redirects=False,
        ) as client:
            return await bounded_json_request(
                client, "GET", "https://algorithm.example/health",
                max_bytes=max_bytes, error_prefix=prefix,
                timeout=ALGORITHM_HEALTH_TIMEOUT,
            )
    return asyncio.run(operation())


def test_valid_json_object_stream_is_accepted():
    value = request_json(lambda request: response(request, b'{"ready":true}'))
    assert value == {"ready": True}


@pytest.mark.parametrize("body,error", [
    (b"not-json", "X02HealthInvalidJson"),
    (b"[]", "X02HealthInvalid: expected an object"),
])
def test_invalid_or_non_object_json_is_rejected(body, error):
    with pytest.raises(RuntimeError, match=error):
        request_json(lambda request: response(request, body))


def test_non_json_content_type_is_rejected_before_body_read():
    body = ChunkStream(b"<html>upstream proxy</html>")
    with pytest.raises(RuntimeError, match="X02HealthInvalidContentType"):
        request_json(lambda request: response(request, body, content_type="text/html"))
    assert body.consumed is False


def test_oversized_response_is_stopped_while_streaming():
    with pytest.raises(RuntimeError, match="X02HealthTooLarge"):
        request_json(
            lambda request: response(request, ChunkStream(b"{" + b" " * 8, b" " * 9 + b"}")),
            max_bytes=16,
        )


def test_declared_oversized_response_is_rejected_before_body_read():
    body = ChunkStream(b"{}")
    with pytest.raises(RuntimeError, match="X02HealthTooLarge"):
        request_json(lambda request: response(
            request, body, headers={"content-length": "65537"},
        ))
    assert body.consumed is False


def test_redirect_is_not_followed_or_read():
    calls = []
    body = ChunkStream(b"secret redirect body")
    def handler(request):
        calls.append(str(request.url))
        return response(request, body, status=307, headers={"location": "https://other.example/"})
    with pytest.raises(RuntimeError, match="X02HealthRedirectRejected: status=307"):
        request_json(handler)
    assert calls == ["https://algorithm.example/health"]
    assert body.consumed is False


def test_upstream_error_body_is_neither_read_nor_exposed():
    body = ChunkStream(b"provider-secret-and-stacktrace")
    with pytest.raises(RuntimeError) as failure:
        request_json(lambda request: response(request, body, status=503))
    assert str(failure.value) == "X02HealthUpstreamError: status=503"
    assert body.consumed is False


def algorithm_health():
    return {
        "modelReady": True,
        "editorPolicy": POLICY,
        "editorRevision": REVISION,
        "previewPath": PREVIEW_PATH,
        "schemaVersion": SCHEMA,
        "uploadCapacity": public_limits(),
    }


def run_worker(monkeypatch, tmp_path, handler, *, result_limit=None):
    from worker import x02_proxy
    calls = []
    transport = httpx.MockTransport(lambda request: (calls.append(request.method), handler(request))[1])
    monkeypatch.setattr(
        x02_proxy, "algorithm_client",
        lambda: httpx.AsyncClient(transport=transport, follow_redirects=False),
    )
    if result_limit is not None:
        monkeypatch.setattr(x02_proxy, "MAX_ALGORITHM_RESULT_BYTES", result_limit)
    frames = tmp_path / "frames"
    frames.mkdir()
    (frames / "frame.jpg").write_bytes(b"evidence")
    manifest = tmp_path / "bundle.json"
    manifest.write_text(json.dumps({"assets": [{"frames": [{
        "frame_id": "frame", "relative_path": "frames/frame.jpg",
    }]}]}), encoding="utf-8")
    return calls, x02_proxy.run_x02_preview(tmp_path, manifest)


def test_invalid_health_prevents_paid_preview_post(monkeypatch, tmp_path):
    def handler(request):
        return response(request, b"proxy html", content_type="text/html")
    calls, operation = run_worker(monkeypatch, tmp_path, handler)
    with pytest.raises(RuntimeError, match="X02HealthInvalidContentType"):
        asyncio.run(operation)
    assert calls == ["GET"]


def test_oversized_preview_result_is_rejected(monkeypatch, tmp_path):
    def handler(request):
        if request.method == "GET":
            return response(request, json.dumps(algorithm_health()).encode())
        return response(request, ChunkStream(b'{"value":"', b"x" * 40, b'"}'))
    calls, operation = run_worker(monkeypatch, tmp_path, handler, result_limit=32)
    with pytest.raises(RuntimeError, match="X02ResultTooLarge"):
        asyncio.run(operation)
    assert calls == ["GET", "POST"]


def test_valid_preview_result_still_passes(monkeypatch, tmp_path):
    def handler(request):
        body = algorithm_health() if request.method == "GET" else {"ok": True}
        return response(request, json.dumps(body).encode())
    calls, operation = run_worker(monkeypatch, tmp_path, handler)
    assert asyncio.run(operation) == {"ok": True}
    assert calls == ["GET", "POST"]
