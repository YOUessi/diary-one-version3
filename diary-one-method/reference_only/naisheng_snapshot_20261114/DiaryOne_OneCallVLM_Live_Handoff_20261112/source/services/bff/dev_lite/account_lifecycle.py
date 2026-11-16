"""Small durable deletion-receipt store for the single-node Dev Lite BFF."""
from __future__ import annotations

import hashlib
import json
import time
from pathlib import Path

from shared.state_lock import state_lock
from shared.atomic_file import atomic_write_text


class DevDeletionReceiptStore:
    def __init__(self, path: Path, ttl_seconds: int = 30 * 24 * 60 * 60) -> None:
        self._path = path
        self._ttl = ttl_seconds

    @staticmethod
    def key(secret: str) -> str:
        return hashlib.sha256(secret.encode("ascii")).hexdigest()

    def _load(self) -> dict[str, dict]:
        if not self._path.exists():
            return {}
        raw = json.loads(self._path.read_text(encoding="utf-8"))
        if not isinstance(raw, dict):
            raise ValueError("Invalid deletion receipt state")
        return raw

    def _save(self, data: dict[str, dict]) -> None:
        self._path.parent.mkdir(parents=True, exist_ok=True)
        atomic_write_text(self._path, json.dumps(data, ensure_ascii=False, indent=2))

    def _prune(self, data: dict[str, dict], now: float) -> bool:
        expired = [key for key, value in data.items()
                   if not isinstance(value, dict) or float(value.get("expires_at", 0)) <= now]
        for key in expired:
            data.pop(key, None)
        return bool(expired)

    def already_used(self, secret: str) -> bool:
        with state_lock(self._path):
            data = self._load()
            changed = self._prune(data, time.time())
            used = self.key(secret) in data
            if changed:
                self._save(data)
            return used

    def record(self, secret: str, scope: str) -> None:
        with state_lock(self._path):
            data = self._load()
            now = time.time()
            self._prune(data, now)
            key = self.key(secret)
            if key in data:
                raise ValueError("deletion_receipt_already_used")
            data[key] = {"scope": scope, "expires_at": now + self._ttl}
            self._save(data)

    def confirmed(self, secret: str) -> bool:
        with state_lock(self._path):
            data = self._load()
            changed = self._prune(data, time.time())
            confirmed = self.key(secret) in data
            if changed:
                self._save(data)
            return confirmed
