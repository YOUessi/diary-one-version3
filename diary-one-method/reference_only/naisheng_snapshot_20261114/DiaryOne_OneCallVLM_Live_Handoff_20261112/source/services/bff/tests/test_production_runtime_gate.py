from types import SimpleNamespace

import pytest

from shared.runtime_config import production_configuration_errors, require_safe_runtime


def configuration(**changes):
    values = dict(
        app_environment="production", deployment_revision="release-20261112",
        allow_lab_auth=False, allow_mock_preview=False, expose_otp_in_response=False,
        smtp_host="smtp.example.com", smtp_from="noreply@example.com",
        smtp_security="ssl", smtp_port=465, otp_ttl_seconds=600,
        minio_access_key="unique-access", minio_secret_key="unique-secret", minio_secure=True,
        database_url="postgresql+asyncpg://app:secret@db:5432/diary",
        database_url_sync="postgresql+psycopg://app:secret@db:5432/diary",
        database_tls_required=True,
        x02_base_url="https://algorithm.example.com", x02_token="service-token",
    )
    values.update(changes)
    return SimpleNamespace(**values)


def test_development_runtime_is_not_blocked_by_local_defaults():
    assert production_configuration_errors(configuration(
        app_environment="development", allow_mock_preview=True,
        minio_access_key="minioadmin", minio_secret_key="minioadmin",
    )) == []


def test_safe_production_runtime_passes():
    require_safe_runtime(configuration())


def test_unsafe_production_runtime_fails_closed_without_secret_values():
    value = configuration(
        deployment_revision="unversioned", allow_lab_auth=True, allow_mock_preview=True,
        expose_otp_in_response=True, smtp_host="", smtp_from="",
        minio_access_key="minioadmin", minio_secret_key="minioadmin", minio_secure=False,
        database_url="postgresql+asyncpg://diary:diary@db/diary",
        database_url_sync="postgresql+psycopg://diary:diary@db/diary",
        database_tls_required=False,
        x02_base_url="http://algorithm.internal:8787", x02_token="",
    )
    with pytest.raises(RuntimeError) as caught:
        require_safe_runtime(value)
    message = str(caught.value)
    for name in ("deployment_revision", "allow_lab_auth", "allow_mock_preview",
                 "expose_otp_in_response", "smtp_delivery", "minio_access_key",
                 "minio_secret_key", "minio_secure", "database_url",
                 "database_url_sync", "database_tls_required", "x02_token"):
        assert name in message
    assert "minioadmin" not in message and "service-token" not in message


def test_loopback_algorithm_does_not_require_network_service_token():
    assert production_configuration_errors(configuration(
        x02_base_url="http://127.0.0.1:8787", x02_token=""
    )) == []


@pytest.mark.parametrize("changes,field", [
    ({"smtp_security": "none"}, "smtp_security"),
    ({"smtp_security": "invalid"}, "smtp_security"),
    ({"smtp_port": 0}, "smtp_port"),
    ({"smtp_port": 65536}, "smtp_port"),
    ({"otp_ttl_seconds": 60}, "otp_ttl_seconds"),
    ({"otp_ttl_seconds": 3600}, "otp_ttl_seconds"),
])
def test_production_rejects_unsafe_mail_transport_or_otp_lifetime(changes, field):
    assert field in production_configuration_errors(configuration(**changes))
