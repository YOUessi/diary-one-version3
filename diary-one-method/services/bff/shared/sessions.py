"""OTP session tokens — validated as Bearer on protected routes."""
from __future__ import annotations

import json
import hashlib
import time
import uuid
from pathlib import Path
from typing import Any
from shared.state_lock import state_lock
from shared.atomic_file import atomic_write_text


class SessionStore:
    def __init__(self, persist_path: Path | None = None, ttl_seconds: int = 60 * 60 * 24 * 30) -> None:
        self._ttl = ttl_seconds
        self._path = persist_path
        self._by_token: dict[str, dict[str, Any]] = {}
        self._scopes: dict[str, str] = {}
        with state_lock(self._path):
            self._load()
            changed = self._migrate_legacy_tokens()
            changed = self._prune() or changed
            if changed:
                self._save()

    def _load(self) -> None:
        if self._path and not self._path.exists():
            self._by_token = {}
            return
        if self._path and self._path.exists():
            raw = json.loads(self._path.read_text(encoding="utf-8"))
            if not isinstance(raw, dict):
                raise ValueError("Invalid session state")
            self._by_token = raw

    def _save(self) -> None:
        if not self._path:
            return
        self._path.parent.mkdir(parents=True, exist_ok=True)
        atomic_write_text(self._path,
            json.dumps(self._by_token, ensure_ascii=False, indent=2),
        )

    @staticmethod
    def _token_key(session_token: str) -> str:
        """Persist a one-way lookup key, never the reusable bearer secret."""
        digest = hashlib.sha256(session_token.encode("utf-8")).hexdigest()
        return f"sha256:{digest}"

    @staticmethod
    def _is_token_key(value: str) -> bool:
        prefix = "sha256:"
        digest = value[len(prefix):] if value.startswith(prefix) else ""
        return len(digest) == 64 and all(c in "0123456789abcdef" for c in digest)

    def _migrate_legacy_tokens(self) -> bool:
        """Hash keys written by older releases without invalidating devices."""
        legacy = [token for token in self._by_token if not self._is_token_key(token)]
        if not legacy:
            return False
        for token in legacy:
            entry = self._by_token.pop(token)
            self._by_token.setdefault(self._token_key(token), entry)
        return True

    def _prune(self) -> bool:
        now = time.time()
        dead = [t for t, v in self._by_token.items() if float(v.get("expires_at", 0)) <= now]
        for t in dead:
            del self._by_token[t]
        return bool(dead)

    def register(self, session_token: str, email: str) -> None:
        with state_lock(self._path):
            self._load()
            self._migrate_legacy_tokens()
            token = session_token.strip()
            if not token:
                return
            self._prune()
            self._by_token.pop(token, None)  # Remove an in-memory legacy key.
            self._by_token[self._token_key(token)] = {
                "email": email.strip().lower(),
                "expires_at": time.time() + self._ttl,
            }
            self._save()

    def resolve_email(self, session_token: str) -> str | None:
        with state_lock(self._path):
            self._load()
            migrated = self._migrate_legacy_tokens()
            token = session_token.strip()
            if not token:
                if migrated:
                    self._save()
                return None
            changed = self._prune() or migrated
            entry = self._by_token.get(self._token_key(token))
            if not entry:
                if changed:
                    self._save()
                return None
            if changed:
                self._save()
            return str(entry.get("email") or "")

    def revoke_email(self, email: str) -> None:
        with state_lock(self._path):
            self._load()
            self._migrate_legacy_tokens()
            owner = email.strip().lower()
            previous = self._by_token
            self._by_token = {token: value for token, value in self._by_token.items()
                              if str(value.get("email") or "").strip().lower() != owner}
            try:
                self._save()
            except OSError:
                self._by_token = previous
                raise
            # This path is used by account deletion. A later registration must
            # not regain the deleted account's device-storage namespace.
            scope_path = self._path.with_name('account_scopes.json') if self._path else None
            with state_lock(scope_path):
                if scope_path and scope_path.exists():
                    self._scopes = json.loads(scope_path.read_text(encoding='utf-8'))
                self._scopes.pop(owner, None)
                if scope_path:
                    atomic_write_text(scope_path, json.dumps(self._scopes))

    def revoke_token(self, session_token: str) -> None:
        """Signing out one phone must not revoke every other phone."""
        with state_lock(self._path):
            self._load()
            self._migrate_legacy_tokens()
            token = session_token.strip()
            self._by_token.pop(token, None)
            self._by_token.pop(self._token_key(token), None)
            self._save()

    def account_scope(self, email: str) -> str:
        """Persistent, server-owned random storage namespace, never a client claim."""
        path = self._path.with_name('account_scopes.json') if self._path else None
        owner = email.strip().lower()
        if not owner:
            raise ValueError('Empty account identity')
        with state_lock(path):
            if path and path.exists():
                self._scopes = json.loads(path.read_text(encoding='utf-8'))
            if owner not in self._scopes:
                self._scopes[owner] = str(uuid.uuid4())
                if path:
                    path.parent.mkdir(parents=True, exist_ok=True)
                    atomic_write_text(path, json.dumps(self._scopes))
            return self._scopes[owner]

    def lookup_account_scope(self, email: str) -> str | None:
        """Read a legacy scope without creating new file-backed production state."""
        path = self._path.with_name('account_scopes.json') if self._path else None
        owner = email.strip().lower()
        if not owner:
            return None
        with state_lock(path):
            if path and path.exists():
                self._scopes = json.loads(path.read_text(encoding='utf-8'))
            value = self._scopes.get(owner)
            try:
                return str(uuid.UUID(value)) if value else None
            except (ValueError, TypeError, AttributeError):
                return None
