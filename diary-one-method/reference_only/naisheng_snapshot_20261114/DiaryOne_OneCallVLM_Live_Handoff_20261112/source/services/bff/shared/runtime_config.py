"""Production startup gate. It reports setting names, never secret values."""
from __future__ import annotations

from urllib.parse import urlsplit


def production_configuration_errors(settings) -> list[str]:
    if str(getattr(settings, "app_environment", "development")).strip().lower() != "production":
        return []
    errors: list[str] = []
    if str(getattr(settings, "deployment_revision", "")).strip() in {"", "unversioned"}:
        errors.append("deployment_revision")
    for name in ("allow_lab_auth", "allow_mock_preview", "expose_otp_in_response"):
        if bool(getattr(settings, name, False)):
            errors.append(name)
    if not (str(getattr(settings, "smtp_host", "")).strip()
            and str(getattr(settings, "smtp_from", "")).strip()):
        errors.append("smtp_delivery")
    if str(getattr(settings, "smtp_security", "ssl")).strip().lower() not in {"ssl", "starttls"}:
        errors.append("smtp_security")
    smtp_port = getattr(settings, "smtp_port", 465)
    if type(smtp_port) is not int or not 1 <= smtp_port <= 65535:
        errors.append("smtp_port")
    otp_ttl = getattr(settings, "otp_ttl_seconds", 600)
    if type(otp_ttl) is not int or not 120 <= otp_ttl <= 1800:
        errors.append("otp_ttl_seconds")
    if str(getattr(settings, "minio_access_key", "")).strip() in {"", "minioadmin"}:
        errors.append("minio_access_key")
    if str(getattr(settings, "minio_secret_key", "")).strip() in {"", "minioadmin"}:
        errors.append("minio_secret_key")
    if not bool(getattr(settings, "minio_secure", False)):
        errors.append("minio_secure")
    for name in ("database_url", "database_url_sync"):
        value = str(getattr(settings, name, ""))
        if not value or "diary:diary@" in value:
            errors.append(name)
    if not bool(getattr(settings, "database_tls_required", False)):
        errors.append("database_tls_required")
    x02 = urlsplit(str(getattr(settings, "x02_base_url", "")))
    if x02.scheme not in {"http", "https"} or not x02.hostname or x02.username or x02.password:
        errors.append("x02_base_url")
    if x02.hostname not in {"127.0.0.1", "localhost", "::1"} and not str(getattr(settings, "x02_token", "")).strip():
        errors.append("x02_token")
    return sorted(set(errors))


def require_safe_runtime(settings) -> None:
    errors = production_configuration_errors(settings)
    if errors:
        raise RuntimeError("unsafe_production_configuration:" + ",".join(errors))
