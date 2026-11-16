from sqlalchemy.schema import CreateTable
from sqlalchemy.dialects import postgresql

from shared.models import (
    AccountScope, AuthSession, CloudJob, DailyQuotaUsage, OtpChallenge, OtpGlobalLimit,
    ServiceAdmissionGate, ServiceAdmissionLease,
)
from shared.schema_migrations import SCHEMA_VERSION, STATEMENTS


def test_schema_migrations_are_idempotent_and_cover_existing_volume_gaps():
    joined = "\n".join(STATEMENTS).lower()
    assert SCHEMA_VERSION == 7
    assert "create table if not exists diary_schema_migrations" in joined
    assert "add column if not exists owner_email" in joined
    assert "add column if not exists input_fingerprint" in joined
    assert "create index if not exists ix_cloud_jobs_owner_email" in joined
    assert "create unique index if not exists uq_cloud_jobs_day_revision_id" in joined
    assert "ix_account_deletion_receipts_expires_at" in joined
    assert "create table if not exists daily_quota_usage" in joined
    assert "primary key (quota_day, caller_key)" in joined
    assert "ck_daily_quota_usage_nonnegative" in joined
    assert "ix_daily_quota_usage_caller_key" in joined
    assert "create table if not exists auth_sessions" in joined
    assert "ix_auth_sessions_email" in joined
    assert "ix_auth_sessions_expires_at" in joined
    assert "create table if not exists account_scopes" in joined
    assert "create table if not exists otp_challenges" in joined
    assert "ck_otp_challenges_attempts_nonnegative" in joined
    assert "ck_otp_challenges_requests_nonnegative" in joined
    assert "ix_otp_challenges_expires_at" in joined
    assert "ix_otp_challenges_window_start" in joined
    assert "create table if not exists otp_global_limits" in joined
    assert "ck_otp_global_limits_requests_nonnegative" in joined
    assert "create table if not exists service_admission_gates" in joined
    assert "create table if not exists service_admission_leases" in joined
    assert "ix_service_admission_leases_resource" in joined
    assert "ix_service_admission_leases_expires_at" in joined
    assert "on conflict (version) do nothing" in joined


def test_new_cloud_job_table_has_database_unique_revision_constraint():
    ddl = str(CreateTable(CloudJob.__table__).compile(dialect=postgresql.dialect()))
    assert "CONSTRAINT uq_cloud_jobs_day_revision_id UNIQUE (day_revision_id)" in ddl


def test_new_quota_table_has_composite_database_primary_key():
    ddl = str(CreateTable(DailyQuotaUsage.__table__).compile(dialect=postgresql.dialect()))
    assert "PRIMARY KEY (quota_day, caller_key)" in ddl
    assert "CONSTRAINT ck_daily_quota_usage_nonnegative CHECK (used >= 0)" in ddl


def test_new_database_auth_tables_store_hashes_and_stable_scopes():
    sessions = str(CreateTable(AuthSession.__table__).compile(dialect=postgresql.dialect()))
    scopes = str(CreateTable(AccountScope.__table__).compile(dialect=postgresql.dialect()))
    assert "token_hash VARCHAR(71)" in sessions
    assert "email VARCHAR(320) NOT NULL" in sessions
    assert "expires_at TIMESTAMP WITH TIME ZONE NOT NULL" in sessions
    assert "PRIMARY KEY (email)" in scopes
    assert "UNIQUE (scope)" in scopes


def test_new_database_otp_tables_are_bounded_and_transactional():
    challenges = str(CreateTable(OtpChallenge.__table__).compile(dialect=postgresql.dialect()))
    global_limit = str(CreateTable(OtpGlobalLimit.__table__).compile(dialect=postgresql.dialect()))
    assert "code_hash VARCHAR(64)" in challenges
    assert "salt VARCHAR(32)" in challenges
    assert "CONSTRAINT ck_otp_challenges_attempts_nonnegative CHECK (attempts >= 0)" in challenges
    assert "CONSTRAINT ck_otp_challenges_requests_nonnegative CHECK (requests >= 0)" in challenges
    assert "PRIMARY KEY (key)" in global_limit
    assert "CONSTRAINT ck_otp_global_limits_requests_nonnegative CHECK (requests >= 0)" in global_limit


def test_new_service_admission_tables_have_global_gate_and_expiring_leases():
    gates = str(CreateTable(ServiceAdmissionGate.__table__).compile(dialect=postgresql.dialect()))
    leases = str(CreateTable(ServiceAdmissionLease.__table__).compile(dialect=postgresql.dialect()))
    assert "PRIMARY KEY (resource)" in gates
    assert "lease_id VARCHAR(36) NOT NULL" in leases
    assert "resource VARCHAR(64) NOT NULL" in leases
    assert "expires_at TIMESTAMP WITH TIME ZONE NOT NULL" in leases


def test_legacy_migration_preserves_unverified_history_and_prevents_new_duplicates():
    import sqlite3
    from contextlib import closing
    import pytest

    index_ddl = next(sql for sql in STATEMENTS if sql.startswith("CREATE UNIQUE INDEX")
                     and "uq_cloud_jobs_day_revision_id" in sql)
    with closing(sqlite3.connect(":memory:")) as db:
        db.execute("CREATE TABLE cloud_jobs (day_revision_id TEXT NOT NULL, input_fingerprint TEXT)")
        db.executemany("INSERT INTO cloud_jobs VALUES (?, NULL)", [("old",), ("old",)])
        db.execute(index_ddl)
        db.execute("INSERT INTO cloud_jobs VALUES ('new', 'first')")
        with pytest.raises(sqlite3.IntegrityError):
            db.execute("INSERT INTO cloud_jobs VALUES ('new', 'retry')")
        assert db.execute("SELECT count(*) FROM cloud_jobs").fetchone() == (3,)
