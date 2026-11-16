"""Crash-safe local state replacement with process-unique staging files."""
from __future__ import annotations

import os
from pathlib import Path
import tempfile
import time


def atomic_write_text(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    descriptor, raw_stage = tempfile.mkstemp(
        prefix=f".{path.name}.", suffix=".tmp", dir=str(path.parent),
    )
    stage = Path(raw_stage)
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8", newline="") as handle:
            handle.write(text)
            handle.flush()
            os.fsync(handle.fileno())
        # Windows virus scanners and indexers can briefly hold a just-closed
        # file. Retry only the atomic replace; never reuse another writer's temp.
        for attempt in range(6):
            try:
                os.replace(stage, path)
                return
            except PermissionError:
                if attempt == 5:
                    raise
                time.sleep(0.01 * (attempt + 1))
    finally:
        try:
            stage.unlink(missing_ok=True)
        except OSError:
            pass
