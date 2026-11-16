"""
Diary One · Dev Lite BFF（无 Docker）

手机 Expo Go → http://<LAN>:8790
  ├─ POST /v1/auth/otp/request|verify
  ├─ POST /v1/day-revisions  → 磁盘存包 → 后台调本机 X02 :8787
  └─ GET  /v1/jobs/{id}

算法服必须绑 127.0.0.1:8787（无需 TLS）。本服务对外 0.0.0.0:8790。
"""
from __future__ import annotations

import asyncio
import json
import logging
import os
import re
import shutil
import time
import uuid
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Any, Optional

import httpx
from fastapi import Depends, FastAPI, Header, HTTPException, Request, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from shared.upload_limit import UploadLimitMiddleware
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic_settings import BaseSettings, SettingsConfigDict

from shared.api_auth import parse_bearer, require_api_bearer
from shared.algorithm_contract import PREVIEW_PATH, supports_algorithm
from shared.atomic_file import atomic_write_text
from shared.evidence_input import EvidenceInputError, validate_stored_bundle
from shared.otp import OtpMailConfig, OtpRequestBody, OtpService, OtpStore, OtpVerifyBody
from shared.oauth import OAuthBody, exchange_oauth
from shared.quota import (
    CallerIdentity,
    assert_inflight,
    assert_quota,
    daily_limit,
    max_inflight_per_user,
    quota_store,
    resolve_caller,
    worker_max_concurrent,
)
from shared.job_visibility import caller_can_read_job, is_mock_result
from shared.http_security import PUBLIC_JOB_FAILURE, cors_origins, secure_api_response
from shared.result_admit import apply_admission
from shared.result_size import bound_public_result, public_result_is_bounded
from shared.recap_render import ffmpeg_available
from dev_lite.mobileclip_backend import get_embedder, mobileclip_status
from shared.sessions import SessionStore
from shared.upload_capacity import MAX_FEATURE_BYTES, MAX_FRAMES, public_limits, supports_capacity
from shared.upload_validation import validate_upload

from dev_lite.job_store import (
    idempotent_reuse_status,
    load_revision_index,
    read_job_meta,
    reload_jobs_from_disk,
    save_revision_index,
    write_job_meta,
)
from dev_lite.account_lifecycle import DevDeletionReceiptStore
from dev_lite.semantic_routes import router as semantic_router, semantic_analyze_form
from dev_lite.share_recap import router as share_recap_router
from dev_lite.share_compose import router as share_compose_router

ROOT = Path(__file__).resolve().parent
DATA = ROOT / "data"
JOBS_DIR = DATA / "jobs"
OTP_PATH = DATA / "otp.json"
SESSIONS_PATH = DATA / "sessions.json"
DELETION_RECEIPTS_PATH = DATA / "deletion_receipts.json"
_revision_index: dict[str, str] = {}
LOGGER = logging.getLogger(__name__)


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=ROOT.parent / ".env", extra="ignore")

    api_token: str = ""
    allow_lab_auth: bool = False
    x02_base_url: str = "http://127.0.0.1:8787"
    x02_token: str = ""
    algorithm_contract_mode: str = "native_v08"
    # 有 SMTP 时必须 false；无 SMTP 时可为 true 仅作应急（商用真测应配 SMTP）
    expose_otp_in_response: bool = True
    otp_ttl_seconds: int = 600
    # 真云默认 false：X02 失败不得用假结果冒充算法质量
    allow_mock_preview: bool = False
    day_revision_daily_limit: int = 8
    day_revision_max_inflight: int = 2
    worker_max_concurrent: int = 2
    smtp_host: str = ""
    smtp_port: int = 465
    smtp_user: str = ""
    smtp_password: str = ""
    smtp_from: str = ""
    smtp_security: str = "ssl"  # ssl | starttls | none
    cors_allowed_origins: str = ""


settings = Settings()
# 配了 SMTP 则默认不回传验证码（仍可被 EXPOSE_OTP_IN_RESPONSE 覆盖）
if settings.smtp_host and os.environ.get("EXPOSE_OTP_IN_RESPONSE") is None:
    settings.expose_otp_in_response = False
