import asyncio
import json

import pytest
from fastapi import HTTPException

from shared import otp


@pytest.mark.parametrize('new_code', ['654321', '123456'])
def test_old_failed_delivery_cannot_invalidate_newer_issuance(monkeypatch, tmp_path, new_code):
    clock = [10000.0]
    monkeypatch.setattr(otp.time, 'time', lambda: clock[0])
    path = tmp_path / 'otp.json'
    first, second = otp.OtpStore(path), otp.OtpStore(path)

    async def scenario():
        old = await first.put('a@example.com', '123456', 10600)
        clock[0] += 61
        new = await second.put('a@example.com', new_code, 10661)
        assert old != new
        before = path.read_bytes()
        await first.invalidate('a@example.com', expected_salt=old)
        assert path.read_bytes() == before
        assert await second.verify('a@example.com', new_code) == ()
    asyncio.run(scenario())


def test_current_delivery_failure_removes_code_but_keeps_rate_limits(monkeypatch, tmp_path):
    monkeypatch.setattr(otp.time, 'time', lambda: 10000)
    path = tmp_path / 'otp.json'
    store = otp.OtpStore(path)

    async def scenario():
        issuance = await store.put('a@example.com', '123456', 10600)
        await store.invalidate('a@example.com', expected_salt=issuance)
        assert await store.verify('a@example.com', '123456') == ('no_otp_requested',)
        with pytest.raises(HTTPException) as error:
            await store.put('a@example.com', '654321', 10600)
        assert error.value.status_code == 429
        state = json.loads(path.read_text())['a@example.com']
        assert state['requests'] == 1 and state['attempts'] == 0
        assert state['sent_at'] == 10000
    asyncio.run(scenario())


def test_failed_delivery_after_account_forget_does_not_recreate_code(tmp_path):
    store = otp.OtpStore(tmp_path / 'otp.json')

    async def scenario():
        issuance = await store.put('a@example.com', '123456', otp.time.time() + 600)
        await store.forget('a@example.com')
        await store.invalidate('a@example.com', expected_salt=issuance)
        assert await store.verify('a@example.com', '123456') == ('no_otp_requested',)
    asyncio.run(scenario())


def test_late_smtp_failure_does_not_destroy_successful_resend(monkeypatch, tmp_path):
    clock = [10000.0]
    monkeypatch.setattr(otp.time, 'time', lambda: clock[0])
    codes = iter(['123456', '654321'])
    monkeypatch.setattr(otp, 'generate_otp_code', lambda: next(codes))
    path = tmp_path / 'otp.json'
    config = otp.OtpMailConfig(smtp_host='mail.example.com', smtp_from='diary@example.com',
                               expose_otp_in_response=False)
    old_service = otp.OtpService(config, otp.OtpStore(path))
    new_service = otp.OtpService(config, otp.OtpStore(path))

    async def scenario():
        entered, finish = asyncio.Event(), asyncio.Event()

        async def delivery(function, cfg, email, code):
            if code == '123456':
                entered.set()
                await finish.wait()
                raise OSError('old SMTP delivery failed')
        monkeypatch.setattr(otp.asyncio, 'to_thread', delivery)
        old = asyncio.create_task(old_service.request('a@example.com'))
        await entered.wait()
        clock[0] += 61
        result = await new_service.request('a@example.com')
        assert result['delivery'] == 'smtp' and 'dev_code' not in result
        finish.set()
        with pytest.raises(OSError):
            await old
        result, error = await new_service.verify('a@example.com', '654321')
        assert error is None and result['ok'] is True
        _, replay_error = await old_service.verify('a@example.com', '654321')
        assert replay_error == 'no_otp_requested'
    asyncio.run(scenario())
