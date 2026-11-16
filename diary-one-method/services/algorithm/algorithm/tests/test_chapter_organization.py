from copy import deepcopy
import pytest
from diary_one_ci import chapter_organization as o


def fixture(count=8):
    facts, assets, labels, chapters = {}, {}, {}, []
    for i in range(count):
        aid, fid = 'V%03d' % i, 'F%03d' % i
        facts[fid] = {'id': fid, 'asset_id': aid, 'text': '可核对的景物%d' % i}
        assets[aid] = {'asset_id': 'source-%d' % i, 'sequence_index': i}
        labels[aid] = {'asset_id': aid, 'environment': 'NATURE', 'activity_key': 'hike-A',
                       'theme_key': 'trees' if i % 2 else 'lake', 'theme_fact_ids': [fid]}
        chapters.append({'id': 'C%d' % i, 'theme': '徒步', 'fact_ids': [fid], 'selected_asset_ids': [aid],
                         'hero_asset_id': aid, 'hero_frame_id': 'frame-%d' % i,
                         'selection_focus': {'experience_kind': 'HIKING', 'focus': '徒步', 'fact_ids': [fid]},
                         'media_choices': [{'asset_id': aid, 'frame_id': 'frame-%d' % i, 'fact_ids': [fid],
                                            'role': 'PRIMARY', 'reason': '已核对'}]})
    return chapters, facts, assets, labels


def test_one_nature_activity_keeps_more_than_five_and_groups_nonchronologically():
    chapters, facts, assets, labels = fixture()
    result, audit = o.organize(chapters, facts, assets, labels)
    assert len(result) == 1
    assert result[0]['selected_asset_ids'] == ['V000', 'V002', 'V004', 'V006', 'V001', 'V003', 'V005', 'V007']
    assert len(result[0]['theme_groups']) == 2
    assert audit['policy'] == o.POLICY


def test_different_natural_activities_never_automatically_merge_by_category():
    chapters, facts, assets, labels = fixture(2)
    labels['V001']['activity_key'] = 'hike-B'
    assert len(o.organize(chapters, facts, assets, labels)[0]) == 2


def gps(lat, lon, accuracy=5):
    return {'location': {'latitude': lat, 'longitude': lon, 'accuracy_m': accuracy,
                         'source': 'PHOTOS', 'coordinate_system': 'WGS84'}}


def test_urban_splits_by_gps_and_keeps_theme_groups():
    chapters, facts, assets, labels = fixture(3)
    for label in labels.values():
        label['environment'] = 'URBAN'
    assets['V000']['capture_metadata'] = gps(-33.85, 151.21)
    assets['V001']['capture_metadata'] = gps(-33.851, 151.21)
    assets['V002']['capture_metadata'] = gps(-33.89, 151.21)
    result, _ = o.organize(chapters, facts, assets, labels)
    assert sorted(len(c['selected_asset_ids']) for c in result) == [1, 2]


def test_unknown_gps_preserves_source_group_without_borrowing_known_location():
    chapters, facts, assets, labels = fixture(2)
    for label in labels.values():
        label['environment'] = 'URBAN'
    assets['V000']['capture_metadata'] = gps(-33.85, 151.21)
    result, audit = o.organize(chapters, facts, assets, labels)
    assert len(result) == 2
    assert audit['chapters'][1]['gps_missing_asset_ids'] == ['V001']


@pytest.mark.parametrize('mutate', [
    lambda labels: labels['V000'].update(theme_fact_ids=['F001']),
    lambda labels: labels['V000'].update(theme_fact_ids=['unknown']),
    lambda labels: labels.pop('V001'),
    lambda labels: labels['V000'].update(environment='CITY'),
])
def test_rejects_foreign_or_incomplete_model_labels(mutate):
    chapters, facts, assets, labels = fixture(2)
    mutate(labels)
    with pytest.raises(ValueError):
        o.organize(chapters, facts, assets, labels)


@pytest.mark.parametrize('metadata', [gps(91, 0), gps(0, float('nan')), gps(0, 0, 1000),
                                      {'location': {'latitude': 0, 'longitude': 0}}])
def test_rejects_unreliable_position(metadata):
    assert o.coordinates({'capture_metadata': metadata}) is None


def test_complete_link_does_not_chain_across_city():
    _, _, assets, _ = fixture(3)
    for i, aid in enumerate(assets):
        assets[aid]['capture_metadata'] = gps(0, i * .005)
    result = o.regions(list(assets), assets, radius_m=800)
    assert result['V000'] == result['V001']
    assert result['V002'] != result['V000']


