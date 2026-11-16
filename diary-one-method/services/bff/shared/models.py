import enum
import uuid
from datetime import date, datetime

from sqlalchemy import CheckConstraint, Date, DateTime, Enum, Integer, String, Text, UniqueConstraint, func
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column


class Base(DeclarativeBase):
    pass


class JobStatus(str, enum.Enum):
    pending = "pending"
    processing = "processing"
    succeeded = "succeeded"
    failed = "failed"


class CloudJob(Base):
    __tablename__ = "cloud_jobs"
    __table_args__ = (UniqueConstraint("day_revision_id", name="uq_cloud_jobs_day_revision_id"),)

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    day_revision_id: Mapped[str] = mapped_column(String(128), index=True)
    owner_email: Mapped[str | None] = mapped_column(String(320), nullable=True, index=True)
    input_fingerprint: Mapped[str | None] = mapped_column(String(64), nullable=True)
    bundle_version: Mapped[str | None] = mapped_column(String(32), nullable=True)
    object_prefix: Mapped[str] = mapped_column(String(512))
    status: Mapped[JobStatus] = mapped_column(Enum(JobStatus), default=JobStatus.pending)
    message: Mapped[str | None] = mapped_column(String(512), nullable=True)
    error: Mapped[str | None] = mapped_column(Text, nullable=True)
    result: Mapped[dict | None] = mapped_column(JSONB, nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now()
    )


class AccountDeletionReceipt(Base):
    """Non-personal proof, committed in the same transaction as job deletion.

    The random capability itself is never stored. No email, source media or
    session token is retained here. A new registration has a different scope.
    """
    __tablename__ = "account_deletion_receipts"

    capability_hash: Mapped[str] = mapped_column(String(64), primary_key=True)
    account_scope: Mapped[str] = mapped_column(String(36))
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), index=True)


class DailyQuotaUsage(Base):
    """Production-wide day revision quota shared by every BFF replica."""
    __tablename__ = "daily_quota_usage"
    __table_args__ = (
        CheckConstraint("used >= 0", name="ck_daily_quota_usage_nonnegative"),
    )

    quota_day: Mapped[date] = mapped_column(Date, primary_key=True)
    caller_key: Mapped[str] = mapped_column(String(400), primary_key=True)
    used: Mapped[int] = mapped_column(Integer, nullable=False, default=0)


class AuthSession(Base):
    """Hashed bearer lookup shared by every production BFF replica."""
    __tablename__ = "auth_sessions"

    token_hash: Mapped[str] = mapped_column(String(71), primary_key=True)
    email: Mapped[str] = mapped_column(String(320), nullable=False, index=True)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, index=True)


class AccountScope(Base):
    """Stable server-owned storage namespace for one normalized account."""
    __tablename__ = "account_scopes"

    email: Mapped[str] = mapped_column(String(320), primary_key=True)
    scope: Mapped[str] = mapped_column(String(36), nullable=False, unique=True)


class OtpChallenge(Base):
    """One account's OTP challenge and abuse budget shared by all replicas."""
    __tablename__ = "otp_challenges"
    __table_args__ = (
        CheckConstraint("attempts >= 0", name="ck_otp_challenges_attempts_nonnegative"),
        CheckConstraint("requests >= 0", name="ck_otp_challenges_requests_nonnegative"),
    )

    email: Mapped[str] = mapped_column(String(320), primary_key=True)
    code_hash: Mapped[str | None] = mapped_column(String(64), nullable=True)
    salt: Mapped[str | None] = mapped_column(String(32), nullable=True)
    expires_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True, index=True)
    attempts: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    sent_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    window_start: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, index=True)
    requests: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now()
    )


class OtpGlobalLimit(Base):
    """Serialized production-wide OTP delivery budget."""
    __tablename__ = "otp_global_limits"
    __table_args__ = (
        CheckConstraint("requests >= 0", name="ck_otp_global_limits_requests_nonnegative"),
    )

    key: Mapped[str] = mapped_column(String(32), primary_key=True)
    window_start: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    requests: Mapped[int] = mapped_column(Integer, nullable=False, default=0)


class ServiceAdmissionGate(Base):
    """Serialization row for one production-wide bounded service resource."""
    __tablename__ = "service_admission_gates"

    resource: Mapped[str] = mapped_column(String(64), primary_key=True)


class ServiceAdmissionLease(Base):
    """Crash-recoverable ownership of one global service execution slot."""
    __tablename__ = "service_admission_leases"

    lease_id: Mapped[str] = mapped_column(String(36), primary_key=True)
    resource: Mapped[str] = mapped_column(String(64), nullable=False, index=True)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False, index=True)