bearer = HTTPBearer(auto_error=False)
_jobs: dict[str, dict[str, Any]] = {}
_sessions = SessionStore(SESSIONS_PATH)
_process_sem: asyncio.Semaphore | None = None
_quota = quota_store(DATA / "day_revision_quota.json")
_deletion_receipts = DevDeletionReceiptStore(DELETION_RECEIPTS_PATH)
_account_lock = asyncio.Lock()


def _otp_mail_config() -> OtpMailConfig:
    return OtpMailConfig(
        smtp_host=settings.smtp_host,
        smtp_port=settings.smtp_port,
        smtp_user=settings.smtp_user,
        smtp_password=settings.smtp_password,
        smtp_from=settings.smtp_from,
        smtp_security=settings.smtp_security,
        otp_ttl_seconds=settings.otp_ttl_seconds,
        expose_otp_in_response=settings.expose_otp_in_response,
        strict_smtp_required=True,
    )


_otp_service = OtpService(_otp_mail_config(), OtpStore(OTP_PATH))


def _ensure_dirs() -> None:
    JOBS_DIR.mkdir(parents=True, exist_ok=True)
    DATA.mkdir(parents=True, exist_ok=True)


def _recover_staging_submissions() -> None:
    """Refund and remove uploads that never reached atomic publication."""
    staging_root = DATA / "submission_staging"
    if not staging_root.exists():
        return
    for staged in list(staging_root.iterdir()):
        if not staged.is_dir():
            continue
        meta_path = staged / "job_meta.json"
        try:
            raw = json.loads(meta_path.read_text(encoding="utf-8"))
            if not isinstance(raw, dict):
                raise ValueError("staging metadata must be an object")
            charge_id = str(raw.get("quota_charge_id") or raw.get("job_id") or "")
            if not charge_id:
                raise ValueError("staging quota charge id missing")
            _quota.refund_charge(charge_id)
        except (OSError, ValueError, json.JSONDecodeError, RuntimeError):
            # Keep the directory as reconciliation evidence when either the
            # metadata or quota ledger cannot be durably updated.
            LOGGER.warning("staged submission recovery deferred: %s", staged, exc_info=True)
            continue
        shutil.rmtree(staged, ignore_errors=False)


async def _form_bytes(part: Any) -> bytes:
    """Starlette may return UploadFile or plain str for multipart fields."""
    if part is None:
        raise HTTPException(status_code=400, detail="missing form field")
    if hasattr(part, "read"):
        return await part.read()
    return str(part).encode("utf-8")


def require_token(
    creds: Optional[HTTPAuthorizationCredentials] = Depends(bearer),
) -> CallerIdentity:
    header = f"Bearer {creds.credentials}" if creds else None
    require_api_bearer(header, settings.api_token, _sessions, invalid_status=401, allow_lab_auth=settings.allow_lab_auth)
    return resolve_caller(header, settings.api_token, _sessions, allow_lab_auth=settings.allow_lab_auth)


@asynccontextmanager
async def lifespan(_app: FastAPI):
    await startup()
    yield


app = FastAPI(title="Diary One Dev Lite BFF", version="0.2.0", lifespan=lifespan)
app.state.production_bff = False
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
            f"[dev_lite] {request.method} {path} → {response.status_code} ({ms:.0f}ms)",
            flush=True,
        )
    return secure_api_response(path, response)


app.include_router(semantic_router, dependencies=[Depends(require_token)])
app.include_router(share_recap_router, dependencies=[Depends(require_token)])
app.include_router(share_compose_router, dependencies=[Depends(require_token)])


@app.post("/v1/evidence/semantic-analyze", dependencies=[Depends(require_token)])
async def semantic_analyze_multipart(request: Request) -> dict[str, Any]:
    """Accept probe_0, probe_1, … JPEG parts (batch)."""
    return await semantic_analyze_form(request)


def _persist_job(job_id: str, job_dir: Path) -> None:
    job = _jobs.get(job_id)
    if not job:
        return
    write_job_meta(job_dir, job)
    rev = str(job.get("day_revision_id") or "").strip()
    if rev:
        _revision_index[rev] = job_id
        try:
            save_revision_index(DATA, _revision_index)
        except OSError:
            # job_meta.json is the durable source of truth. The revision index
            # is only a startup cache and is rebuilt from validated metadata.
            LOGGER.warning("revision index cache write failed for job %s", job_id, exc_info=True)


