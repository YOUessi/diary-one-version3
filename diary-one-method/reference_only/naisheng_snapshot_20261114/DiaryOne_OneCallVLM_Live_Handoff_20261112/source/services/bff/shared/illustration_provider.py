"""Real image editing. Never silently substitute a photographic filter."""
from __future__ import annotations

import asyncio
import base64
from io import BytesIO
import os
from urllib.parse import urlparse

import httpx
from PIL import Image, ImageOps, UnidentifiedImageError
from shared.outbound_response import (
    OutboundResponseError,
    bounded_bytes,
    bounded_json_object,
)

_slots = asyncio.Semaphore(2)
MAX_IMAGE_BYTES = 10 * 1024 * 1024
MAX_PROVIDER_JSON_BYTES = 512 * 1024
PROVIDER_TIMEOUT = httpx.Timeout(connect=10.0, read=180.0, write=60.0, pool=10.0)
ALLOWED_OUTPUT_TYPES = {"image/jpeg", "image/png", "image/webp"}
STYLE_PROMPTS = {
    "A": "Turn this photograph into a delicate hand-drawn pencil and watercolor illustration on warm paper, with light natural colors.",
    "B": "Turn this photograph into a soft painterly gouache illustration with warm muted colors and gentle brushwork.",
    "C": "Turn this photograph into a clean editorial illustration with simple shapes, subtle texture and restrained colors.",
}


class IllustrationError(RuntimeError):
    def __init__(self, code: str, status: int = 502):
        super().__init__(code)
        self.status = status


def illustration_status() -> dict:
    """Configuration only, never a claim that a paid generation succeeded."""
    endpoint = urlparse(os.getenv('ILLUSTRATION_API_URL', '').strip())
    key_present = bool(os.getenv('ILLUSTRATION_API_KEY', '').strip())
    endpoint_valid = _trusted_aliyun_https(endpoint)
    return {'configured': bool(key_present and endpoint_valid), 'generation_verified': False,
            'model': os.getenv('ILLUSTRATION_MODEL', '').strip() or 'qwen-image-2.0-pro',
            'styles': ['A', 'B', 'C'], 'uses_original_photo': True}


def _jpeg(data: bytes) -> bytes:
    try:
        with Image.open(BytesIO(data)) as image:
            if image.width * image.height > 24_000_000:
                raise IllustrationError("illustration_image_too_large", 413)
            image = ImageOps.exif_transpose(image).convert("RGB")
            image.thumbnail((1536, 1536))
            out = BytesIO()
            image.save(out, "JPEG", quality=92)
            return out.getvalue()
    except (UnidentifiedImageError, OSError, Image.DecompressionBombError) as exc:
        raise IllustrationError("illustration_invalid_image", 400) from exc


async def generate_illustration(image: bytes, style: str, *, title: str = "") -> bytes:
    # A separate key prevents accidental reuse of a text-only restricted key.
    key = os.getenv("ILLUSTRATION_API_KEY", "").strip()
    endpoint = os.getenv("ILLUSTRATION_API_URL", "").strip()
    parsed = urlparse(endpoint)
    if not key or not endpoint:
        raise IllustrationError("illustration_provider_not_configured", 503)
    if not _trusted_aliyun_https(parsed):
        raise IllustrationError("illustration_provider_invalid_endpoint", 503)
    if style not in STYLE_PROMPTS:
        raise IllustrationError("illustration_invalid_style", 400)
    if not image or len(image) > MAX_IMAGE_BYTES:
        raise IllustrationError("illustration_image_too_large", 413)
    prompt = STYLE_PROMPTS[style] + (
        " Preserve the recorded scene, people, objects and composition. Do not invent events or add people."
        " No captions, lettering, frames or logos. This is a stylized copy, not new evidence."
    )
    try:
        await asyncio.wait_for(_slots.acquire(), timeout=5)
    except TimeoutError as exc:
        raise IllustrationError("illustration_busy", 429) from exc
    try:
        source = await _drained_to_thread(_jpeg, image)
        payload = {"model": os.getenv("ILLUSTRATION_MODEL", "").strip() or "qwen-image-2.0-pro",
            "input": {"messages": [{"role": "user", "content": [
                {"image": "data:image/jpeg;base64," + base64.b64encode(source).decode("ascii")},
                {"text": prompt}]}]},
            "parameters": {"n": 1, "watermark": False, "prompt_extend": False}}
        async with httpx.AsyncClient(timeout=PROVIDER_TIMEOUT, follow_redirects=False) as client:
            async with client.stream(
                "POST", endpoint, headers={"Authorization": f"Bearer {key}"}, json=payload,
            ) as response:
                if response.status_code in (401, 403):
                    raise IllustrationError("illustration_model_access_denied", 503)
                if response.status_code == 429:
                    raise IllustrationError("illustration_provider_busy", 429)
                if response.status_code != 200:
                    raise IllustrationError("illustration_generation_failed")
                try:
                    body = await bounded_json_object(response, MAX_PROVIDER_JSON_BYTES)
                except OutboundResponseError as exc:
                    raise IllustrationError("illustration_invalid_provider_response") from exc
            try:
                content = body["output"]["choices"][0]["message"]["content"]
                if not isinstance(content, list):
                    raise ValueError('invalid_image_content')
                image_url = next(item['image'] for item in content
                    if isinstance(item, dict) and isinstance(item.get('image'), str) and item['image'])
                result_url = urlparse(image_url)
                if not _trusted_aliyun_https(result_url):
                    raise ValueError("untrusted_result_url")
            except (KeyError, IndexError, StopIteration, TypeError, ValueError) as exc:
                raise IllustrationError("illustration_invalid_provider_response") from exc
            # Signed output URL is used only server-side; no key is sent to OSS.
            async with client.stream("GET", image_url) as output:
                if output.status_code != 200:
                    raise IllustrationError("illustration_download_failed")
                output_type = output.headers.get("content-type", "").partition(";")[0].strip().lower()
                if output_type not in ALLOWED_OUTPUT_TYPES:
                    raise IllustrationError("illustration_invalid_output_type")
                try:
                    data = await bounded_bytes(output, MAX_IMAGE_BYTES)
                except OutboundResponseError as exc:
                    raise IllustrationError("illustration_output_too_large") from exc
            try:
                return await _drained_to_thread(_jpeg, data)
            except IllustrationError as exc:
                raise IllustrationError("illustration_invalid_provider_output") from exc
    except httpx.HTTPError as exc:
        raise IllustrationError("illustration_provider_unavailable", 503) from exc
    finally:
        _slots.release()


def _trusted_aliyun_https(value) -> bool:
    try:
        port = value.port
    except ValueError:
        return False
    return (value.scheme == "https" and bool(value.hostname)
            and value.hostname.endswith(".aliyuncs.com")
            and not value.username and not value.password
            and port in (None, 443) and not value.fragment)


async def _drained_to_thread(function, *args):
    """Keep the provider slot until uncancellable Pillow work has stopped."""
    task = asyncio.create_task(asyncio.to_thread(function, *args))
    try:
        return await asyncio.shield(task)
    except asyncio.CancelledError:
        try:
            await task
        except Exception:
            pass
        raise
