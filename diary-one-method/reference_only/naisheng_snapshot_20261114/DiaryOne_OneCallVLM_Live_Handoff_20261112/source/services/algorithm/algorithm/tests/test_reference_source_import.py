import importlib.util
from pathlib import Path


def importer(name='prepare_scene_references'):
    path = Path(__file__).parents[1] / ('tools/' + name + '.py')
    spec = importlib.util.spec_from_file_location('scene_import_test', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def test_importer_retains_attribution_and_rejects_unknown_or_noncommercial_license():
    source = importer()
    assert source.plain('<a>Photo &amp; author</a>') == 'Photo & author'
    for name in ('CC BY 4.0', 'CC BY-SA 3.0', 'Public domain', 'CC0'):
        permit = source.allowed_license({'LicenseShortName': {'value': name},
            'LicenseUrl': {'value': 'https://creativecommons.org/licenses/by/4.0/'}})
        assert permit and permit[0] == name
    for name in ('CC BY-NC 4.0', 'All rights reserved', '', 'GFDL'):
        assert source.allowed_license({'LicenseShortName': {'value': name}}) is None
    assert source.allowed_license({'LicenseShortName': {'value': 'CC BY 4.0'},
        'LicenseUrl': {'value': 'https://example.com/not-license'}}) is None


def test_catalog_distinguishes_generic_scenes_and_identity():
    rows = importer().CATALOG
    assert len({row[0] for row in rows}) == len(rows)
    assert {row[2] for row in rows} == {'LANDMARK', 'HOME_SCENE', 'PLACE_SCENE', 'SPORT_SCENE'}
    assert all('用户的家' not in row[1] and '用户正在' not in row[1] for row in rows)


def test_assembler_preserves_review_and_refuses_conflicting_source_bytes(tmp_path):
    import json
    import pytest
    source_dir = tmp_path / 'pool'
    source_dir.mkdir()
    (source_dir / 'sample.jpg').write_bytes(b'source-one')
    source = source_dir / 'sources.json'
    source.write_text(json.dumps({'references': [{'reference_id': 'r1', 'entity_id': 'kitchen',
        'name': '厨房', 'entity_type': 'HOME_SCENE', 'image': 'sample.jpg'}]}), encoding='utf-8')
    review = tmp_path / 'review.json'
    review.write_text(json.dumps({'accepted': ['r1'], 'excluded': {}, 'negative_controls': []}), encoding='utf-8')
    assemble = importer('assemble_reference_library').assemble
    merged, audited = assemble(tmp_path, [source], [review])
    assert merged['references'][0]['image'] == 'pool/sample.jpg'
    assert merged['references'][0]['review_status'] == 'VISUALLY_REVIEWED'
    assert audited['accepted'] == ['r1']
    other = tmp_path / 'other'
    other.mkdir()
    (other / 'sample.jpg').write_bytes(b'different-source')
    duplicate = other / 'sources.json'
    duplicate.write_bytes(source.read_bytes())
    with pytest.raises(ValueError, match='Conflicting'):
        assemble(tmp_path, [source, duplicate], [review])
    review.write_text(json.dumps({'accepted': ['r1'], 'excluded': {'r1': 'rejected'}}), encoding='utf-8')
    with pytest.raises(ValueError, match='accepted and excluded'):
        assemble(tmp_path, [source], [review])
