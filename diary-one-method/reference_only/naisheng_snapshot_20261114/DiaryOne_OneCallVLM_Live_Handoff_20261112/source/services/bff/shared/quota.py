"""Per-caller daily day-revision quota for multi-user beta."""
from __future__ import annotations

import json
import os
import threading
from dataclasses import dataclass
from datetime import datetime, timezone, timedelta
from pathlib import Path
from typing import Optional

from fastapi import HTTPException

from shared.api_auth import parse_bearer
from shared.sessions import SessionStore
from shared.state_lock import state_lock
from shared.atomic_file import atomic_write_text


def daily_limit() -> int:
    raw = os.environ.get("DAY_REVISION_DAILY_LIMIT", "8").strip()
    try:
        n = int(raw)
    except ValueError:
        n = 8
    return max(0, n)


def max_inflight_per_user() -> int:
    raw = os.environ.get("DAY_REVISION_MAX_INFLIGHT", "2").strip()
    try:
        n = int(raw)
    except ValueError:
        n = 2
    return max(1, n)


def worker_max_concurrent() -> int:
    raw = os.environ.get("WORKER_MAX_CONCURRENT", "1").strip()
    try:
        n = int(raw)
    except ValueError:
        n = 1
    return max(1, min(n, 8))


@dataclass(frozen=True)
class CallerIdentity:
    """Stable quota key + optional email for job ownership."""

    key: str
    email: Optional[str]
    kind: str  # session | api_token | open


@dataclass(frozen=True)
class QuotaCharge:
    """Durable, idempotently refundable quota reservation."""

    key: str
    day: str
    charge_id: str
    used: int


def resolve_caller(
    authorization: str | None,
    api_token: str,
    sessions: SessionStore | None,
    *, allow_lab_auth: bool = False,
) -> CallerIdentity:
    token = parse_bearer(authorization)
    if token and sessions:
        email = sessions.resolve_email(token)
        if email:
            return CallerIdentity(key=f"email:{email}", email=email, kind="session")
    if allow_lab_auth and token and api_token and token == api_token:
        return CallerIdentity(key="lab:api_token", email=None, kind="api_token")
    if allow_lab_auth and not authorization and not api_token:
        return CallerIdentity(key="lab:open", email=None, kind="open")
    raise HTTPException(status_code=401, detail="unauthorized")


