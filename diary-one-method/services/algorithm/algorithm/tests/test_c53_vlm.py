"""C53 behavior at the actual HTTP boundary; no real provider calls in tests."""
import base64
import copy
import json
from pathlib import Path

import pytest
from jsonschema import validate

from diary_one_ci import direct_vlm
from diary_one_ci.x01 import QwenChatCompletionsAdapter
from diary_one_ci.x02 import QwenStageGateway, X02ExecutionError
from test_direct_vlm import specimen


def fixture(tmp_path, monkeypatch):
    bundle, evidence, owners, _ = specimen(tmp_path)
    for _, frame, _ in evidence:
        frame["canonical_offset_ms"] = 2500
    monkeypatch.setattr(direct_vlm, "prepare_evidence", lambda _: (bundle, evidence, owners, 4))
    draft = {"chapters": [
        {"range": [1, 2], "title": "街区漫步", "story": "街道两旁分布着不同建筑，沿途可见商店门面。", "cover": 1, "images": [1, 2]},
        {"range": [3, 4], "title": "海边步道", "story": "沿着步道走到海边，水面与岸边建筑一起展开。", "cover": 3, "images": [3, 4]},
    ]}
    gallery = {"chapters": [{"chapter": 1, "cover": 2, "images": [2]},
                            {"chapter": 2, "cover": 4, "images": [3, 4]}]}
    return bundle, evidence, draft, gallery


def gateway(outputs, requests, timeouts=None, advance=None):
    def transport(url, headers, body, timeout_seconds):
        requests.append(json.loads(body))
        if timeouts is not None:
            timeouts.append(timeout_seconds)
        if advance is not None:
            advance()
        output = outputs[len(requests) - 1]
        if isinstance(output, int):
            return output, {"x-request-id": "req-" + str(len(requests))}, b'{"error":"busy"}'
        text = output if isinstance(output, str) else json.dumps(output, ensure_ascii=False)
        response = {"id": "req-" + str(len(requests)), "model": "qwen3.8-flash",
                    "choices": [{"message": {"content": text}, "finish_reason": "stop"}],
                    "usage": {"prompt_tokens": 100, "completion_tokens": 40}}
        return 200, {}, json.dumps(response).encode()
    return QwenStageGateway(QwenChatCompletionsAdapter(
        api_key="test-not-real", model="qwen3.8-flash", transport=transport, timeout_seconds=900))


def test_c53_payload_uses_original_images_then_prompt_without_legacy_defaults(tmp_path):
    image = tmp_path / "original.jpg"
    image.write_bytes(b"original-jpeg-bytes")
    asset = {"asset_id": "asset_one", "media_kind": "PHOTO"}
    frame = {"frame_id": "f1", "canonical_offset_ms": 0}
    requests = []
    gw = gateway([{"chapters": []}, {"chapters": []}], requests)
    for stage in ("C53_DRAFT", "C53_GALLERY"):
        gw.call(stage, "original prompt", {}, evidence=[(asset, frame, image)],
                context={"_audit_stage_failures": True, "_c53_image_labels": {"f1": "图片1；源片段1"}})
    for body in requests:
        content = body["messages"][0]["content"]
        assert content[0] == {"type": "text", "text": "图片1；源片段1"}
        assert content[-1] == {"type": "text", "text": "original prompt"}
        assert base64.b64decode(content[1]["image_url"]["url"].split(",", 1)[1]) == b"original-jpeg-bytes"
        assert "response_format" not in body and "temperature" not in body
    assert "enable_thinking" not in requests[0]
    assert requests[0]["max_completion_tokens"] == 32768
    assert requests[1]["enable_thinking"] is True
    assert requests[1]["thinking_budget"] == 8192
    assert requests[1]["max_completion_tokens"] == 16384