def _commit_terminal_job(job: dict[str, Any], job_dir: Path, **updates: Any) -> None:
    """Durably publish terminal metadata before exposing it in memory."""
    terminal = dict(job)
    terminal.update(updates)
    write_job_meta(job_dir, terminal)
    job.clear()
    job.update(terminal)


def _job_dir_for(job_id: str) -> Path:
    return JOBS_DIR / job_id


def _hydrate_job_from_disk(job_id: str) -> dict[str, Any] | None:
    """Load only verified metadata; a result file alone proves no ownership."""
    if job_id in _jobs:
        return _jobs[job_id]
    job_dir = _job_dir_for(job_id)
    meta = read_job_meta(job_dir)
    if meta:
        _jobs[job_id] = meta
        return meta
    return None


async def startup() -> None:
    global _jobs, _revision_index, _process_sem
    _ensure_dirs()
    _recover_staging_submissions()
    _process_sem = asyncio.Semaphore(max(1, int(settings.worker_max_concurrent or worker_max_concurrent())))
    _otp_service.mail = _otp_mail_config()
    _jobs, _revision_index = reload_jobs_from_disk(JOBS_DIR, DATA)
    for job_id, job in list(_jobs.items()):
        status = str(job.get("status") or "")
        if status not in ("pending", "processing"):
            continue
        job_dir = _job_dir_for(job_id)
        if not (job_dir / "bundle.json").exists():
            continue
        if status == "processing":
            job["status"] = "pending"
            job["message"] = "Resuming after restart"
            _persist_job(job_id, job_dir)
        asyncio.create_task(_process_job(job_id, job_dir))


_ALGORITHM_HEALTH_FIELDS = (
    "modelReady", "adapter", "visualReferences", "editorPolicy", "editorRevision",
    "previewPath", "schemaVersion", "uploadCapacity",
)


async def _x02_health() -> tuple[bool, dict[str, Any]]:
    try:
        from shared.algorithm_transport import (
            ALGORITHM_HEALTH_TIMEOUT,
            MAX_ALGORITHM_HEALTH_BYTES,
            algorithm_client,
            bounded_json_request,
        )
        headers = {"Accept": "application/json"}
        if settings.x02_token:
            headers["Authorization"] = f"Bearer {settings.x02_token}"
        async with algorithm_client() as client:
            body = await bounded_json_request(
                client, "GET", f"{settings.x02_base_url.rstrip('/')}/health",
                headers=headers, timeout=ALGORITHM_HEALTH_TIMEOUT,
                max_bytes=MAX_ALGORITHM_HEALTH_BYTES, error_prefix="X02Health",
            )
            detail = {name: body.get(name) for name in _ALGORITHM_HEALTH_FIELDS}
            detail["adapter"] = detail.get("adapter") or body.get("mode") or body.get("provider")
            return True, detail
    except Exception:  # noqa: BLE001
        return False, {}


def _dev_worker_status() -> dict[str, Any]:
    concurrency = max(1, int(settings.worker_max_concurrent or worker_max_concurrent()))
    inflight = sum(1 for job in _jobs.values() if str(job.get("status") or "") == "processing")
    return {"available": _process_sem is not None, "inflight": min(inflight, concurrency),
            "concurrency": concurrency}


@app.get("/health")
async def health() -> dict[str, Any]:
    x02_ok, x02_detail = await _x02_health()

    # Touch MobileCLIP lazy loader so /health reflects checkpoint readiness.
    get_embedder()
    return {
        "status": "ok",
        "service": "diary-one-bff",
        "version": "0.2.0",
        "deployment_revision": "dev-lite-local",
        "mode": "dev_lite",
        "docker_required": False,
        "ffmpeg_available": ffmpeg_available(),
        "mobileclip": mobileclip_status(),
        "day_revision_daily_limit": settings.day_revision_daily_limit or daily_limit(),
        "day_revision_max_inflight": settings.day_revision_max_inflight or max_inflight_per_user(),
        "worker_max_concurrent": settings.worker_max_concurrent or worker_max_concurrent(),
        "worker": _dev_worker_status(),
        "upload_capacity": public_limits(),
        "recap_capacity": {"version": "NATIVE_RECAP_V2", "max_slides": 30},
        "x02": {"reachable": x02_ok, **x02_detail},
    }


