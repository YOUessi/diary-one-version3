"""BFF direct VLM admission requires actual evidence and exact input lineage."""
import copy
import hashlib
import io
import json
import uuid

import pytest
from PIL import Image

from shared.result_admit import apply_admission
from shared.direct_result_contract import validate_direct_result, SCHEMA_VERSION as DIRECT


def direct_sample(tmp_path):
    content = io.BytesIO()
    Image.new("RGB", (768, 1024), "orange").save(content, format="JPEG")
    image_bytes = content.getvalue()
    file = tmp_path / "frames" / "f000.jpg"
    file.parent.mkdir()
    file.write_bytes(image_bytes)
    sid = str(uuid.uuid4())
    source = "asset_" + str(uuid.uuid4())
    fid = "f000"
    manifest = {
        "bundle_version": "DIARY_ONE_APP_LIBRARY_BUNDLE_V05",
        "session": {"session_id": sid},
        "assets": [{
            "asset_id": source, "media_kind": "PHOTO",
            "original_duration_ms": None,
            "frames": [{
                "frame_id": fid, "relative_path": "frames/f000.jpg",
                "sha256": hashlib.sha256(image_bytes).hexdigest(),
                "width": 768, "height": 1024,
            }],
        }],
    }
    raw = json.dumps(manifest).encode()
    public_id = str(uuid.uuid5(uuid.UUID(sid), "direct_vlm_v01:C01"))
    chapter = {
        "id": public_id, "candidate_id": "C01", "title": "街区一景",
        "story": "一个阳光下的街区画面，可以看见建筑和街道。",
        "preview_story": "街区一景",
        "tags": [], "moment_ids": [], "highlights": [], "claims": [],
        "hero_frame_id": fid, "hero_asset_id": source[6:],
        "experience_frame_ids": [fid],
        "key_moments": [{"description": "清晰的建筑街区", "frame_ids": [fid]}],
        "selected_media": [{
            "asset_id": source[6:], "source_asset_id": source,
            "media_kind": "PHOTO", "role": "HERO", "representative_frame_id": fid,
            "evidence_frame_ids": [fid], "start_ms": None, "end_ms": None,
            "focus_pts_ms": None, "range_basis": "STILL_IMAGE",
        }],
        "publication_status": "STAGED_PREVIEW_VALIDATED",
    }
    result = {
        "schema_version": DIRECT, "editor_policy": "DIRECT_VLM_GLOBAL_EDITOR_V01",
        "experimental": True, "production_ready": False,
        "session_id": sid, "bundle_manifest_sha256": hashlib.sha256(raw).hexdigest(),
        "delivery_state": "READY_PRIMARY_COPY", "coverage_status": "INPUT_ALL_FRAMES_SUBMITTED",
        "unresolved_asset_ids": [], "chapters": [chapter], "ahas": [],
        "moments": [], "observations": [], "day_summary": "一天的街区生活。",
        "chapter_count_rationale": "单张图片仅有一个主题。",
        "excluded_non_lived_frame_ids": [],
        "selected_memory_outcomes": [{
            "memory_type": "CHAPTER", "memory_id": public_id,
            "visibility_state": "VISIBLE_PREVIEW",
        }],
        "trace": {
            "pipeline_version": "X02_DIRECT_VLM_CHAPTER_V01",
            "provider": "mock-test", "model": "fixture",
            "request_ids": ["test-001"], "model_calls": 1,
            "input_tokens": 50, "output_tokens": 30,
            "estimated_cost_usd": 0.001, "stage_metrics": [{"stage": "DIRECT_VLM_GLOBAL_EDITOR"}],
        },
        "decision_trace": {
            "no_staged_pipeline": True, "visual_fact_reviewed": False,
            "semantic_copy_verified": False, "prompt_sha256": "f" * 64,
            "input_coverage": {"frames_submitted": 1, "clips_received": 1,
                               "image_bytes": len(image_bytes)},
        },
    }
    return result, raw, file


def test_direct_input_bound_publish_passes(tmp_path):
    result, raw, _ = direct_sample(tmp_path)
    validate_direct_result(result, raw, tmp_path)
    prepared, env = apply_admission(result, manifest_bytes=raw,
        bundle_dir=tmp_path, bundle_version="DIARY_ONE_APP_LIBRARY_BUNDLE_V05",
        allow_mock=False, algorithm_contract_mode="direct_vlm")
    assert env["publish_admit"] and env["input_bound"]


def test_configured_direct_mode_uses_strict_onecall_contract(tmp_path):
    result, raw, _ = direct_sample(tmp_path)
    prepared, env = apply_admission(
        result, manifest_bytes=raw, bundle_dir=tmp_path,
        bundle_version="DIARY_ONE_APP_LIBRARY_BUNDLE_V05", allow_mock=False,
        algorithm_contract_mode="direct_vlm",
    )
    assert prepared["_publish"]["algorithm_contract_mode"] == "direct_vlm"
    assert env["publish_admit"] and env["input_bound"]
    assert env["result_contract_version"] == DIRECT


