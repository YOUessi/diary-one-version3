"""Dev Lite job persistence and day_revision idempotency."""
from __future__ import annotations

import json
from pathlib import Path
from typing import Any
from shared.atomic_file import atomic_write_text

INDEX_NAME = "revision_job_index.json"
META_NAME = "job_meta.json"
VALID_STATUSES = frozenset(("pending", "processing", "running", "succeeded", "failed"))


def valid_job_meta(value: object, expected_job_id: str) -> bool:
    """Fail closed on partial, legacy, or type-confused job metadata."""
    if not isinstance(value, dict):
        return False
    required = ("job_id", "day_revision_id", "status", "message", "owner_email", "result")
    if any(key not in value for key in required):
        return False
    if value.get("job_id") != expected_job_id:
        return False
    if not isinstance(value.get("day_revision_id"), str):
        return False
    status = value.get("status")
    if not isinstance(status, str) or status not in VALID_STATUSES:
        return False
    if not isinstance(value.get("message"), str):
        return False
    if value.get("owner_email") is not None and not isinstance(value.get("owner_email"), str):
        return False
    if value.get("result") is not None and not isinstance(value.get("result"), dict):
        return False
    submitted = value.get("submitted_at_ns")
    return submitted is None or (type(submitted) is int and submitted >= 0)


def index_path(data_dir: Path) -> Path:
    return data_dir / INDEX_NAME


def load_revision_index(data_dir: Path) -> dict[str, str]:
    path = index_path(data_dir)
    if not path.exists():
        return {}
    try:
        raw = json.loads(path.read_text(encoding="utf-8"))
        if isinstance(raw, dict):
            return {str(k): str(v) for k, v in raw.items()}
    except json.JSONDecodeError:
        return {}
    return {}


def save_revision_index(data_dir: Path, index: dict[str, str]) -> None:
    data_dir.mkdir(parents=True, exist_ok=True)
    target = index_path(data_dir)
    atomic_write_text(target,
        json.dumps(index, ensure_ascii=False, indent=2),
    )


def write_job_meta(job_dir: Path, meta: dict[str, Any]) -> None:
    job_dir.mkdir(parents=True, exist_ok=True)
    target = job_dir / META_NAME
    atomic_write_text(target,
        json.dumps(meta, ensure_ascii=False, indent=2),
    )


def read_job_meta(job_dir: Path) -> dict[str, Any] | None:
    path = job_dir / META_NAME
    if not path.exists():
        return None
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
        return value if valid_job_meta(value, job_dir.name) else None
    except (json.JSONDecodeError, OSError, UnicodeError):
        return None


def reload_jobs_from_disk(
    jobs_dir: Path,
    data_dir: Path,
) -> tuple[dict[str, dict[str, Any]], dict[str, str]]:
    """Rebuild in-memory jobs + revision index after BFF restart."""
    jobs: dict[str, dict[str, Any]] = {}
    # The index is a cache. Rebuild it only from verified job metadata so a
    # stale/corrupt index cannot resurrect deleted or foreign jobs.
    index: dict[str, str] = {}
    revision_order: dict[str, tuple[int, str]] = {}

    if not jobs_dir.exists():
        return jobs, index

    for child in jobs_dir.iterdir():
        if not child.is_dir():
            continue
        job_id = child.name
        meta = read_job_meta(child)
        if meta is None:
            continue
        jobs[job_id] = meta
        rev = str(meta.get("day_revision_id") or "").strip()
        if rev:
            order = (int(meta.get("submitted_at_ns") or 0), job_id)
            if order > revision_order.get(rev, (-1, "")):
                revision_order[rev] = order
                index[rev] = job_id

    return jobs, index


def idempotent_reuse_status(status: str) -> bool:
    """Same day_revision_id: reuse job while in-flight or already succeeded."""
    return status in ("pending", "processing", "running", "succeeded")
