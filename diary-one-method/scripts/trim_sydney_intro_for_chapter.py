"""Create an immutable-input copy with Sydney's opening segment removed.

The direct-VLM path must never receive frames whose source clip starts before
the configured cutoff.  This utility copies only admitted assets into a new
bundle, leaves the source untouched, and records an auditable receipt.
"""

from __future__ import annotations

import argparse
import csv
from decimal import Decimal, InvalidOperation
import hashlib
import json
from pathlib import Path
import re
import shutil
import uuid


DEFAULT_CUTOFF_SECONDS = Decimal("80")
_ASSET_CLIP = re.compile(r"^sydney_\d{2}_(\d{6})$")


def _decimal_text(value: Decimal) -> str:
    rendered = format(value, "f")
    if "." in rendered:
        rendered = rendered.rstrip("0").rstrip(".")
    return rendered or "0"


def _load_intervals(path: Path) -> dict[int, tuple[Decimal, Decimal]]:
    intervals: dict[int, tuple[Decimal, Decimal]] = {}
    with path.open("r", encoding="utf-8-sig", newline="") as handle:
        reader = csv.DictReader(handle)
        required = {"original_clip_id", "start_seconds", "end_seconds"}
        if reader.fieldnames is None or not required.issubset(reader.fieldnames):
            raise ValueError("timestamp CSV is missing required columns")
        for row in reader:
            try:
                clip_id = int(row["original_clip_id"])
                start = Decimal(row["start_seconds"])
                end = Decimal(row["end_seconds"])
            except (TypeError, ValueError, InvalidOperation) as exc:
                raise ValueError("timestamp CSV contains an invalid interval") from exc
            if clip_id in intervals:
                raise ValueError(f"duplicate timestamp for clip {clip_id}")
            if not start.is_finite() or not end.is_finite() or start < 0 or end <= start:
                raise ValueError(f"invalid timestamp interval for clip {clip_id}")
            intervals[clip_id] = (start, end)
    return intervals


def _contained(root: Path, relative: str) -> Path:
    if not isinstance(relative, str) or not relative or "\\" in relative:
        raise ValueError("invalid frame relative_path")
    candidate = (root / relative).resolve()
    resolved_root = root.resolve()
    try:
        candidate.relative_to(resolved_root)
    except ValueError as exc:
        raise ValueError("frame relative_path escapes the source bundle") from exc
    return candidate


def create_clean_input(
    source_manifest: str | Path,
    timestamps_csv: str | Path,
    output_dir: str | Path,
    cutoff_seconds: Decimal = DEFAULT_CUTOFF_SECONDS,
) -> dict:
    """Copy assets starting at or after ``cutoff_seconds`` to ``output_dir``.

    Clips crossing the cutoff are excluded as a whole.  Missing absolute source
    timing is a hard failure because guessing would allow opening footage into
    the model input.
    """

    source_manifest = Path(source_manifest)
    source_root = source_manifest.parent
    timestamps_csv = Path(timestamps_csv)
    output_dir = Path(output_dir)
    cutoff = Decimal(cutoff_seconds)
    if not cutoff.is_finite() or cutoff < 0:
        raise ValueError("cutoff_seconds must be a finite non-negative value")
    if output_dir.exists():
        raise FileExistsError(output_dir)

    try:
        manifest = json.loads(source_manifest.read_text(encoding="utf-8"))
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        raise ValueError("source manifest is not valid UTF-8 JSON") from exc
    if not isinstance(manifest, dict) or not isinstance(manifest.get("assets"), list):
        raise ValueError("source manifest must contain an assets list")
    intervals = _load_intervals(timestamps_csv)

    kept: list[dict] = []
    removed_frame_ids: list[str] = []
    removed_intervals: list[dict] = []
    copy_plan: list[tuple[Path, str, str | None]] = []
    first_remaining: Decimal | None = None

    for asset in manifest["assets"]:
        if not isinstance(asset, dict):
            raise ValueError("manifest asset must be an object")
        match = _ASSET_CLIP.fullmatch(str(asset.get("asset_id", "")))
        if match is None:
            raise ValueError("Sydney cut requires canonical sydney_DD_NNNNNN asset IDs")
        clip_id = int(match.group(1))
        if clip_id not in intervals:
            raise ValueError(f"missing absolute timestamp for clip {clip_id}")
        start, end = intervals[clip_id]
        frames = asset.get("frames")
        if not isinstance(frames, list) or not frames:
            raise ValueError(f"asset {asset['asset_id']} has no frames")
        if start < cutoff:
            removed_frame_ids.extend(str(frame.get("frame_id")) for frame in frames)
            removed_intervals.append({
                "asset_id": asset["asset_id"],
                "original_clip_id": clip_id,
                "start_seconds": _decimal_text(start),
                "end_seconds": _decimal_text(end),
                "crosses_cutoff": end > cutoff,
            })
            continue

        admitted = json.loads(json.dumps(asset))
        admitted["sequence_index"] = len(kept)
        kept.append(admitted)
        first_remaining = start if first_remaining is None else min(first_remaining, start)
        for frame in frames:
            if not isinstance(frame, dict):
                raise ValueError("manifest frame must be an object")
            relative = frame.get("relative_path")
            source = _contained(source_root, relative)
            if not source.is_file():
                raise ValueError(f"missing frame file: {relative}")
            expected = frame.get("sha256")
            actual = hashlib.sha256(source.read_bytes()).hexdigest()
            if expected is not None and expected != actual:
                raise ValueError(f"frame hash mismatch: {relative}")
            copy_plan.append((source, relative, expected))

    if not kept:
        raise ValueError("cutoff removes every asset; no model input remains")

    clean_manifest = json.loads(json.dumps(manifest))
    clean_manifest["assets"] = kept
    session = clean_manifest.get("session")
    if not isinstance(session, dict):
        raise ValueError("source manifest must contain a session object")
    source_session_id = session.get("session_id")
    session["session_id"] = str(uuid.uuid4())

    receipt = {
        "schema_version": "DIARY_ONE_SOURCE_INTRO_CUT_RECEIPT_V1",
        "source_manifest": str(source_manifest.resolve()),
        "source_session_id": source_session_id,
        "output_session_id": session["session_id"],
        "source_intro_cutoff_seconds": _decimal_text(cutoff),
        "source_assets": len(manifest["assets"]),
        "retained_assets": len(kept),
        "removed_assets": len(removed_intervals),
        "removed_frame_ids": removed_frame_ids,
        "removed_intervals": removed_intervals,
        "first_remaining_clip_start_seconds": _decimal_text(first_remaining),
    }

    staging = output_dir.with_name(output_dir.name + f".staging-{uuid.uuid4().hex}")
    try:
        staging.mkdir(parents=True, exist_ok=False)
        for source, relative, _ in copy_plan:
            destination = staging / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, destination)
        (staging / "bundle.json").write_text(
            json.dumps(clean_manifest, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        (staging / "source_intro_cut_receipt.json").write_text(
            json.dumps(receipt, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        output_dir.parent.mkdir(parents=True, exist_ok=True)
        staging.rename(output_dir)
    except Exception:
        if staging.exists():
            shutil.rmtree(staging)
        raise
    return receipt


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source_manifest", type=Path)
    parser.add_argument("timestamps_csv", type=Path)
    parser.add_argument("output_dir", type=Path)
    parser.add_argument("--cutoff-seconds", type=Decimal, default=DEFAULT_CUTOFF_SECONDS)
    args = parser.parse_args()
    receipt = create_clean_input(
        args.source_manifest, args.timestamps_csv, args.output_dir, args.cutoff_seconds,
    )
    print(json.dumps(receipt, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
