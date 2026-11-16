"""Small idempotent PostgreSQL migrations for the bounded BFF schema."""

SCHEMA_VERSION = 7

STATEMENTS = (
    "CREATE TABLE IF NOT EXISTS diary_schema_migrations (version INTEGER PRIMARY KEY, applied_at TIMESTAMPTZ NOT NULL DEFAULT now())",
    "ALTER TABLE cloud_jobs ADD COLUMN IF NOT EXISTS owner_email VARCHAR(320)",
    "ALTER TABLE cloud_jobs ADD COLUMN IF NOT EXISTS input_fingerprint VARCHAR(64)",
    "CREATE INDEX IF NOT EXISTS ix_cloud_jobs_owner_email ON cloud_jobs (owner_email)",
    "CREATE UNIQUE INDEX IF NOT EXISTS uq_cloud_jobs_day_revision_id ON cloud_jobs (day_revision_id) WHERE input_fingerprint IS NOT NULL",
    "CREATE INDEX IF NOT EXISTS ix_account_deletion_receipts_expires_at ON account_deletion_receipts (expires_at)",
    "CREATE TABLE IF NOT EXISTS daily_quota_usage (quota_day DATE NOT NULL, caller_key VARCHAR(400) NOT NULL, used INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (quota_day, caller_key), CONSTRAINT ck_daily_quota_usage_nonnegative CHECK (used >= 0))",
    "CREATE INDEX IF NOT EXISTS ix_daily_quota_usage_caller_key ON daily_quota_usage (caller_key)",
    "CREATE TABLE IF NOT EXISTS auth_sessions (token_hash VARCHAR(71) PRIMARY KEY, email VARCHAR(320) NOT NULL, expires_at TIMESTAMPTZ NOT NULL)",
    "CREATE INDEX IF NOT EXISTS ix_auth_sessions_email ON auth_sessions (email)",
    "CREATE INDEX IF NOT EXISTS ix_auth_sessions_expires_at ON auth_sessions (expires_at)",
    "CREATE TABLE IF NOT EXISTS account_scopes (email VARCHAR(320) PRIMARY KEY, scope VARCHAR(36) NOT NULL UNIQUE)",
    "CREATE TABLE IF NOT EXISTS otp_challenges (email VARCHAR(320) PRIMARY KEY, code_hash VARCHAR(64), salt VARCHAR(32), expires_at TIMESTAMPTZ, attempts INTEGER NOT NULL DEFAULT 0, sent_at TIMESTAMPTZ, window_start TIMESTAMPTZ NOT NULL, requests INTEGER NOT NULL DEFAULT 0, updated_at TIMESTAMPTZ NOT NULL DEFAULT now(), CONSTRAINT ck_otp_challenges_attempts_nonnegative CHECK (attempts >= 0), CONSTRAINT ck_otp_challenges_requests_nonnegative CHECK (requests >= 0))",
    "CREATE INDEX IF NOT EXISTS ix_otp_challenges_expires_at ON otp_challenges (expires_at)",
    "CREATE INDEX IF NOT EXISTS ix_otp_challenges_window_start ON otp_challenges (window_start)",
    "CREATE TABLE IF NOT EXISTS otp_global_limits (key VARCHAR(32) PRIMARY KEY, window_start TIMESTAMPTZ NOT NULL, requests INTEGER NOT NULL DEFAULT 0, CONSTRAINT ck_otp_global_limits_requests_nonnegative CHECK (requests >= 0))",
    "CREATE TABLE IF NOT EXISTS service_admission_gates (resource VARCHAR(64) PRIMARY KEY)",
    "CREATE TABLE IF NOT EXISTS service_admission_leases (lease_id VARCHAR(36) PRIMARY KEY, resource VARCHAR(64) NOT NULL, expires_at TIMESTAMPTZ NOT NULL)",
    "CREATE INDEX IF NOT EXISTS ix_service_admission_leases_resource ON service_admission_leases (resource)",
    "CREATE INDEX IF NOT EXISTS ix_service_admission_leases_expires_at ON service_admission_leases (expires_at)",
    f"INSERT INTO diary_schema_migrations (version) VALUES ({SCHEMA_VERSION}) ON CONFLICT (version) DO NOTHING",
)
