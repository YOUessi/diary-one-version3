"""Evidence semantic endpoints for production BFF (same contract as Dev Lite)."""
from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends, Request

from bff.auth import require_bearer
from shared.config import settings
from dev_lite.semantic_routes import (
    SemanticRouteRequest,
    semantic_analyze_form,
    semantic_route as semantic_route_shared,
)

router = APIRouter(dependencies=[Depends(require_bearer)])


@router.post("/v1/evidence/semantic-route")
async def semantic_route(body: SemanticRouteRequest) -> dict[str, Any]:
    return await semantic_route_shared(body)


@router.post("/v1/evidence/semantic-analyze")
async def semantic_analyze_multipart(request: Request) -> dict[str, Any]:
    production_app = bool(getattr(
        getattr(getattr(request, "app", None), "state", None), "production_bff", False,
    ))
    distributed = production_app and settings.app_environment.strip().lower() == "production"
    return await semantic_analyze_form(request, distributed=distributed)
