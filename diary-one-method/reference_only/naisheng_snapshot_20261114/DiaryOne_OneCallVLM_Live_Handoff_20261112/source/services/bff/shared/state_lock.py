"""Serialize JSON transactions across processes sharing one local data volume."""
from contextlib import contextmanager
import os
from pathlib import Path
import threading

_locks: dict[str, threading.RLock] = {}
_guard = threading.Lock()


@contextmanager
def state_lock(path: Path | None):
    key = str(path.resolve()) if path else 'memory'
    with _guard:
        lock = _locks.setdefault(key, threading.RLock())
    with lock:
        if path is None:
            yield
            return
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.with_suffix(path.suffix + '.lock').open('a+b') as handle:
            if os.name == 'nt':
                import msvcrt
                handle.seek(0, 2)
                if not handle.tell():
                    handle.write(b'0')
                    handle.flush()
                handle.seek(0)
                msvcrt.locking(handle.fileno(), msvcrt.LK_LOCK, 1)
            else:
                import fcntl
                fcntl.flock(handle.fileno(), fcntl.LOCK_EX)
            try:
                yield
            finally:
                if os.name == 'nt':
                    handle.seek(0)
                    msvcrt.locking(handle.fileno(), msvcrt.LK_UNLCK, 1)
                else:
                    fcntl.flock(handle.fileno(), fcntl.LOCK_UN)
