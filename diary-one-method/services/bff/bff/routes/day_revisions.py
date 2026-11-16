import asyncio
import uuid
import logging

from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy import func, select, text
from sqlalchemy.ext.asyncio import AsyncSession

from bff.auth import require_bearer
from bff.account_guard import lock_account
from shared.config import settings
from shared.db import get_async_session, AsyncSessionLocal
from shared.models import CloudJob, JobStatus
from shared.database_quota import consume_database_quota
from shared.database_admission import DatabaseAdmissionLease, DatabaseAdmissionStore
from shared.queue import enqueue_job
from shared.quota import (
    CallerIdentity,
    assert_inflight,
    assert_quota,
    quota_store,
)
from shared.storage import minio_client, upload_bytes, delete_prefix
from shared.upload_validation import validate_upload
from shared.visual_features import FEATURE_FILE
from shared.upload_capacity import MAX_FRAMES, MAX_FEATURE_BYTES

router = APIRouter(prefix="/v1", dependencies=[Depends(require_bearer)])
logger = logging.getLogger(__name__)
_submission_slots = asyncio.Semaphore(2)
_submission_admission = DatabaseAdmissionStore()
SUBMISSION_QUEUE_TIMEOUT_SECONDS = 5.0
SUBMISSION_GLOBAL_LIMIT = 2


async def finish_storage_call(operation, *args, **kwargs):
    """Drain a blocking write before propagating cancellation to its cleanup.

    Cancelling to_thread's await does not stop its thread. Deleting a prefix
    before that thread finishes can leave late evidence writes behind.
    """
    return await finish_pending_operation(asyncio.to_thread(operation, *args, **kwargs))


async def finish_pending_operation(awaitable):
    """Finish the active I/O operation before releasing its owning request."""
    work = asyncio.ensure_future(awaitable)
    interrupted = None
    while True:
        try:
            value = await asyncio.shield(work)
        except asyncio.CancelledError as exc:
            if work.cancelled():
                raise
            interrupted = exc
            if not work.done():
                continue
            # Retrieve a completed exception as well; cancellation remains the
            # request's outcome and the caller compensates the uncommitted data.
            try:
                work.result()
            except Exception:
                pass
        except Exception:
            if interrupted is not None:
                raise interrupted
            raise
        else:
            if interrupted is None:
                return value
        raise interrupted


async def compensate_uncommitted_upload(store, caller, used, quota_day, client, prefix):
    """Attempt quota and storage compensation independently, never after unknown commit."""
    interrupted = None
    if store is not None and used > 0:
        try:
            await finish_storage_call(store.refund, caller.key, day=quota_day)
        except asyncio.CancelledError as exc:
            interrupted = exc
        except Exception:
            logger.exception('Uncommitted upload requires quota reconciliation: %s', prefix)
    if client is not None:
        try:
            await finish_storage_call(delete_prefix, client, prefix)
        except asyncio.CancelledError as exc:
            interrupted = exc
        except Exception:
            logger.exception('Uncommitted upload requires storage cleanup: %s', prefix)
    if interrupted is not None:
        raise interrupted


def notify_worker(job_id: str) -> None:
    # Postgres pending rows are the durable delivery record; Redis is a wake-up hint.
    try:
        enqueue_job(job_id)
    except Exception:
        logger.exception("Worker notification failed for job %s; database recovery will retry", job_id)


async def submission_committed(job_id, revision: str) -> bool:
    """Resolve a lost commit acknowledgement without racing the original transaction."""
    async with AsyncSessionLocal() as probe:
        unlocked = await probe.scalar(
            text("SELECT pg_try_advisory_xact_lock(hashtextextended(:revision, 0))"),
            {"revision": "revision:" + revision},
        )
        if not unlocked:
            raise RuntimeError("Submission transaction still unresolved")
        return await probe.get(CloudJob, job_id) is not None


