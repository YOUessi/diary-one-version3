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


def place_fixture(names):
    chapters, facts, assets, labels = fixture(len(names))
    for i, name in enumerate(names):
        labels['V%03d' % i]['environment'] = 'URBAN'
        if name:
            facts['F%03d' % i]['visual_place'] = {
                'id': name, 'name': name.title(), 'frame_ids': ['frame-%d' % i]}
    return chapters, facts, assets, labels


def test_visual_ids_group_without_gps_and_never_copy_another_frames_identity():
    chapters, facts, assets, labels = place_fixture(['opera', 'church', 'opera', 'opera'])
    facts['F003']['visual_place']['frame_ids'] = ['not-selected']
    result, audit = o.organize(chapters, facts, assets, labels)
    assert [set(c['selected_asset_ids']) for c in result] == [{'V000', 'V002'}, {'V001'}, {'V003'}]
    assert [(c['region_id'], c['location_basis']) for c in result] == [
        ('opera', 'VISUAL_ID'), ('church', 'VISUAL_ID'), (None, 'UNKNOWN')]
    assert result[0]['recognized_places'] == [{'id': 'opera', 'name': 'Opera'}]
    assert audit['chapters'][0]['gps_missing_asset_ids'] == result[0]['selected_asset_ids']


def test_nearby_gps_uses_recognized_identity_and_gps_free_matching_view_can_join():
    chapters, facts, assets, labels = place_fixture(['opera', 'church', 'opera', 'opera'])
    for i, aid in enumerate(['V000', 'V001', 'V002']):
        assets[aid]['capture_metadata'] = gps(-33.85, 151.21 + i*.0001)
    result, audit = o.organize(chapters, facts, assets, labels)
    assert [set(c['selected_asset_ids']) for c in result] == [{'V000', 'V002', 'V003'}, {'V001'}]
    assert all(c['location_basis'] == 'GPS_AND_VISUAL_ID' for c in result)
    assert result[0]['region_id'] == result[1]['region_id']
    assert result[0]['region_id'].startswith('region-')
    assert audit['chapters'][0]['gps_missing_asset_ids'] == ['V003']


def test_distant_camera_regions_stay_separate_even_with_the_same_visible_place():
    chapters, facts, assets, labels = place_fixture(['opera'] * 3)
    assets['V000']['capture_metadata'] = gps(-33.85, 151.21)
    assets['V001']['capture_metadata'] = gps(-33.90, 151.20)
    result, _ = o.organize(chapters, facts, assets, labels)
    assert len(result) == 3
    assert result[0]['region_id'] != result[1]['region_id']
    assert result[2]['region_id'] == 'opera'
    assert result[2]['location_basis'] == 'VISUAL_ID'


def test_revisiting_an_identified_landmark_keeps_an_intervening_timed_experience():
    chapters, facts, assets, labels = place_fixture(['opera', 'church', 'opera'])
    for i, a in enumerate(assets.values()):
        a['capture_metadata'] = {'captured_at_utc': '2026-06-23T0%d:00:00Z' % i,
                                 'time_source': 'EMBEDDED'}
    result, _ = o.organize(chapters, facts, assets, labels)
    assert [c['region_id'] for c in result] == ['opera','church','opera']


@pytest.mark.parametrize('accuracy', [None, 250])
def test_approximate_capture_position_is_evidence_without_becoming_a_district(accuracy):
    chapters, facts, assets, labels = place_fixture(['opera', None])
    for asset in assets.values():
        asset['capture_metadata'] = gps(-33.85, 151.21, accuracy)
        assert o.capture_position(asset) == (-33.85, 151.21, accuracy)
        assert o.coordinates(asset) is None
    result, audit = o.organize(chapters, facts, assets, labels)
    assert [(c['location_basis'], c['region_id']) for c in result] == [
        ('GPS_AND_VISUAL_ID', None), ('GPS', None)]
    assert all(row['gps_missing_asset_ids'] == [] for row in audit['chapters'])


def test_simultaneous_images_do_not_create_an_artificial_revisit():
    chapters, facts, assets, labels = place_fixture(['opera', 'church', 'opera'])
    for a in assets.values():
        a['capture_metadata'] = {'captured_at_utc': '2026-06-23T03:00:00Z', 'time_source': 'PHOTOS'}
    result, _ = o.organize(chapters, facts, assets, labels)
    assert [c['region_id'] for c in result] == ['opera', 'church']


def test_landmark_merge_gives_writer_the_distinct_selected_views_as_chapter_focus():
    chapters, facts, assets, labels = place_fixture(['opera', 'opera'])
    chapters[0]['selection_focus']['focus'] = '屋顶部位'
    chapters[0]['theme'] = '单个局部'
    result, _ = o.organize(chapters, facts, assets, labels)
    assert len(result) == 1
    assert result[0]['selection_focus']['focus'] == 'Opera'
    assert result[0]['theme'] == 'Opera'
    assert set(result[0]['selection_focus']['fact_ids']) == {'F000', 'F001'}


def test_two_named_subjects_keep_secondary_identity_without_joining_its_own_episode():
    chapters, facts, assets, labels = place_fixture(['opera', 'fountain', 'fountain', 'church'])
    facts['F001']['visual_places'] = [
        facts['F001']['visual_place'],
        {'id': 'church', 'name': 'Church', 'frame_ids': ['frame-1']},
        {'id': 'park', 'name': 'Park', 'frame_ids': ['other-frame']},
    ]
    result, _ = o.organize(chapters, facts, assets, labels)
    assert [c['region_id'] for c in result] == ['opera', 'fountain', 'church']
    focus = result[1]
    assert set(focus['selected_asset_ids']) == {'V001', 'V002'}
    assert focus['recognized_places'] == [{'id': 'fountain', 'name': 'Fountain'},
                                          {'id': 'church', 'name': 'Church'}]
    assert set(focus['selection_focus']['fact_ids']) == {'F001', 'F002'}


def test_confirmed_subject_is_usable_even_if_environment_label_is_unknown():
    chapters, facts, assets, labels = place_fixture(['bridge', 'bridge'])
    for label in labels.values():
        label['environment'] = 'UNKNOWN'
    result, _ = o.organize(chapters, facts, assets, labels)
    assert len(result) == 1
    assert result[0]['region_id'] == 'bridge'


def test_compatible_camera_positions_and_primary_id_tolerate_unclear_environment():
    chapters, facts, assets, labels = place_fixture(['bridge', 'bridge'])
    labels['V001']['environment'] = 'OTHER'
    for i, aid in enumerate(assets):
        assets[aid]['capture_metadata'] = gps(-33.85, 151.21 + .0001*i)
    result, _ = o.organize(chapters, facts, assets, labels)
    assert len(result) == 1
    assert result[0]['location_basis'] == 'GPS_AND_VISUAL_ID'
