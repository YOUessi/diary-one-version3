"""Evidence capacity regression checks, not real-image quality evaluation."""
import pytest

from diary_one_ci import product_editor as p


def evidence(count):
    facts = {f'F{i:03d}': {'id': f'F{i:03d}', 'asset_id': f'V{i:03d}',
                          'text': '街边散步'} for i in range(1, count + 1)}
    assets = {f['asset_id']: {} for f in facts.values()}
    return facts, assets


@pytest.mark.parametrize('count', [200, 201, 240])
@pytest.mark.parametrize('wire', [False, True])
def test_large_chapter_survives_compilation_with_complete_coverage(count, wire):
    facts, assets = evidence(count)
    refs = list(facts)
    chapter = dict(id='C01', theme='街边散步', fact_ids=refs,
                   grouping_reason='同一次街边散步的连续记录')
    output = dict(chapters=[chapter], moments=[], chapter_boundaries=[], unselected_facts=[])
    if wire:
        chapter.update(experience_kind='CITYWALK', focus='街边散步', focus_fact_ids=refs)
        chapters, moments, rejected, coverage = p.compile_structure_wire(output, facts, assets)
    else:
        chapter.update(selection_focus=dict(experience_kind='CITYWALK', focus='街边散步', fact_ids=refs),
                       selected_asset_ids=list(assets), hero_asset_id=next(iter(assets)))
        chapters, moments, rejected, coverage = p.compile_selection(output, facts, assets,
                                                                   enforce_focus=True)
    assert rejected == []
    assert moments == []
    assert len(chapters) == 1
    assert chapters[0]['fact_ids'] == refs
    assert chapters[0]['selection_focus']['fact_ids'] == refs
    assert len(coverage) == count
    assert all(row['status'] == 'SELECTED' and not row['review_missing'] for row in coverage)


@pytest.mark.parametrize('bad', ['unknown', 'duplicate'])
def test_large_chapter_still_rejects_invalid_evidence(bad):
    facts, assets = evidence(240)
    refs = list(facts)
    refs[-1] = 'FOREIGN' if bad == 'unknown' else refs[0]
    chapter = dict(id='C01', theme='街边散步', fact_ids=refs,
                   experience_kind='CITYWALK', focus='街边散步', focus_fact_ids=list(facts),
                   grouping_reason='同一次散步')
    output = dict(chapters=[chapter], moments=[], chapter_boundaries=[], unselected_facts=[])
    chapters, _, rejected, coverage = p.compile_structure_wire(output, facts, assets)
    assert chapters == []
    assert any(('Unknown or cross-memory reference' if bad == 'unknown' else 'Duplicate reference')
               in row['reason'] for row in rejected)
    assert all(row['status'] == 'NOT_SELECTED' for row in coverage)


def test_explicit_capacity_is_preserved():
    with pytest.raises(ValueError, match='Invalid reference count'):
        p.checked_ids(['A', 'B', 'C'], ['A', 'B', 'C'], maximum=2)


def test_empty_optional_references_are_allowed():
    assert p.checked_ids([], [], minimum=0) == []


def test_empty_required_references_are_rejected():
    with pytest.raises(ValueError, match='Invalid reference count'):
        p.checked_ids([], [])
