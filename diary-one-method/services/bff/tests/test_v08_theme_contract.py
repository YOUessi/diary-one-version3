"""Migrate a historical grounded fixture and attack the V08 group guarantees."""
import json
from copy import deepcopy
import uuid
import pytest
from test_product_result_contract import fixture, admit


def grouped_fixture(tmp_path, name='photo_v07'):
    result, manifest, raw = fixture(tmp_path, name)
    old = result['editor_policy']
    policy = 'EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08'
    namespace = uuid.UUID(result['session_id'])
    ids = {}
    structure = result['decision_trace']['selected_structure']
    for chapter in structure['chapters']:
        ids[str(uuid.uuid5(namespace, old + ':chapter:' + chapter['id']))] = str(uuid.uuid5(namespace, policy + ':chapter:' + chapter['id']))
    for moment in structure['moments']:
        kind = 'highlight' if moment['parent_chapter_id'] is not None else 'aha'
        ids[str(uuid.uuid5(namespace, old + ':' + kind + ':' + moment['id']))] = str(uuid.uuid5(namespace, policy + ':' + kind + ':' + moment['id']))
    def replace(value):
        if isinstance(value, dict): return {k: replace(v) for k, v in value.items()}
        if isinstance(value, list): return [replace(v) for v in value]
        return ids.get(value, value) if isinstance(value, str) else value
    result = replace(result)
    result['editor_policy'] = policy
    result['trace']['pipeline_version'] = 'X02_PRODUCT_EDITOR_V08'
    by_public = {str(uuid.uuid5(namespace, policy + ':chapter:' + c['id'])): c
                 for c in result['decision_trace']['selected_structure']['chapters']}
    aliases = {a['asset_id']: 'V%03d' % (i + 1) for i, a in enumerate(manifest['assets'])}
    for chapter in result['chapters']:
        # Historical V06 public galleries used source order even when their
        # internal choices had a different order. Explicitly migrate this
        # fixture to V08's shared structure/gallery/theme order.
        selected = [aliases[m['source_asset_id']] for m in chapter['selected_media']]
        assert set(selected) == set(by_public[chapter['id']]['selected_asset_ids'])
        by_public[chapter['id']]['selected_asset_ids'] = selected
        groups = []
        for index, media in enumerate(chapter['selected_media']):
            facts = [f for f in chapter['claims'] if f['id'] in media['selection_fact_ids']]
            groups.append(dict(id='group-' + str(index), theme_key='fixture-theme-' + str(index),
                asset_ids=[media['asset_id']], fact_ids=[f['id'] for f in facts],
                description='；'.join(dict.fromkeys(f['text'] for f in facts)), description_basis='EXTRACTIVE_VERIFIED_FACTS'))
        chapter.update(theme_groups=groups, organization_basis='UNKNOWN', region_id=None)
    return result, manifest, raw


def test_v08_theme_result_remains_grounded_and_admissible(tmp_path):
    result, manifest, raw = grouped_fixture(tmp_path)
    assert admit(result, manifest, raw, tmp_path)[1]['publish_admit']


@pytest.mark.parametrize('fault', ['invented_description', 'foreign_asset', 'foreign_fact', 'missing', 'duplicate', 'missing_frame'])
def test_invalid_theme_result_cannot_publish(tmp_path, fault):
    result, manifest, raw = grouped_fixture(tmp_path)
    chapter = result['chapters'][0]
    group = chapter['theme_groups'][0]
    if fault == 'invented_description': group['description'] = '用户今天很开心。'
    elif fault == 'foreign_asset': group['asset_ids'] = [str(uuid.uuid4())]
    elif fault == 'foreign_fact': group['fact_ids'] = ['F999']
    elif fault == 'missing': chapter['theme_groups'] = []
    elif fault == 'duplicate': chapter['theme_groups'].append(dict(group))
    else: chapter['selected_media'][0].pop('representative_frame_id')
    envelope = admit(result, manifest, raw, tmp_path)[1]
    assert not envelope['publish_admit'] and envelope['fail_job']


