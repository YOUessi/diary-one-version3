import io
import json
import re
from pathlib import Path

from minio import Minio
from urllib3 import PoolManager, Timeout
from urllib3.util.retry import Retry

from shared.config import settings
from shared.visual_features import contained_file
from shared.upload_capacity import MAX_REQUEST_BYTES, MAX_FRAMES, MAX_FEATURE_BYTES, MAX_CHECKPOINT_BYTES

MAX_DOWNLOAD_BYTES = MAX_REQUEST_BYTES + MAX_CHECKPOINT_BYTES
MAX_DOWNLOAD_OBJECTS = MAX_FRAMES + 4
STORAGE_CONNECT_TIMEOUT_SECONDS = 3
STORAGE_READ_TIMEOUT_SECONDS = 30


def evidence_object_limit(relative: str) -> int:
    limits = {'bundle.json': 4 * 1024 * 1024,
              'mobileclip_features.json': MAX_FEATURE_BYTES,
              'app_client_profile.json': 256 * 1024,
              'worker_result_checkpoint.json': MAX_CHECKPOINT_BYTES}
    if relative in limits:
        return limits[relative]
    if re.fullmatch(r'frames/[A-Za-z0-9_-]{1,180}\.jpg', relative):
        return 8 * 1024 * 1024
    raise ValueError('Unexpected evidence storage object')


def minio_client() -> Minio:
    return Minio(
        settings.minio_endpoint,
        access_key=settings.minio_access_key,
        secret_key=settings.minio_secret_key,
        secure=settings.minio_secure,
        # Bound each socket wait. Whole bundles contain many operations, so
        # this is not a deadline for an entire upload or recovery pass.
        # An ambiguous write must surface to submission/checkpoint recovery;
        # do not silently repeat it in the HTTP transport.
        http_client=PoolManager(
            timeout=Timeout(connect=STORAGE_CONNECT_TIMEOUT_SECONDS,
                            read=STORAGE_READ_TIMEOUT_SECONDS),
            retries=Retry(total=0, connect=0, read=0, redirect=0, status=0),
            maxsize=10,
            cert_reqs='CERT_REQUIRED',
        ),
    )


def ensure_bucket(client: Minio) -> None:
    if not client.bucket_exists(settings.minio_bucket):
        client.make_bucket(settings.minio_bucket)


def upload_bytes(client: Minio, object_name: str, data: bytes, content_type: str) -> None:
    ensure_bucket(client)
    client.put_object(
        settings.minio_bucket,
        object_name,
        io.BytesIO(data),
        length=len(data),
        content_type=content_type,
    )


def upload_json(client: Minio, object_name: str, payload: dict) -> None:
    raw = json.dumps(payload).encode("utf-8")
    upload_bytes(client, object_name, raw, "application/json")


def download_bytes(client: Minio, object_name: str, *, max_bytes: int = MAX_REQUEST_BYTES) -> bytes:
    resp = client.get_object(settings.minio_bucket, object_name)
    try:
        chunks, total = [], 0
        while True:
            chunk = resp.read(min(1024 * 1024, max_bytes + 1 - total))
            if not chunk:
                return b''.join(chunks)
            total += len(chunk)
            if total > max_bytes:
                raise ValueError('Evidence storage object exceeds capacity')
            chunks.append(chunk)
    finally:
        try:
            resp.close()
        finally:
            resp.release_conn()


def download_to_dir(client: Minio, prefix: str, dest: Path) -> None:
    if not prefix or not prefix.endswith('/'):
        raise ValueError('Invalid evidence storage prefix')
    dest.mkdir(parents=True, exist_ok=True)
    total, count = 0, 0
    for obj in client.list_objects(settings.minio_bucket, prefix=prefix, recursive=True):
        name = obj.object_name
        if not name or name.endswith("/"):
            continue
        if not name.startswith(prefix):
            raise ValueError('Evidence storage prefix mismatch')
        rel = name[len(prefix) :]
        count += 1
        if count > MAX_DOWNLOAD_OBJECTS:
            raise ValueError('Too many evidence storage objects')
        limit = min(evidence_object_limit(rel), MAX_DOWNLOAD_BYTES - total)
        size = getattr(obj, 'size', None)
        if size is not None and (type(size) is not int or size < 0 or size > limit):
            raise ValueError('Evidence storage object exceeds capacity')
        target = contained_file(dest, rel)
        target.parent.mkdir(parents=True, exist_ok=True)
        data = download_bytes(client, name, max_bytes=limit)
        if size is not None and size != len(data):
            raise ValueError('Evidence storage object size changed')
        total += len(data)
        target.write_bytes(data)


def delete_prefix(client: Minio, prefix: str) -> None:
    from minio.deleteobjects import DeleteObject
    objects = client.list_objects(settings.minio_bucket, prefix=prefix, recursive=True, include_version=True)
    errors = client.remove_objects(settings.minio_bucket,
        (DeleteObject(obj.object_name, version_id=obj.version_id) for obj in objects))
    if next(iter(errors), None) is not None:
        raise RuntimeError("Evidence cleanup failed")