class DailyQuotaStore:
    """JSON file counter: { day: { key: count } }."""

    _CHARGES = "__charges__"

    def __init__(self, path: Path) -> None:
        self._path = path
        self._lock = threading.Lock()

    def _day(self) -> str:
        return datetime.now(timezone.utc).strftime("%Y-%m-%d")

    def _load(self) -> dict:
        if not self._path.exists():
            return {}
        try:
            raw = json.loads(self._path.read_text(encoding="utf-8"))
            if not isinstance(raw, dict):
                raise ValueError("Invalid quota state")
            return raw
        except (OSError, json.JSONDecodeError) as exc:
            raise RuntimeError("Quota state unreadable") from exc

    def _save(self, data: dict) -> None:
        self._path.parent.mkdir(parents=True, exist_ok=True)
        atomic_write_text(self._path, json.dumps(data, ensure_ascii=False, indent=2))

    def count_today(self, key: str) -> int:
        with state_lock(self._path):
            data = self._load()
            day = self._day()
            bucket = data.get(day) or {}
            return int(bucket.get(key, 0))

    def delete_caller(self, key: str) -> None:
        with state_lock(self._path):
            data = self._load()
            for day, bucket in data.items():
                if day == self._CHARGES:
                    continue
                if isinstance(bucket, dict):
                    bucket.pop(key, None)
            charges = data.get(self._CHARGES)
            if isinstance(charges, dict):
                for charge_id, charge in list(charges.items()):
                    if isinstance(charge, dict) and charge.get("key") == key:
                        charges.pop(charge_id, None)
            self._save(data)

    def refund(self, charge: QuotaCharge | str, *, day: str | None = None) -> None:
        """Refund once by durable charge id, or use the legacy key/day form."""
        with state_lock(self._path):
            data = self._load()
            key: str
            ledger_changed = False
            if isinstance(charge, QuotaCharge):
                charge_id = charge.charge_id
            elif day is None:
                charge_id = charge
            else:
                charge_id = ""

            if charge_id:
                charges = data.get(self._CHARGES)
                record = charges.get(charge_id) if isinstance(charges, dict) else None
                if not isinstance(record, dict):
                    return
                key = str(record.get("key") or "")
                day = str(record.get("day") or "")
                charges.pop(charge_id, None)
                ledger_changed = True
            else:
                key = str(charge)

            bucket = data.get(str(day), {})
            if isinstance(bucket, dict) and key in bucket:
                bucket[key] = max(0, int(bucket[key]) - 1)
                ledger_changed = True
            if ledger_changed:
                self._save(data)

    def refund_charge(self, charge_id: str) -> None:
        """Recovery-only idempotent refund by submission id."""
        DailyQuotaStore.refund(self, charge_id)

    def charge(
        self,
        key: str,
        charge_id: str,
        *,
        limit: int | None = None,
        day: str | None = None,
    ) -> QuotaCharge:
        """Charge quota once for a stable submission id."""
        if not charge_id:
            raise ValueError("charge_id is required")
        lim = daily_limit() if limit is None else limit
        resolved_day = day or self._day()
        if lim <= 0:
            return QuotaCharge(key, resolved_day, charge_id, 0)
        with state_lock(self._path):
            data = self._load()
            charges = data.setdefault(self._CHARGES, {})
            if not isinstance(charges, dict):
                raise RuntimeError("Quota charge ledger invalid")
            previous = charges.get(charge_id)
            if previous is not None:
                if not isinstance(previous, dict) or previous.get("key") != key:
                    raise RuntimeError("Quota charge id collision")
                previous_day = str(previous.get("day") or resolved_day)
                used = int((data.get(previous_day) or {}).get(key, 0))
                return QuotaCharge(key, previous_day, charge_id, used)

            cutoff = (datetime.now(timezone.utc) - timedelta(days=1)).strftime("%Y-%m-%d")
            data = {
                item_key: value
                for item_key, value in data.items()
                if item_key == self._CHARGES or item_key >= cutoff
            }
            charges = data.setdefault(self._CHARGES, {})
            bucket = data.setdefault(resolved_day, {})
            cur = int(bucket.get(key, 0))
            if cur >= lim:
                now = datetime.now(timezone.utc)
                reset = (now + timedelta(days=1)).replace(hour=0, minute=0, second=0, microsecond=0)
                raise HTTPException(
                    status_code=429,
                    headers={"Retry-After": str(max(1, int((reset - now).total_seconds()) + 1))},
                    detail={
                        "error": "day_revision_quota_exceeded",
                        "message": f"Daily upload limit reached ({lim}). Try again tomorrow.",
                        "limit": lim,
                        "used": cur,
                        "reset": "UTC midnight",
                    },
                )
            cur += 1
            bucket[key] = cur
            charges[charge_id] = {"key": key, "day": resolved_day}
            self._save(data)
            return QuotaCharge(key, resolved_day, charge_id, cur)

    def consume(self, key: str, *, limit: int | None = None, day: str | None = None) -> int:
        """Increment and return new count. Raises HTTP 429 if over limit."""
        lim = daily_limit() if limit is None else limit
        if lim <= 0:
            return 0
        with state_lock(self._path):
            data = self._load()
            day = day or self._day()
            # Retain yesterday for in-flight submissions crossing UTC midnight.
            cutoff = (datetime.now(timezone.utc) - timedelta(days=1)).strftime("%Y-%m-%d")
            data = {
                item_key: value
                for item_key, value in data.items()
                if item_key == self._CHARGES or item_key >= cutoff
            }
            bucket = data.setdefault(day, {})
            cur = int(bucket.get(key, 0))
            if cur >= lim:
                now = datetime.now(timezone.utc)
                reset = (now + timedelta(days=1)).replace(hour=0, minute=0, second=0, microsecond=0)
                raise HTTPException(
                    status_code=429,
                    headers={"Retry-After": str(max(1, int((reset - now).total_seconds()) + 1))},
                    detail={
                        "error": "day_revision_quota_exceeded",
                        "message": f"Daily upload limit reached ({lim}). Try again tomorrow.",
                        "limit": lim,
                        "used": cur,
                        "reset": "UTC midnight",
                    },
                )
            cur += 1
            bucket[key] = cur
            data[day] = bucket
            self._save(data)
            return cur


# Process-local default for Dev Lite / single-node BFF
_DEFAULT_PATH = Path(__file__).resolve().parents[1] / "data" / "day_revision_quota.json"
_store: DailyQuotaStore | None = None


def quota_store(path: Path | None = None) -> DailyQuotaStore:
    global _store
    if path is not None:
        return DailyQuotaStore(path)
    if _store is None:
        env_path = os.environ.get("DAY_REVISION_QUOTA_PATH", "").strip()
        _store = DailyQuotaStore(Path(env_path) if env_path else _DEFAULT_PATH)
    return _store


def assert_quota(
    caller: CallerIdentity,
    store: DailyQuotaStore | None = None,
    *,
    limit: int | None = None,
    day: str | None = None,
) -> int:
    return (store or quota_store()).consume(caller.key, limit=limit, day=day)


def assert_inflight(current: int, *, limit: int | None = None) -> None:
    lim = max_inflight_per_user() if limit is None else limit
    if current < lim:
        return
    raise HTTPException(
        status_code=429,
        headers={"Retry-After": "3"},
        detail={
            "error": "day_revision_inflight_limit",
            "message": f"Too many jobs still processing ({lim}). Wait for one to finish.",
            "limit": lim,
            "inflight": current,
        },
    )
