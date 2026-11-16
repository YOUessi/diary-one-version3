"""Reject unusable reference vectors before quota, storage or model calls."""
import asyncio
import importlib.util
import io
import json
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import pytest
from fastapi import HTTPException
from starlette.datastructures import FormData, UploadFile

from bff.routes import day_revisions
from shared.visual_features import FEATURE_SPACE, validate_features
from test_native_upload_contract import native_request


FAULTS = ['missing_space', 'model', 'preprocessing', 'dimension', 'extra_space',
          'missing_origin', 'unknown_origin', 'missing_hash', 'invalid_hash', 'photo_hash',
          'boolean_vector', 'infinite_vector', 'overflowing_integer_vector']


def changed_form(fault):
    form = native_request()
    packet = json.loads(form['mobileclip_features'].file.getvalue())
    if fault == 'missing_space': packet.pop('space')
    elif fault == 'model': packet['space']['model_sha256'] = 'b' * 64
    elif fault == 'preprocessing': packet['space']['preprocessing'] = 'different-resize'
    elif fault == 'dimension': packet['space']['dimension'] = 768
    elif fault == 'extra_space': packet['space']['unexpected'] = True
    elif fault == 'missing_origin': packet['frames'][0].pop('embedding_source')
    elif fault == 'unknown_origin': packet['frames'][0]['embedding_source'] = 'TEXT_PROMPT'
    elif fault == 'missing_hash': packet['frames'][0].pop('input_sha256')
    elif fault == 'invalid_hash': packet['frames'][0]['input_sha256'] = 'invalid'
    elif fault == 'photo_hash': packet['frames'][0]['input_sha256'] = 'b' * 64
    elif fault == 'boolean_vector': packet['frames'][0]['vector'][0] = True
    elif fault == 'infinite_vector': packet['frames'][0]['vector'][0] = float('inf')
    elif fault == 'overflowing_integer_vector': packet['frames'][0]['vector'][0] = 10 ** 400
    return FormData([(name, UploadFile(io.BytesIO(json.dumps(packet).encode()), filename='features.json')
        if name == 'mobileclip_features' else part) for name, part in form.multi_items()])


@pytest.mark.parametrize('fault', FAULTS)
def test_unusable_features_rejected_before_creating_or_charging_job(monkeypatch, fault):
    form = changed_form(fault)
    request = SimpleNamespace(form=AsyncMock(return_value=form))
    session = SimpleNamespace(execute=AsyncMock())
    quota, upload, notify = Mock(), Mock(), Mock()
    monkeypatch.setattr(day_revisions, 'assert_quota', quota)
    monkeypatch.setattr(day_revisions, 'upload_bytes', upload)
    monkeypatch.setattr(day_revisions, 'notify_worker', notify)
    with pytest.raises(HTTPException) as error:
        asyncio.run(day_revisions.create_day_revision(request, session, SimpleNamespace(email=None)))
    assert error.value.status_code == 422
    assert error.value.detail["code"] == "EVIDENCE_INPUT_INVALID"
    assert error.value.detail["retryable"] is False
    assert error.value.detail["action"] == "reimport"
    session.execute.assert_not_awaited()
    quota.assert_not_called()
    upload.assert_not_called()
    notify.assert_not_called()


@pytest.mark.parametrize('kind', ['PHOTO', 'VIDEO'])
def test_real_native_wire_contract_passes_both_bff_and_reference_reader_without_reencoding(kind):
    form = native_request(kind)
    raw = form['manifest'].file.getvalue()
    features = form['mobileclip_features'].file.getvalue()
    source = Path(__file__).resolve().parents[2] / 'algorithm/algorithm/src/diary_one_ci/visual_references.py'
    spec = importlib.util.spec_from_file_location('reference_wire_contract', source)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    assert FEATURE_SPACE == module.SPACE
    assert validate_features(features, raw) == features
    accepted = module.validate_packet(features, raw)
    assert len(accepted['frames']) == (1 if kind == 'PHOTO' else 3)
