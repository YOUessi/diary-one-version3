import copy
import hashlib
import json
from pathlib import Path
from types import SimpleNamespace
from io import BytesIO
from email.message import Message

import pytest
from diary_one_ci import visual_references as r


def test_expanded_feature_packet_preserves_all_512_bound_rows():
    frames = [dict(frame_id=f'f{i}', sha256='a' * 64) for i in range(512)]
    manifest = json.dumps({'assets': [dict(asset_id='a', frames=frames)]}).encode()
    packet = dict(schema_version=r.FEATURE_SCHEMA, space=r.SPACE,
        manifest_sha256=hashlib.sha256(manifest).hexdigest(),
        frames=[dict(asset_id='a', frame_id=f'f{i}', evidence_sha256='a' * 64,
                     embedding_source='NORMALIZED_PHOTO', input_sha256='a' * 64,
                     vector=[1 / (512 ** 0.5)] * 512) for i in range(512)])
    raw = json.dumps(packet).encode()
    assert len(raw) > 2 * 1024 * 1024
    r.validate_packet(raw, manifest)
    packet['frames'].append(packet['frames'][0])
    with pytest.raises(ValueError, match='row limit'):
        r.validate_packet(json.dumps(packet).encode(), manifest)


def vector(i):
    return [float(j == i) for j in range(512)]


def fixture(tmp_path, monkeypatch):
    root = tmp_path / 'bundle'
    root.mkdir()
    query = root / 'query.jpg'
    query.write_bytes(b'query-image')
    digest = hashlib.sha256(query.read_bytes()).hexdigest()
    frame = dict(frame_id='f1', sha256=digest, relative_path='query.jpg', source_timestamp_ms=10)
    asset = dict(asset_id='a1', media_kind='VIDEO', frames=[frame])
    raw = json.dumps({'assets': [asset]}).encode()
    manifest_path = root / 'bundle.json'
    manifest_path.write_bytes(raw)
    packet = dict(schema_version=r.FEATURE_SCHEMA, space=r.SPACE,
        manifest_sha256=hashlib.sha256(raw).hexdigest(), frames=[dict(asset_id='a1', frame_id='f1',
        evidence_sha256=digest, input_sha256='a' * 64, embedding_source='DECODED_PROBE', vector=vector(0))])
    (root / r.FEATURE_FILE).write_text(json.dumps(packet))
    refs = []
    for n, entity in enumerate(['sydney', 'sydney', 'other', 'other']):
        p = tmp_path / ('ref%d.jpg' % n)
        p.write_bytes(('reference-%d' % n).encode())
        refs.append(dict(reference_id='ref%d' % n, entity_id=entity, name='悉尼歌剧院' if n < 2 else '其他地标',
            entity_type='LANDMARK', image=p.name, image_sha256=hashlib.sha256(p.read_bytes()).hexdigest(),
            source='Synthetic test fixture', license='TEST_ONLY', vector=vector(0 if n < 2 else 1)))
    index = dict(schema_version=r.INDEX_SCHEMA, space=r.SPACE, references=refs)
    index_path = tmp_path / 'index.json'
    index_path.write_text(json.dumps(index), encoding='utf-8')
    monkeypatch.setenv('DIARY_ONE_REFERENCE_INDEX', str(index_path))
    monkeypatch.setenv('DIARY_ONE_REFERENCE_CONFIRM', '1')
    facts = {'F1': dict(asset_id='V001', source_asset_id='a1', text='水边有建筑。', evidence_frame_ids=['f1'])}
    return SimpleNamespace(manifest_path=manifest_path), {'V001': asset}, facts, packet, index


def test_packet_binds_manifest_frame_hash_model_and_finite_normalized_vector(tmp_path, monkeypatch):
    bundle, assets, facts, packet, index = fixture(tmp_path, monkeypatch)
    raw = bundle.manifest_path.read_bytes()
    assert r.validate_packet(json.dumps(packet).encode(), raw) == packet
    for edit in [lambda p: p.update(manifest_sha256='wrong'),
                 lambda p: p['space'].update(model_sha256='another-512-model'),
                 lambda p: p['frames'][0].update(evidence_sha256='wrong'),
                 lambda p: p['frames'][0].update(vector=[float('nan')] * 512),
                 lambda p: p['frames'].append(copy.deepcopy(p['frames'][0]))]:
        bad = copy.deepcopy(packet)
        edit(bad)
        with pytest.raises(ValueError):
            r.validate_packet(json.dumps(bad).encode(), raw)