def test_c53_freezes_draft_and_publishes_two_call_direct_contract(tmp_path, monkeypatch):
    from diary_one_ci.c53_vlm import run_c53_vlm
    bundle, evidence, draft, gallery = fixture(tmp_path, monkeypatch)
    original = copy.deepcopy(draft)
    requests = []
    result = run_c53_vlm(bundle.manifest_path, gateway([draft, gallery], requests), audit_dir=tmp_path / "audit")
    assert len(requests) == 2
    assert draft == original
    assert [(c["title"], c["story"]) for c in result["chapters"]] == [(c["title"], c["story"]) for c in draft["chapters"]]
    assert result["chapters"][0]["hero_frame_id"] == "f1"
    assert [m["representative_frame_id"] for c in result["chapters"] for m in c["selected_media"]] == ["f1", "f2", "f3"]
    media = result["chapters"][0]["selected_media"][0]
    assert (media["focus_pts_ms"], media["start_ms"], media["end_ms"]) == (2500, 0, 9000)
    assert result["trace"]["request_ids"] == ["req-1", "req-2"]
    assert result["trace"]["model_calls"] == 2
    assert result["trace"]["strategy"] == "c53_max10"
    assert result["trace"]["model_frame_count"] == 8
    assert result["decision_trace"]["frozen_chapter_ranges"] == [[1, 2], [3, 4]]
    schema = Path(__file__).resolve().parents[3] / "bff/shared/contracts/direct_vlm_chapter_v01.schema.json"
    validate(result, json.loads(schema.read_text()))
    assert len(list((tmp_path / "audit").glob("*.json"))) == 2
    for body in requests:
        assert sum(c["type"] == "image_url" for c in body["messages"][0]["content"]) == 4
    frozen = json.loads(requests[1]["messages"][0]["content"][-1]["text"].splitlines()[-1])
    assert frozen["chapters"][0] == {"chapter": 1, "range": [1, 2], "title": draft["chapters"][0]["title"], "story": draft["chapters"][0]["story"]}


@pytest.mark.parametrize("bad_gallery", [
    {"chapters": [{"chapter": 1, "cover": 2, "images": [2]}]},
    {"chapters": [{"chapter": 1, "cover": 3, "images": [3]}, {"chapter": 2, "cover": 4, "images": [4]}]},
    {"chapters": [{"chapter": 1, "cover": 1, "images": [2]}, {"chapter": 2, "cover": 4, "images": [4]}]},
    {"chapters": [{"chapter": 1, "cover": 1, "images": [1, 1]}, {"chapter": 2, "cover": 4, "images": [4]}]},
    [],
])
def test_invalid_gallery_is_not_repaired_or_retried(tmp_path, monkeypatch, bad_gallery):
    from diary_one_ci.c53_vlm import run_c53_vlm
    bundle, _, draft, _ = fixture(tmp_path, monkeypatch)
    requests = []
    with pytest.raises(X02ExecutionError) as error:
        run_c53_vlm(bundle.manifest_path, gateway([draft, bad_gallery], requests))
    assert len(requests) == 2
    assert len(error.value.stage_runs) == 2
    assert error.value.code == "C53_GALLERY_INVALID"


def test_invalid_first_call_stops_without_billable_retry(tmp_path, monkeypatch):
    from diary_one_ci.c53_vlm import run_c53_vlm
    bundle, _, _, _ = fixture(tmp_path, monkeypatch)
    requests = []
    with pytest.raises(X02ExecutionError) as error:
        run_c53_vlm(bundle.manifest_path, gateway([{"chapters": []}], requests))
    assert len(requests) == 1 and len(error.value.stage_runs) == 1


def test_second_call_http_failure_preserves_both_receipts(tmp_path, monkeypatch):
    from diary_one_ci.c53_vlm import run_c53_vlm
    bundle, _, draft, _ = fixture(tmp_path, monkeypatch)
    requests = []
    with pytest.raises(X02ExecutionError) as error:
        run_c53_vlm(bundle.manifest_path, gateway([draft, 429], requests), audit_dir=tmp_path / "audit")
    assert len(requests) == 2
    assert error.value.code == "MODEL_HTTP_429"
    assert [r.request_id for r in error.value.stage_runs] == ["req-1", "req-2"]
    assert error.value.stage_runs[-1].call_status == "HTTP_FAILED"
    assert len(list((tmp_path / "audit").glob("*.json"))) == 2


@pytest.mark.parametrize("broken", ["```broken```", "{", ""])
def test_malformed_provider_text_stops_with_a_counted_receipt(tmp_path, monkeypatch, broken):
    from diary_one_ci.c53_vlm import run_c53_vlm
    bundle, _, _, _ = fixture(tmp_path, monkeypatch)
    requests = []
    with pytest.raises(X02ExecutionError) as error:
        run_c53_vlm(bundle.manifest_path, gateway([broken], requests))
    assert len(requests) == 1 and len(error.value.stage_runs) == 1
    assert error.value.code == "MODEL_STRUCTURED_OUTPUT_INVALID"


def test_more_than_ten_images_rejected_without_truncation():
    from diary_one_ci.c53_vlm import validate_gallery
    chapters = [{"range": [1, 15], "title": "丰富的一天", "story": "不同地点的连续活动。"}]
    output = {"chapters": [{"chapter": 1, "cover": 1, "images": list(range(1, 12))}]}
    before = copy.deepcopy(output)
    assert validate_gallery(output, chapters)
    assert output == before
    output["chapters"][0]["images"] = list(range(1, 11))
    assert not validate_gallery(output, chapters)


