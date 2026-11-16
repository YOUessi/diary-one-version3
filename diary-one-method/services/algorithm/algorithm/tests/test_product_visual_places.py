from types import SimpleNamespace

import pytest

from diary_one_ci import narrative_focus, product_evidence, product_editor


def landmark(frame, place_id, name, kind='PHYSICAL_LANDMARK'):
    return {'frame_id': frame, 'id': place_id, 'name': name, 'kind': kind}


def review(tmp_path, places, confirmation, *, gps=None, fact_text='白色屋顶沿水面展开。', reason='图中可见。'):
    frame_ids = ['harbour', 'roof', 'poster']
    frames = [{'frame_id': i, 'source_timestamp_ms': j * 1000, 'relative_path': i + '.jpg'}
              for j, i in enumerate(frame_ids)]
    asset = {'asset_id': 'original', 'frames': frames, 'capture_metadata': {'location': gps}}
    facts = {fid: {'id': fid, 'asset_id': 'V001', 'source_asset_id': 'original', 'text': text,
                   'support_grade': 'STRONG'}
             for fid, text in [('F001', fact_text), ('F002', '人行道边有一张海报。')]}
    seen = []

    def ask(stage, prompt, schema, context, evidence):
        seen.append((stage, context))
        assert [path for _, _, path in evidence] == [tmp_path / (frame + '.jpg') for frame in frame_ids]
        if stage.endswith('_SCENE'):
            assert set(context) == {'shown_frames', 'language'}
            return {'assets': [{'asset_id': 'original', 'landmarks': places, 'uncertainties': [],
                                'observations': [{'text': facts['F001']['text'], 'temporal_support': 'STATE',
                                                  'evidence_frame_ids': ['roof']}]}]}
        return {'items': [{'fact_id': fid, 'text': fact['text'], 'decision': 'KEEP', 'corrections': [],
                           'temporal_support': 'STATE', 'reason': reason,
                           'evidence_frame_ids': ['roof', 'harbour'] if fid == 'F001' else ['poster'],
                           **({'visual_places': confirmation} if isinstance(confirmation, list) else
                              {'visual_place': confirmation})} for fid, fact in facts.items()]}

    verified, _, _ = product_evidence.review_visual_facts(
        facts, {'V001': asset}, SimpleNamespace(manifest_path=tmp_path / 'bundle.json'), ask)
    assert len(seen) == 2
    return verified, seen[1][1]


@pytest.mark.parametrize('gps', [None] + [{'latitude': -33.85, 'longitude': 151.22, 'accuracy_m': accuracy,
                                         'source': 'PHOTOS', 'coordinate_system': 'WGS84'}
                                        for accuracy in (35, None, 1250)])
def test_independent_recognition_uses_only_confirmed_frames_with_or_without_gps(tmp_path, gps):
    places = [landmark('roof', 'Sydney Opera House', '悉尼歌剧院'),
              landmark('poster', 'sydney-opera-house', '悉尼歌剧院', 'DEPICTION')]
    facts, recheck = review(tmp_path, places, {'id': 'sydney-opera-house', 'frame_ids': ['roof']}, gps=gps)
    assert facts['F001']['visual_place'] == {'id': 'sydney-opera-house', 'name': '悉尼歌剧院', 'frame_ids': ['roof']}
    assert 'visual_place' not in facts['F002']
    assert ('capture_gps' in recheck) == bool(gps)
    if gps:
        assert recheck['capture_gps']['V001'] == gps


@pytest.mark.parametrize('places,answer', [
    ([landmark('poster', 'sydney-opera-house', '悉尼歌剧院', 'DEPICTION')], {'id': 'sydney-opera-house', 'frame_ids': ['poster']}),
    ([landmark('roof', 'sydney-opera-house', '悉尼歌剧院'),
      landmark('roof', 'sydney-opera-house', '悉尼歌剧院', 'DEPICTION')], {'id': 'sydney-opera-house', 'frame_ids': ['roof']}),
    ([landmark('roof', 'sydney-opera-house', '埃菲尔铁塔')], {'id': 'sydney-opera-house', 'frame_ids': ['roof']}),
    ([landmark('roof', 'sydney-opera-house', '不明地点')], {'id': 'sydney-opera-house', 'frame_ids': ['roof']}),
    ([landmark('roof', '', '', 'UNKNOWN')], {'id': 'sydney-opera-house', 'frame_ids': ['roof']}),
    ([landmark('other-asset', 'sydney-opera-house', '悉尼歌剧院')], {'id': 'sydney-opera-house', 'frame_ids': ['roof']}),
    ([landmark('roof', 'sydney-opera-house', '悉尼歌剧院')], {'id': 'sydney-opera-house', 'frame_ids': ['harbour']}),
    ([landmark('roof', 'sydney-opera-house', '悉尼歌剧院')], None),
])
def test_unconfirmed_depicted_and_unrelated_identity_do_not_label_facts(tmp_path, places, answer):
    facts, _ = review(tmp_path, places, answer)
    assert set(facts) == {'F001', 'F002'}
    assert all('visual_place' not in fact for fact in facts.values())


