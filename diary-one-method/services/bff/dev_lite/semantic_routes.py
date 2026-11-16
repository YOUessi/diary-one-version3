"""
Dev Lite evidence semantic endpoints.

- POST /v1/evidence/semantic-analyze — JPEG probes → vectors + labels
    Windows: MobileCLIP via diary_one_app_evidence_v0_2_dev8_mobileclip_router
    when DIARY_ONE_MOBILECLIP_CHECKPOINT is set
- POST /v1/evidence/semantic-route — stateless audit echo (routing authority stays on phone TS)
"""
from __future__ import annotations

import json
import asyncio
import logging
import math
import platform
import sys
from pathlib import Path
from typing import Annotated, Any

from fastapi import APIRouter, HTTPException, UploadFile, Request
from pydantic import BaseModel, Field, FiniteFloat, StringConstraints
from starlette.concurrency import run_in_threadpool
from shared.share_inputs import unique_fields, validate_image
from shared.database_admission import DatabaseAdmissionLease, DatabaseAdmissionStore

from dev_lite.mobileclip_backend import (
    analyze_jpeg_bytes,
    ensure_reference_on_path,
    get_embedder,
    mobileclip_status,
)

router = APIRouter(prefix="/v1/evidence", tags=["evidence"])
MAX_PROBES = 16
MAX_PROBE_BYTES = 8 * 1024 * 1024
MAX_BATCH_BYTES = 32 * 1024 * 1024
SEMANTIC_VECTOR_DIMENSIONS = 512
_ANALYZE_LOCK = asyncio.Semaphore(1)
_SEMANTIC_ADMISSION = DatabaseAdmissionStore()
ANALYZE_QUEUE_TIMEOUT_SECONDS = 5.0
logger = logging.getLogger(__name__)

EVIDENCE_ROUTER_ROOT = Path(__file__).resolve().parents[2] / "evidence-router"


class SemanticClassificationIn(BaseModel):
    identifier: str = Field(min_length=1, max_length=128)
    confidence: FiniteFloat = Field(ge=0.0, le=1.0)


class SemanticProbeIn(BaseModel):
    requested_ms: int = Field(default=0, ge=0, le=86_400_000)
    actual_pts_ms: int = Field(default=0, ge=0, le=86_400_000)
    vector: list[FiniteFloat] = Field(min_length=1, max_length=4096)
    classifications: list[SemanticClassificationIn] = Field(default_factory=list, max_length=32)
    mean_luma: FiniteFloat | None = None
    dark_pixel_ratio: FiniteFloat | None = None
    sharpness: FiniteFloat | None = None
    eligible_for_selection: bool = True
    quality_reason_codes: list[Annotated[str, StringConstraints(min_length=1, max_length=128)]] = Field(
        default_factory=list, max_length=32,
    )


class SemanticRouteRequest(BaseModel):
    duration_ms: int = Field(gt=0, le=86_400_000)
    profile_id: str = Field(default="APPLE_VISION_SEMANTIC_GATE_V07", min_length=1, max_length=128)
    model_id: str = Field(default="APPLE_VISION_FEATURE_PRINT_REVISION_2", min_length=1, max_length=128)
    analyzer_degraded: bool = False
    probes: list[SemanticProbeIn] = Field(min_length=1, max_length=128)


def _try_import_reference_router() -> Any | None:
    ensure_reference_on_path()
    try:
        from diary_one_app.engine.semantic import SemanticProbeEngine  # type: ignore

        return SemanticProbeEngine
    except Exception:
        return None


@router.post("/semantic-route")
async def semantic_route(body: SemanticRouteRequest) -> dict[str, Any]:
    """Stateless audit: echoes probe count; authoritative routing runs on device TS."""
    profile_path = EVIDENCE_ROUTER_ROOT / "semantic_profile_defaults.json"
    profile_defaults: dict[str, Any] = {}
    if profile_path.is_file():
        profile_defaults = json.loads(profile_path.read_text(encoding="utf-8"))
    reference = _try_import_reference_router()
    mc = mobileclip_status()
    return {
        "ok": True,
        "platform": platform.system(),
        "python": sys.version.split()[0],
        "probe_count": len(body.probes),
        "model_id": body.model_id,
        "analyzer_degraded": body.analyzer_degraded,
        "profile_id": body.profile_id,
        "profile_defaults_keys": list(profile_defaults.keys()),
        "reference_router_importable": reference is not None,
        "mobileclip": mc,
        "message": (
            "Authoritative semantic routing runs in apps/mobile TypeScript. "
            "On Windows, probe embeddings come from MobileCLIP via "
            "POST /v1/evidence/semantic-analyze when the checkpoint is configured."
        ),
        "target_frame_hint": min(10, max(1, len(body.probes))),
    }


