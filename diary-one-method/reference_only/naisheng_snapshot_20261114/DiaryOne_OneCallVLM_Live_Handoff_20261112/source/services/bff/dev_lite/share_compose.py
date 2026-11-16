"""Collage + illustrated still-image render for Expo Go (Pillow on PC)."""
from __future__ import annotations

import shutil
import uuid
from pathlib import Path
from typing import Any

from fastapi import APIRouter, BackgroundTasks, HTTPException, Request
from fastapi.responses import Response

from bff.routes.share_compose import (
    render_collage as production_render_collage,
    render_illustrated as production_render_illustrated,
)

router = APIRouter()
ROOT = Path(__file__).resolve().parent
WORK_ROOT = ROOT / "data" / "share_stills"


async def _form_bytes(part: Any) -> bytes:
    if part is None:
        return b""
    if hasattr(part, "read"):
        return await part.read()
    return str(part).encode("utf-8")


def _cleanup(work_dir: Path) -> None:
    shutil.rmtree(work_dir, ignore_errors=True)


@router.post("/v1/share/collage/render")
async def render_collage(request: Request, background_tasks: BackgroundTasks) -> Response:
    return await production_render_collage(request, background_tasks)


@router.post("/v1/share/illustrated/render")
async def render_illustrated(request: Request, background_tasks: BackgroundTasks) -> Response:
    return await production_render_illustrated(request, background_tasks)
