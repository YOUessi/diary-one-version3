"""Short Redis lease from the actual worker loop, not a cached startup flag."""
import json
import time
import uuid
from itertools import islice

import redis
from shared.config import settings

LEASE_SECONDS = 30
HEARTBEAT_SECONDS = 5
MAX_WORKER_LEASES = 64
_INSTANCE_ID = uuid.uuid4().hex


def _client():
    return redis.from_url(settings.redis_url, decode_responses=True,
                          socket_connect_timeout=2, socket_timeout=2)


def _prefix():
    return settings.queue_key + ':worker_heartbeat'


def _key(instance_id: str | None = None):
    return _prefix() if instance_id is None else _prefix() + ':' + instance_id


def publish(inflight: int, concurrency: int):
    payload = {'observed_at': time.time(), 'inflight': inflight, 'concurrency': concurrency}
    with _client() as client:
        client.set(_key(_INSTANCE_ID), json.dumps(payload), ex=LEASE_SECONDS)


def _valid_lease(raw, ttl):
    try:
        payload = json.loads(raw) if raw else None
    except (TypeError, ValueError, json.JSONDecodeError):
        return None
    if not isinstance(payload, dict) or type(ttl) is not int or not 0 < ttl <= LEASE_SECONDS:
        return None
    inflight, concurrency = payload.get('inflight'), payload.get('concurrency')
    if (type(inflight) is not int or type(concurrency) is not int
            or not 1 <= concurrency <= 8 or not 0 <= inflight <= concurrency):
        return None
    return inflight, concurrency, ttl


def status():
    # Redis expiry supplies lease lifetime without comparing two hosts' clocks.
    try:
        with _client() as client:
            # The unsuffixed key is retained as a read-only rolling-deploy
            # compatibility source for an older worker replica.
            keys = [_key(), *list(islice(client.scan_iter(
                match=_prefix() + ':*', count=MAX_WORKER_LEASES,
            ), MAX_WORKER_LEASES + 1))]
            keys = list(dict.fromkeys(keys))
            if len(keys) > MAX_WORKER_LEASES + 1:
                return {'available': False}
            pipeline = client.pipeline(transaction=False)
            for key in keys:
                pipeline.get(key)
                pipeline.ttl(key)
            values = pipeline.execute()
        leases = []
        for index in range(0, len(values), 2):
            lease = _valid_lease(values[index], values[index + 1])
            if lease is not None:
                leases.append(lease)
        if not leases:
            return {'available': False}
        return {
            'available': True,
            'inflight': sum(lease[0] for lease in leases),
            'concurrency': sum(lease[1] for lease in leases),
            'lease_remaining_seconds': min(lease[2] for lease in leases),
        }
    except Exception:
        return {'available': False}
