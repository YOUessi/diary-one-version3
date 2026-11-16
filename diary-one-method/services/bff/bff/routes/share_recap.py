"""Daily Recap render — same contract as Dev Lite."""
from __future__ import annotations

import math
import asyncio
import logging
import shutil
import subprocess
import uuid
from pathlib import Path
from typing import Any

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Request
from fastapi.responses import Response
from starlette.concurrency import run_in_threadpool

from bff.auth import require_bearer
from shared.recap_audio import read_audio_uploads, mux_original_audio
from shared.recap_render import ffmpeg_available, render_slideshow_mp4
from shared.share_inputs import unique_fields, bounded_field, image_upload, validate_image
from shared.config import settings
from shared.database_admission import DatabaseAdmissionLease, DatabaseAdmissionStore

router = APIRouter(prefix="/v1/share", dependencies=[Depends(require_bearer)])
logger = logging.getLogger(__name__)

DATA = Path(__file__).resolve().parents[2] / "data" / "recap_videos"
_render_slot = asyncio.Semaphore(1)
_render_admission = DatabaseAdmissionStore()
RECAP_QUEUE_TIMEOUT_SECONDS = 5.0
RECAP_GLOBAL_LIMIT = 1


class RecapBusyError(RuntimeError):
    pass


async def _drained_thread_call(function, *args, **kwargs):
    """Do not delete transient inputs while an uncancellable thread uses them."""
    task = asyncio.create_task(run_in_threadpool(function, *args, **kwargs))
    try:
        return await asyncio.shield(task)
    except asyncio.CancelledError:
        try:
            await task
        except Exception:  # The original request cancellation remains primary.
            pass
        raise


async def _render_with_audio(paths, out, clips, *, fps, slide_duration, slide_count):
    # Bound ffmpeg CPU work per API process; native recap jobs must not starve
    # the login/upload endpoints on the existing small CPU server.
    await _acquire_render_slot()
    try:
        return await _render_with_audio_locked(
            paths, out, clips, fps=fps, slide_duration=slide_duration,
            slide_count=slide_count,
        )
    finally:
        _render_slot.release()


async def _acquire_render_slot() -> None:
    try:
        await asyncio.wait_for(_render_slot.acquire(), timeout=RECAP_QUEUE_TIMEOUT_SECONDS)
    except TimeoutError as exc:
        raise RecapBusyError("recap_render_busy") from exc


async def _render_with_audio_locked(paths, out, clips, *, fps, slide_duration, slide_count):
    await _drained_thread_call(render_slideshow_mp4, paths, out,
        fps=fps, slide_duration_sec=slide_duration, crossfade_sec=0)
    return await _drained_thread_call(
        mux_original_audio, out, clips, count=slide_count, duration=slide_duration,
    )


async def _form_bytes(part: Any) -> bytes:
    if part is None:
        return b""
    if hasattr(part, "read"):
        return await part.read()
    return str(part).encode("utf-8")


def _cleanup_work_dir(work_dir: Path) -> None:
    shutil.rmtree(work_dir, ignore_errors=True)


async def _validated_plan(form):
    unique_fields(form)
    try:
        slide_count = int((await bounded_field(form.get("slide_count"), 64)).decode("utf-8").strip() or "0")
        fps = int((await bounded_field(form.get("fps"), 64)).decode("utf-8").strip() or "24")
        slide_duration = float((await bounded_field(form.get("slide_duration_sec"), 64)).decode("utf-8").strip() or "2.5")
    except (ValueError, UnicodeError):
        raise HTTPException(400, "invalid_recap_timeline")
    if not 1 <= slide_count <= 30:
        raise HTTPException(400, "slide_count required (1..30)")
    if not math.isfinite(slide_duration):
        raise HTTPException(400, "invalid_slide_duration")
    slide_duration = max(0.8, min(slide_duration, 10.0))
    # Preserve the old maximum render work (8 * 10s) on the small CPU host.
    if slide_count * slide_duration > 80:
        raise HTTPException(400, "recap_timeline_too_long")
    allowed = {"slide_count", "fps", "slide_duration_sec"} | {
        f"{prefix}_{i}" for i in range(slide_count) for prefix in ("slide", "audio", "audio_start")}
    if set(form) - allowed:
        raise HTTPException(400, "unexpected_recap_fields")
    if any(f"audio_start_{i}" in form and f"audio_{i}" not in form for i in range(slide_count)):
        raise HTTPException(400, "audio_start_without_audio")
    # Decode images before writing user material or occupying an ffmpeg slot.
    slides = []
    image_bytes = 0
    for i in range(slide_count):
        data = await image_upload(form, f"slide_{i}", 12 * 1024 * 1024)
        image_bytes += len(data)
        if image_bytes > 32 * 1024 * 1024:
            raise HTTPException(413, "recap_images_too_large")
        await run_in_threadpool(validate_image, data)
        slides.append(data)
    return slides, max(1, min(fps, 60)), max(0.8, min(slide_duration, 10.0))


