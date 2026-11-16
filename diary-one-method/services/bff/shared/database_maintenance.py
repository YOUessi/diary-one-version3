"""Bounded retention for transient PostgreSQL BFF state."""
from __future__ import annotations

import asyncio
from datetime import datetime, timedelta, timezone
from typing import Any

from sqlalchemy import and_, delete, or_

from shared.models import (
    AccountDeletionReceipt,
    AuthSession,
    DailyQuotaUsage,
    OtpChallenge,
    ServiceAdmissionLease,
)

MAINTENANCE_INTERVAL_SECONDS = 6 * 60 * 60
QUOTA_RETENTION_DAYS = 32
OTP_RETENTION_SECONDS = 24 * 60 * 60


async def prune_expired_database_state(session: Any, *, now: datetime | None = None) -> dict[str, int]:
    """Delete only expired/transient rows and commit all pruning atomically."""
    current = now or datetime.now(timezone.utc)
    otp_cutoff = current - timedelta(seconds=OTP_RETENTION_SECONDS)
    quota_cutoff = current.date() - timedelta(days=QUOTA_RETENTION_DAYS)
    statements = {
        "auth_sessions": delete(AuthSession).where(AuthSession.expires_at <= current),
        "account_deletion_receipts": delete(AccountDeletionReceipt).where(
            AccountDeletionReceipt.expires_at <= current,
        ),
        "daily_quota_usage": delete(DailyQuotaUsage).where(
            DailyQuotaUsage.quota_day < quota_cutoff,
        ),
        "otp_challenges": delete(OtpChallenge).where(and_(
            OtpChallenge.window_start < otp_cutoff,
            or_(OtpChallenge.sent_at.is_(None), OtpChallenge.sent_at < otp_cutoff),
            or_(OtpChallenge.expires_at.is_(None), OtpChallenge.expires_at < otp_cutoff),
        )),
        "service_admission_leases": delete(ServiceAdmissionLease).where(
            ServiceAdmissionLease.expires_at <= current,
        ),
    }
    removed: dict[str, int] = {}
    for name, statement in statements.items():
        result = await session.execute(statement)
        removed[name] = max(0, int(result.rowcount or 0))
    await session.commit()
    return removed


async def run_database_maintenance_once(session_factory=None) -> dict[str, int]:
    if session_factory is None:
        from shared.db import AsyncSessionLocal
        session_factory = AsyncSessionLocal
    async with session_factory() as session:
        return await prune_expired_database_state(session)


async def database_maintenance_loop(
    session_factory=None,
    *,
    interval_seconds: int = MAINTENANCE_INTERVAL_SECONDS,
) -> None:
    """Run bounded cleanup periodically; startup performs the first strict run."""
    while True:
        await asyncio.sleep(max(60, interval_seconds))
        try:
            removed = await run_database_maintenance_once(session_factory)
            if any(removed.values()):
                print(f"[bff] database maintenance removed {sum(removed.values())} expired rows", flush=True)
        except asyncio.CancelledError:
            raise
        except Exception:  # A later interval retries; never expose database details.
            print("[bff] database maintenance failed; retry scheduled", flush=True)
