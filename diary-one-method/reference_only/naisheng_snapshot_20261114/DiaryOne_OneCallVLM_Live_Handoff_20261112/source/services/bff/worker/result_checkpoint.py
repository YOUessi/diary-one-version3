"""Recover an admitted attempt after a lost database completion commit."""
import hashlib
import json
from pathlib import Path
from shared.upload_capacity import MAX_CHECKPOINT_BYTES

CHECKPOINT_FILE = 'worker_result_checkpoint.json'
CHECKPOINT_VERSION = 'DIARY_ONE_WORKER_RESULT_CHECKPOINT_V1'


def encode_checkpoint(result: dict, manifest_bytes: bytes) -> bytes:
    raw = json.dumps(dict(version=CHECKPOINT_VERSION,
        manifest_sha256=hashlib.sha256(manifest_bytes).hexdigest(), result=result),
        ensure_ascii=False, allow_nan=False, separators=(',', ':')).encode('utf-8')
    if len(raw) > MAX_CHECKPOINT_BYTES:
        raise ValueError('WorkerResultCheckpointTooLarge')
    return raw


def load_checkpoint(bundle_dir: Path, manifest_bytes: bytes) -> dict | None:
    path = bundle_dir / CHECKPOINT_FILE
    if not path.exists():
        return None
    if path.is_symlink() or not path.is_file() or path.stat().st_size > MAX_CHECKPOINT_BYTES:
        raise ValueError('WorkerResultCheckpointInvalid')
    try:
        value = json.loads(path.read_bytes())
        if (not isinstance(value, dict) or value.get('version') != CHECKPOINT_VERSION or
                value.get('manifest_sha256') != hashlib.sha256(manifest_bytes).hexdigest() or
                not isinstance(value.get('result'), dict)):
            raise ValueError('invalid checkpoint identity')
        return value['result']
    except (ValueError, TypeError, RecursionError) as exc:
        # A present but unreadable record must not silently trigger another
        # paid model attempt. Result admission is repeated by the processor.
        raise ValueError('WorkerResultCheckpointInvalid') from exc
