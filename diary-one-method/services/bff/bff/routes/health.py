import httpx
from fastapi import APIRouter

from shared.config import settings
from shared.recap_render import ffmpeg_available
from shared.illustration_provider import illustration_status
from shared import worker_health
from shared.upload_capacity import public_limits, supports_capacity
from shared.algorithm_contract import supports_algorithm
from shared.algorithm_transport import (
    ALGORITHM_HEALTH_TIMEOUT,
    MAX_ALGORITHM_HEALTH_BYTES,
    algorithm_client,
    bounded_json_request,
)
from starlette.concurrency import run_in_threadpool

router = APIRouter()


@router.get("/health")
async def health():
    x02_ok = False
    x02_detail: dict = {}
    try:
        headers = {"Accept": "application/json"}
        if settings.x02_token:
            headers["Authorization"] = f"Bearer {settings.x02_token}"
        async with algorithm_client() as client:
            body = await bounded_json_request(
                client, "GET", f"{settings.x02_base_url.rstrip('/')}/health",
                headers=headers, timeout=ALGORITHM_HEALTH_TIMEOUT,
                max_bytes=MAX_ALGORITHM_HEALTH_BYTES, error_prefix="X02Health",
            )
            x02_ok = True
            x02_detail = {
                "modelReady": body.get("modelReady"),
                "adapter": body.get("adapter") or body.get("mode"),
                "visualReferences": body.get("visualReferences"),
                "editorPolicy": body.get("editorPolicy"),
                "editorRevision": body.get("editorRevision"),
                "previewPath": body.get("previewPath"),
                "schemaVersion": body.get("schemaVersion"),
                "uploadCapacity": body.get("uploadCapacity"),
            }
    except Exception:  # noqa: BLE001
        x02_ok = False

    return {
        "status": "ok",
        "service": "diary-one-bff",
        "version": "0.1.0",
        "deployment_revision": settings.deployment_revision,
        "mode": "production",
        "ffmpeg_available": ffmpeg_available(),
        "illustration": illustration_status(),
        "x02": {"reachable": x02_ok, **x02_detail},
        "day_revision_daily_limit": settings.day_revision_daily_limit,
        "day_revision_max_inflight": settings.day_revision_max_inflight,
        "worker_max_concurrent": settings.worker_max_concurrent,
        "worker": await run_in_threadpool(worker_health.status),
        "upload_capacity": public_limits(),
        "recap_capacity": {"version": "NATIVE_RECAP_V2", "max_slides": 30},
    }


@router.get("/ready")
async def readiness():
    """Separate process liveness from dependencies required for real generation."""
    import asyncio
    from sqlalchemy import text
    from fastapi.responses import JSONResponse
    from shared.db import AsyncSessionLocal
    from shared.storage import minio_client

    async def database():
        async with AsyncSessionLocal() as session:
            await session.execute(text("SELECT 1"))
        return True

    async def storage():
        return await asyncio.to_thread(lambda: minio_client().bucket_exists(settings.minio_bucket))

    async def algorithm():
        headers = {"Authorization": f"Bearer {settings.x02_token}"} if settings.x02_token else {}
        async with algorithm_client() as client:
            body = await bounded_json_request(
                client, "GET", f"{settings.x02_base_url.rstrip('/')}/health",
                headers=headers, timeout=ALGORITHM_HEALTH_TIMEOUT,
                max_bytes=MAX_ALGORITHM_HEALTH_BYTES, error_prefix="X02Health",
            )
            return (supports_algorithm(body, settings.algorithm_contract_mode) and
                    supports_capacity(body.get("uploadCapacity")))

    async def worker():
        return (await asyncio.to_thread(worker_health.status)).get('available') is True

    async def check(probe):
        try:
            return bool(await asyncio.wait_for(probe(), timeout=5.0))
        except Exception:
            return False

    values = await asyncio.gather(*(check(probe) for probe in (database, storage, algorithm, worker)))
    checks = dict(zip(("database", "storage", "algorithm", "worker"), values))
    ready = all(values)
    return JSONResponse({"status": "ready" if ready else "not_ready", "checks": checks},
                        status_code=200 if ready else 503)