def test_open_set_identity_combines_only_the_reviewed_frames(tmp_path):
    places = [landmark(frame, 'La Sagrada Família', '圣家堂') for frame in ['roof', 'harbour']]
    facts, _ = review(tmp_path, places, {'id': 'la-sagrada-familia', 'frame_ids': ['roof', 'harbour']})
    assert facts['F001']['visual_place'] == {'id': product_evidence.verified_name_id('圣家堂'), 'name': '圣家堂',
                                            'frame_ids': ['roof', 'harbour']}


def test_writing_facts_keep_names_within_gallery_and_moment_frame_scope(tmp_path):
    places = [landmark('roof', 'sydney-opera-house', '悉尼歌剧院')]
    facts, _ = review(tmp_path, places, {'id': 'sydney-opera-house', 'frame_ids': ['roof']})
    place = facts['F001']['visual_place']
    chapter = {'id': 'C01', 'theme': '水边', 'fact_ids': ['F001'], 'hero_asset_id': 'V001', 'hero_frame_id': 'roof',
               'media_choices': [{'asset_id': 'V001', 'frame_id': 'roof', 'fact_ids': ['F001']}]}
    moment = {'id': 'M01', 'focus': '水边', 'fact_id': 'F001', 'parent_chapter_id': 'C01', 'revisit_reason': '水边',
              'anchor_reviewed_with_images': True, 'focus_frame_ids': ['harbour']}
    memory, highlight = product_editor.memory_specs([chapter], [moment], facts)
    assert memory['facts'][0]['visual_place'] == place
    assert 'visual_place' not in highlight['facts'][0]
    assert narrative_focus.writing_context(memory)['facts'][0]['visual_place'] == place
    brief = {'narrative_details': [{'fact_id': 'F001', 'role': 'MAIN', 'quote': '白色屋顶'}]}
    assert narrative_focus.writing_context(memory, brief)['writing_material'][0]['visual_place'] == place
    chapter['media_choices'][0]['frame_id'] = 'harbour'
    other = product_editor.memory_specs([chapter], [], facts)[0]
    assert 'visual_place' not in other['chapter_anchor']['facts'][0]


def test_final_review_sees_approved_name_only_on_identifying_frame(tmp_path):
    from diary_one_ci.final_copy_evidence import build_final_claim_batches, build_final_copy_scope

    places = [landmark('roof', 'sydney-opera-house', '悉尼歌剧院')]
    facts, _ = review(tmp_path, places, {'id': 'sydney-opera-house', 'frame_ids': ['roof']})
    fact = facts['F001']
    frames = []
    for frame_id in ['roof', 'harbour']:
        path = tmp_path / (frame_id + '.jpg')
        path.write_bytes(b'fixture')
        frames.append({'frame_id': frame_id, 'relative_path': path.name})
    assets = {'V001': {'asset_id': 'original', 'media_kind': 'VIDEO', 'frames': frames}}
    memory = {'id': 'C01', 'kind': 'CHAPTER', 'facts': [fact], 'fact_ids': ['F001']}
    evidence, scope = build_final_copy_scope([memory], assets, SimpleNamespace(manifest_path=tmp_path/'bundle.json'))
    claim = {'id': 'C01', 'kind': 'CHAPTER', 'title': '悉尼歌剧院', 'title_fact_ids': ['F001'],
             'title_evidence': [fact], 'sentence_checks': []}
    plan = build_final_claim_batches([claim], evidence, scope)
    refs = {r['frame_id']: r for r in plan['claims'][0]['frame_refs']}
    assert refs['roof']['visual_place'] == {'id': 'sydney-opera-house', 'name': '悉尼歌剧院'}
    assert 'visual_place' not in refs['harbour']


@pytest.mark.parametrize('field,invalid', [('source', 'DERIVED'), ('coordinate_system', 'UNKNOWN'),
                                          ('latitude', 91), ('longitude', '151.22'), ('accuracy_m', -1)])
def test_gps_review_rejects_invalid_position_fields(tmp_path, field, invalid):
    gps = {'source': 'PHOTOS', 'coordinate_system': 'WGS84', 'latitude': -33.85,
           'longitude': 151.22, 'accuracy_m': 35, field: invalid}
    _, context = review(tmp_path, [], None, gps=gps)
    assert 'capture_gps' not in context