@app.get("/ready")
async def readiness() -> JSONResponse:
    x02_ok, x02_detail = await _x02_health()
    try:
        load_revision_index(DATA)
        database = True
    except Exception:  # noqa: BLE001
        database = False
    storage = DATA.is_dir() and JOBS_DIR.is_dir() and os.access(DATA, os.W_OK) and os.access(JOBS_DIR, os.W_OK)
    algorithm = (x02_ok and supports_algorithm(x02_detail, settings.algorithm_contract_mode)
                 and supports_capacity(x02_detail.get("uploadCapacity")))
    worker = _dev_worker_status()["available"] is True
    checks = {"database": database, "storage": storage, "algorithm": algorithm, "worker": worker}
    ready = all(checks.values())
    return JSONResponse({"status": "ready" if ready else "not_ready", "checks": checks},
                        status_code=200 if ready else 503)


@app.post("/v1/auth/otp/request")
async def otp_request(body: OtpRequestBody) -> dict[str, Any]:
    """ACC03：真 SMTP 发信；未配 SMTP 时仅在 expose_otp 下回传码（不推荐商用验收）。"""
    try:
        out = await _otp_service.request(body.email)
    except HTTPException:
        raise
    except RuntimeError as e:
        if str(e) == "smtp_not_configured":
            raise HTTPException(status_code=502, detail="smtp_send_failed:smtp_not_configured") from e
        raise
    except Exception as e:  # noqa: BLE001
        raise HTTPException(status_code=502, detail="smtp_send_failed") from e
    if out.get("_error") == "smtp_required":
        raise HTTPException(
            status_code=503,
            detail="smtp_required: set SMTP_HOST/SMTP_FROM or temporarily EXPOSE_OTP_IN_RESPONSE=true",
        )
    return out


@app.post("/v1/auth/otp/verify")
async def otp_verify(body: OtpVerifyBody) -> dict[str, Any]:
    result, err = await _otp_service.verify(body.email, body.code, sessions=_sessions)
    if err:
        status = 429 if err == "too_many_attempts" else 400
        raise HTTPException(status_code=status, detail=err)
    return result or {}


@app.post("/v1/auth/oauth")
async def oauth_login(body: OAuthBody) -> dict[str, Any]:
    return await exchange_oauth(body, _sessions)


def _native_session(authorization: str | None) -> tuple[str, str]:
    token = parse_bearer(authorization)
    email = _sessions.resolve_email(token or "")
    if not token or not email:
        raise HTTPException(status_code=401, detail="session_expired")
    return token, email


@app.get("/v1/auth/session")
async def get_session(authorization: str | None = Header(default=None)) -> dict[str, Any]:
    _, email = _native_session(authorization)
    return {"scope_id": _sessions.account_scope(email), "mode": "authenticated"}


@app.post("/v1/auth/logout")
async def logout(authorization: str | None = Header(default=None)) -> dict[str, Any]:
    token, _ = _native_session(authorization)
    _sessions.revoke_token(token)
    return {"ok": True}


def _deletion_secret(request: Request, *, required: bool = False) -> str | None:
    value = request.headers.get("X-Deletion-Receipt")
    if value is None and not required:
        return None
    if not isinstance(value, str) or not re.fullmatch(r"[0-9a-f]{64}", value):
        raise HTTPException(status_code=400, detail="invalid_deletion_receipt")
    return value


@app.post("/v1/account/deletion-status")
async def deletion_status(request: Request) -> JSONResponse:
    secret = _deletion_secret(request, required=True)
    confirmed = _deletion_receipts.confirmed(secret or "")
    return JSONResponse({"deleted": confirmed}, headers={"Cache-Control": "no-store"})