def test_c53_mode_is_dispatched_through_existing_direct_entry(tmp_path, monkeypatch):
    bundle, _, draft, gallery = fixture(tmp_path, monkeypatch)
    monkeypatch.setenv("DIARY_ONE_DIRECT_VLM_STRATEGY", "c53_max10")
    requests = []
    result = direct_vlm.run_direct_vlm(bundle.manifest_path, gateway([draft, gallery], requests))
    assert result["trace"]["strategy"] == "c53_max10" and len(requests) == 2


def test_health_keeps_installed_app_contract_and_reports_c53(tmp_path, monkeypatch):
    import threading
    import urllib.request
    from diary_one_ci.x01_server import make_server
    monkeypatch.setenv("DIARY_ONE_X02_EDITOR", "direct_vlm")
    monkeypatch.setenv("DIARY_ONE_DIRECT_VLM_STRATEGY", "c53_max10")
    server = make_server("127.0.0.1", 0, adapter_name="qwen", qwen_api_key="test-not-real", run_audit_dir=tmp_path, x02_run_audit_dir=tmp_path)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{server.server_address[1]}/health") as response:
            health = json.load(response)
        assert health["editorRevision"] == "DIRECT_VLM_V01"
        assert health["schemaVersion"] == "DIARY_ONE_DIRECT_VLM_CHAPTER_V01"
        assert health["runtimePolicies"]["strategy"] == "c53_max10"
        assert health["runtimePolicies"]["max_model_calls"] == 2
    finally:
        server.shutdown()
        server.server_close()
        thread.join(timeout=2)


def test_unpublishable_english_draft_does_not_pay_for_gallery(tmp_path, monkeypatch):
    from diary_one_ci.c53_vlm import run_c53_vlm
    bundle, _, draft, gallery = fixture(tmp_path, monkeypatch)
    draft["chapters"][0]["title"] = "City Walk"
    requests = []
    with pytest.raises(X02ExecutionError) as error:
        run_c53_vlm(bundle.manifest_path, gateway([draft, gallery], requests))
    assert error.value.code == "C53_DRAFT_INVALID"
    assert len(requests) == 1 and len(error.value.stage_runs) == 1
    assert draft["chapters"][0]["title"] == "City Walk"


def test_reverse_gallery_is_rejected_without_sorting(tmp_path, monkeypatch):
    from diary_one_ci.c53_vlm import run_c53_vlm
    bundle, _, draft, gallery = fixture(tmp_path, monkeypatch)
    gallery["chapters"][1]["images"] = [4, 3]
    requests = []
    with pytest.raises(X02ExecutionError) as error:
        run_c53_vlm(bundle.manifest_path, gateway([draft, gallery], requests))
    assert error.value.code == "C53_GALLERY_INVALID" and len(requests) == 2
    assert gallery["chapters"][1]["images"] == [4, 3]


@pytest.mark.parametrize("elapsed,remaining", [(500, 340), (841, None)])
def test_two_calls_share_time_budget_below_worker_deadline(tmp_path, monkeypatch, elapsed, remaining):
    from diary_one_ci import c53_vlm
    bundle, _, draft, gallery = fixture(tmp_path, monkeypatch)
    clock = [0]
    monkeypatch.setattr(c53_vlm, "monotonic", lambda: clock[0], raising=False)
    requests, timeouts = [], []
    gw = gateway([draft, gallery], requests, timeouts,
                 lambda: clock.__setitem__(0, clock[0] + (elapsed if len(requests) == 1 else 1)))
    if remaining is None:
        with pytest.raises(X02ExecutionError) as error:
            c53_vlm.run_c53_vlm(bundle.manifest_path, gw)
        assert error.value.code == "C53_TIME_BUDGET_EXHAUSTED"
        assert len(error.value.stage_runs) == 1 and timeouts == [840]
    else:
        c53_vlm.run_c53_vlm(bundle.manifest_path, gw)
        assert timeouts == [840, remaining]


@pytest.mark.parametrize("strategy,model", [("c53_max10", "wrong-model"), ("unknown", "qwen3.8-flash")])
def test_incompatible_c53_config_fails_before_advertising_health(monkeypatch, strategy, model):
    from diary_one_ci.x01_server import make_server
    monkeypatch.setenv("DIARY_ONE_X02_EDITOR", "direct_vlm")
    monkeypatch.setenv("DIARY_ONE_DIRECT_VLM_STRATEGY", strategy)
    monkeypatch.setenv("DIARY_ONE_DIRECT_VLM_MODEL", model)
    with pytest.raises(ValueError):
        server = make_server("127.0.0.1", 0, adapter_name="qwen", qwen_api_key="test-not-real")
        server.server_close()