def test_normal_v08_route_publishes_the_independent_selected_frame_identity(tmp_path):
    import json
    from pathlib import Path

    import jsonschema
    from diary_one_ci.x02 import run_x02_product
    from test_codex_full_frame_bundle import make_x02_bundle_v04
    from test_product_editor import Gateway

    class PlaceGateway(Gateway):
        def call(self, stage, prompt, schema, evidence=(), context=None):
            if stage == 'S11_PRODUCT_WRITER':
                self.writer_frames = [frame['frame_id'] for _, frame, _ in evidence]
            result = super().call(stage, prompt, schema, evidence, context)
            if stage.endswith('_SCENE') and 'shown_frames' in context:
                for row in result.output['assets']:
                    frame = context['shown_frames'][row['asset_id']][0]['id']
                    row['landmarks'] = [landmark(frame, 'Sydney Opera House', '悉尼歌剧院'),
                                        landmark(frame, 'sydney-harbour-bridge', '悉尼海港大桥')]
            elif stage == 'S09A_PRODUCT_VISUAL_00':
                for row in result.output['items']:
                    row['visual_places'] = [{'id': place_id, 'frame_ids': row['evidence_frame_ids'][:1]}
                                           for place_id in ('sydney-opera-house', 'sydney-harbour-bridge')]
            return result

    gateway = PlaceGateway()
    result = run_x02_product(make_x02_bundle_v04(tmp_path), gateway)
    selected = result['chapters'][0]
    fact = result['decision_trace']['verified_facts']['F001']
    assert fact['visual_place']['frame_ids'] == [selected['hero_frame_id']]
    assert selected['hero_frame_id'] in gateway.writer_frames
    assert set(gateway.writer_frames) == {
        media['representative_frame_id'] for chapter in result['chapters'] for media in chapter['selected_media']
        if chapter['recognized_places']}
    assert fact['visual_place']['id'] == 'sydney-opera-house'
    assert selected['claims'][0]['visual_place'] == fact['visual_place']
    writer = next(c['context']['items'][0] for c in gateway.calls if c['stage'] == 'S11_PRODUCT_WRITER')
    assert writer['chapter_anchor']['facts'][0]['visual_place'] == fact['visual_place']
    assert [p['id'] for p in fact['visual_places']] == ['sydney-opera-house', product_evidence.verified_name_id('悉尼海港大桥')]
    assert writer['chapter_anchor']['facts'][0]['visual_places'] == fact['visual_places']
    assert {m['id'] for m in selected['recognized_places']} == {p['id'] for p in fact['visual_places']}
    schema = Path(__file__).parents[1] / 'contracts/product_preview_v01.schema.json'
    jsonschema.validate(result, json.loads(schema.read_text()))

@pytest.mark.parametrize('confirmed', [True, False])
def test_background_identity_is_independent_of_ambiguous_foreground(tmp_path, confirmed):
    # Pin the instruction that changed after the provider returned a proper name
    # only in its explanation. Downstream code must still require structured proof.
    assert '前景和背景' in product_evidence.SCENE_PROMPT and '自造译名' in product_evidence.SCENE_PROMPT
    assert '逐个候选' in product_evidence.VISUAL_PROMPT and '另一个候选不确定' in product_evidence.VISUAL_PROMPT
    places = [landmark('roof', 'old-market-statue', '市场雕像'), landmark('roof', 'tower-bridge', '伦敦塔桥')]
    answer = {'id': 'tower-bridge', 'frame_ids': ['roof']} if confirmed else None
    facts, _ = review(tmp_path, places, answer, fact_text='石像立在河岸边，背景是一座双塔桥。',
                      reason='背景为伦敦塔桥，前景石像的专名无法判定。')
    assert facts['F001']['text'] == '石像立在河岸边，背景是一座双塔桥。'
    if confirmed:
        assert facts['F001']['visual_place'] == {'id': 'tower-bridge', 'name': '伦敦塔桥', 'frame_ids': ['roof']}
    else:
        assert 'visual_place' not in facts['F001']


