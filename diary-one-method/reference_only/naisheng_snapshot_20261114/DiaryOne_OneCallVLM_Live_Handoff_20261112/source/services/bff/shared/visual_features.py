"""Bounded optional feature transport. Identity decisions belong to the algorithm."""
import hashlib
import json
import math
import re
from pathlib import Path
from shared.upload_capacity import MAX_FEATURE_BYTES, MAX_FRAMES

FEATURE_FIELD = 'mobileclip_features'
FEATURE_FILE = 'mobileclip_features.json'
FEATURE_SPACE = {
    'model_sha256': '7ea0ab32ddbbd1c51b6158f12ccb669968de37125dd7455f04b6e1988cb9a141',
    'preprocessing': 'MOBILECLIP_PIL_RGB_SHORT269_CENTER256_V1', 'dimension': 512,
}


def finite_number(value):
    if type(value) not in (int, float):
        return False
    try:
        return math.isfinite(value)
    except OverflowError:
        return False


def validate_features(raw: bytes, manifest_bytes: bytes) -> bytes:
    if len(raw) > MAX_FEATURE_BYTES:
        raise ValueError('MobileCLIP features exceed byte capacity')
    value = json.loads(raw.decode('utf-8'))
    if not isinstance(value, dict) or value.get('schema_version') != 'DIARY_ONE_MOBILECLIP_FEATURES_V1':
        raise ValueError('Unsupported MobileCLIP feature schema')
    if value.get('space') != FEATURE_SPACE:
        raise ValueError('Incompatible MobileCLIP model or preprocessing')
    if value.get('manifest_sha256') != hashlib.sha256(manifest_bytes).hexdigest():
        raise ValueError('MobileCLIP features do not bind uploaded manifest bytes')
    manifest = json.loads(manifest_bytes)
    allowed = {(a['asset_id'], f['frame_id']): f['sha256'] for a in manifest.get('assets', []) for f in a.get('frames', [])}
    rows = value.get('frames')
    if not isinstance(rows, list) or len(rows) > MAX_FRAMES:
        raise ValueError('Too many MobileCLIP feature rows')
    seen = set()
    for row in rows:
        if not isinstance(row, dict):
            raise ValueError('Invalid MobileCLIP feature row')
        key = (row.get('asset_id'), row.get('frame_id'))
        if key in seen or key not in allowed or row.get('evidence_sha256') != allowed[key]:
            raise ValueError('Duplicate or unbound feature frame')
        seen.add(key)
        if row.get('embedding_source') not in ('NORMALIZED_PHOTO', 'DECODED_PROBE'):
            raise ValueError('Unknown MobileCLIP feature provenance')
        input_hash = row.get('input_sha256')
        if not isinstance(input_hash, str) or not re.fullmatch(r'[0-9a-f]{64}', input_hash):
            raise ValueError('Missing MobileCLIP input hash')
        if row['embedding_source'] == 'NORMALIZED_PHOTO' and input_hash != row['evidence_sha256']:
            raise ValueError('Photo feature is bound to different pixels')
        v = row.get('vector')
        if not isinstance(v, list) or len(v) != 512 or not all(finite_number(x) for x in v):
            raise ValueError('Invalid MobileCLIP vector')
        if abs(sum(x * x for x in v) - 1) > 0.02:
            raise ValueError('MobileCLIP vector must be unit normalized')
    return raw


def contained_file(root: Path, relative: str) -> Path:
    # Works for Windows and Linux path spelling; reject before any file access.
    if not relative or '\\' in relative or ':' in relative or any(p in ('', '.', '..') for p in relative.split('/')):
        raise ValueError('Unsafe evidence path')
    path = root / relative
    if path.is_symlink() or not path.resolve().is_relative_to(root.resolve()):
        raise ValueError('Evidence path escapes bundle')
    return path
