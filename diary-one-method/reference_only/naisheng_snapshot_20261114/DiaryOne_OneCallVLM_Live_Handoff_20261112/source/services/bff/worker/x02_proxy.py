import json
from pathlib import Path

import httpx

from shared.config import settings
from shared.algorithm_transport import (
    ALGORITHM_HEALTH_TIMEOUT,
    ALGORITHM_PREVIEW_TIMEOUT,
    MAX_ALGORITHM_HEALTH_BYTES,
    MAX_ALGORITHM_RESULT_BYTES,
    algorithm_client,
    bounded_json_request,
)
from shared.visual_features import FEATURE_FILE, FEATURE_FIELD, contained_file
from shared.upload_capacity import supports_capacity
from shared.algorithm_contract import PREVIEW_PATH, supports_algorithm


async def run_x02_preview(bundle_dir: Path, manifest_path: Path) -> dict:
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    base = settings.x02_base_url.rstrip("/")
    headers = {"Accept": "application/json"}
    if settings.x02_token:
        headers["Authorization"] = f"Bearer {settings.x02_token}"

    async with algorithm_client() as client:
        health_json = await bounded_json_request(
            client,
            "GET",
            f"{base}/health",
            headers=headers,
            timeout=ALGORITHM_HEALTH_TIMEOUT,
            max_bytes=MAX_ALGORITHM_HEALTH_BYTES,
            error_prefix="X02Health",
        )
        if not isinstance(health_json, dict) or health_json.get("modelReady") is not True:
            raise RuntimeError(
                "X02ModelNotReady: DashScope/qwen adapter not ready — set DASHSCOPE_API_KEY on the X02 host"
            )
        assets = manifest.get('assets') or []
        frame_count = sum(len(asset.get('frames') or []) for asset in assets)
        feature_file = contained_file(bundle_dir, FEATURE_FILE)
        feature_bytes = feature_file.stat().st_size if feature_file.exists() else 0
        if len(assets) > 128 or frame_count > 128 or feature_bytes > 2 * 1024 * 1024:
            # Old algorithm deployments share the V08 editor name but still
            # reject expanded feature packets. Fail before sending pixels.
            limits = health_json.get('uploadCapacity')
            required = {'max_assets': len(assets), 'max_frames': frame_count,
                        'max_windows': sum(asset.get('evidence_window_count', 1) for asset in assets),
                        'max_feature_bytes': feature_bytes}
            if not supports_capacity(limits, required):
                raise RuntimeError('X02CapacityMismatch: deploy the matching expanded-upload algorithm')
        if not supports_algorithm(health_json, settings.algorithm_contract_mode):
            raise RuntimeError(
                'X02ContractMismatch: deploy the algorithm revision selected by '
                'ALGORITHM_CONTRACT_MODE'
            )
        # Do not let an old or misconfigured health response route a native
        # task to a legacy preview or research sidecar that can incur model work.
        url = f"{base}{PREVIEW_PATH}"

        files: list[tuple[str, tuple[str, bytes, str]]] = []
        files.append(
            (
                "manifest",
                ("bundle.json", manifest_path.read_bytes(), "application/json"),
            )
        )

        profile_path = bundle_dir / "app_client_profile.json"
        if profile_path.exists():
            files.append(
                (
                    "app_client_profile",
                    (
                        "app_client_profile.json",
                        profile_path.read_bytes(),
                        "application/json",
                    ),
                )
            )

        attached: set[str] = set()
        feature_path = contained_file(bundle_dir, FEATURE_FILE)
        if feature_path.exists():
            files.append((FEATURE_FIELD, (FEATURE_FILE, feature_path.read_bytes(), 'application/json')))
        for asset in manifest.get("assets") or []:
            for frame in asset.get("frames") or []:
                frame_id = str(frame.get("frame_id") or "")
                rel = str(frame.get("relative_path") or "")
                if not frame_id:
                    continue
                candidates = []
                if rel:
                    candidates.append(contained_file(bundle_dir, rel))
                candidates.append(contained_file(bundle_dir, f"frames/{frame_id}.jpg"))
                local = next((path for path in candidates if path.exists()), None)
                if local is None:
                    raise FileNotFoundError(f"Evidence frame missing for {frame_id}")
                files.append((frame_id, (local.name, local.read_bytes(), "image/jpeg")))
                attached.add(frame_id)

        if not attached:
            raise FileNotFoundError("No Evidence frames found to send to X02")

        return await bounded_json_request(
            client,
            "POST",
            url,
            headers=headers,
            files=files,
            timeout=ALGORITHM_PREVIEW_TIMEOUT,
            max_bytes=MAX_ALGORITHM_RESULT_BYTES,
            error_prefix="X02Result",
        )
