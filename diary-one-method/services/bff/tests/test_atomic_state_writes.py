"""Local state writers use unique staging files and bounded replace retries."""
import os

import pytest

from shared import atomic_file


def test_atomic_write_retries_transient_windows_permission_error(monkeypatch, tmp_path):
    target = tmp_path / "sessions.json"
    real_replace = os.replace
    attempts = []

    def replace(source, destination):
        attempts.append((source, destination))
        if len(attempts) < 3:
            raise PermissionError("scanner holds file")
        return real_replace(source, destination)

    monkeypatch.setattr(atomic_file.os, "replace", replace)
    monkeypatch.setattr(atomic_file.time, "sleep", lambda _seconds: None)
    atomic_file.atomic_write_text(target, '{"ok":true}')
    assert target.read_text(encoding="utf-8") == '{"ok":true}'
    assert len(attempts) == 3
    assert not list(tmp_path.glob(".sessions.json.*.tmp"))


def test_atomic_write_cleans_unique_stage_after_terminal_failure(monkeypatch, tmp_path):
    target = tmp_path / "quota.json"
    monkeypatch.setattr(
        atomic_file.os, "replace", lambda *_args: (_ for _ in ()).throw(PermissionError("busy")),
    )
    monkeypatch.setattr(atomic_file.time, "sleep", lambda _seconds: None)
    with pytest.raises(PermissionError, match="busy"):
        atomic_file.atomic_write_text(target, "{}")
    assert not target.exists()
    assert not list(tmp_path.glob(".quota.json.*.tmp"))