def idempotent_owner_decision(
    *,
    owner_email: str | None,
    caller_email: str | None,
) -> str:
    """Return reuse | conflict | legacy_ok for day_revision idempotency."""
    owner = (owner_email or "").strip().lower()
    caller = (caller_email or "").strip().lower()
    if owner and caller and owner != caller:
        return "conflict"
    if owner and caller and owner == caller:
        return "reuse"
    if not owner and not caller:
        return "legacy_ok"
    return "conflict"


@router.post("/day-revisions")
async def create_day_revision(
    request: Request,
    session: AsyncSession = Depends(get_async_session),
    caller: CallerIdentity = Depends(require_bearer),
):
    try:
        await asyncio.wait_for(
            _submission_slots.acquire(), timeout=SUBMISSION_QUEUE_TIMEOUT_SECONDS,
        )
    except TimeoutError as exc:
        raise HTTPException(
            429, "day_revision_submission_busy", headers={"Retry-After": "5"},
        ) from exc
    lease: DatabaseAdmissionLease | None = None
    try:
        lease = await _acquire_global_submission_slot()
        return await _create_day_revision(request, session, caller)
    finally:
        if lease is not None:
            try:
                await lease.release()
            except Exception:
                # The lease has a bounded TTL and will be reclaimed. A cleanup
                # outage must not replace a successfully committed job response.
                logger.exception("Global submission lease release failed")
        _submission_slots.release()


async def _acquire_global_submission_slot() -> DatabaseAdmissionLease | None:
    if settings.app_environment.strip().lower() != "production":
        return None
    try:
        lease = await _submission_admission.acquire(
            "day_revision_submission", limit=SUBMISSION_GLOBAL_LIMIT,
        )
    except Exception as exc:
        raise HTTPException(503, "day_revision_submission_admission_unavailable") from exc
    if lease is None:
        raise HTTPException(
            429, "day_revision_submission_busy", headers={"Retry-After": "5"},
        )
    return lease


