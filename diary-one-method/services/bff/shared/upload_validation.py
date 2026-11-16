"""Validate evidence before consuming quota or persisting a job."""
import hashlib
import io
import json
import re
import warnings

from fastapi import HTTPException
from PIL import Image
from starlette.concurrency import run_in_threadpool

from shared.form_fields import read_form_bytes
from shared.visual_features import FEATURE_FIELD, validate_features
from shared.upload_capacity import MAX_ASSETS, MAX_FRAMES, MAX_WINDOWS, MAX_FEATURE_BYTES, MAX_EVIDENCE_BYTES, MAX_REQUEST_BYTES

CONTROL_FIELDS = {'manifest', 'app_client_profile', 'day_revision_id', FEATURE_FIELD}


def strict_json_loads(raw: bytes) -> object:
    def reject_constant(value: str) -> object:
        raise ValueError(f'Non-finite JSON number: {value}')

    return json.loads(raw, parse_constant=reject_constant)


def validate_evidence_image(raw, frame):
    """Decode on the shared worker pool, never on the API event loop."""
    if hashlib.sha256(raw).hexdigest() != frame['sha256']:
        raise ValueError('Frame SHA256 mismatch')
    with warnings.catch_warnings():
        warnings.simplefilter('error', Image.DecompressionBombWarning)
        with Image.open(io.BytesIO(raw)) as img:
            if img.format != 'JPEG' or img.width * img.height > 16_000_000:
                raise ValueError('Expected bounded JPEG evidence')
            if (img.width, img.height) != (frame.get('width'), frame.get('height')):
                raise ValueError('Frame dimensions mismatch')
            img.load()  # A valid JPEG header alone is not evidence.


async def bounded_bytes(value, limit: int) -> bytes:
    if hasattr(value, 'read'):
        data = await value.read(limit + 1)
    else:
        data = await read_form_bytes(value) or b''
    if len(data) > limit:
        raise HTTPException(413, 'Upload field too large')
    return data


async def validate_upload(form):
    try:
        if hasattr(form, 'multi_items'):
            keys = [key for key, _ in form.multi_items()]
            if len(keys) != len(set(keys)):
                raise ValueError('Duplicate multipart field')
        manifest_bytes = await bounded_bytes(form.get('manifest'), 4 * 1024 * 1024)
        manifest = await run_in_threadpool(strict_json_loads, manifest_bytes)
        if not isinstance(manifest, dict) or not isinstance(manifest.get('assets'), list):
            raise ValueError('manifest.assets must be an array')
        version = manifest.get('bundle_version')
        if not isinstance(version, str) or not 1 <= len(version) <= 32:
            raise ValueError('Invalid bundle_version')
        frames = {}
        paths = set()
        assets = set()
        windows = 0
        if not 1 <= len(manifest['assets']) <= MAX_ASSETS:
            raise ValueError('Asset capacity exceeded')
        for asset in manifest['assets']:
            if not isinstance(asset, dict) or not isinstance(asset.get('asset_id'), str):
                raise ValueError('Invalid asset')
            if asset['asset_id'] in assets:
                raise ValueError('Duplicate asset_id')
            assets.add(asset['asset_id'])
            count = asset.get('evidence_window_count', 1)
            if type(count) is not int or count < 1:
                raise ValueError('Invalid evidence window count')
            windows += count
            if windows > MAX_WINDOWS:
                raise ValueError('Evidence window capacity exceeded')
            if not isinstance(asset.get('frames'), list) or not asset['frames']:
                raise ValueError('Asset frames required')
            for frame in asset['frames']:
                if not isinstance(frame, dict):
                    raise ValueError('Invalid frame')
                key = frame.get('frame_id')
                path = frame.get('relative_path')
                if not isinstance(key, str) or not re.fullmatch(r'[A-Za-z0-9_-]{1,160}', key) or key in frames or key in CONTROL_FIELDS:
                    raise ValueError('Duplicate or unsafe frame ID')
                if not isinstance(path, str) or not re.fullmatch(r'frames/[A-Za-z0-9_-]{1,180}\.jpg', path) or path in paths:
                    raise ValueError('Duplicate or unsafe frame path')
                if not isinstance(frame.get('sha256'), str) or not re.fullmatch(r'[0-9a-f]{64}', frame['sha256']):
                    raise ValueError('Invalid frame SHA256')
                frames[key] = frame
                paths.add(path)
        if not 1 <= len(frames) <= MAX_FRAMES:
            raise ValueError('Frame capacity exceeded')
        if set(form) - CONTROL_FIELDS != set(frames):
            raise ValueError('Missing or unknown uploaded frames')
        blobs = {}
        evidence_bytes = 0
        for key, frame in frames.items():
            raw = await bounded_bytes(form[key], 8 * 1024 * 1024)
            evidence_bytes += len(raw)
            if evidence_bytes > MAX_EVIDENCE_BYTES:
                raise HTTPException(413, 'Evidence exceeds single-job byte capacity')
            await run_in_threadpool(validate_evidence_image, raw, frame)
            blobs[frame['relative_path']] = raw
        features = await bounded_bytes(form[FEATURE_FIELD], MAX_FEATURE_BYTES) if FEATURE_FIELD in form else None
        if features is not None:
            await run_in_threadpool(validate_features, features, manifest_bytes)
        profile = await bounded_bytes(form['app_client_profile'], 256 * 1024) if 'app_client_profile' in form else None
        canonical_profile = b''
        if profile is not None:
            profile_value = await run_in_threadpool(strict_json_loads, profile)
            if not isinstance(profile_value, dict):
                raise ValueError('Profile must be a JSON object')
            canonical_profile = json.dumps(
                profile_value,
                ensure_ascii=False,
                allow_nan=False,
                sort_keys=True,
                separators=(',', ':'),
            ).encode('utf-8')
        rev = (await bounded_bytes(form.get('day_revision_id'), 512)).decode('utf-8').strip()
        if rev and not re.fullmatch(r'[A-Za-z0-9_-]{1,128}', rev):
            raise ValueError('Invalid day_revision_id')
        fingerprint = hashlib.sha256()
        for value in (manifest_bytes, features or b'', canonical_profile):
            fingerprint.update(len(value).to_bytes(8, 'big'))
            fingerprint.update(value)
        return manifest_bytes, manifest, features, profile, blobs, rev, fingerprint.hexdigest()
    except HTTPException:
        raise
    except (ValueError, TypeError, KeyError, UnicodeError, OSError, RecursionError, Image.DecompressionBombError, Image.DecompressionBombWarning) as exc:
        reason = str(exc).strip() or exc.__class__.__name__
        raise HTTPException(
            422,
            {
                'code': 'EVIDENCE_INPUT_INVALID',
                'retryable': False,
                'action': 'reimport',
                'reason': reason[:180],
            },
        ) from exc