async def semantic_analyze_form(
    request: Request,
    *,
    distributed: bool = False,
) -> dict[str, Any]:
    # Acquire before Starlette parses/spools the multipart body. A saturated
    # model process must reject the request without consuming probe storage.
    await _acquire_analyzer()
    lease: DatabaseAdmissionLease | None = None
    try:
        if distributed:
            lease = await _acquire_global_analyzer()
        async with request.form(max_files=MAX_PROBES, max_fields=1) as form:
            unique_fields(form)
            # Numeric, contiguous positions retain the caller's actual frame order.
            if not form or set(form) != {f'probe_{i}' for i in range(len(form))}:
                raise HTTPException(400, 'invalid_probe_fields')
            files = [form[f'probe_{i}'] for i in range(len(form))]
            if any(not hasattr(part, 'read') for part in files):
                raise HTTPException(400, 'probe_file_required')
            return await _semantic_analyze_locked(files)
    finally:
        if lease is not None:
            try:
                await lease.release()
            except Exception:
                logger.exception("Global semantic analyzer lease release failed")
        _ANALYZE_LOCK.release()


async def semantic_analyze_batch(files: list[UploadFile]) -> dict[str, Any]:
    if not 1 <= len(files) <= MAX_PROBES:
        raise HTTPException(400, 'probe_count_required_1_to_16')
    await _acquire_analyzer()
    try:
        return await _semantic_analyze_locked(files)
    finally:
        _ANALYZE_LOCK.release()


async def _acquire_analyzer() -> None:
    try:
        await asyncio.wait_for(_ANALYZE_LOCK.acquire(), timeout=ANALYZE_QUEUE_TIMEOUT_SECONDS)
    except TimeoutError as exc:
        raise HTTPException(429, 'semantic_analyzer_busy', headers={'Retry-After': '5'}) from exc


async def _acquire_global_analyzer() -> DatabaseAdmissionLease:
    try:
        lease = await _SEMANTIC_ADMISSION.acquire('semantic_analyzer', limit=1)
    except Exception as exc:
        raise HTTPException(503, 'semantic_admission_unavailable') from exc
    if lease is None:
        raise HTTPException(429, 'semantic_analyzer_busy', headers={'Retry-After': '5'})
    return lease


async def _semantic_analyze_locked(files: list[UploadFile]) -> dict[str, Any]:
    if not 1 <= len(files) <= MAX_PROBES:
        raise HTTPException(400, 'probe_count_required_1_to_16')
    blobs, total = [], 0
    for part in files:
        raw = await part.read(MAX_PROBE_BYTES + 1)
        total += len(raw)
        if len(raw) > MAX_PROBE_BYTES or total > MAX_BATCH_BYTES:
            raise HTTPException(413, 'semantic_probe_too_large')
        if not raw.startswith(b'\xff\xd8'):
            raise HTTPException(400, 'invalid_probe_jpeg')
        await _drained_thread_call(validate_image, raw)
        blobs.append(raw)
    # Serialize model initialization/inference within one API process; do
    # not execute CPU model loading or prediction on the request thread.
    try:
        embedder = await _drained_thread_call(get_embedder)
    except Exception as exc:
        raise HTTPException(503, 'semantic_analyzer_unavailable') from exc
    if embedder is None:
        raise HTTPException(501, 'semantic_analyzer_unavailable')
    try:
        result = await _drained_thread_call(analyze_jpeg_bytes, blobs)
        return _validated_semantic_result(result, len(blobs))
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(500, 'semantic_analysis_failed') from exc


async def _drained_thread_call(function, *args):
    task = asyncio.create_task(run_in_threadpool(function, *args))
    try:
        return await asyncio.shield(task)
    except asyncio.CancelledError:
        try:
            await task
        except Exception:
            pass
        raise


def _finite_number(value: Any) -> bool:
    return type(value) in (int, float) and math.isfinite(float(value))


def _validated_semantic_result(value: Any, expected: int) -> dict[str, Any]:
    if not isinstance(value, dict):
        raise ValueError('semantic_result_object_required')
    model = value.get('modelId')
    results = value.get('results')
    if not isinstance(model, str) or not 1 <= len(model) <= 128:
        raise ValueError('semantic_model_id_invalid')
    if not isinstance(value.get('degraded'), bool):
        raise ValueError('semantic_degraded_invalid')
    if not isinstance(results, list) or len(results) != expected:
        raise ValueError('semantic_result_count_mismatch')
    for result in results:
        if not isinstance(result, dict):
            raise ValueError('semantic_result_invalid')
        vector = result.get('vector')
        classifications = result.get('classifications', [])
        if (not isinstance(vector, list) or len(vector) != SEMANTIC_VECTOR_DIMENSIONS
                or not all(_finite_number(item) for item in vector)
                or not any(float(item) != 0.0 for item in vector)):
            raise ValueError('semantic_vector_invalid')
        if not isinstance(classifications, list) or len(classifications) > 32:
            raise ValueError('semantic_classifications_invalid')
        for item in classifications:
            if (not isinstance(item, dict)
                    or not isinstance(item.get('identifier'), str)
                    or not 1 <= len(item['identifier']) <= 128
                    or not _finite_number(item.get('confidence'))
                    or not 0 <= float(item['confidence']) <= 1):
                raise ValueError('semantic_classification_invalid')
    return value