@app.delete("/v1/account")
async def delete_account(request: Request, caller: CallerIdentity = Depends(require_token)) -> dict[str, bool]:
    if caller.kind != "session" or not caller.email:
        raise HTTPException(status_code=403, detail="account_session_required")
    secret = _deletion_secret(request)
    async with _account_lock:
        _, current_email = _native_session(request.headers.get("authorization"))
        if current_email != caller.email:
            raise HTTPException(status_code=401, detail="session_expired")
        if secret and _deletion_receipts.already_used(secret):
            raise HTTPException(status_code=409, detail="deletion_receipt_already_used")
        owned = {job_id: job for job_id, job in _jobs.items()
                 if str(job.get("owner_email") or "").strip().lower() == caller.email}
        if any(str(job.get("status") or "") in ("pending", "processing") for job in owned.values()):
            raise HTTPException(status_code=409, detail="processing_in_progress_try_again_when_finished")
        scope = _sessions.account_scope(caller.email) if secret else None
        try:
            for job_id in owned:
                canonical = str(uuid.UUID(job_id))
                path = _job_dir_for(canonical)
                if path.exists():
                    await asyncio.to_thread(shutil.rmtree, path)
            filtered_index = {revision: job_id for revision, job_id in _revision_index.items()
                              if job_id not in owned}
            save_revision_index(DATA, filtered_index)
        except (OSError, ValueError) as exc:
            raise HTTPException(status_code=503, detail="data_deletion_incomplete_retry") from exc
        for job_id in owned:
            _jobs.pop(job_id, None)
        _revision_index.clear()
        _revision_index.update(filtered_index)
        _quota.delete_caller(caller.key)
        await _otp_service.store.forget(caller.email)
        _sessions.revoke_email(caller.email)
        if secret and scope:
            try:
                _deletion_receipts.record(secret, scope)
            except ValueError as exc:
                raise HTTPException(status_code=409, detail="deletion_receipt_already_used") from exc
        return {"deleted": True}


_submission_lock = asyncio.Lock()
SUBMISSION_QUEUE_TIMEOUT_SECONDS = 5.0


@app.post("/v1/day-revisions")
async def create_day_revision(request: Request, caller: CallerIdentity = Depends(require_token)) -> dict[str, Any]:
    # Dev Lite intentionally supports one process; production uses database locks.
    try:
        await asyncio.wait_for(
            _submission_lock.acquire(), timeout=SUBMISSION_QUEUE_TIMEOUT_SECONDS,
        )
    except TimeoutError as exc:
        raise HTTPException(
            429, "day_revision_submission_busy", headers={"Retry-After": "5"},
        ) from exc
    try:
        return await _create_day_revision(request, caller)
    finally:
        _submission_lock.release()


async def _create_day_revision(
    request: Request,
    caller: CallerIdentity = Depends(require_token),
) -> dict[str, Any]:
    from shared.visual_features import FEATURE_FILE
    form = await request.form(
        max_files=MAX_FRAMES + 4,
        max_fields=16,
        max_part_size=MAX_FEATURE_BYTES,
    )
    try:
        manifest_bytes, manifest_json, feature_bytes, profile_bytes, frames, rev_id, fingerprint = await validate_upload(form)
    finally:
        if hasattr(form, "close"):
            await form.close()
    rev_id = rev_id or f"dayrev_{uuid.uuid4()}"

    existing_id = _revision_index.get(rev_id)
    if existing_id:
        existing = _jobs.get(existing_id)
        if existing is None:
            meta = read_job_meta(JOBS_DIR / existing_id)
            if meta:
                _jobs[existing_id] = meta
                existing = meta
        if existing and str(existing.get("owner_email") or "").strip().lower() != str(caller.email or "").strip().lower():
            raise HTTPException(409, "day_revision_id already used by another account")
        if existing and existing.get("input_fingerprint") != fingerprint:
            raise HTTPException(
                409,
                "day_revision_id input changed or legacy input unverified; use a new day_revision_id",
            )
        if existing and idempotent_reuse_status(str(existing.get("status", ""))):
            return {
                "job_id": existing_id,
                "day_revision_id": rev_id,
                "status": existing.get("status", "pending"),
                "idempotent": True,
            }

    if caller.email:
        inflight = sum(
            1
            for j in _jobs.values()
            if j.get("owner_email") == caller.email
            and str(j.get("status") or "") in ("pending", "processing")
        )
        assert_inflight(inflight, limit=settings.day_revision_max_inflight)

    job_id = str(uuid.uuid4())
    quota_day = _quota._day()
    staging_dir = DATA / "submission_staging" / job_id
    job_dir = JOBS_DIR / job_id
    job = {
        "job_id": job_id,
        "day_revision_id": rev_id,
        "owner_email": caller.email,
        "input_fingerprint": fingerprint,
        "status": "pending",
        "message": "Queued (dev_lite)",
        "bundle_version": manifest_json.get("bundle_version"),
        "result": None,
        "error": None,
        "submitted_at_ns": time.time_ns(),
        "quota_key": caller.key,
        "quota_day": quota_day,
        "quota_charge_id": job_id,
        "quota_charged": False,
    }
    charge = None
    try:
        staging_dir.mkdir(parents=True, exist_ok=False)
        # Publish recovery metadata before charging so every durable charge has
        # an on-disk reconciliation record.
        write_job_meta(staging_dir, job)
        charge = _quota.charge(
            caller.key,
            job_id,
            limit=settings.day_revision_daily_limit,
            day=quota_day,
        )
        job["quota_charged"] = True
        write_job_meta(staging_dir, job)

        (staging_dir / "bundle.json").write_bytes(manifest_bytes)
        if feature_bytes is not None:
            (staging_dir / FEATURE_FILE).write_bytes(feature_bytes)
        if profile_bytes is not None:
            (staging_dir / "app_client_profile.json").write_bytes(profile_bytes)
        for relative, raw in frames.items():
            target = staging_dir / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(raw)
        JOBS_DIR.mkdir(parents=True, exist_ok=True)
        staging_dir.rename(job_dir)
    except OSError as exc:
        refunded = charge is None
        if charge is not None:
            try:
                _quota.refund(charge)
                refunded = True
            except OSError:
                LOGGER.warning("quota refund deferred for staged job %s", job_id, exc_info=True)
        if refunded:
            shutil.rmtree(staging_dir, ignore_errors=True)
            shutil.rmtree(job_dir, ignore_errors=True)
        raise HTTPException(503, "Submission not saved; retry upload") from exc

    _jobs[job_id] = job
    _revision_index[rev_id] = job_id
    try:
        save_revision_index(DATA, _revision_index)
    except OSError:
        LOGGER.warning("revision index cache write failed for job %s", job_id, exc_info=True)

    asyncio.create_task(_process_job(job_id, job_dir))
    return {
        "job_id": job_id,
        "day_revision_id": rev_id,
        "status": "pending",
        "quota_used": charge.used if charge is not None else 0,
        "quota_limit": settings.day_revision_daily_limit,
    }


