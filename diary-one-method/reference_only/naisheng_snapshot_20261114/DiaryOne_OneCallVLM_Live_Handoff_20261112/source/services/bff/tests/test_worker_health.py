import json
from types import SimpleNamespace

import pytest
from shared import worker_health


class PipelineDouble:
    def __init__(self, store):
        self.store = store
        self.commands = []

    def get(self, key):
        self.commands.append(("get", key))
        return self

    def ttl(self, key):
        self.commands.append(("ttl", key))
        return self

    def execute(self):
        return [getattr(self.store, command)(key) for command, key in self.commands]


class RedisDouble:
    def __init__(self):
        self.data = {}
        self.remaining = {}

    def __enter__(self): return self
    def __exit__(self, *args): pass

    def set(self, key, value, ex):
        self.key = key
        self.data[key] = value
        self.remaining[key] = ex

    def get(self, key):
        return self.data.get(key)

    def ttl(self, key):
        return self.remaining.get(key, -2)

    def scan_iter(self, *, match, count):
        prefix = match[:-1]
        return (key for key in sorted(self.data) if key.startswith(prefix))

    def pipeline(self, transaction=False):
        assert transaction is False
        return PipelineDouble(self)


def configure(monkeypatch, store):
    monkeypatch.setattr(worker_health, '_client', lambda: store)
    monkeypatch.setattr(worker_health, 'settings', SimpleNamespace(queue_key='test:jobs'))


def test_worker_lease_is_instance_scoped_and_expires(monkeypatch):
    store = RedisDouble()
    configure(monkeypatch, store)
    monkeypatch.setattr(worker_health, '_INSTANCE_ID', 'worker-one')
    assert worker_health.status() == {'available': False}
    worker_health.publish(1, 2)
    assert store.key == 'test:jobs:worker_heartbeat:worker-one'
    assert worker_health.status() == {
        'available': True, 'inflight': 1, 'concurrency': 2,
        'lease_remaining_seconds': 30,
    }
    store.remaining[store.key] = -2
    assert worker_health.status() == {'available': False}


def test_multiple_worker_leases_are_aggregated(monkeypatch):
    store = RedisDouble()
    configure(monkeypatch, store)
    monkeypatch.setattr(worker_health, '_INSTANCE_ID', 'worker-one')
    worker_health.publish(1, 2)
    monkeypatch.setattr(worker_health, '_INSTANCE_ID', 'worker-two')
    worker_health.publish(0, 3)
    store.remaining['test:jobs:worker_heartbeat:worker-two'] = 17
    assert worker_health.status() == {
        'available': True, 'inflight': 1, 'concurrency': 5,
        'lease_remaining_seconds': 17,
    }


def test_expired_worker_is_ignored_while_live_worker_remains(monkeypatch):
    store = RedisDouble()
    configure(monkeypatch, store)
    store.set('test:jobs:worker_heartbeat:expired', json.dumps({
        'inflight': 1, 'concurrency': 1,
    }), ex=30)
    store.remaining['test:jobs:worker_heartbeat:expired'] = -2
    store.set('test:jobs:worker_heartbeat:live', json.dumps({
        'inflight': 2, 'concurrency': 4,
    }), ex=30)
    assert worker_health.status() == {
        'available': True, 'inflight': 2, 'concurrency': 4,
        'lease_remaining_seconds': 30,
    }


def test_legacy_single_key_is_read_during_rolling_deploy(monkeypatch):
    store = RedisDouble()
    configure(monkeypatch, store)
    store.set('test:jobs:worker_heartbeat', json.dumps({
        'inflight': 1, 'concurrency': 2,
    }), ex=30)
    assert worker_health.status() == {
        'available': True, 'inflight': 1, 'concurrency': 2,
        'lease_remaining_seconds': 30,
    }


@pytest.mark.parametrize('payload,ttl', [
    ('bad-json', 30), ('{}', 30), ('[]', 30),
    (json.dumps({'inflight': 2, 'concurrency': 1}), 30),
    (json.dumps({'inflight': 0, 'concurrency': 0}), 30),
    (json.dumps({'inflight': True, 'concurrency': 1}), 30),
    (json.dumps({'inflight': 0, 'concurrency': 1}), -1),
])
def test_corrupt_or_non_expiring_lease_cannot_report_worker_ready(monkeypatch, payload, ttl):
    store = RedisDouble()
    configure(monkeypatch, store)
    store.set('test:jobs:worker_heartbeat:bad', payload, ex=30)
    store.remaining['test:jobs:worker_heartbeat:bad'] = ttl
    assert worker_health.status() == {'available': False}


def test_worker_lease_scan_is_bounded(monkeypatch):
    store = RedisDouble()
    configure(monkeypatch, store)
    for index in range(worker_health.MAX_WORKER_LEASES + 1):
        store.set(f'test:jobs:worker_heartbeat:{index:03d}', json.dumps({
            'inflight': 0, 'concurrency': 1,
        }), ex=30)
    assert worker_health.status() == {'available': False}


def test_unavailable_redis_is_not_mistaken_for_running_worker(monkeypatch):
    def fail(): raise OSError('offline')
    monkeypatch.setattr(worker_health, '_client', fail)
    assert worker_health.status() == {'available': False}