@router.post("/daily-recap/render")
async def render_daily_recap(request: Request, background_tasks: BackgroundTasks) -> Response:
    if not ffmpeg_available():
        raise HTTPException(503, "ffmpeg_not_installed")
    try:
        await _acquire_render_slot()
    except RecapBusyError as exc:
        raise HTTPException(429, "recap_render_busy", headers={"Retry-After": "5"}) from exc
    lease: DatabaseAdmissionLease | None = None
    try:
        lease = await _acquire_global_render_slot(request)
        return await _render_daily_recap_locked(request, background_tasks)
    finally:
        if lease is not None:
            try:
                await lease.release()
            except Exception:
                # The bounded TTL reclaims it without corrupting a completed MP4.
                logger.exception("Global recap render lease release failed")
        _render_slot.release()


async def _acquire_global_render_slot(request: Request) -> DatabaseAdmissionLease | None:
    production_app = bool(getattr(
        getattr(getattr(request, "app", None), "state", None), "production_bff", False,
    ))
    if not production_app or settings.app_environment.strip().lower() != "production":
        return None
    try:
        lease = await _render_admission.acquire("daily_recap_render", limit=RECAP_GLOBAL_LIMIT)
    except Exception as exc:
        raise HTTPException(503, "recap_render_admission_unavailable") from exc
    if lease is None:
        raise HTTPException(429, "recap_render_busy", headers={"Retry-After": "5"})
    return lease


async def _render_daily_recap_locked(
    request: Request, background_tasks: BackgroundTasks,
) -> Response:
    # Context ownership closes spooled files on success, validation failure and
    # cancellation. Thirty images plus thirty optional original-sound clips.
    async with request.form(max_files=60, max_fields=33) as form:
        slides, fps, slide_duration = await _validated_plan(form)
        DATA.mkdir(parents=True, exist_ok=True)
        work_dir = DATA / str(uuid.uuid4())
        work_dir.mkdir()
        try:
            paths = []
            for i, blob in enumerate(slides):
                path = work_dir / f"in_{i:03d}.jpg"
                path.write_bytes(blob)
                paths.append(path)
            clips = await read_audio_uploads(form, work_dir, len(slides))
            out = work_dir / "recap.mp4"
            has_audio = await _render_with_audio_locked(paths, out, clips, fps=fps,
                slide_duration=slide_duration, slide_count=len(slides))
            if not out.is_file() or not 0 < out.stat().st_size <= 64 * 1024 * 1024:
                raise HTTPException(502, "invalid_recap_output")
            content = out.read_bytes()
        except ValueError as exc:
            raise HTTPException(400, "invalid_recap_media") from exc
        except (RuntimeError, OSError, subprocess.TimeoutExpired) as exc:
            raise HTTPException(503, "recap_render_failed_retry") from exc
        finally:
            # No user material remains after a response write fails. Source
            # images/audio are transient, not an undeclared cloud backup.
            _cleanup_work_dir(work_dir)
    return Response(content=content, media_type="video/mp4",
        headers={"X-Recap-Has-Audio": str(has_audio).lower(), "Cache-Control": "no-store"})