def test_exact_extractive_descriptions_and_source_objects_unchanged():
    chapters, facts, assets, labels = fixture(2)
    before = deepcopy(chapters)
    result, _ = o.organize(chapters, facts, assets, labels)
    assert chapters == before
    for group in result[0]['theme_groups']:
        assert group['description'] == '；'.join(facts[f]['text'] for f in group['fact_ids'])


def video_fixture():
    chapters, facts, assets, labels = fixture(1)
    facts['F000'].update(text='选中画面的林间路线', evidence_frame_ids=['frame-0'])
    facts['F-lake'] = {'id': 'F-lake', 'asset_id': 'V000',
                       'text': '同一视频后面的湖泊', 'evidence_frame_ids': ['frame-later']}
    chapters[0]['fact_ids'].append('F-lake')
    labels['V000'].update(theme_key='forest-route')
    return chapters, facts, assets, labels


def test_merged_chapter_has_one_primary_matching_the_cover():
    chapters, facts, assets, labels = fixture(3)
    before = deepcopy(chapters)
    merged, _ = o.organize(chapters, facts, assets, labels)
    assert len(merged) == 1
    choices = merged[0]['media_choices']
    primary = [c for c in choices if c['role'] == 'PRIMARY']
    assert len(primary) == 1
    assert (primary[0]['asset_id'], primary[0]['frame_id']) == (
        merged[0]['hero_asset_id'], merged[0]['hero_frame_id'])
    assert chapters == before


def test_geographic_split_promotes_a_new_cover_without_losing_context_roles():
    chapters, facts, assets, labels = fixture(3)
    combined = deepcopy(chapters[0])
    combined.update(fact_ids=list(facts), selected_asset_ids=list(assets),
                    media_choices=[deepcopy(c['media_choices'][0]) for c in chapters])
    combined['media_choices'][1]['role'] = 'SUPPORT'
    combined['media_choices'][2]['role'] = 'CONTEXT'
    for label in labels.values():
        label.update(environment='URBAN', theme_key='street')
    assets['V000']['capture_metadata'] = gps(0, 0)
    assets['V001']['capture_metadata'] = gps(0, .02)
    assets['V002']['capture_metadata'] = gps(0, .0201)
    result, _ = o.organize([combined], facts, assets, labels)
    assert len(result) == 2
    split = next(c for c in result if 'V001' in c['selected_asset_ids'])
    roles = {c['asset_id']: c['role'] for c in split['media_choices']}
    assert roles == {'V001': 'PRIMARY', 'V002': 'CONTEXT'}
    assert split['hero_asset_id'] == 'V001'


def test_video_theme_context_only_exposes_selected_frame_evidence():
    chapters, facts, assets, labels = video_fixture()
    rows = o.classification_context(chapters, facts)
    assert rows[0]['frame_id'] == 'frame-0'
    assert rows[0]['facts'] == [{'id': 'F000', 'text': '选中画面的林间路线'}]
    result, _ = o.organize(chapters, facts, assets, labels)
    group = result[0]['theme_groups'][0]
    assert group['fact_ids'] == ['F000']
    assert group['description'] == '选中画面的林间路线'
    # Broader chapter evidence is preserved for other uses, never relabelled
    # as a rejected or unreviewed observation by this display grouping step.
    assert result[0]['fact_ids'] == ['F000', 'F-lake']


def test_theme_cannot_borrow_another_frame_even_from_the_same_video():
    chapters, facts, assets, labels = video_fixture()
    labels['V000']['theme_fact_ids'] = ['F-lake']
    with pytest.raises(ValueError, match='outside asset evidence'):
        o.organize(chapters, facts, assets, labels)


def test_organization_does_not_expose_unselected_fact_on_the_same_frame():
    chapters, facts, _, _ = video_fixture()
    facts['F-lake']['evidence_frame_ids'] = ['frame-0']
    assert [f['id'] for f in o.classification_context(chapters, facts)[0]['facts']] == ['F000']


@pytest.mark.parametrize('change', ['missing', 'duplicate', 'wrong_frame', 'foreign_asset'])
def test_organization_fails_when_selected_frame_binding_is_missing_or_invalid(change):
    chapters, facts, _, _ = video_fixture()
    choices = chapters[0]['media_choices']
    if change == 'missing':
        choices.clear()
    elif change == 'duplicate':
        choices.append(deepcopy(choices[0]))
    elif change == 'wrong_frame':
        choices[0]['frame_id'] = 'frame-later'
    else:
        facts['F000']['asset_id'] = 'foreign-asset'
    with pytest.raises(ValueError, match='Organization'):
        o.classification_context(chapters, facts)
