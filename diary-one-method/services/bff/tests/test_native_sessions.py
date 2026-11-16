import asyncio
import uuid
import pytest
from fastapi import HTTPException
from shared.sessions import SessionStore
from bff.routes import auth_otp


def test_scope_survives_token_rotation_and_store_restart(tmp_path):
    path = tmp_path / 'sessions.json'
    first = SessionStore(path)
    scope = first.account_scope(' User@Example.com ')
    assert str(uuid.UUID(scope)) == scope
    first.register('phone-one', 'user@example.com')
    first.revoke_token('phone-one')
    second = SessionStore(path)
    assert second.account_scope('user@example.com') == scope
    assert second.account_scope('another@example.com') != scope


def test_logout_revokes_only_the_presented_phone(tmp_path, monkeypatch):
    store = SessionStore(tmp_path / 'sessions.json')
    store.register('one', 'user@example.com')
    store.register('two', 'user@example.com')
    monkeypatch.setattr(auth_otp, '_sessions', store)
    before = asyncio.run(auth_otp.get_session('Bearer one'))
    assert before['mode'] == 'authenticated'
    assert asyncio.run(auth_otp.logout('Bearer one')) == {'ok': True}
    assert store.resolve_email('one') is None
    assert store.resolve_email('two') == 'user@example.com'
    assert asyncio.run(auth_otp.get_session('Bearer two'))['scope_id'] == before['scope_id']


def test_deleted_account_does_not_recover_its_old_storage_scope(tmp_path):
    store = SessionStore(tmp_path / 'sessions.json')
    old = store.account_scope('user@example.com')
    store.register('old-phone', 'user@example.com')
    store.revoke_email('user@example.com')
    assert store.resolve_email('old-phone') is None
    assert SessionStore(tmp_path / 'sessions.json').account_scope('user@example.com') != old


@pytest.mark.parametrize('authorization', [None, '', 'lab-token', 'Bearer invalid', 'Basic invalid'])
def test_native_session_never_accepts_lab_or_unverified_identity(tmp_path, monkeypatch, authorization):
    monkeypatch.setattr(auth_otp, '_sessions', SessionStore(tmp_path / 'sessions.json'))
    with pytest.raises(HTTPException) as error:
        asyncio.run(auth_otp.get_session(authorization))
    assert error.value.status_code == 401