async def _create_day_revision(
    request: Request,
    session: AsyncSession,
    caller: CallerIdentity,
):
    """
    Multipart compatible with App Library Bundle upload (manifest + frame_id files).
    Same shape as X02 research preview.
    """
    form = await request.form(max_files=MAX_FRAMES + 4, max_fields=16, max_part_size=MAX_FEATURE_BYTES)
    try:
        manifest_bytes, manifest_json, feature_bytes, profile_bytes, frames, rev_id, fingerprint = await validate_upload(form)
    finally:
        if hasattr(form, "close"):
            await form.close()
    if caller.email:
        await lock_account(session, caller.email, request)
    rev_id = rev_id or f"dayrev_{uuid.uuid4()}"
    # All callers using the same revision serialize, including first submissions.
    await session.execute(text("SELECT pg_advisory_xact_lock(hashtextextended(:revision, 0))"), {"revision": "revision:" + rev_id})

    existing = await session.scalar(
        select(CloudJob)
        .where(CloudJob.day_revision_id == rev_id)
        .order_by(CloudJob.created_at.desc())
        .limit(1)
    )
    if existing:
        decision = idempotent_owner_decision(owner_email=existing.owner_email, caller_email=caller.email)
        if decision == "conflict":
            raise HTTPException(409, "day_revision_id already used by another account")
        # Failure is terminal for this input identity too. A replay after a lost
        # response must not silently create another paid model run. Explicit
        # regeneration requires a new revision ID, as the native queue already does.
        if existing.input_fingerprint != fingerprint:
            raise HTTPException(409, "day_revision_id input changed or legacy input unverified; use a new day_revision_id")
        if existing.status == JobStatus.pending:
            await asyncio.to_thread(notify_worker, str(existing.id))
        return {"job_id": str(existing.id), "day_revision_id": rev_id,
                "status": existing.status.value, "idempotent": True}

    if caller.email:
        inflight = await session.scalar(
            select(func.count())
            .select_from(CloudJob)
            .where(
                CloudJob.owner_email == caller.email,
                CloudJob.status.in_([JobStatus.pending, JobStatus.processing]),
            )
        )
        assert_inflight(int(inflight or 0), limit=settings.day_revision_max_inflight)

    database_quota = isinstance(session, AsyncSession)
    store = None if database_quota else quota_store()
    if database_quota:
        from datetime import datetime, timezone
        quota_day = datetime.now(timezone.utc).date()
        used = await consume_database_quota(
            session, caller.key, limit=settings.day_revision_daily_limit, quota_day=quota_day,
        )
    else:  # Unit-test doubles only; Dev Lite has its own explicit file quota path.
        quota_day = store._day()
        used = assert_quota(caller, store, limit=settings.day_revision_daily_limit, day=quota_day)
    job_id = uuid.uuid4()
    prefix = f"jobs/{job_id}/"
    client = None
    try:
        client = minio_client()
        await finish_storage_call(upload_bytes, client, f"{prefix}bundle.json", manifest_bytes, "application/json")
        if feature_bytes is not None:
            await finish_storage_call(upload_bytes, client, f"{prefix}{FEATURE_FILE}", feature_bytes, "application/json")
        if profile_bytes is not None:
            await finish_storage_call(upload_bytes, client, f"{prefix}app_client_profile.json", profile_bytes, "application/json")
        for relative_path, raw in frames.items():
            await finish_storage_call(upload_bytes, client, prefix + relative_path, raw, "image/jpeg")
    except asyncio.CancelledError:
        # No database commit has started in this phase. The active write has
        # drained, so compensation cannot race a late write from this request.
        if database_quota:
            await finish_pending_operation(session.rollback())
        await compensate_uncommitted_upload(store, caller, used, quota_day, client, prefix)
        raise
    except Exception as exc:
        if database_quota:
            await session.rollback()
        await compensate_uncommitted_upload(store, caller, used, quota_day, client, prefix)
        raise HTTPException(503, "Evidence storage unavailable; retry upload") from exc

    bundle_version = manifest_json.get("bundle_version")

    job = CloudJob(
        id=job_id,
        day_revision_id=rev_id,
        owner_email=caller.email,
        input_fingerprint=fingerprint,
        bundle_version=bundle_version,
        object_prefix=prefix,
        status=JobStatus.pending,
        message="Queued for cloud processing",
    )
    session.add(job)
    try:
        await finish_pending_operation(session.commit())
    except asyncio.CancelledError as interrupted:
        # A cancelled client reply does not prove that COMMIT failed. Keep the
        # session alive until commit drains, then resolve ownership under the
        # same revision lock before considering any destructive compensation.
        try:
            await finish_pending_operation(session.rollback())
            committed = await finish_pending_operation(submission_committed(job_id, rev_id))
        except (Exception, asyncio.CancelledError):
            logger.exception('Cancelled submission outcome unresolved for job %s; evidence retained', job_id)
            raise interrupted
        if committed:
            await finish_storage_call(notify_worker, str(job_id))
        else:
            await compensate_uncommitted_upload(store, caller, used, quota_day, client, prefix)
        raise interrupted
    except Exception as exc:
        try:
            await session.rollback()
            committed = await submission_committed(job_id, rev_id)
        except Exception:
            # Preserve evidence if the database may have committed. Deleting here
            # can corrupt a real job after a lost network acknowledgement.
            logger.exception("Submission outcome unresolved for job %s", job_id)
            raise HTTPException(503, "Submission outcome unknown; retry the same day_revision_id") from exc
        if not committed:
            await compensate_uncommitted_upload(store, caller, used, quota_day, client, prefix)
            raise HTTPException(503, "Submission not saved; retry upload") from exc

    await asyncio.to_thread(notify_worker, str(job_id))

    return {
        "job_id": str(job_id),
        "day_revision_id": rev_id,
        "status": "pending",
        "quota_used": used,
        "quota_limit": settings.day_revision_daily_limit,
    }