@pytest.mark.parametrize('fault,expected', [
    ('hero_frame', 'hero_representative_frame_mismatch'),
    ('representative', 'representative_frame_must_lead_evidence'),
    ('selection_fact', 'invalid_or_unknown_references'),
    ('primary', 'primary_role_must_match_hero'),
    ('structural_frame', 'public_selected_structure_choice_mismatch'),
    ('structural_role', 'public_selected_structure_choice_mismatch'),
    ('structural_assets', 'public_selected_structure_asset_mismatch'),
])
def test_v08_cover_and_public_choices_cannot_disagree_with_selected_structure(tmp_path, fault, expected):
    result, manifest, raw = grouped_fixture(tmp_path)
    chapter = result['chapters'][0]
    media = chapter['selected_media'][0]
    structure = result['decision_trace']['selected_structure']['chapters'][0]
    if fault == 'hero_frame': chapter['hero_frame_id'] = 'not-the-cover-frame'
    elif fault == 'representative': media['representative_frame_id'] = 'not-the-selected-frame'
    elif fault == 'selection_fact': media['selection_fact_ids'] = ['F999']
    elif fault == 'primary': media['selection_role'] = 'SUPPORT'
    elif fault == 'structural_frame': structure['media_choices'][0]['frame_id'] = 'different-frame'
    elif fault == 'structural_role': structure['media_choices'][0]['role'] = 'CONTEXT'
    else: structure['selected_asset_ids'] = []
    envelope = admit(result, manifest, raw, tmp_path)[1]
    assert not envelope['publish_admit'] and envelope['fail_job'], envelope
    assert expected in envelope['admit_reason'], envelope


@pytest.mark.parametrize('delivery,allowed', [('READY_PRIMARY_COPY', False), ('READY_WITH_ITEM_BLOCKS', True)])
def test_held_highlights_require_partial_delivery_without_losing_valid_chapter(tmp_path, delivery, allowed):
    result, manifest, raw = grouped_fixture(tmp_path)
    result['decision_trace']['chapter_organization'] = {'held_highlight_ids': ['held-highlight']}
    result['delivery_state'] = delivery
    saved, envelope = admit(result, manifest, raw, tmp_path)
    assert envelope['publish_admit'] is allowed, envelope
    assert saved['chapters'] == result['chapters']
    if not allowed:
        assert 'held_highlights_require_partial_delivery' in envelope['admit_reason']


@pytest.mark.parametrize('held', ['not-a-list', ['H1', 'H1'], [''], [False]])
def test_invalid_held_highlight_diagnostics_cannot_publish(tmp_path, held):
    result, manifest, raw = grouped_fixture(tmp_path)
    result['decision_trace']['chapter_organization'] = {'held_highlight_ids': held}
    result['delivery_state'] = 'READY_WITH_ITEM_BLOCKS'
    envelope = admit(result, manifest, raw, tmp_path)[1]
    assert not envelope['publish_admit'] and 'invalid_held_highlight_ids' in envelope['admit_reason']


def test_valid_same_video_frame_still_cannot_replace_the_explicit_selected_frame(tmp_path):
    result, manifest, raw = grouped_fixture(tmp_path, 'nagoya_r52')
    baseline_envelope = admit(result, manifest, raw, tmp_path)[1]
    assert baseline_envelope['publish_admit'], baseline_envelope
    chapter = result['chapters'][0]
    media = chapter['selected_media'][0]
    original = media['representative_frame_id']
    alternate = next(fid for fid in media['evidence_frame_ids'] if fid != original)
    # Both frames belong to the upload and support the same verified fact.
    # A valid source reference alone must not override the chosen frame.
    media['representative_frame_id'] = alternate
    media['evidence_frame_ids'] = [alternate] + [fid for fid in media['evidence_frame_ids'] if fid != alternate]
    chapter['hero_frame_id'] = alternate
    envelope = admit(result, manifest, raw, tmp_path)[1]
    assert not envelope['publish_admit'] and 'public_selected_structure_choice_mismatch' in envelope['admit_reason']


def test_theme_group_cannot_borrow_unselected_fact_even_from_same_source(tmp_path):
    result, manifest, raw = grouped_fixture(tmp_path)
    trace = result['decision_trace']
    # Replay a second identified claim from the same original observation.
    # It is valid chapter evidence, but not part of this frame's chosen scope.
    extra = deepcopy(trace['verified_facts']['F001'])
    extra['id'] = 'F-extra'
    trace['verified_facts'][extra['id']] = extra
    visual = deepcopy(trace['visual_fact_ledger'][0])
    visual['fact_id'] = extra['id']
    trace['visual_fact_ledger'].append(visual)
    trace['selected_structure']['chapters'][0]['fact_ids'].append(extra['id'])
    chapter = result['chapters'][0]
    chapter['claims'].append(extra)
    assert admit(result, manifest, raw, tmp_path)[1]['publish_admit']
    group = chapter['theme_groups'][0]
    group['fact_ids'] = [extra['id']]
    group['description'] = extra['text']
    envelope = admit(result, manifest, raw, tmp_path)[1]
    assert not envelope['publish_admit'] and 'theme_group_outside_selected_frame_facts' in envelope['admit_reason']
