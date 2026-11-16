import uuid

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.ext.asyncio import AsyncSession

from bff.auth import require_bearer
from shared.db import get_async_session
from shared.job_visibility import caller_can_read_job, is_mock_result
from shared.http_security import PUBLIC_JOB_FAILURE
from shared.models import CloudJob, JobStatus
from shared.quota import CallerIdentity
from shared.result_size import public_result_is_bounded

router = APIRouter(prefix="/v1", dependencies=[Depends(require_bearer)])


@router.get("/jobs/{job_id}")
async def get_job(
    job_id: str,
    session: AsyncSession = Depends(get_async_session),
    caller: CallerIdentity = Depends(require_bearer),
):
    try:
        jid = uuid.UUID(job_id)
    except ValueError:
        raise HTTPException(status_code=400, detail="Invalid job_id")

    job = await session.get(CloudJob, jid)
    if not job:
        raise HTTPException(status_code=404, detail="Job not found")

    # Account sessions only see their own jobs. Lab/open callers are restricted
    # to unowned jobs so enabling lab auth cannot expose account data.
    if not caller_can_read_job(job.owner_email, caller):
        raise HTTPException(status_code=404, detail="Job not found")

    # A result persisted before account/mock isolation was deployed must not be
    # published later merely because it already has a succeeded database state.
    quarantined_mock = caller.kind == "session" and is_mock_result(job.result)
    invalid_public_result = bool(job.result) and not public_result_is_bounded(job.result)

    body: dict = {
        "job_id": str(job.id),
        "status": "failed" if quarantined_mock or invalid_public_result else job.status.value,
        "message": (
            "Stored mock preview rejected; regenerate this day"
            if quarantined_mock else
            "Stored result exceeds the supported response boundary; regenerate this day"
            if invalid_public_result else job.message
        ),
        "day_revision_id": job.day_revision_id,
        "bundle_version": job.bundle_version,
    }
    if quarantined_mock or invalid_public_result:
        return body
    if job.result and isinstance(job.result, dict):
        pub = job.result.get("_publish")
        if isinstance(pub, dict):
            body["publish"] = pub
    if job.status == JobStatus.succeeded and job.result:
        body["result"] = job.result
    if job.status == JobStatus.failed:
        body["message"] = PUBLIC_JOB_FAILURE
        if job.result:
            body["result"] = job.result
    return body
