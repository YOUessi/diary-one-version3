"""PostgreSQL-backed, replica-safe production submission quota."""
from __future__ import annotations

from datetime import date, datetime, timedelta, timezone

from fastapi import HTTPException
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession


async def consume_database_quota(
    session: AsyncSession, caller_key: str, *, limit: int, quota_day: date,
) -> int:
    if limit <= 0:
        return 0
    used = await session.scalar(text("""
        INSERT INTO daily_quota_usage (quota_day, caller_key, used)
        VALUES (:quota_day, :caller_key, 1)
        ON CONFLICT (quota_day, caller_key) DO UPDATE
        SET used = daily_quota_usage.used + 1
        WHERE daily_quota_usage.used < :limit
        RETURNING used
    """), {"quota_day": quota_day, "caller_key": caller_key, "limit": limit})
    if used is not None:
        return int(used)
    current = await session.scalar(text("""
        SELECT used FROM daily_quota_usage
        WHERE quota_day = :quota_day AND caller_key = :caller_key
    """), {"quota_day": quota_day, "caller_key": caller_key})
    now = datetime.now(timezone.utc)
    reset = (now + timedelta(days=1)).replace(hour=0, minute=0, second=0, microsecond=0)
    raise HTTPException(
        status_code=429,
        headers={"Retry-After": str(max(1, int((reset - now).total_seconds()) + 1))},
        detail={
            "error": "day_revision_quota_exceeded",
            "message": f"Daily upload limit reached ({limit}). Try again tomorrow.",
            "limit": limit,
            "used": int(current or limit),
            "reset": "UTC midnight",
        },
    )
