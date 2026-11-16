import redis
from redis.backoff import NoBackoff
from redis.retry import Retry

from shared.config import settings


def redis_client(*, read_timeout: int = 3) -> redis.Redis:
    return redis.from_url(
        settings.redis_url,
        decode_responses=True,
        socket_connect_timeout=2,
        socket_timeout=read_timeout,
        retry_on_timeout=False,
        retry=Retry(NoBackoff(), 0),
    )


def enqueue_job(job_id: str) -> None:
    # Bounded notification channel. Postgres retains the durable pending work.
    with redis_client() as client:
        with client.pipeline() as pipe:
            pipe.lpush(settings.queue_key, job_id)
            pipe.ltrim(settings.queue_key, 0, 999)
            pipe.execute()


def blocking_pop_job(timeout: int = 5) -> str | None:
    if type(timeout) is not int or not 1 <= timeout <= 60:
        raise ValueError('Queue wait must be a bounded number of seconds')
    # The socket deadline must outlast BRPOP's normal empty-queue wait. A lost
    # server reply must still return control to the durable recovery scan.
    with redis_client(read_timeout=timeout + 2) as client:
        item = client.brpop(settings.queue_key, timeout=timeout)
    if not item:
        return None
    return item[1]
