"""Large evidence checks must leave the API loop available to other requests."""
import asyncio
import threading

import pytest

from shared import upload_validation
from test_native_upload_contract import native_request


@pytest.mark.parametrize('operation', ['validate_evidence_image', 'validate_features'])
def test_expensive_upload_check_yields_api_loop_without_skipping_validation(monkeypatch, operation):
    original = getattr(upload_validation, operation)
    api_thread = threading.get_ident()
    released = threading.Event()
    executed = []

    async def scenario():
        loop = asyncio.get_running_loop()
        entered = asyncio.Event()

        def slow_check(*args):
            executed.append(threading.get_ident())
            loop.call_soon_threadsafe(entered.set)
            # The API loop must run to release the checker. Running the checker
            # directly in that loop would block and fail this assertion.
            assert released.wait(3), 'upload check blocked the API event loop'
            return original(*args)

        monkeypatch.setattr(upload_validation, operation, slow_check)
        task = asyncio.create_task(upload_validation.validate_upload(native_request()))
        try:
            await asyncio.wait_for(entered.wait(), timeout=2)
            released.set()
            result = await task
        finally:
            released.set()
            if not task.done():
                task.cancel()
            await asyncio.gather(task, return_exceptions=True)
        assert len(result[4]) == 1
        assert result[2] is not None

    asyncio.run(scenario())
    assert executed and all(thread != api_thread for thread in executed)
