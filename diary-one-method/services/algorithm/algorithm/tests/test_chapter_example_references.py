from copy import deepcopy
import json
import sqlite3

import pytest

from diary_one_ci.chapter_examples import build_catalog, prompt_reference


def annotations(title='标注章节'):
    return {'chapters': [{'chapter_id': 'c1', 'title': title, 'intro': '有依据的编辑示例。'}],
            'images': [{'image_id': 'i1', 'note': '湖边的长椅。'},
                       {'image_id': 'i2', 'note': '林间的道路。'},
                       {'image_id': 'foreign', 'note': '另一章的素材不能混进来。'}],
            'chapter_images': [{'chapter_id': 'c1', 'image_id': 'i2', 'position': 2},
                               {'chapter_id': 'c1', 'image_id': 'i1', 'position': 1},
                               {'chapter_id': 'other', 'image_id': 'foreign', 'position': 0}],
            'scene_groups': []}


def catalog(**kwargs):
    return dict(documents=[], annotation_databases=[], annotation_exports=[], exports=[], **kwargs)


def test_database_chapters_are_used_without_scene_groups():
    data = catalog()
    data['annotation_databases'] = [{'path': 'labels.sqlite3', 'tables': annotations()}]
    reference = prompt_reference(data)
    row = reference['references'][0]
    assert row['kind'] == 'annotated_chapter'
    assert row['title'] == '标注章节'
    assert row['source_path'] == 'labels.sqlite3'
    assert row['notes'] == ['湖边的长椅。', '林间的道路。']
    assert reference['is_user_evidence'] is False


def test_standalone_annotations_are_not_silently_ignored():
    data = catalog()
    data['annotation_exports'] = [{'path': '新标注数据.json', 'data': annotations('新增范例')}]
    assert prompt_reference(data)['references'][0]['title'] == '新增范例'


def test_theme_groups_are_read_from_database_and_json_formats():
    data = catalog()
    data['annotation_databases'] = [{'path': 'a.sqlite3', 'tables': {'scene_groups': [
        {'group_id': 'g1', 'title': '湖泊', 'description': '湖面的描述。'}]}}]
    data['annotation_exports'] = [{'path': 'b.json', 'data': {'groups': [
        {'group_id': 'g2', 'title': '林间', 'description': '林间的描述。'}]}}]
    assert {row['title'] for row in prompt_reference(data)['references']} == {'湖泊', '林间'}


def test_identical_database_and_json_snapshots_do_not_consume_budget_twice():
    data = catalog()
    data['annotation_databases'] = [{'path': 'a.sqlite3', 'tables': annotations()}]
    data['annotation_exports'] = [{'path': 'b.json', 'data': annotations()}]
    assert len(prompt_reference(data)['references']) == 1


def test_round_robin_includes_later_sources_before_first_source_fills_budget():
    data = catalog()
    data['exports'] = [{'path': path, 'chapters': [
        {'title': path + str(i), 'intro': '短描述。', 'images': []} for i in range(count)]}
        for path, count in [('first', 30), ('second', 1), ('third', 1)]]
    result = prompt_reference(data, max_characters=1300)
    assert {row['source_path'] for row in result['references']} == {'first', 'second', 'third'}


def test_budget_counts_complete_serialized_rows_with_unicode_and_provenance():
    data = catalog()
    data['exports'] = [{'path': '湖边范例/整理结果.json', 'chapters': [
        {'title': str(i) + '湖泊', 'intro': '可引用的原文。' * 30, 'images': []} for i in range(20)]}]
    result = prompt_reference(data, max_characters=1100)
    assert result['references']
    assert result['reference_characters'] == len(json.dumps(result['references'], ensure_ascii=False))
    assert result['reference_characters'] <= 1100
    assert prompt_reference(data, max_characters=2)['references'] == []


def test_long_chapter_becomes_marked_excerpt_instead_of_disappearing():
    data = catalog()
    original = '湖边的记录。' * 1000
    data['exports'] = [{'path': 'long.json', 'chapters': [
        {'title': '一次徒步', 'intro': original,
         'images': [{'note': '同一条标注。'}, {'note': '同一条标注。'}]}]}]
    row = prompt_reference(data)['references'][0]
    assert row['description'] == original[:1000]
    assert row['notes'] == ['同一条标注。']
    assert row['is_excerpt'] is True


def test_reference_selection_does_not_modify_full_catalog():
    data = catalog()
    data['annotation_exports'] = [{'path': 'a.json', 'data': annotations()}]
    before = deepcopy(data)
    assert prompt_reference(data) == prompt_reference(data)
    assert data == before


def test_catalog_builder_keeps_annotation_database_read_only(tmp_path):
    database = tmp_path / 'labels.sqlite3'
    with sqlite3.connect(database) as connection:
        connection.execute('CREATE TABLE chapters (chapter_id TEXT, title TEXT, intro TEXT)')
        connection.execute("INSERT INTO chapters VALUES ('c1', '数据库范例', '原始描述。')")
    raw = database.read_bytes()
    result = prompt_reference(build_catalog(tmp_path))
    assert result['references'][0]['title'] == '数据库范例'
    assert database.read_bytes() == raw


@pytest.mark.parametrize('budget', [-1, 0, 1, True, 2.5])
def test_invalid_budget_is_rejected(budget):
    with pytest.raises(ValueError):
        prompt_reference(catalog(), max_characters=budget)
