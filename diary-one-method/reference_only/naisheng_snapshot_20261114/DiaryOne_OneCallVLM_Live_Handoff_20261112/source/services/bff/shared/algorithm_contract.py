"""Select and verify the algorithm contract used by this handoff.

The OneCall delivery defaults to its Direct VLM contract.  A deployment may
explicitly select the newer native V08 product editor without weakening either
contract or accepting an arbitrary research health response.
"""
from __future__ import annotations

from shared.direct_result_contract import SCHEMA_VERSION as DIRECT_SCHEMA
from shared.native_algorithm_contract import (
    POLICY as NATIVE_POLICY,
    PREVIEW_PATH,
    REVISION as NATIVE_REVISION,
    SCHEMA as NATIVE_SCHEMA,
)

DIRECT_MODE = "direct_vlm"
NATIVE_MODE = "native_v08"
DIRECT_POLICY = "DIRECT_VLM_GLOBAL_EDITOR_V01"
DIRECT_REVISION = "DIRECT_VLM_V01"
SUPPORTED_MODES = frozenset((DIRECT_MODE, NATIVE_MODE))


def normalize_mode(value: str | None) -> str:
    mode = str(value or DIRECT_MODE).strip().lower()
    if mode not in SUPPORTED_MODES:
        raise ValueError("algorithm_contract_mode must be direct_vlm or native_v08")
    return mode


def expected_contract(mode: str | None) -> tuple[str, str, str]:
    if normalize_mode(mode) == DIRECT_MODE:
        return DIRECT_SCHEMA, DIRECT_POLICY, DIRECT_REVISION
    return NATIVE_SCHEMA, NATIVE_POLICY, NATIVE_REVISION


def supports_algorithm(body: object, mode: str | None) -> bool:
    if not isinstance(body, dict) or body.get("modelReady") is not True:
        return False
    schema, policy, revision = expected_contract(mode)
    return (
        body.get("schemaVersion") == schema
        and body.get("editorPolicy") == policy
        and body.get("editorRevision") == revision
        and body.get("previewPath") == PREVIEW_PATH
    )