def test_configured_direct_mode_rejects_native_editor_result(tmp_path):
    result, raw, _ = direct_sample(tmp_path)
    result["schema_version"] = "DIARY_ONE_X02_PRODUCT_PREVIEW_V01"
    result["editor_policy"] = "EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08"
    _, env = apply_admission(
        result, manifest_bytes=raw, bundle_dir=tmp_path,
        bundle_version="DIARY_ONE_APP_LIBRARY_BUNDLE_V05", allow_mock=False,
        algorithm_contract_mode="direct_vlm",
    )
    assert not env["publish_admit"] and env["fail_job"]
    assert env["admit_reason"] == "configured_algorithm_contract_mismatch"


@pytest.mark.parametrize("mutate", [
    lambda r: r["chapters"][0].update(hero_frame_id="unknown"),
    lambda r: r["chapters"][0]["selected_media"][0].update(representative_frame_id="unknown"),
    lambda r: r["chapters"][0]["selected_media"][0].update(source_asset_id="other"),
    lambda r: r["chapters"][0]["selected_media"][0].update(range_basis="WHOLE_SOURCE_CLIP"),
    lambda r: r["chapters"][0].update(claims=[{"text": "fabricated old verified fact"}]),
    lambda r: r["selected_memory_outcomes"].clear(),
    lambda r: r["decision_trace"]["input_coverage"].update(frames_submitted=0),
    lambda r: r["excluded_non_lived_frame_ids"].append("f000"),
    lambda r: r["trace"].update(pipeline_version="X02_PRODUCT_EDITOR_V07"),
])
def test_direct_mutations_fail_closed(tmp_path, mutate):
    result, raw, _ = direct_sample(tmp_path)
    mutate(result)
    _, env = apply_admission(result, manifest_bytes=raw,
        bundle_dir=tmp_path, bundle_version="DIARY_ONE_APP_LIBRARY_BUNDLE_V05",
        allow_mock=False, algorithm_contract_mode="direct_vlm")
    assert not env["publish_admit"] and env["fail_job"], env


def test_direct_missing_or_corrupt_jpeg_rejected(tmp_path):
    result, raw, file = direct_sample(tmp_path)
    file.write_bytes(b"not-a-jpeg")
    _, env = apply_admission(result, manifest_bytes=raw,
        bundle_dir=tmp_path, bundle_version="DIARY_ONE_APP_LIBRARY_BUNDLE_V05",
        allow_mock=False, algorithm_contract_mode="direct_vlm")
    assert not env["publish_admit"]
    file.unlink()
    _, env2 = apply_admission(result, manifest_bytes=raw,
        bundle_dir=tmp_path, bundle_version="DIARY_ONE_APP_LIBRARY_BUNDLE_V05",
        allow_mock=False, algorithm_contract_mode="direct_vlm")
    assert not env2["publish_admit"]



def test_direct_publisher_rejects_english_chapter_prose(tmp_path):
    result, raw, _ = direct_sample(tmp_path)
    result["chapters"][0]["title"] = "The Rocks District"
    result["chapters"][0]["story"] = "A pleasant walk through historic city alleys and streets beside the harbour."
    _, envelope = apply_admission(
        result, manifest_bytes=raw, bundle_dir=tmp_path,
        bundle_version="DIARY_ONE_APP_LIBRARY_BUNDLE_V05", allow_mock=False,
        algorithm_contract_mode="direct_vlm",
    )
    assert not envelope["publish_admit"]
    assert envelope["fail_job"]


def test_twenty_distinct_selected_photos_are_rejected_without_truncation(tmp_path):
    import shutil
    result, raw, original = direct_sample(tmp_path)
    manifest = json.loads(raw)
    first = manifest["assets"][0]
    chapter = result["chapters"][0]
    source_media = chapter["selected_media"][0]
    for index in range(1, 20):
        source = copy.deepcopy(first)
        source["asset_id"] = "asset_" + str(uuid.uuid4())
        source["frames"][0]["frame_id"] = f"f{index:03d}"
        rel = f"frames/f{index:03d}.jpg"
        source["frames"][0]["relative_path"] = rel
        shutil.copyfile(original, tmp_path/rel)
        manifest["assets"].append(source)
        media = copy.deepcopy(source_media)
        media["asset_id"] = source["asset_id"][6:]
        media["source_asset_id"] = source["asset_id"]
        media["role"] = "SUPPORT"
        media["representative_frame_id"] = source["frames"][0]["frame_id"]
        media["evidence_frame_ids"] = [source["frames"][0]["frame_id"]]
        chapter["selected_media"].append(media)
        chapter["experience_frame_ids"].append(media["representative_frame_id"])
    assert len(chapter["selected_media"]) == 20
    raw = json.dumps(manifest).encode()
    result["bundle_manifest_sha256"] = hashlib.sha256(raw).hexdigest()
    result["decision_trace"]["input_coverage"]["frames_submitted"] = 20
    result["decision_trace"]["input_coverage"]["clips_received"] = 20
    result["decision_trace"]["input_coverage"]["image_bytes"] = 20 * original.stat().st_size
    _, envelope = apply_admission(
        result, manifest_bytes=raw, bundle_dir=tmp_path,
        bundle_version="DIARY_ONE_APP_LIBRARY_BUNDLE_V05", allow_mock=False,
        algorithm_contract_mode="direct_vlm",
    )
    assert not envelope["publish_admit"]
    assert envelope["fail_job"]
    assert "too_many_gallery_frames" in envelope["admit_reason"]
