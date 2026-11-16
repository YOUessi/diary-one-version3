"""Collage + illustrated still-image render — production BFF (same as Dev Lite)."""
from __future__ import annotations

import asyncio
import logging
import shutil
import uuid
from pathlib import Path
from typing import Any

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Request
from fastapi.responses import Response
from starlette.concurrency import run_in_threadpool

from bff.auth import require_bearer
from shared.share_compose import compose_collage
from shared.illustration_provider import generate_illustration, IllustrationError, MAX_IMAGE_BYTES
from shared.share_inputs import unique_fields, bounded_field, image_upload, validate_image
from shared.config import settings
from shared.database_admission import DatabaseAdmissionLease, DatabaseAdmissionStore

router = APIRouter(prefix="/v1/share", dependencies=[Depends(require_bearer)])
logger = logging.getLogger(__name__)
WORK_ROOT = Path(__file__).resolve().parents[2] / "data" / "share_stills"
_compose_slots = asyncio.Semaphore(2)
_compose_admission = DatabaseAdmissionStore()
COMPOSE_QUEUE_TIMEOUT_SECONDS = 5.0
COMPOSE_GLOBAL_LIMIT = 2


class ShareComposeBusyError(RuntimeError):
    pass


async def _form_bytes(part: Any) -> bytes:
    if part is None:
        return b""
    if hasattr(part, "read"):
        return await part.read()
    return str(part).encode("utf-8")


def _cleanup(work_dir: Path) -> None:
    shutil.rmtree(work_dir, ignore_errors=True)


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


async def _local_image_work(function, *args):
    await _acquire_compose_slot()
    try:
        return await _drained_thread_call(function, *args)
    finally:
        _compose_slots.release()


async def _acquire_compose_slot() -> None:
    try:
        await asyncio.wait_for(_compose_slots.acquire(), timeout=COMPOSE_QUEUE_TIMEOUT_SECONDS)
    except TimeoutError as exc:
        raise ShareComposeBusyError("share_compose_busy") from exc


def _validated_collage(images: list[bytes]) -> bytes:
    for image in images:
        validate_image(image)
    return compose_collage(images)


def _stage_output(jpeg: bytes, background_tasks: BackgroundTasks) -> None:
    work_dir = WORK_ROOT / str(uuid.uuid4())
    try:
        work_dir.mkdir(parents=True, exist_ok=False)
        (work_dir / "out.jpg").write_bytes(jpeg)
    except OSError as exc:
        _cleanup(work_dir)
        raise HTTPException(503, "share_output_stage_failed") from exc
    background_tasks.add_task(_cleanup, work_dir)


@router.post("/collage/render")
async def render_collage(request: Request, background_tasks: BackgroundTasks) -> Response:
    try:
        await _acquire_compose_slot()
    except ShareComposeBusyError as exc:
        raise HTTPException(429, "share_compose_busy", headers={"Retry-After": "5"}) from exc
    lease: DatabaseAdmissionLease | None = None
    try:
        lease = await _acquire_global_compose_slot(request)
        return await _render_collage_locked(request, background_tasks)
    finally:
        if lease is not None:
            try:
                await lease.release()
            except Exception:
                logger.exception("Global share compose lease release failed")
        _compose_slots.release()


async def _render_collage_locked(
    request: Request, background_tasks: BackgroundTasks,
) -> Response:
    async with request.form(max_files=4, max_fields=8) as form:
        unique_fields(form)
        try:
            image_count = int((await bounded_field(form.get('image_count'))).decode('utf-8'))
        except (ValueError, UnicodeError):
            raise HTTPException(400, 'image_count required (1..4)')
        if not 1 <= image_count <= 4:
            raise HTTPException(400, 'image_count required (1..4)')
        if set(form) != {'image_count'} | {f'image_{i}' for i in range(image_count)}:
            raise HTTPException(400, 'unexpected_collage_fields')
        images = [await image_upload(form, f'image_{i}', MAX_IMAGE_BYTES) for i in range(image_count)]
    jpeg = await _drained_thread_call(_validated_collage, images)
    _stage_output(jpeg, background_tasks)
    return Response(content=jpeg, media_type="image/jpeg")


@router.post("/illustrated/render")
async def render_illustrated(request: Request, background_tasks: BackgroundTasks) -> Response:
    try:
        await _acquire_compose_slot()
    except ShareComposeBusyError as exc:
        raise HTTPException(429, "share_compose_busy", headers={"Retry-After": "5"}) from exc
    lease: DatabaseAdmissionLease | None = None
    try:
        lease = await _acquire_global_compose_slot(request)
        return await _render_illustrated_locked(request, background_tasks)
    finally:
        if lease is not None:
            try:
                await lease.release()
            except Exception:
                logger.exception("Global share compose lease release failed")
        _compose_slots.release()


async def _acquire_global_compose_slot(request: Request) -> DatabaseAdmissionLease | None:
    production_app = bool(getattr(
        getattr(getattr(request, "app", None), "state", None), "production_bff", False,
    ))
    if not production_app or settings.app_environment.strip().lower() != "production":
        return None
    try:
        lease = await _compose_admission.acquire("share_image_compose", limit=COMPOSE_GLOBAL_LIMIT)
    except Exception as exc:
        raise HTTPException(503, "share_compose_admission_unavailable") from exc
    if lease is None:
        raise HTTPException(429, "share_compose_busy", headers={"Retry-After": "5"})
    return lease


async def _render_illustrated_locked(
    request: Request, background_tasks: BackgroundTasks,
) -> Response:
    async with request.form(max_files=1, max_fields=8) as form:
        unique_fields(form)
        if set(form) - {'style', 'title', 'image_0'}:
            raise HTTPException(400, 'unexpected_illustration_fields')
        try:
            style = (await bounded_field(form.get('style'), 8)).decode('utf-8').strip() or 'A'
            title = (await bounded_field(form.get('title'))).decode('utf-8').strip()
        except UnicodeError as exc:
            raise HTTPException(400, 'invalid_share_text') from exc
        if style not in ('A', 'B', 'C'):
            raise HTTPException(400, 'invalid_illustration_style')
        data = await image_upload(form, 'image_0', MAX_IMAGE_BYTES)
    await _drained_thread_call(validate_image, data)

    try:
        jpeg = await generate_illustration(data, style, title=title)
    except IllustrationError as exc:
        raise HTTPException(status_code=exc.status, detail=str(exc)) from exc

    _stage_output(jpeg, background_tasks)
    return Response(content=jpeg, media_type="image/jpeg")
