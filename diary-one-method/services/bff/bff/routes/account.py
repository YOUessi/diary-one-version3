import hashlib
import re
import secrets
import uuid
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException, Request
from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession
from starlette.concurrency import run_in_threadpool
from minio.deleteobjects import DeleteObject

from bff.account_guard import lock_account
from bff.auth import require_bearer
from bff.routes.auth_otp import session_store, _otp
from shared.config import settings
from shared.db import get_async_session
from shared.models import (
    AccountDeletionReceipt,
    AccountScope,
    AuthSession,
    CloudJob,
    DailyQuotaUsage,
    JobStatus,
    OtpChallenge,
)
from shared.quota import CallerIdentity, quota_store
from shared.storage import minio_client

router = APIRouter(prefix="/v1/account")


def deletion_capability(request: Request, *, required: bool = False) -> str | None:
    value = request.headers.get("X-Deletion-Receipt")
    if value is None and not required:
        return None
    if not isinstance(value, str) or not re.fullmatch(r"[0-9a-f]{64}", value):
        raise HTTPException(400, "invalid_deletion_receipt")
    return hashlib.sha256(value.encode("ascii")).hexdigest()


@router.post("/deletion-status")
async def deletion_status(request: Request, session: AsyncSession = Depends(get_async_session)):
    # A 256-bit bearer capability, sent in a header, survives session revocation.
    # Never disclose an email/scope or treat absence/expiry as deletion success.
    key = deletion_capability(request, required=True)
    receipt = await session.get(AccountDeletionReceipt, key)
    deleted = receipt is not None and receipt.expires_at > datetime.now(timezone.utc)
    from fastapi.responses import JSONResponse
    return JSONResponse({"deleted": deleted}, headers={"Cache-Control": "no-store"})


def delete_job_evidence(job_ids: list[str]) -> None:
    client = minio_client()
    for job_id in job_ids:
        # Prefix comes from the owned job's UUID, never an arbitrary request path.
        objects = client.list_objects(settings.minio_bucket, prefix=f"jobs/{job_id}/",
                                      recursive=True, include_version=True)
        errors = client.remove_objects(settings.minio_bucket, (
            DeleteObject(obj.object_name, obj.version_id) for obj in objects if obj.object_name
        ))
        if next(iter(errors), None) is not None:
            raise RuntimeError("Evidence deletion incomplete")


async def _clear_legacy_migration_sources(email: str) -> None:
    """Clear file migration sources only after the database commit succeeds."""
    otp_store = _otp.store
    forget_legacy = getattr(otp_store, "forget_legacy", None)
    if forget_legacy is not None:
        await forget_legacy(email)
    else:  # Unit-test/local compatibility; production store exposes the narrow hook.
        await otp_store.forget(email)

    sessions = session_store()
    forget_legacy_email = getattr(sessions, "forget_legacy_email", None)
    if forget_legacy_email is not None:
        forget_legacy_email(email)
    else:  # Unit-test/local compatibility.
        sessions.revoke_email(email)


@router.delete("")
async def delete_account(request: Request, caller: CallerIdentity = Depends(require_bearer),
                         session: AsyncSession = Depends(get_async_session)):
    if caller.kind != "session" or not caller.email:
        raise HTTPException(status_code=403, detail="account_session_required")
    await lock_account(session, caller.email, request)
    # Optional for backwards compatibility. New native clients persist the
    # random capability before DELETE, so a lost successful reply is recoverable.
    capability = deletion_capability(request)
    scope = None
    production = isinstance(session, AsyncSession)
    if production:
        scope_row = await session.get(AccountScope, caller.email)
        # This scope also acts as a rolling-migration generation barrier.
        scope = scope_row.scope if scope_row is not None else str(uuid.uuid4())
    elif capability:
        scope = session_store().account_scope(caller.email)
    if capability:
        if production:
            # A receipt only needs to distinguish this deletion generation
            # from a later registration. Never open a second transaction just
            # to create a scope while account deletion is in progress.
            assert scope is not None
        existing = await session.get(AccountDeletionReceipt, capability)
        if existing is not None:
            # Never let an old operation delete a re-registered account.
            raise HTTPException(409, "deletion_receipt_already_used")
    # Refuse while work is active; no deletion races with a worker reading evidence.
    jobs = list((await session.scalars(select(CloudJob).where(CloudJob.owner_email == caller.email))).all())
    if any(job.status in (JobStatus.pending, JobStatus.processing) for job in jobs):
        raise HTTPException(status_code=409, detail="processing_in_progress_try_again_when_finished")
    try:
        await run_in_threadpool(delete_job_evidence, [str(job.id) for job in jobs])
    except Exception as exc:
        raise HTTPException(status_code=503, detail="data_deletion_incomplete_retry") from exc
    for job in jobs:
        await session.delete(job)
    if production or capability:
        # Even legacy clients without a recovery capability need an account
        # generation barrier so old file-backed tokens cannot be migrated
        # back during the short post-commit cleanup window.
        receipt_key = capability or hashlib.sha256(secrets.token_bytes(32)).hexdigest()
        session.add(AccountDeletionReceipt(capability_hash=receipt_key, account_scope=scope,
            expires_at=datetime.now(timezone.utc) + timedelta(days=30)))
    if production:
        await session.execute(delete(DailyQuotaUsage).where(DailyQuotaUsage.caller_key == caller.key))
        await session.execute(delete(OtpChallenge).where(OtpChallenge.email == caller.email))
        await session.execute(delete(AuthSession).where(AuthSession.email == caller.email))
        await session.execute(delete(AccountScope).where(AccountScope.email == caller.email))
    await session.commit()
    if production:
        await _clear_legacy_migration_sources(caller.email)
    else:  # Unit-test doubles retain local state hooks after durable commit.
        quota_store().delete_caller(caller.key)
        await _otp.store.forget(caller.email)
        session_store().revoke_email(caller.email)
    return {"deleted": True}
