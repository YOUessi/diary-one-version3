"""Offline RSA signature/claims checks; no Apple credentials or network."""
import asyncio
import time
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import rsa
from fastapi import HTTPException

from shared import oauth
from shared.sessions import SessionStore


@pytest.fixture(scope='module')
def key():
    return rsa.generate_private_key(public_exponent=65537, key_size=2048)


@pytest.fixture
def claims(monkeypatch, key):
    monkeypatch.setattr(oauth, 'settings', SimpleNamespace(apple_client_ids='our.app, our.app.internal'))
    jwk = jwt.algorithms.RSAAlgorithm.to_jwk(key.public_key(), as_dict=True)
    jwk['kid'] = 'offline-test'
    monkeypatch.setattr(oauth, '_apple_jwks', AsyncMock(return_value={'keys': [jwk]}))
    return dict(iss='https://appleid.apple.com', aud='our.app.internal', exp=int(time.time()) + 600,
                iat=int(time.time()), sub='opaque-apple-subject', email=' User@Example.com ', email_verified=True)


def exchange(claims, key, sessions):
    token = jwt.encode(claims, key, algorithm='RS256', headers={'kid': 'offline-test'})
    return asyncio.run(oauth.exchange_oauth(oauth.OAuthBody(provider='apple', identity_token=token), sessions))


def test_real_signature_for_configured_native_audience_issues_verified_account(claims, key, tmp_path):
    sessions = SessionStore(tmp_path / 'sessions.json')
    result = exchange(claims, key, sessions)
    assert result['provider'] == 'apple'
    assert sessions.resolve_email(result['session_token']) == 'user@example.com'


@pytest.mark.parametrize('fault', ['other_app', 'expired', 'missing_exp', 'unverified_email',
                                  'missing_sub', 'other_issuer', 'missing_email', 'future_iat'])
def test_wrong_or_incomplete_signed_identity_does_not_create_session(claims, key, fault):
    if fault == 'other_app': claims['aud'] = 'host.exp.Exponent'
    elif fault == 'expired': claims['exp'] = int(time.time()) - 30
    elif fault == 'missing_exp': claims.pop('exp')
    elif fault == 'unverified_email': claims['email_verified'] = False
    elif fault == 'missing_sub': claims.pop('sub')
    elif fault == 'other_issuer': claims['iss'] = 'https://attacker.invalid'
    elif fault == 'missing_email': claims.pop('email')
    else: claims['iat'] = int(time.time()) + 3600
    sessions = Mock()
    with pytest.raises(HTTPException) as caught:
        exchange(claims, key, sessions)
    assert caught.value.status_code == 401
    sessions.register.assert_not_called()


def test_wrong_signing_key_is_rejected(claims):
    other_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    sessions = Mock()
    with pytest.raises(HTTPException) as caught:
        exchange(claims, other_key, sessions)
    assert caught.value.status_code == 401
    sessions.register.assert_not_called()


def test_no_apple_configuration_fails_before_fetching_keys(monkeypatch):
    monkeypatch.setattr(oauth, 'settings', SimpleNamespace(apple_client_ids=''))
    jwks = Mock()
    monkeypatch.setattr(jwt, 'PyJWKClient', jwks)
    with pytest.raises(HTTPException) as caught:
        oauth._verified_apple_email('unused-token')
    assert caught.value.status_code == 503
    jwks.assert_not_called()