def test_duplicate_views_do_not_create_two_independent_reference_images(tmp_path, monkeypatch):
    _, _, _, _, index = fixture(tmp_path, monkeypatch)
    index['references'][1]['image_sha256'] = index['references'][0]['image_sha256']
    ranked = r.rank(vector(0), index)
    assert ranked[0]['distinct_images'] == 1
    excluded = r.rank(vector(0), index, exclude_hashes=[index['references'][0]['image_sha256']])
    assert excluded[0]['entity_id'] == 'other'


@pytest.mark.parametrize('edit', [
    lambda row: row.update(name='另一个实体'),
    lambda row: row.update(entity_type='ARTWORK'),
    lambda row: row.update(image_sha256='not-a-hash'),
])
def test_invalid_reference_metadata_disables_enrichment_without_changing_facts(tmp_path, monkeypatch, edit):
    bundle, assets, facts, _, index = fixture(tmp_path, monkeypatch)
    edit(index['references'][1])
    (tmp_path / 'index.json').write_text(json.dumps(index), encoding='utf-8')
    def ask(*args, **kwargs):
        pytest.fail('Invalid reference index must not call the model')
    result, audit = r.enrich_facts(facts, assets, bundle, ask)
    assert result == facts
    assert audit['status'] == 'UNAVAILABLE'


@pytest.mark.parametrize('judgment', [None, [], 'MATCH'])
def test_malformed_reference_judgment_keeps_original_evidence(tmp_path, monkeypatch, judgment):
    bundle, assets, facts, _, _ = fixture(tmp_path, monkeypatch)
    result, audit = r.enrich_facts(facts, assets, bundle, lambda *args, **kwargs: judgment)
    assert result == facts
    assert audit['failures'] and not audit['verified']


@pytest.mark.parametrize('kind,name', [('HOME_SCENE', '厨房'), ('PLACE_SCENE', '咖啡馆'), ('SPORT_SCENE', '跑步场景')])
def test_scene_verification_uses_category_not_identity_and_never_infers_personal_claims(tmp_path, monkeypatch, kind, name):
    bundle, assets, facts, packet, index = fixture(tmp_path, monkeypatch)
    for ref in index['references']:
        ref['entity_type'] = kind
        if ref['entity_id'] == 'sydney':
            ref['name'] = name
    path = Path(__import__('os').environ['DIARY_ONE_REFERENCE_INDEX'])
    path.write_text(json.dumps(index), encoding='utf-8')
    seen = []
    def ask(stage, prompt, schema, context, *, evidence):
        seen.append((prompt, context))
        return dict(decision='MATCH', depiction='REAL_SCENE', reason='Fixture visible scene features')
    result, audit = r.enrich_facts(facts, assets, bundle, ask)
    assert seen and seen[0][0] == r.SCENE_VERIFY_PROMPT
    assert 'user participation' in seen[0][1]['instruction']
    assert '画面可见%s。' % name in result['F1']['text']
    assert 'reference_identity' not in result['F1']
    assert result['F1']['reference_scenes'][0]['entity_type'] == kind
    assert audit['verified'][0]['entity_type'] == kind


def test_generic_scene_does_not_compete_with_landmark_identity(tmp_path, monkeypatch):
    bundle, assets, facts, packet, index = fixture(tmp_path, monkeypatch)
    for n in range(4):
        ref = copy.deepcopy(index['references'][n])
        ref.update(reference_id='scene'+str(n), entity_id='kitchen' if n < 2 else 'bedroom',
                   entity_type='HOME_SCENE', name='厨房' if n < 2 else '卧室')
        index['references'].append(ref)
    groups = r.rank_groups(vector(0), index)
    assert groups['LANDMARK'][0]['entity_id'] == 'sydney'
    assert groups['HOME_SCENE'][0]['entity_id'] == 'kitchen'
    path = Path(__import__('os').environ['DIARY_ONE_REFERENCE_INDEX'])
    path.write_text(json.dumps(index), encoding='utf-8')
    def ask(*args, **kwargs):
        return dict(decision='MATCH', depiction='REAL_SCENE', reason='Synthetic features')
    result, audit = r.enrich_facts(facts, assets, bundle, ask)
    assert len(audit['verified']) == 2
    assert 'reference_identity' in result['F1'] and 'reference_scenes' in result['F1']
    assert '悉尼歌剧院' in result['F1']['text'] and '厨房' in result['F1']['text']


