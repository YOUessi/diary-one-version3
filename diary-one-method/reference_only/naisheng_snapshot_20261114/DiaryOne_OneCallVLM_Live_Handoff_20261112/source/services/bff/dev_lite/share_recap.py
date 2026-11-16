"""Daily Recap video render for Expo Go (requires ffmpeg on PC)."""
from __future__ import annotations

import math
import shutil
import subprocess
import uuid
from pathlib import Path
from typing import Any

from fastapi import APIRouter, BackgroundTasks, HTTPException, Request
from fastapi.responses import Response
from starlette.concurrency import run_in_threadpool

from shared.recap_audio import read_audio_uploads, mux_original_audio
from shared.recap_render import ffmpeg_available, render_slideshow_mp4
from bff.routes.share_recap import (
    RecapBusyError,
    _acquire_render_slot,
    _render_slot,
    _render_with_audio,
    _render_with_audio_locked,
    _validated_plan,
)

router = APIRouter()
ROOT = Path(__file__).resolve().parent
RECAP_DIR = ROOT / "data" / "recap_videos"


async def _form_bytes(part: Any) -> bytes:
    if part is None:
        return b""
    if hasattr(part, "read"):
        return await part.read()
    return str(part).encode("utf-8")


def _cleanup_work_dir(work_dir: Path) -> None:
    shutil.rmtree(work_dir, ignore_errors=True)


@router.post("/v1/share/daily-recap/render")
async def render_daily_recap(
    request: Request,
    background_tasks: BackgroundTasks,
) -> Response:
    if not ffmpeg_available():
        raise HTTPException(
            status_code=503,
            detail="ffmpeg_not_installed: install ffmpeg and add to PATH (see docs/DAILY_RECAP_VIDEO.md)",
        )
    try:
        await _acquire_render_slot()
    except RecapBusyError as exc:
        raise HTTPException(429, "recap_render_busy", headers={"Retry-After": "5"}) from exc
    try:
        return await _render_daily_recap_locked(request, background_tasks)
    finally:
        _render_slot.release()


async def _render_daily_recap_locked(
    request: Request,
    background_tasks: BackgroundTasks,
) -> Response:

    async with request.form(max_files=60, max_fields=33) as form:
        slides, fps, slide_duration = await _validated_plan(form)
        RECAP_DIR.mkdir(parents=True, exist_ok=True)
        work_dir = RECAP_DIR / str(uuid.uuid4())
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
            _cleanup_work_dir(work_dir)
    return Response(content=content, media_type="video/mp4",
        headers={"X-Recap-Has-Audio": str(has_audio).lower(), "Cache-Control": "no-store"})
