"""Crash-recoverable PostgreSQL admission leases for bounded BFF work."""
from __future__ import annotations

import asyncio
import logging
import re
import uuid
from datetime import datetime, timedelta, timezone

from sqlalchemy import delete, func, select, text, update

from shared.models import ServiceAdmissionGate, ServiceAdmissionLease

logger = logging.getLogger(__name__)


async def _drained_thread_call(function, *args):
    """Finish lease mutation before propagating request cancellation."""
    task = asyncio.create_task(asyncio.to_thread(function, *args))
    try:
        return await asyncio.shield(task)
    except asyncio.CancelledError:
        try:
            await task
        except Exception:
            pass
        raise


class DatabaseAdmissionLease:
    def __init__(self, store: "DatabaseAdmissionStore", lease_id: str, resource: str) -> None:
        self.store = store
        self.lease_id = lease_id
        self.resource = resource
        self._heartbeat_task: asyncio.Task | None = None
        self._release_lock = asyncio.Lock()
        self._released = False

    def start(self) -> None:
        if self.store.heartbeat_seconds > 0:
            self._heartbeat_task = asyncio.create_task(self._heartbeat())

    async def _heartbeat(self) -> None:
        while True:
            await asyncio.sleep(self.store.heartbeat_seconds)
            try:
                renewed = await asyncio.to_thread(self.store._renew_sync, self.lease_id)
            except Exception:
                # The original TTL remains a bounded fail-safe. Do not cancel a
                # request in the middle of an ambiguous storage write.
                logger.exception("Admission lease heartbeat failed for %s", self.resource)
                return
            if not renewed:
                logger.error("Admission lease was lost for %s", self.resource)
                return

    async def release(self) -> None:
        async with self._release_lock:
            if self._released:
                return
            heartbeat = self._heartbeat_task
            self._heartbeat_task = None
            if heartbeat is not None:
                heartbeat.cancel()
                try:
                    await heartbeat
                except asyncio.CancelledError:
                    pass
            await _drained_thread_call(self.store._release_sync, self.lease_id)
            self._released = True

    async def __aenter__(self) -> "DatabaseAdmissionLease":
        return self

    async def __aexit__(self, exc_type, exc, traceback) -> None:
        await self.release()


class DatabaseAdmissionStore:
    def __init__(
        self,
        session_factory=None,
        *,
        lease_seconds: int = 15 * 60,
        heartbeat_seconds: int = 60,
    ) -> None:
        if lease_seconds < 30:
            raise ValueError("lease_seconds_too_short")
        if heartbeat_seconds < 0 or heartbeat_seconds >= lease_seconds:
            raise ValueError("invalid_heartbeat_seconds")
        self._session_factory = session_factory
        self.lease_seconds = lease_seconds
        self.heartbeat_seconds = heartbeat_seconds

    def _factory(self):
        if self._session_factory is not None:
            return self._session_factory
        from shared.db import SyncSessionLocal
        return SyncSessionLocal

    @staticmethod
    def _resource(value: str) -> str:
        resource = value.strip().lower()
        if not re.fullmatch(r"[a-z][a-z0-9_]{0,63}", resource):
            raise ValueError("invalid_admission_resource")
        return resource

    def _acquire_sync(self, resource: str, limit: int) -> tuple[str, str] | None:
        resource = self._resource(resource)
        if type(limit) is not int or limit <= 0:
            raise ValueError("invalid_admission_limit")
        now = datetime.now(timezone.utc)
        lease_id = str(uuid.uuid4())
        with self._factory()() as session, session.begin():
            session.execute(text("""
                INSERT INTO service_admission_gates (resource)
                VALUES (:resource)
                ON CONFLICT (resource) DO NOTHING
            """), {"resource": resource})
            gate = session.scalar(
                select(ServiceAdmissionGate)
                .where(ServiceAdmissionGate.resource == resource)
                .with_for_update()
            )
            if gate is None:
                raise RuntimeError("admission_gate_not_persisted")
            session.execute(delete(ServiceAdmissionLease).where(
                ServiceAdmissionLease.resource == resource,
                ServiceAdmissionLease.expires_at <= now,
            ))
            active = session.scalar(
                select(func.count())
                .select_from(ServiceAdmissionLease)
                .where(ServiceAdmissionLease.resource == resource)
            )
            if int(active or 0) >= limit:
                return None
            session.add(ServiceAdmissionLease(
                lease_id=lease_id,
                resource=resource,
                expires_at=now + timedelta(seconds=self.lease_seconds),
            ))
        return lease_id, resource

    async def acquire(self, resource: str, *, limit: int) -> DatabaseAdmissionLease | None:
        acquired = await asyncio.to_thread(self._acquire_sync, resource, limit)
        if acquired is None:
            return None
        lease = DatabaseAdmissionLease(self, *acquired)
        lease.start()
        return lease

    def _renew_sync(self, lease_id: str) -> bool:
        expires = datetime.now(timezone.utc) + timedelta(seconds=self.lease_seconds)
        with self._factory()() as session, session.begin():
            result = session.execute(update(ServiceAdmissionLease).where(
                ServiceAdmissionLease.lease_id == lease_id,
            ).values(expires_at=expires))
            return result.rowcount == 1

    def _release_sync(self, lease_id: str) -> None:
        with self._factory()() as session, session.begin():
            session.execute(delete(ServiceAdmissionLease).where(
                ServiceAdmissionLease.lease_id == lease_id,
            ))
