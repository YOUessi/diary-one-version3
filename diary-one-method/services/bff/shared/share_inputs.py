"""Validate share uploads before decoding or invoking a paid provider."""
import io
import warnings

from fastapi import HTTPException
from PIL import Image, UnidentifiedImageError


def unique_fields(form):
    keys = [key for key, _ in form.multi_items()]
    if len(keys) != len(set(keys)):
        raise HTTPException(400, 'duplicate_share_field')


async def bounded_field(part, limit=4096):
    if part is None:
        return b''
    data = await part.read(limit + 1) if hasattr(part, 'read') else str(part).encode('utf-8')
    if len(data) > limit:
        raise HTTPException(413, 'share_field_too_large')
    return data


def validate_image(data):
    try:
        with warnings.catch_warnings():
            warnings.simplefilter('error', Image.DecompressionBombWarning)
            with Image.open(io.BytesIO(data)) as image:
                if image.width * image.height > 24_000_000:
                    raise HTTPException(413, 'share_image_dimensions_too_large')
                image.load()
    except (UnidentifiedImageError, OSError, ValueError, Image.DecompressionBombError, Image.DecompressionBombWarning) as exc:
        raise HTTPException(400, 'invalid_share_image') from exc


async def image_upload(form, key, limit):
    part = form.get(key)
    if part is None or not hasattr(part, 'read'):
        raise HTTPException(400, f'{key} missing')
    data = await bounded_field(part, limit)
    if not data:
        raise HTTPException(400, f'{key} empty')
    return data
