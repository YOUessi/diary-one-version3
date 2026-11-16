"""Native wire examples against the actual upload validator and V04 schema.

Synthetic JPEG/vector fixtures test transport only, never model quality.
The corresponding Swift path/response tests still need Xcode execution.
"""
import asyncio
import hashlib
import io
import json
from pathlib import Path

from fastapi import HTTPException
from jsonschema import Draft202012Validator
from PIL import Image
import pytest
from starlette.datastructures import FormData, UploadFile

from shared.upload_validation import validate_upload


def native_request(kind='PHOTO', legacy_path=False):
    aid = 'asset_7e291b62-99b8-429d-a09c-01c782ebd720'
    output = io.BytesIO()
    Image.new('RGB', (768, 1024), (25, 50, 75)).save(output, 'JPEG')
    jpeg = output.getvalue()
    digest = hashlib.sha256(jpeg).hexdigest()
    frames, rows, files = [], [], []
    offsets = [4500] if kind == 'PHOTO' else [1500, 4500, 7500]
    roles = ['PHOTO_REPRESENTATIVE'] if kind == 'PHOTO' else ['WINDOW_EARLY', 'WINDOW_MIDDLE', 'WINDOW_LATE']
    for index, (offset, role) in enumerate(zip(offsets, roles)):
        fid = f'frame_{aid[6:]}_{index:02d}'
        relative = f'evidence/{aid}/frame_{index:02d}.jpg' if legacy_path else f'frames/{aid}_frame_{index:02d}.jpg'
        frames.append(dict(frame_id=fid, window_index=0, window_count=1, sample_role=role,
            canonical_offset_ms=offset, source_timestamp_ms=None if kind == 'PHOTO' else offset,
            relative_path=relative, sha256=digest, width=768, height=1024, spatial_transform='ASPECT_FIT_LETTERBOX'))
        rows.append(dict(asset_id=aid, frame_id=fid, evidence_sha256=digest,
            embedding_source='NORMALIZED_PHOTO' if kind == 'PHOTO' else 'DECODED_PROBE',
            input_sha256=digest, vector=[1.0] + [0.0] * 511))
        files.append((fid, UploadFile(io.BytesIO(jpeg), filename=fid + '.jpg')))
    manifest = dict(bundle_version='DIARY_ONE_APP_LIBRARY_BUNDLE_V04', research_only=True,
        session=dict(session_id='e298c463-87e7-4c98-92ee-5fbcb5bdd0c2', exported_at='2026-11-01T00:00:00Z', timezone='TEST_DAY_NO_TIMEZONE'),
        device=dict(device_id='native-local-import', hardware_revision='IPHONE_PHOTO_LIBRARY', firmware_version='NOT_APPLICABLE', sdk_version='ios-v4-native-integration-v1'),
        normalization=dict(width=768, height=1024, orientation='PORTRAIT', aspect_ratio='3:4',
            spatial_transform='ASPECT_FIT_LETTERBOX', temporal_transform='PHONE_TEST_DURATION_WINDOWS_V01',
            evidence_profile_version='PHONE_TEST_DURATION_WINDOWS_V01', canonical_frame_offsets_ms=[1500, 4500, 7500]),
        assets=[dict(asset_id=aid, media_kind=kind, media_source='PHONE_LIBRARY_DAY_TEST',
            original_file_extension='jpg' if kind == 'PHOTO' else 'mp4', original_sha256='b' * 64,
            original_bytes=1024, original_width=1920, original_height=1080,
            original_duration_ms=None if kind == 'PHOTO' else 9000, original_included=False,
            sequence_index=0, logical_asset_duration_ms=9000, materialized_video=False, evidence_window_count=1,
            evidence_sampling_profile='PHOTO_SINGLE_FRAME' if kind == 'PHOTO' else 'VIDEO_SINGLE_WINDOW_THREE',
            frames=frames, capture_metadata=dict(captured_at_utc=None, time_source='UNKNOWN',
                capture_origin='UNKNOWN', import_source='PHOTO_LIBRARY', location=None))])
    schema_path = Path(__file__).resolve().parents[2] / 'algorithm/algorithm/contracts/codex_app_library_bundle_v04.schema.json'
    Draft202012Validator(json.loads(schema_path.read_text(encoding='utf-8'))).validate(manifest)
    raw = json.dumps(manifest, separators=(',', ':'), sort_keys=True).encode()
    features = dict(schema_version='DIARY_ONE_MOBILECLIP_FEATURES_V1', manifest_sha256=hashlib.sha256(raw).hexdigest(),
        space=dict(model_sha256='7ea0ab32ddbbd1c51b6158f12ccb669968de37125dd7455f04b6e1988cb9a141',
            preprocessing='MOBILECLIP_PIL_RGB_SHORT269_CENTER256_V1', dimension=512), frames=rows)
    return FormData([('manifest', UploadFile(io.BytesIO(raw), filename='bundle.json')),
        ('mobileclip_features', UploadFile(io.BytesIO(json.dumps(features).encode()), filename='mobileclip_features.json')),
        ('day_revision_id', 'fd6b716c-04be-40bd-a502-a2c142612408'), *files])


@pytest.mark.parametrize('kind', ['PHOTO', 'VIDEO'])
def test_native_wire_example_passes_actual_upload_and_manifest_contract(kind):
    form = native_request(kind)
    raw, manifest, features, _, frames, revision, fingerprint = asyncio.run(validate_upload(form))
    assert len(frames) == (1 if kind == 'PHOTO' else 3)
    assert json.loads(features)['manifest_sha256'] == hashlib.sha256(raw).hexdigest()
    assert manifest['assets'][0]['capture_metadata']['captured_at_utc'] is None
    assert revision == 'fd6b716c-04be-40bd-a502-a2c142612408' and len(fingerprint) == 64


def test_pre_fix_nested_native_paths_are_rejected_before_job_creation():
    with pytest.raises(HTTPException) as error:
        asyncio.run(validate_upload(native_request(legacy_path=True)))
    assert error.value.status_code == 422
    assert error.value.detail["code"] == "EVIDENCE_INPUT_INVALID"