@app.get("/v1/jobs/{job_id}")
async def get_job(
    job_id: str,
    caller: CallerIdentity = Depends(require_token),
) -> dict[str, Any]:
    try:
        job_id = str(uuid.UUID(job_id))
    except ValueError:
        raise HTTPException(status_code=404, detail="Job not found")
    job = _hydrate_job_from_disk(job_id)
    if not job:
        raise HTTPException(status_code=404, detail="Job not found")
    owner = job.get("owner_email")
    if not caller_can_read_job(owner, caller):
        raise HTTPException(status_code=404, detail="Job not found")

    quarantined_mock = caller.kind == "session" and is_mock_result(job.get("result"))
    invalid_public_result = bool(job.get("result")) and not public_result_is_bounded(job.get("result"))

    body: dict[str, Any] = {
        "job_id": job["job_id"],
        "status": "failed" if quarantined_mock or invalid_public_result else job["status"],
        "message": (
            "Stored mock preview rejected; regenerate this day"
            if quarantined_mock else
            "Stored result exceeds the supported response boundary; regenerate this day"
            if invalid_public_result else job["message"]
        ),
        "day_revision_id": job["day_revision_id"],
    }
    if quarantined_mock or invalid_public_result:
        return body
    if job["status"] == "succeeded" and job.get("result"):
        body["result"] = job["result"]
    if job["status"] == "failed":
        body["message"] = PUBLIC_JOB_FAILURE
    return body


def _mock_preview(manifest: dict[str, Any]) -> dict[str, Any]:
    """合同形状占位：仅用于无 X02 / 无 Key 时验 App 写回。含 hero_asset_id / selected_media。"""
    from shared.mock_preview import mock_preview_result

    result = mock_preview_result(manifest)
    # Keep shorter story for dev lite UI.
    if result.get("chapters"):
        result["chapters"][0]["story"] = (
            "Dev lite mock preview. Start X02 with a DashScope key for real V1.75 output."
        )
    return result