def test_unconfirmed_scene_cannot_change_facts(tmp_path, monkeypatch):
    bundle, assets, facts, packet, index = fixture(tmp_path, monkeypatch)
    for ref in index['references']:
        ref['entity_type'] = 'SPORT_SCENE'
    path = Path(__import__('os').environ['DIARY_ONE_REFERENCE_INDEX'])
    path.write_text(json.dumps(index), encoding='utf-8')
    result, audit = r.enrich_facts(facts, assets, bundle,
        lambda *a, **kw: dict(decision='UNCERTAIN', depiction='REAL_SCENE', reason='Only equipment visible'))
    assert result == facts and audit['verified'][0]['status'] == 'UNCONFIRMED'


@pytest.mark.parametrize('decision,depiction,expected', [
    ('MATCH', 'REAL_SCENE', '可见建筑悉尼歌剧院。'),
    ('MATCH', 'SCREEN_OR_PRINT', '可见建筑悉尼歌剧院的图像。'),
    ('MATCH', 'UNCERTAIN', None), ('NO_MATCH', 'REAL_SCENE', None), ('UNCERTAIN', 'REAL_SCENE', None)])
def test_reference_verification_never_turns_identity_into_a_user_visit(tmp_path, monkeypatch, decision, depiction, expected):
    bundle, assets, facts, _, _ = fixture(tmp_path, monkeypatch)
    calls = []
    def ask(stage, prompt, schema, context, *, evidence):
        calls.append((stage, evidence))
        return dict(decision=decision, depiction=depiction, reason='Synthetic verdict, not a quality test')
    result, audit = r.enrich_facts(facts, assets, bundle, ask)
    assert len(calls) == 1 and len(calls[0][1]) == 3
    assert facts['F1']['text'] == '水边有建筑。'
    assert (expected in result['F1']['text']) if expected else result == facts
    assert '来到' not in result['F1']['text'] and '今天' not in result['F1']['text']
    assert audit['identity_does_not_prove_user_visit']


def test_missing_index_provider_failure_and_disabled_confirmation_preserve_existing_facts(tmp_path, monkeypatch):
    bundle, assets, facts, _, _ = fixture(tmp_path, monkeypatch)
    def fail(*a, **k):
        raise RuntimeError('provider unavailable')
    result, audit = r.enrich_facts(facts, assets, bundle, fail)
    assert result == facts and audit['failures']
    monkeypatch.setenv('DIARY_ONE_REFERENCE_CONFIRM', '0')
    result, audit = r.enrich_facts(facts, assets, bundle, fail)
    assert result == facts and audit['confirmation'] == 'DISABLED_UNTIL_ROLLOUT'
    monkeypatch.setenv('DIARY_ONE_REFERENCE_INDEX', str(tmp_path / 'missing.json'))
    assert r.enrich_facts(facts, assets, bundle, fail)[0] == facts


def test_reference_or_evidence_tampering_prevents_named_enrichment(tmp_path, monkeypatch):
    bundle, assets, facts, _, _ = fixture(tmp_path, monkeypatch)
    (tmp_path / 'ref0.jpg').write_bytes(b'tampered')
    def never(*a, **k):
        pytest.fail('Tampered image must not be sent to the model')
    result, audit = r.enrich_facts(facts, assets, bundle, never)
    assert result == facts and audit['failures']


@pytest.mark.parametrize('path', ['../secret', '/absolute', 'frames/../../secret', 'C:/file', 'frames\\file'])
def test_reference_and_query_paths_cannot_escape(tmp_path, path):
    with pytest.raises(ValueError):
        r.contained(tmp_path, path)


def test_http_materialization_keeps_optional_features_as_json_not_a_jpeg(tmp_path, monkeypatch):
    from diary_one_ci.x01_server import X01RequestHandler
    bundle, _, _, packet, _ = fixture(tmp_path, monkeypatch)
    boundary = 'DIARY-REFERENCE-TEST'
    parts = []
    for name, data in [('manifest', bundle.manifest_path.read_bytes()), ('f1', b'query-image'),
                       ('mobileclip_features', json.dumps(packet).encode())]:
        parts.append(('--' + boundary + '\r\nContent-Disposition: form-data; name="' + name +
                      '"; filename="' + name + '"\r\nContent-Type: application/octet-stream\r\n\r\n').encode() + data + b'\r\n')
    body = b''.join(parts) + ('--' + boundary + '--\r\n').encode()
    content_type = 'multipart/form-data; boundary=' + boundary
    headers = Message()
    headers['Content-Type'] = content_type
    headers['Content-Length'] = str(len(body))
    handler = SimpleNamespace(rfile=BytesIO(body), headers=headers, max_assets=5)
    output = tmp_path / 'received'
    output.mkdir()
    result = X01RequestHandler._materialize_bundle(handler, output, content_type, len(body))
    assert result.read_bytes() == bundle.manifest_path.read_bytes()
    assert json.loads((output / r.FEATURE_FILE).read_bytes()) == packet
    assert (output / 'query.jpg').read_bytes() == b'query-image'
    assert not (output / 'mobileclip_features.jpg').exists()


