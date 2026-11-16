import io
from types import SimpleNamespace
from unittest.mock import Mock

import pytest

from shared import storage
from shared.models import JobStatus


class Response(io.BytesIO):
    def __init__(self, data):
        super().__init__(data)
        self.release_conn = Mock()
        self.read_sizes = []
    def read(self, size=-1):
        self.read_sizes.append(size)
        return super().read(size)


def client_for(objects, data):
    responses = []
    def get(bucket, name):
        response = Response(data[name])
        responses.append(response)
        return response
    return SimpleNamespace(list_objects=Mock(return_value=objects), get_object=Mock(side_effect=get)), responses


def test_download_streams_bounded_reads_and_releases_connection_on_overflow():
    client, responses = client_for([], {'job': b'123456'})
    with pytest.raises(ValueError, match='exceeds capacity'):
        storage.download_bytes(client, 'job', max_bytes=4)
    assert responses[0].closed
    responses[0].release_conn.assert_called_once()
    assert responses[0].read_sizes == [5]


def test_allowed_evidence_and_checkpoint_roundtrip_preserves_original_bytes(tmp_path):
    values = {'bundle.json': b'manifest', 'frames/frame_01.jpg': b'pixels',
              'mobileclip_features.json': b'vector', 'app_client_profile.json': b'profile',
              'worker_result_checkpoint.json': b'result'}
    objects = [SimpleNamespace(object_name='jobs/one/' + name, size=len(data)) for name, data in values.items()]
    client, responses = client_for(objects, {'jobs/one/' + name: data for name, data in values.items()})
    storage.download_to_dir(client, 'jobs/one/', tmp_path)
    for name, data in values.items():
        assert (tmp_path / name).read_bytes() == data
    assert all(response.closed for response in responses)
    for response in responses:
        response.release_conn.assert_called_once()


@pytest.mark.parametrize('name,size', [('bundle.json', 4 * 1024 * 1024 + 1),
    ('mobileclip_features.json', 8 * 1024 * 1024 + 1), ('worker_result_checkpoint.json', 16 * 1024 * 1024 + 1),
    ('frames/f1.jpg', 8 * 1024 * 1024 + 1), ('app_client_profile.json', 256 * 1024 + 1),
    ('frames/f1.jpg', True), ('frames/f1.jpg', -1)])
def test_oversized_or_invalid_listing_is_rejected_before_fetch(tmp_path, name, size):
    client, _ = client_for([SimpleNamespace(object_name='jobs/one/' + name, size=size)], {})
    with pytest.raises(ValueError, match='exceeds capacity'):
        storage.download_to_dir(client, 'jobs/one/', tmp_path)
    client.get_object.assert_not_called()


@pytest.mark.parametrize('name', ['jobs/other/frames/f1.jpg', 'jobs/one//frames/f1.jpg',
                                'jobs/one/frames/../../outside.jpg', 'jobs/one/original.mp4'])
def test_unexpected_or_other_job_objects_are_not_downloaded(tmp_path, name):
    client, _ = client_for([SimpleNamespace(object_name=name, size=1)], {})
    with pytest.raises(ValueError):
        storage.download_to_dir(client, 'jobs/one/', tmp_path)
    client.get_object.assert_not_called()


def test_missing_listing_size_does_not_bypass_total_stream_budget(tmp_path, monkeypatch):
    monkeypatch.setattr(storage, 'MAX_DOWNLOAD_BYTES', 3)
    objects = [SimpleNamespace(object_name='jobs/one/frames/f1.jpg'),
               SimpleNamespace(object_name='jobs/one/frames/f2.jpg')]
    client, responses = client_for(objects, {'jobs/one/frames/f1.jpg': b'ab', 'jobs/one/frames/f2.jpg': b'cd'})
    with pytest.raises(ValueError, match='exceeds capacity'):
        storage.download_to_dir(client, 'jobs/one/', tmp_path)
    assert not (tmp_path / 'frames/f2.jpg').exists()
    assert responses[-1].closed


def test_actual_size_change_is_rejected_without_writing_file(tmp_path):
    client, responses = client_for([SimpleNamespace(object_name='jobs/one/bundle.json', size=3)],
                                  {'jobs/one/bundle.json': b'ab'})
    with pytest.raises(ValueError, match='size changed'):
        storage.download_to_dir(client, 'jobs/one/', tmp_path)
    assert not (tmp_path / 'bundle.json').exists()
    assert responses[0].closed


def test_object_count_is_bounded_even_for_small_files(tmp_path, monkeypatch):
    monkeypatch.setattr(storage, 'MAX_DOWNLOAD_OBJECTS', 1)
    objects = [SimpleNamespace(object_name=f'jobs/one/frames/f{i}.jpg', size=1) for i in range(2)]
    client, _ = client_for(objects, {obj.object_name: b'a' for obj in objects})
    with pytest.raises(ValueError, match='Too many'):
        storage.download_to_dir(client, 'jobs/one/', tmp_path)
    assert client.get_object.call_count == 1


def test_oversized_recovery_file_ends_worker_without_another_model_call(tmp_path, monkeypatch):
    from worker import processor
    from test_worker_result_checkpoint import setup_worker
    _, job, session, model, _, _, saved = setup_worker(tmp_path, monkeypatch)
    client, _ = client_for([SimpleNamespace(object_name=job.object_prefix + 'worker_result_checkpoint.json',
                                            size=storage.MAX_CHECKPOINT_BYTES + 1)], {})
    monkeypatch.setattr(processor, 'minio_client', lambda: client)
    monkeypatch.setattr(processor, 'download_to_dir', storage.download_to_dir)
    processor.process_job_sync(str(job.id))
    assert job.status == JobStatus.failed
    assert 'exceeds capacity' in job.error
    model.assert_not_called()
    client.get_object.assert_not_called()
    assert session.commit.call_count == 2
    assert saved == []
