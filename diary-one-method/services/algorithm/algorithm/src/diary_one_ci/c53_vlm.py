"""C50 draft + C53 frozen-draft gallery, adapted to the installed Direct contract.

Exactly two successful Flash requests. No semantic repairs, truncation, fallback
or paid retry. Numeric decisions map to uploaded frame IDs and original PTS.
"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
from time import monotonic

from . import direct_vlm as direct
from .direct_vlm_language import chinese_text_errors
from .x02 import X02ExecutionError, X02ModelNotReady, X02StageCallError

STRATEGY = "c53_max10"
DRAFT_STAGE = "C53_DRAFT"
GALLERY_STAGE = "C53_GALLERY"
# Worker waits 900s for the entire response, not 900s per provider request.
RUN_BUDGET_SECONDS = 840.0

# Original c50_light_fixed prompt, unmodified.
DRAFT_PROMPT = '''请把这卷按时间排序的生活实拍整理成一份可回看的个人相册。先理解整趟行程，再按完整经历分成少量章节：交通和短转场并入相邻主活动，同一区域连续逛店、看展合成一次游逛，不按每个场景拆章。不同场所的前后关系要写清。
每章用2—4句话自然回顾实际所见，保留辨认出的主要地标与特色；精确的小建筑名称没有把握时写外观。内容来自照片，不补目的、心情、声音、饮品种类、停留时长或未拍到的行动，也不写镜头和拍摄过程。
挑选清晰、有特色、互补的照片，保留有意义的不同停留，近似连拍留代表；封面表现本章主要经历。图库按时间顺序，属于本章连续时段。
只返回JSON：{"chapters":[{"range":[1,12],"title":"自然具体的章名","story":"正文","cover":4,"images":[4,9]}]}。使用图片ID。'''

# Original c53 prompt, with only the user-approved gallery maximum added.
GALLERY_PROMPT = '''你负责相册的照片编辑。下面的章节标题、正文和时间范围已经由前一次VLM生成并冻结，请只为它们选择更好的封面与图库，不改章节或文字。
先看每章的全部原图，再把“表达同一件事”的照片放在一起比较，只留最值得放大看的一张。同一主体重复出现不等于多一段值得展示的内容；同一舞台仅灯色不同、同一桌面只是手机角度不同、同一展墙近远重复，都不必成串保留。主体有实质不同、能补足经历的特色细节要留下。
选择图像本身好看且有内容的照片：主体清楚、构图舒展、少遮挡。有清晰替代时不选歪斜、暗糊、手机挡住主要场景的照片。交通、台阶、等餐时的普通桌面通常不需要连续展示；当它本身是本章主活动时留代表即可。不要为了覆盖每一小段或凑张数而选图。
封面是主要经历最鲜明的主体，从本章入选图中选；图库按照片ID排序，只能引用本章范围内的照片。每章多少张由实际内容决定，内容丰富可以多，内容重复就少。
每章最多选择10张图片；由你比较原图后选出最值得保留的照片，不为凑数保留重复或普通画面。
仅返回JSON：{"chapters":[{"chapter":1,"cover":4,"images":[4,9]}]}。chapter沿用所给编号，图片沿用唯一ID。'''


def image_labels(evidence):
    """Short numeric IDs; no invented inter-clip time or opaque UUIDs in prompts."""
    labels, clips = {}, {}
    for number, (asset, frame, _) in enumerate(evidence, 1):
        aid = asset["asset_id"]
        clips.setdefault(aid, len(clips) + 1)
        label = f"图片{number}；源片段{clips[aid]}"
        pts = frame.get("source_timestamp_ms")
        if asset.get("media_kind") == "VIDEO" and type(pts) is int:
            label += f"；本片段内相对时间{pts / 1000:.3f}秒（不是拍摄时钟，不代表片段之间间隔）"
        if (asset.get("capture_time_confidence") == "VERIFIED"
                and asset.get("capture_time_source") in ("EXIF_OFFSET", "DEVICE_VERIFIED")
                and type(asset.get("capture_time_ms")) is int):
            label += f"；已核实拍摄时间Unix毫秒{asset['capture_time_ms']}"
        labels[str(frame["frame_id"])] = label
    return labels


def validate_draft(value, image_count):
    if not isinstance(value, dict) or not isinstance(value.get("chapters"), list):
        return ["chapters_missing"]
    chapters = value["chapters"]
    if not 1 <= len(chapters) <= direct.MAX_CHAPTERS:
        return ["chapter_count_outside_app_contract"]
    errors, previous_end = [], 0
    for i, chapter in enumerate(chapters, 1):
        if not isinstance(chapter, dict):
            return ["chapter_not_object"]
        bounds = chapter.get("range")
        if (not isinstance(bounds, list) or len(bounds) != 2
                or any(type(n) is not int for n in bounds)
                or not previous_end < bounds[0] <= bounds[1] <= image_count):
            errors.append(f"chapter_{i}_range_invalid")
        else:
            previous_end = bounds[1]
        for field, maximum in (("title", 80), ("story", 1800)):
            text = chapter.get(field)
            if not isinstance(text, str) or not text.strip() or len(text) > maximum:
                errors.append(f"chapter_{i}_{field}_invalid")
    return errors + chinese_text_errors(value)


def validate_gallery(value, chapters):
    if not isinstance(value, dict) or not isinstance(value.get("chapters"), list):
        return ["gallery_chapters_missing"]
    edits = value["chapters"]
    if len(edits) != len(chapters):
        return ["gallery_chapter_count_changed"]
    errors = []
    for i, (edit, chapter) in enumerate(zip(edits, chapters), 1):
        if not isinstance(edit, dict) or type(edit.get("chapter")) is not int or edit["chapter"] != i:
            errors.append(f"chapter_{i}_identity_changed")
            continue
        images = edit.get("images")
        start, end = chapter["range"]
        if (not isinstance(images, list) or not 1 <= len(images) <= direct.MAX_GALLERY
                or any(type(n) is not int or not start <= n <= end for n in images)
                or len(images) != len(set(images)) or images != sorted(images)):
            errors.append(f"chapter_{i}_gallery_invalid")
        elif type(edit.get("cover")) is not int or edit["cover"] not in images:
            errors.append(f"chapter_{i}_cover_not_in_gallery")
    return errors


def _audit(folder, index, run, prompt, errors):
    if folder is None:
        return
    folder = Path(folder)
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    folder.chmod(0o700)
    record = {"strategy": STRATEGY, "stage": run.stage, "request_id": run.request_id,
              "model": run.model, "call_status": run.call_status,
              "prompt": prompt, "model_output": run.output, "validation_errors": errors,
              "model_frame_count": run.model_frame_count, "input_tokens": run.input_tokens,
              "output_tokens": run.output_tokens, "estimated_cost_native": run.estimated_cost_native,
              "latency_seconds": run.latency_seconds, "finish_reason": run.finish_reason}
    fd = os.open(folder / f"c53_{index:02d}.json", os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w") as output:
        json.dump(record, output, ensure_ascii=False, indent=2)


def run_c53_vlm(manifest_path, gateway, *, audit_dir=None):
    if not gateway.ready:
        raise X02ModelNotReady("C53 requires a configured Flash gateway")
    if gateway.model != "qwen3.8-flash":
        raise X02ExecutionError("C53 requires qwen3.8-flash", stage=DRAFT_STAGE,
                                code="C53_FLASH_REQUIRED", stage_runs=[])
    bundle, evidence, owners, total_bytes = direct.prepare_evidence(manifest_path)
    labels = image_labels(evidence)
    runs = []
    deadline = monotonic() + RUN_BUDGET_SECONDS

    def fail(code, errors):
        raise X02ExecutionError(";".join(errors), stage=runs[-1].stage if runs else DRAFT_STAGE,
                                code=code, stage_runs=runs)

    def call(stage, prompt):
        remaining = deadline - monotonic()
        if remaining <= 0:
            fail("C53_TIME_BUDGET_EXHAUSTED", ["C53 processing deadline reached; no further call"])
        try:
            run = gateway.call(stage, prompt, {}, evidence=evidence,
                               context={"_audit_stage_failures": True, "_c53_image_labels": labels,
                                        "_c53_timeout_seconds": remaining})
        except X02StageCallError as exc:
            runs.append(exc.stage_run)
            _audit(audit_dir, len(runs), exc.stage_run, prompt, [exc.code])
            fail(exc.code, ["C53 provider request failed; no automatic retry"])
        runs.append(run)
        return run

    draft_run = call(DRAFT_STAGE, DRAFT_PROMPT)
    errors = validate_draft(draft_run.output, len(evidence))
    _audit(audit_dir, 1, draft_run, DRAFT_PROMPT, errors)
    if errors:
        fail("C53_DRAFT_INVALID", errors)
    chapters = draft_run.output["chapters"]
    frozen = {"chapters": [{"chapter": i, "range": c["range"], "title": c["title"], "story": c["story"]}
                           for i, c in enumerate(chapters, 1)]}
    frozen_text = json.dumps(frozen, ensure_ascii=False)
    gallery_prompt = GALLERY_PROMPT + "\n" + frozen_text
    gallery_run = call(GALLERY_STAGE, gallery_prompt)
    errors = validate_gallery(gallery_run.output, chapters)
    _audit(audit_dir, 2, gallery_run, gallery_prompt, errors)
    if errors:
        fail("C53_GALLERY_INVALID", errors)
    if monotonic() > deadline:
        fail("C53_TIME_BUDGET_EXHAUSTED", ["C53 completed after processing deadline"])
    frame_ids = [str(frame["frame_id"]) for _, frame, _ in evidence]
    proposal = {"day_summary": "；".join(c["title"] for c in chapters),
                "chapter_count_rationale": "沿用首次模型生成的章节，第二次仅重选封面和图库。",
                "excluded_non_lived_frame_ids": [], "chapters": []}
    for i, (chapter, edit) in enumerate(zip(chapters, gallery_run.output["chapters"]), 1):
        selected = [frame_ids[n - 1] for n in edit["images"]]
        start, end = chapter["range"]
        proposal["chapters"].append({
            "id": f"C{i:02d}", "title": chapter["title"], "story": chapter["story"],
            "hero_frame_id": frame_ids[edit["cover"] - 1], "gallery_frame_ids": selected,
            "experience_frame_ids": frame_ids[start - 1:end],
            # Compatibility metadata repeats the model's title; no invented fact.
            "key_moments": [{"description": chapter["title"], "frame_ids": selected}],
            "editorial_summary": chapter["title"],
        })
    result = direct.build_result(proposal, bundle, owners, runs,
                                 total_bytes=total_bytes, attempt_errors=[])
    result["trace"].update(strategy=STRATEGY, execution_mode="C53_DRAFT_THEN_FROZEN_GALLERY_TWO_CALLS")
    result["decision_trace"].update(
        strategy=STRATEGY, stage_count=2, no_legacy_staged_pipeline=True,
        frozen_chapter_ranges=[c["range"] for c in chapters],
        frozen_draft_sha256=hashlib.sha256(frozen_text.encode()).hexdigest(),
        prompt_sha256=hashlib.sha256(DRAFT_PROMPT.encode()).hexdigest(),
        gallery_prompt_sha256=hashlib.sha256(gallery_prompt.encode()).hexdigest(),
        manual_semantic_edits=False, automatic_retries=0,
    )
    return result
