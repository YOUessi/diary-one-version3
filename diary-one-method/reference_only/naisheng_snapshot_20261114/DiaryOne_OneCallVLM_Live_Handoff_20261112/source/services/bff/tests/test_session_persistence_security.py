"""Bearer persistence must remain usable without storing replayable secrets."""
import json

from shared import sessions


def test_registered_session_persists_only_a_one_way_token_key(tmp_path):
    path = tmp_path / "sessions.json"
    token = "replayable-secret-token"

    store = sessions.SessionStore(path)
    store.register(token, "User@Example.com")

    raw = path.read_text(encoding="utf-8")
    saved = json.loads(raw)
    assert token not in raw
    assert list(saved) == [sessions.SessionStore._token_key(token)]
    assert sessions.SessionStore(path).resolve_email(token) == "user@example.com"


def test_legacy_plaintext_session_is_migrated_without_logging_out_device(monkeypatch, tmp_path):
    path = tmp_path / "sessions.json"
    token = "existing-device-token"
    monkeypatch.setattr(sessions.time, "time", lambda: 10_000.0)
    path.write_text(json.dumps({token: {
        "email": "user@example.com", "expires_at": 20_000.0,
    }}), encoding="utf-8")

    store = sessions.SessionStore(path)

    assert store.resolve_email(token) == "user@example.com"
    saved = path.read_text(encoding="utf-8")
    assert token not in saved
    assert sessions.SessionStore._token_key(token) in json.loads(saved)


def test_running_new_process_migrates_session_written_by_old_process(monkeypatch, tmp_path):
    path = tmp_path / "sessions.json"
    token = "token-written-during-rolling-deploy"
    monkeypatch.setattr(sessions.time, "time", lambda: 10_000.0)
    store = sessions.SessionStore(path)
    path.write_text(json.dumps({token: {
        "email": "user@example.com", "expires_at": 20_000.0,
    }}), encoding="utf-8")

    assert store.resolve_email(token) == "user@example.com"
    saved = path.read_text(encoding="utf-8")
    assert token not in saved
    assert sessions.SessionStore._token_key(token) in json.loads(saved)


def test_expired_sessions_are_removed_from_disk_on_restart(monkeypatch, tmp_path):
    path = tmp_path / "sessions.json"
    expired, valid = "expired-token", "valid-token"
    monkeypatch.setattr(sessions.time, "time", lambda: 10_000.0)
    path.write_text(json.dumps({
        expired: {"email": "old@example.com", "expires_at": 10_000.0},
        valid: {"email": "live@example.com", "expires_at": 20_000.0},
    }), encoding="utf-8")

    store = sessions.SessionStore(path)

    assert store.resolve_email(expired) is None
    assert store.resolve_email(valid) == "live@example.com"
    saved = path.read_text(encoding="utf-8")
    assert expired not in saved and valid not in saved
    assert list(json.loads(saved)) == [sessions.SessionStore._token_key(valid)]


def test_logout_removes_hashed_session_without_affecting_other_device(tmp_path):
    path = tmp_path / "sessions.json"
    store = sessions.SessionStore(path)
    store.register("phone-one", "user@example.com")
    store.register("phone-two", "user@example.com")

    store.revoke_token("phone-one")

    restored = sessions.SessionStore(path)
    assert restored.resolve_email("phone-one") is None
    assert restored.resolve_email("phone-two") == "user@example.com"