def test_composite_fact_names_each_approved_landmark_and_scopes_writer_and_final_images(tmp_path):
    from diary_one_ci.final_copy_evidence import build_final_claim_batches, build_final_copy_scope

    places = [landmark('roof', 'tower-bridge', '伦敦塔桥'),
              landmark('roof', 'tower-of-london', '伦敦塔'),
              landmark('harbour', 'tower-bridge', '伦敦塔桥'),
              landmark('poster', 'clock-tower', '钟楼', 'DEPICTION')]
    answer = [{'id': 'tower-bridge', 'frame_ids': ['harbour', 'roof']},
              {'id': 'clock-tower', 'frame_ids': ['roof']},
              {'id': 'tower-of-london', 'frame_ids': ['roof']}]
    facts, _ = review(tmp_path, places, answer, fact_text='前方是双塔桥，背景是城堡。')
    fact = facts['F001']
    assert [p['id'] for p in fact['visual_places']] == ['tower-bridge', product_evidence.verified_name_id('伦敦塔')]
    assert fact['visual_place'] == fact['visual_places'][0]
    assert 'visual_places' not in facts['F002']
    chapter = {'id': 'C01', 'theme': '水边', 'fact_ids': ['F001'], 'hero_asset_id': 'V001', 'hero_frame_id': 'roof',
               'media_choices': [{'asset_id': 'V001', 'frame_id': 'roof', 'fact_ids': ['F001']}]}
    moment = {'id': 'M01', 'focus': '水边', 'fact_id': 'F001', 'parent_chapter_id': 'C01', 'revisit_reason': '水边',
              'anchor_reviewed_with_images': True, 'focus_frame_ids': ['harbour']}
    memory, highlight = product_editor.memory_specs([chapter], [moment], facts)
    for writer_fact in [memory['chapter_anchor']['facts'][0], narrative_focus.writing_context(memory)['facts'][0],
                        narrative_focus.writing_context(memory, {'narrative_details': [
                            {'role': 'MAIN', 'fact_id': 'F001', 'quote': '双塔桥'}]})['writing_material'][0]]:
        assert [(p['name'], p['frame_ids']) for p in writer_fact['visual_places']] == [
            ('伦敦塔桥', ['roof']), ('伦敦塔', ['roof'])]
    assert [p['id'] for p in highlight['facts'][0]['visual_places']] == ['tower-bridge']
    frames = []
    for frame_id in ['roof', 'harbour']:
        path = tmp_path / (frame_id + '.jpg')
        path.write_bytes(b'fixture')
        frames.append({'frame_id': frame_id, 'relative_path': path.name})
    assets = {'V001': {'asset_id': 'original', 'media_kind': 'VIDEO', 'frames': frames}}
    evidence, scope = build_final_copy_scope([memory], assets, SimpleNamespace(manifest_path=tmp_path/'bundle.json'))
    claim = {'id': 'C01', 'kind': 'CHAPTER', 'title': '水边', 'title_fact_ids': ['F001'],
             'title_evidence': [fact], 'sentence_checks': []}
    plan = build_final_claim_batches([claim], evidence, scope)
    names = {r['frame_id']: [p['name'] for p in r['visual_places']] for r in plan['claims'][0]['frame_refs']}
    assert names == {'harbour': ['伦敦塔桥'], 'roof': ['伦敦塔桥', '伦敦塔']}


def test_explicit_empty_array_does_not_resurrect_old_primary_or_reason():
    row = {'visual_places': [], 'visual_place': {'id': 'tower-bridge', 'frame_ids': ['roof']}}
    source = {'id': 'F001', 'asset_id': 'V001', 'text': '有一座桥。'}
    request = {'items': [{**row, 'fact_id': 'F001', 'evidence_frame_ids': ['roof'],
                          'decision': 'KEEP', 'text': source['text'], 'corrections': [], 'temporal_support': 'STATE',
                          'reason': '明确是伦敦塔桥。'}]}
    facts, _ = product_evidence.compile_visual(request, {'F001': source}, {'V001': {'roof': {'source_timestamp_ms': 0}}},
        landmarks={'V001': [{'id': 'tower-bridge', 'name': '伦敦塔桥', 'frame_id': 'roof'}]})
    assert 'visual_place' not in facts['F001'] and 'visual_places' not in facts['F001']


def test_model_alias_is_not_a_durable_identity_for_an_open_set_place():
    def resolved(alias, name):
        row = {'id': alias, 'frame_ids': ['roof']}
        proposals = [{'id': alias, 'name': name, 'frame_id': 'roof'}]
        return product_evidence.verified_place(row, proposals, ['roof'])['id']
    assert resolved('bishops-palace', '海德公园阿奇博尔德喷泉') == 'archibald-fountain'
    assert resolved('archibald-memorial-fountain', '阿奇博尔德喷泉') == 'archibald-fountain'
    open_id = resolved('some-other-castle', 'Northmere Observatory')
    assert open_id.startswith('place-')
    assert open_id == resolved('observatory-of-northmere', 'NORTHMERE  Observatory')
    assert open_id != resolved('some-other-castle', 'Southmere Observatory')
