from unittest.mock import Mock

import pytest
from urllib3.exceptions import ReadTimeoutError

from shared import storage


def test_storage_transport_bounds_connect_and_read_and_disables_implicit_retries(monkeypatch):
    factory = Mock()
    monkeypatch.setattr(storage, 'Minio', factory)
    storage.minio_client()
    kwargs = factory.call_args.kwargs
    assert kwargs['secure'] == storage.settings.minio_secure
    pool = kwargs['http_client']
    timeout = pool.connection_pool_kw['timeout']
    assert timeout.connect_timeout == 3
    assert timeout.read_timeout == 30
    retry = pool.connection_pool_kw['retries']
    assert retry.total == retry.connect == retry.read == retry.redirect == retry.status == 0
    assert pool.connection_pool_kw['cert_reqs'] == 'CERT_REQUIRED'


def test_storage_transport_is_accepted_by_installed_minio_client():
    # Constructor only: no network and no credentials are emitted.
    assert isinstance(storage.minio_client(), storage.Minio)


def test_download_read_timeout_releases_response_and_surfaces_failure():
    response = Mock()
    response.read.side_effect = ReadTimeoutError(None, '/evidence', 'lost reply')
    client = Mock()
    client.get_object.return_value = response
    with pytest.raises(ReadTimeoutError):
        storage.download_bytes(client, 'user/job/frames/one.jpg')
    response.close.assert_called_once()
    response.release_conn.assert_called_once()
    client.get_object.assert_called_once()


def test_upload_timeout_is_not_swallowed_or_repeated():
    client = Mock()
    client.bucket_exists.return_value = True
    client.put_object.side_effect = ReadTimeoutError(None, '/evidence', 'write outcome unknown')
    with pytest.raises(ReadTimeoutError):
        storage.upload_bytes(client, 'user/job/bundle.json', b'{}', 'application/json')
    client.put_object.assert_called_once()


def test_bucket_probe_timeout_never_starts_object_write():
    client = Mock()
    client.bucket_exists.side_effect = ReadTimeoutError(None, '/bucket', 'lost reply')
    with pytest.raises(ReadTimeoutError):
        storage.upload_bytes(client, 'user/job/bundle.json', b'{}', 'application/json')
    client.put_object.assert_not_called()
