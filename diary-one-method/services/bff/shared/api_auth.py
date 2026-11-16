import secrets

from fastapi import HTTPException

from shared.sessions import SessionStore

MAX_BEARER_TOKEN_LENGTH = 4096

def parse_bearer(authorization: str | None) -> str | None:
    if not authorization:
        return None
    parts = authorization.split()
    if len(parts) != 2 or parts[0].lower() != "bearer":
        return None
    token = parts[1]
    if len(token) > MAX_BEARER_TOKEN_LENGTH:
        return None
    return token


def require_api_bearer(
    authorization: str | None,
    api_token: str,
    sessions: SessionStore | None,
    *,
    invalid_status: int = 401,
    allow_lab_auth: bool = False,
) -> None:
    """User sessions by default; shared/anonymous lab access requires an explicit opt-in."""
    token = parse_bearer(authorization)
    if not token:
        if allow_lab_auth and not api_token and not authorization:
            return
        raise HTTPException(status_code=401, detail="unauthorized")

    if allow_lab_auth and api_token and secrets.compare_digest(token, api_token):
        return

    if sessions and sessions.resolve_email(token):
        return

    raise HTTPException(status_code=invalid_status, detail="unauthorized")