@pytest.mark.parametrize('kind,name', [('LANDMARK', '悉尼歌剧院'), ('HOME_SCENE', '厨房'),
                                      ('PLACE_SCENE', '咖啡馆'), ('SPORT_SCENE', '骑行场景')])
def test_reference_name_reaches_product_generation_with_existing_result_contract(tmp_path, monkeypatch, kind, name):
    import dataclasses
    import jsonschema
    from test_product_editor import Gateway
    from test_x02 import make_x02_bundle, ScriptedGateway
    from diary_one_ci.x02 import run_x02_product
    _, _, _, _, index = fixture(tmp_path, monkeypatch)  # Synthetic index, no model/API calls.
    for ref in index['references']:
        ref['entity_type'] = kind
        if ref['entity_id'] == 'sydney':
            ref['name'] = name
    index_path = Path(__import__('os').environ['DIARY_ONE_REFERENCE_INDEX'])
    index_path.write_text(json.dumps(index), encoding='utf-8')
    manifest_path = make_x02_bundle(tmp_path / 'full-run', 1)
    manifest = json.loads(manifest_path.read_text())
    for a in manifest['assets']:
        for f in a['frames']:
            f['relative_path'] = f['relative_path'].replace('\\', '/')
    manifest_path.write_text(json.dumps(manifest))
    a, f = manifest['assets'][0], manifest['assets'][0]['frames'][0]
    packet = dict(schema_version=r.FEATURE_SCHEMA, space=r.SPACE,
        manifest_sha256=hashlib.sha256(manifest_path.read_bytes()).hexdigest(), frames=[dict(
        asset_id=a['asset_id'], frame_id=f['frame_id'], evidence_sha256=f['sha256'],
        input_sha256='a' * 64, embedding_source='DECODED_PROBE', vector=vector(0))])
    (manifest_path.parent / r.FEATURE_FILE).write_text(json.dumps(packet))
    class NamedGateway(Gateway):
        def call(self, stage, prompt, schema, evidence=(), context=None):
            if stage.startswith('S09A_REFERENCE_IDENTITY'):
                result = ScriptedGateway.call(self, stage, prompt, schema, evidence, context)
                return dataclasses.replace(result, output={'decision': 'MATCH', 'depiction': 'REAL_SCENE',
                    'reason': 'Synthetic test verdict; not actual photo recognition'})
            if stage.startswith('S09A_FRAME_OBSERVATION'):
                result = ScriptedGateway.call(self, stage, prompt, schema, evidence, context)
                return dataclasses.replace(result, output={'images': [dict(
                    candidate_id=c['candidate_id'], observation=c['facts'][0]['text'], subject_role='SPECIFIC_SUBJECT',
                    visibility='CLEAR', prominence='READABLE', occlusion='NONE',
                    fact_checks=[dict(fact_id=fact['fact_id'], support='VISIBLE', visible_quote=fact['text'],
                                      not_visible_quote='') for fact in c['facts']]) for c in context['candidate_frames']]})
            return super().call(stage, prompt, schema, evidence, context)
    gateway = NamedGateway()
    result = run_x02_product(manifest_path, gateway)
    audit = result['decision_trace']['visual_reference_retrieval']
    assert audit['verified'][0]['status'] == 'IMAGE_REFERENCE_VERIFIED'
    assert name in json.dumps(result['decision_trace']['verified_facts'], ensure_ascii=False)
    assert any(name in json.dumps(c['context'], ensure_ascii=False)
               for c in gateway.calls if c['stage'] == 'S11_PRODUCT_WRITER')
    schema = json.loads((Path(__file__).parents[1] / 'contracts/product_preview_v01.schema.json').read_text())
    jsonschema.validate(result, schema)
