"""Chapter membership provenance, not model quality or real image evaluation."""
from copy import deepcopy

import pytest

from diary_one_ci import chapter_organization as o
from diary_one_ci.x02 import run_x02_product
from test_chapter_organization import fixture, gps
from test_product_editor import Gateway
from test_x02 import make_x02_bundle


def highlight(parent='old', fid='F000'):
    return {'id': 'H1', 'parent_chapter_id': parent, 'fact_id': fid,
            'focus': '已核验的独特细节', 'revisit_reason': '可回看的细节',
            'chapter_relations': [{'chapter_id': parent, 'relation': 'WITHIN_CHAPTER'}]}


def test_merged_chapter_rebinds_highlight_to_unique_evidence_parent():
    chapters, facts, assets, labels = fixture(2)
    organized, _ = o.organize(chapters, facts, assets, labels)
    item = highlight('C0')
    before = deepcopy(item)
    kept, ledger = o.rebind_highlights([item], organized)
    assert len(organized) == len(kept) == 1
    assert kept[0]['parent_chapter_id'] == organized[0]['id']
    assert kept[0]['chapter_relations'] == [
        {'chapter_id': organized[0]['id'], 'relation': 'WITHIN_CHAPTER'}]
    assert ledger[0]['status'] == 'REBOUND'
    assert kept[0]['focus'] == before['focus'] and item == before


def test_geographic_split_uses_fact_membership_not_first_chapter():
    chapters, facts, assets, labels = fixture(2)
    original = deepcopy(chapters[0])
    original.update(fact_ids=list(facts), selected_asset_ids=list(assets),
                    media_choices=[c['media_choices'][0] for c in chapters])
    for i, aid in enumerate(assets):
        labels[aid]['environment'] = 'URBAN'
        assets[aid]['capture_metadata'] = gps(0, i * .02)
    organized, _ = o.organize([original], facts, assets, labels)
    kept, ledger = o.rebind_highlights([highlight('C0', 'F001')], organized)
    expected = next(c for c in organized if 'F001' in c['fact_ids'])
    assert len(organized) == 2
    assert kept[0]['parent_chapter_id'] == expected['id']
    assert kept[0]['parent_chapter_id'] != organized[0]['id']
    assert ledger[0]['status'] == 'REBOUND'


@pytest.mark.parametrize('chapters,reason', [
    ([], 'NO_CURRENT_PARENT_EVIDENCE'),
    ([{'id': 'C-new', 'fact_ids': ['F001']}], 'NO_CURRENT_PARENT_EVIDENCE'),
    ([{'id': 'C-a', 'fact_ids': ['F000']}, {'id': 'C-b', 'fact_ids': ['F000']}],
     'AMBIGUOUS_CURRENT_PARENT_EVIDENCE'),
])
def test_unresolved_highlight_is_held_without_stale_parent_or_aha_conversion(chapters, reason):
    item = highlight()
    before = deepcopy(item)
    kept, ledger = o.rebind_highlights([item], chapters)
    assert kept == [] and item == before
    assert ledger[0]['status'] == 'HELD' and ledger[0]['reason'] == reason
    assert ledger[0]['original_parent_chapter_id'] == 'old'
    assert ledger[0]['fact_id'] == item['fact_id']


def test_unchanged_parent_keeps_highlight_without_inventing_sibling_relations():
    chapters = [{'id': 'old', 'fact_ids': ['F000']}, {'id': 'new-sibling', 'fact_ids': ['F001']}]
    kept, ledger = o.rebind_highlights([highlight()], chapters)
    assert kept[0]['parent_chapter_id'] == 'old'
    assert kept[0]['chapter_relations'] == [{'chapter_id': 'old', 'relation': 'WITHIN_CHAPTER'}]
    assert ledger[0]['status'] == 'RETAINED'


def test_standalone_aha_is_left_for_existing_complete_relation_review():
    item = highlight(None)
    item['chapter_relations'] = [{'chapter_id': 'old', 'relation': 'DISTINCT'}]
    kept, ledger = o.rebind_highlights([item], [{'id': 'new', 'fact_ids': ['F001']}])
    assert kept == [item] and ledger == []
    kept[0]['chapter_relations'].clear()
    assert item['chapter_relations'] == [{'chapter_id': 'old', 'relation': 'DISTINCT'}]


def test_held_highlight_does_not_remove_another_valid_candidate():
    valid = highlight('old', 'F001')
    valid['id'] = 'H2'
    kept, ledger = o.rebind_highlights([highlight(), valid], [{'id': 'new', 'fact_ids': ['F001']}])
    assert [m['id'] for m in kept] == ['H2']
    assert [r['status'] for r in ledger] == ['HELD', 'REBOUND']


def test_pipeline_publishes_highlight_under_reorganized_parent(tmp_path, monkeypatch):
    organize = o.organize

    def renamed(*args, **kwargs):
        chapters, audit = organize(*args, **kwargs)
        for chapter in chapters:
            chapter['id'] = 'reorganized-' + chapter['id']
        return chapters, audit

    monkeypatch.setattr(o, 'organize', renamed)
    bundle = make_x02_bundle(tmp_path, 1)
    result = run_x02_product(bundle, Gateway())
    chapter = result['chapters'][0]
    assert chapter['highlights']
    assert chapter['highlights'][0]['parent_chapter_id'] == chapter['id']
    organization = result['decision_trace']['chapter_organization']
    assert organization['highlight_rebinding'][0]['status'] == 'REBOUND'
    assert organization['held_highlight_ids'] == []


@pytest.mark.parametrize('failure', ['missing', 'ambiguous'])
def test_pipeline_marks_held_highlight_incomplete_instead_of_successful_loss(tmp_path, monkeypatch, failure):
    rebind = o.rebind_highlights

    def inject_membership_failure(moments, chapters):
        # Inject an unresolved membership at the organization boundary while
        # keeping the valid chapter/copy pipeline intact. No model fallback.
        parents = [] if failure == 'missing' else [chapters[0], {**chapters[0], 'id': 'duplicate-parent'}]
        return rebind(moments, parents)

    monkeypatch.setattr(o, 'rebind_highlights', inject_membership_failure)
    result = run_x02_product(make_x02_bundle(tmp_path, 1), Gateway())
    assert result['delivery_state'] == 'READY_WITH_ITEM_BLOCKS'
    assert result['chapters'] and not result['chapters'][0]['highlights']
    assert not result['ahas']
    organization = result['decision_trace']['chapter_organization']
    assert organization['held_highlight_ids'] == ['M01']
    assert organization['highlight_rebinding'][0]['status'] == 'HELD'
