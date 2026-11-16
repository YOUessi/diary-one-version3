"""Exhaustive decisions for the frozen nexleap-1029-main network surfaces."""
from __future__ import annotations

import json
import re
from pathlib import Path

from dev_lite import semantic_routes
from shared.integration_inventory import MANIFEST, public_routes


def _frontend_root() -> Path:
    repository_root = Path(__file__).resolve().parents[4]
    candidates = (repository_root, repository_root / "diary-one-version4.0")
    for candidate in candidates:
        if ((candidate / "nexleap-1029-main").is_dir()
                and (candidate / "nexleap-native-integrated").is_dir()):
            return candidate
    raise RuntimeError("final frontend baseline and integrated source were not found")


ROOT = _frontend_root()
BASELINE = ROOT / "nexleap-1029-main"
INTEGRATED = ROOT / "nexleap-native-integrated"


def inventory() -> dict:
    return json.loads(MANIFEST.read_text(encoding="utf-8"))


def test_formal_product_routes_are_all_implemented_and_decided():
    document = inventory()
    formal = document["formal_frontend_alignment"]
    assert formal["baseline"] == "nexleap-1029-main"
    assert set(formal["product_network_routes"]) == set(document["bff"]) == set(public_routes())
    assert formal["product_entry"].startswith("DiaryOneNativeIntegrated")
    assert (INTEGRATED / "DiaryOneProductIntegration/V4NativeRuntime.swift").is_file()


def test_every_final_frontend_internal_job_protocol_route_has_an_explicit_disposition():
    source = (BASELINE / "DiaryOneProductIntegration/JobServiceClient.swift").read_text(encoding="utf-8")
    expected = {
        "GET /v1/service-info",
        "POST /v1/jobs",
        "GET /v1/attempts/{client_attempt_id}",
        "GET /v1/jobs/{job_id}",
        "GET /v1/jobs/{job_id}/result",
        "POST /v1/attempts/{client_attempt_id}/cancel",
    }
    decisions = inventory()["formal_frontend_alignment"]["internal_debug_protocols_not_in_product_entry"]
    assert set(decisions) == expected
    for literal in ("v1/service-info", "v1/jobs", "v1/attempts/", "/result", "/cancel"):
        assert literal in source
    assert all(isinstance(value, str) and value.strip() for value in decisions.values())


def test_all_non_network_frontend_capability_groups_have_a_storage_or_external_decision():
    formal = inventory()["formal_frontend_alignment"]
    local = formal["local_only_capabilities"]
    external = formal["external_prerequisites_not_backend_code"]
    assert set(local) == {
        "photo_import_and_original_ledger", "chapter_search",
        "chapter_notes_feedback_and_stars", "display_language_and_notification_preferences",
        "detail_media_playback_and_live_derivatives", "system_share_and_save_to_photos",
        "profile_name_and_avatar",
    }
    assert set(external) == {
        "apple_google_sign_in", "hardware_pairing_and_sync", "push_notifications",
        "privacy_terms", "ios_release",
    }
    assert all(value for value in [*local.values(), *external.values()])


def test_product_route_inventory_is_extracted_from_actual_v4_swift_call_sites():
    files = (
        "V4BFFClient.swift",
        "V4BackendServices.swift",
        "V4DailyRecapService.swift",
        "V4NativeRuntime.swift",
    )
    source = "\n".join(
        (INTEGRATED / "DiaryOneProductIntegration" / name).read_text(encoding="utf-8")
        for name in files
    )
    actual = set(re.findall(r'path:\s*"([^"]+)"', source))
    if "v1/jobs/" in actual:
        actual.remove("v1/jobs/")
        actual.add("v1/jobs/{job_id}")
    expected = {
        route.split(" ", 1)[1].lstrip("/")
        for route in inventory()["formal_frontend_alignment"]["product_network_routes"]
    }
    assert actual == expected


def test_semantic_analysis_output_matches_native_decoder_dimensions_and_nonzero_rule():
    source = (INTEGRATED / "DiaryOneProductIntegration/V4BackendServices.swift").read_text(encoding="utf-8")
    assert "row.vector.count == 512" in source
    assert "row.vector.contains(where: { $0 != 0 })" in source
    assert semantic_routes.SEMANTIC_VECTOR_DIMENSIONS == 512
