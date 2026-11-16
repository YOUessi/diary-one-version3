import hashlib
import json
from pathlib import Path

from diary_one_ci import visual_references as r


def test_shipped_reference_library_has_real_bound_images_and_no_holdout_leakage():
    root = Path(__file__).parents[1] / 'reference_data'
    path = root / 'scene_library_v1/index.json'
    stat = path.stat()
    index, digest = r._read_index(str(path), stat.st_mtime_ns, stat.st_size)
    assert digest == hashlib.sha256(path.read_bytes()).hexdigest()
    assert {x['entity_type'] for x in index['references']} == {'LANDMARK', 'HOME_SCENE', 'PLACE_SCENE', 'SPORT_SCENE'}
    report = json.loads((path.parent / 'heldout-report.json').read_text(encoding='utf-8'))
    heldout = {x['image_sha256'] for x in report['results']}
    assert not heldout & {x['image_sha256'] for x in index['references']}
    for ref in index['references']:
        assert ref.get('source_url') and ref.get('license')
        image = r.contained(path.parent, ref['image'])
        assert image.is_file() and hashlib.sha256(image.read_bytes()).hexdigest() == ref['image_sha256']
    review = json.loads((root / 'scene-library-v1-curation.json').read_text(encoding='utf-8'))
    accepted = set(review['accepted'])
    assert all(ref['reference_id'].removesuffix('-RAW').removesuffix('-EVIDENCE_LETTERBOX') in accepted
               for ref in index['references'])