async def _call_x02(job_dir: Path) -> dict[str, Any]:
    from shared.algorithm_transport import (
        ALGORITHM_HEALTH_TIMEOUT,
        ALGORITHM_PREVIEW_TIMEOUT,
        MAX_ALGORITHM_HEALTH_BYTES,
        MAX_ALGORITHM_RESULT_BYTES,
        algorithm_client,
        bounded_json_request,
    )
    from shared.visual_features import FEATURE_FILE, FEATURE_FIELD, contained_file
    manifest_path = job_dir / "bundle.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    base = settings.x02_base_url.rstrip("/")
    headers = {"Accept": "application/json"}
    if settings.x02_token:
        headers["Authorization"] = f"Bearer {settings.x02_token}"

    async with algorithm_client() as client:
        health_json = await bounded_json_request(
            client, "GET", f"{base}/health", headers=headers,
            timeout=ALGORITHM_HEALTH_TIMEOUT,
            max_bytes=MAX_ALGORITHM_HEALTH_BYTES, error_prefix="X02Health",
        )
        if not supports_algorithm(health_json, settings.algorithm_contract_mode):
            raise RuntimeError(
                "X02ContractMismatch: deploy the algorithm revision selected by "
                "ALGORITHM_CONTRACT_MODE"
            )
        if not supports_capacity(health_json.get("uploadCapacity")):
            raise RuntimeError("X02CapacityMismatch: deploy the matching expanded-upload algorithm")

        files: list[tuple[str, tuple[str, bytes, str]]] = [
            ("manifest", ("bundle.json", manifest_path.read_bytes(), "application/json")),
        ]
        profile = job_dir / "app_client_profile.json"
        if profile.exists():
            files.append(
                (
                    "app_client_profile",
                    ("app_client_profile.json", profile.read_bytes(), "application/json"),
                )
            )
        for asset in manifest.get("assets") or []:
            for frame in asset.get("frames") or []:
                frame_id = str(frame.get("frame_id") or "")
                rel = str(frame.get("relative_path") or "")
                if not frame_id:
                    continue
                candidates = []
                if rel:
                    candidates.append(contained_file(job_dir, rel))
                candidates.append(contained_file(job_dir, f"frames/{frame_id}.jpg"))
                local = next((path for path in candidates if path.exists()), None)
                if local is None:
                    raise FileNotFoundError(f"Evidence frame missing for {frame_id}")
                files.append((frame_id, (local.name, local.read_bytes(), "image/jpeg")))

        feature_path = contained_file(job_dir, FEATURE_FILE)
        if feature_path.exists():
            files.append((FEATURE_FIELD, (FEATURE_FILE, feature_path.read_bytes(), 'application/json')))
        # Use the frozen product path after validating health; never follow an
        # arbitrary or legacy path advertised by a mismatched deployment.
        return await bounded_json_request(
            client, "POST", f"{base}{PREVIEW_PATH}", headers=headers, files=files,
            timeout=ALGORITHM_PREVIEW_TIMEOUT,
            max_bytes=MAX_ALGORITHM_RESULT_BYTES, error_prefix="X02Result",
        )


async def _process_job(job_id: str, job_dir: Path) -> None:
    sem = _process_sem or asyncio.Semaphore(1)
    async with sem:
        await _process_job_inner(job_id, job_dir)


