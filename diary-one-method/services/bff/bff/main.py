import asyncio
import time
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from shared.upload_limit import UploadLimitMiddleware
from shared.http_security import cors_origins, secure_api_response
from shared.config import settings
from shared.runtime_config import require_safe_runtime

from bff.routes import account, auth_otp, day_revisions, evidence, health, jobs, share_compose, share_recap
from shared.database_maintenance import database_maintenance_loop, run_database_maintenance_once
from shared.db import init_db_async
from shared.storage import ensure_bucket, minio_client


@asynccontextmanager
async def lifespan(_app: FastAPI):
    require_safe_runtime(settings)
    await init_db_async()
    await run_database_maintenance_once()
    ensure_bucket(minio_client())
    maintenance = asyncio.create_task(database_maintenance_loop())
    try:
        yield
    finally:
        maintenance.cancel()
        await asyncio.gather(maintenance, return_exceptions=True)


app = FastAPI(title="Diary One BFF", version="0.1.0", lifespan=lifespan)
app.state.production_bff = True

app.add_middleware(UploadLimitMiddleware)

_cors_origins = cors_origins(settings.cors_allowed_origins)
if _cors_origins:
    app.add_middleware(
        CORSMiddleware,
        allow_origins=_cors_origins,
        allow_credentials=True,
        allow_methods=["GET", "POST", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type", "Accept", "Cache-Control", "X-Deletion-Receipt"],
    )


@app.middleware("http")
async def access_log(request: Request, call_next):  # type: ignore[no-untyped-def]
    started = time.perf_counter()
    response = await call_next(request)
    ms = (time.perf_counter() - started) * 1000
    path = request.url.path
    if path != "/health":
        print(
            f"[bff] {request.method} {path} → {response.status_code} ({ms:.0f}ms)",
            flush=True,
        )
    return secure_api_response(path, response)


app.include_router(health.router)
app.include_router(auth_otp.router)
app.include_router(account.router)
app.include_router(day_revisions.router)
app.include_router(jobs.router)
app.include_router(share_recap.router)
app.include_router(share_compose.router)
app.include_router(evidence.router)