async def _process_job_inner(job_id: str, job_dir: Path) -> None:
    job = _jobs[job_id]
    # ALLOW_MOCK_PREVIEW is only for explicit unowned lab uploads. Email/OAuth
    # accounts always receive real, honest-empty, or failed algorithm outcomes.
    allow_mock = bool(settings.allow_mock_preview and
                      not str(job.get("owner_email") or "").strip())
    job["status"] = "processing"
    job["message"] = "Calling X02…"
    _persist_job(job_id, job_dir)
    terminal: dict[str, Any]
    try:
        validate_stored_bundle(job_dir)
        result_path = job_dir / "result.json"
        recovered_result = result_path.exists()
        if recovered_result:
            loaded = json.loads(result_path.read_text(encoding="utf-8"))
            if not isinstance(loaded, dict):
                raise ValueError("RecoveredJobResultInvalid")
            result = loaded
        else:
            result = await _call_x02(job_dir)
        # Fixture / tiny evidence often returns EMPTY_DAY with zero memories.
        # For Expo Go internal beta (ALLOW_MOCK_PREVIEW), substitute a contract-shaped mock
        # so Demo → Diary still shows a chapter (quality still counts as non-real).
        if allow_mock and _preview_has_no_memories(result):
            manifest = json.loads((job_dir / "bundle.json").read_text(encoding="utf-8"))
            mock = _mock_preview(manifest)
            mock["dev_lite_fallback"] = True
            mock["dev_lite_x02_empty"] = True
            mock["dev_lite_x02_delivery_state"] = result.get("delivery_state")
            result = mock
            job["message"] = "Mock preview (X02 returned no grounded memories)"
        else:
            job["message"] = "X02 preview succeeded"
        result, envelope = apply_admission(
            result,
            bundle_version=job.get("bundle_version"),
            allow_mock=allow_mock,
            manifest_bytes=(job_dir / "bundle.json").read_bytes(),
            bundle_dir=job_dir,
            algorithm_contract_mode=settings.algorithm_contract_mode,
        )
        result, envelope = bound_public_result(result, envelope)
        atomic_write_text(
            result_path,
            # ASCII-safe JSON remains UTF-8 compatible and can also be read by
            # Windows recovery tooling that still defaults to a legacy code page.
            json.dumps(result, ensure_ascii=True, allow_nan=False),
        )
        if envelope.get("fail_job"):
            terminal = {
                "status": "failed",
                "error": str(envelope.get("admit_reason") or "not_admitted"),
                "message": f"Result not admitted ({envelope.get('admit_reason')})",
                "result": result,
            }
        else:
            message = job.get("message") or "X02 preview succeeded"
            if envelope.get("admit_reason") == "no_grounded_memory":
                message = "Completed with no grounded memories (honest empty)"
            terminal = {
                "status": "succeeded", "result": result,
                "error": None, "message": message,
            }
    except EvidenceInputError as e:
        terminal = {
            "status": "failed", "result": None,
            "error": f"EVIDENCE_INPUT_INVALID:{e.reason}",
            "message": "Evidence validation failed before cloud processing",
        }
    except Exception as e:  # noqa: BLE001
        if allow_mock:
            manifest = json.loads((job_dir / "bundle.json").read_text(encoding="utf-8"))
            result = _mock_preview(manifest)
            result["dev_lite_fallback"] = True
            result["dev_lite_x02_error"] = str(e)
            result, _envelope = apply_admission(
                result,
                bundle_version=job.get("bundle_version"),
                allow_mock=True,
                algorithm_contract_mode=settings.algorithm_contract_mode,
            )
            result, _envelope = bound_public_result(result, _envelope)
            atomic_write_text(
                job_dir / "result.json",
                # Keep the durable checkpoint ASCII-safe so recovery tools on
                # Windows do not depend on the host's legacy code page.
                json.dumps(result, ensure_ascii=True, allow_nan=False),
            )
            if _envelope.get("fail_job"):
                terminal = {
                    "status": "failed", "result": result,
                    "error": str(_envelope.get("admit_reason") or "not_admitted"),
                    "message": "Mock preview result not returnable",
                }
            else:
                terminal = {
                    "status": "succeeded", "result": result, "error": None,
                    "message": f"Mock preview (X02 unavailable: {e})",
                }
        else:
            terminal = {
                "status": "failed", "result": None,
                "error": str(e), "message": "Cloud processing failed",
            }
    _commit_terminal_job(job, job_dir, **terminal)


def _preview_has_no_memories(result: dict[str, Any]) -> bool:
    chapters = result.get("chapters") or []
    ahas = result.get("ahas") or []
    if chapters or ahas:
        return False
    delivery = str(result.get("delivery_state") or "")
    semantic = str(result.get("semantic_day_state") or "")
    if delivery in ("NO_GROUNDED_MEMORY",) or semantic in ("EMPTY_DAY",):
        return True
    outcomes = result.get("selected_memory_outcomes") or []
    return len(outcomes) == 0


def main() -> None:
    import uvicorn

    host = os.environ.get("DEV_LITE_HOST", "0.0.0.0")
    port = int(os.environ.get("DEV_LITE_PORT", "8790"))
    print(
        f"Dev Lite BFF on http://{host}:{port} · lab_auth={settings.allow_lab_auth} · "
        f"X02={settings.x02_base_url} · expose_otp={settings.expose_otp_in_response}",
        flush=True,
    )
    uvicorn.run(
        "dev_lite.app:app",
        host=host,
        port=port,
        reload=False,
        app_dir=str(ROOT.parent),
    )


if __name__ == "__main__":
    main()
