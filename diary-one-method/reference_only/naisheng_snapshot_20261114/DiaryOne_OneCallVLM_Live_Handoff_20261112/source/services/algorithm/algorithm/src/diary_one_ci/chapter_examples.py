"""Read-only, refreshable example catalog. Examples are never user evidence."""
from pathlib import Path
import hashlib
import json
import sqlite3
from itertools import zip_longest

POLICY = 'CHAPTER_EXAMPLE_CATALOG_V01'


def build_catalog(root):
    root = Path(root).resolve()
    if not root.is_dir():
        raise ValueError('Example root does not exist')
    documents, exports, databases = [], [], []
    for path in sorted(root.rglob('*')):
        if not path.is_file() or any(p in ('.git', '__pycache__') for p in path.relative_to(root).parts):
            continue
        relative = path.relative_to(root).as_posix()
        if path.suffix.lower() in ('.md', '.json', '.sqlite3'):
            documents.append({'path': relative, 'sha256': hashlib.sha256(path.read_bytes()).hexdigest()})
        if path.name == '整理结果.json':
            value = json.loads(path.read_text(encoding='utf-8-sig'))
            exports.append({'path': relative, 'days': value.get('days', []), 'chapters': value.get('chapters', []),
                            'filters': value.get('filters', {}),
                            'split_group': 'national_park' if '国家公园' in relative else 'sydney'})
        if path.suffix == '.sqlite3':
            with sqlite3.connect(path.as_uri() + '?mode=ro', uri=True) as connection:
                connection.row_factory = sqlite3.Row
                allowed = {'days', 'chapters', 'images', 'chapter_images', 'chapter_covers', 'scene_groups', 'scene_group_images'}
                present = {r[0] for r in connection.execute("SELECT name FROM sqlite_master WHERE type='table'")}
                # Table names come exclusively from this fixed allowlist.
                tables = {table: [dict(row) for row in connection.execute('SELECT * FROM ' + table)]
                          for table in sorted(allowed & present)}
                databases.append({'path': relative, 'tables': tables})
    standalone = []
    for path in sorted(root.glob('*标注数据.json')):
        standalone.append({'path': path.name, 'data': json.loads(path.read_text(encoding='utf-8-sig'))})
    return {'schema_version': POLICY, 'documents': documents, 'exports': exports,
            'annotation_databases': databases, 'annotation_exports': standalone,
            'usage': {'is_user_evidence': False, 'contains_historical_time_based_chapters': True,
                'priority': '2026-11-01 user region/activity/thematic policy overrides historical chapter boundaries',
                'evaluation_split': 'All offsets from the same source video must remain in one split'}}


def _text(value):
    return value.strip() if isinstance(value, str) else ''


def _reference(kind, path, chapter, notes, *, description_key='intro'):
    """Keep an explicit excerpt; do not rewrite examples into inferred facts."""
    title, description = _text(chapter.get('title')), _text(chapter.get(description_key))
    notes = list(dict.fromkeys(_text(note) for note in notes if _text(note)))
    if not (title or description or notes):
        return None
    return {'kind': kind, 'source_path': _text(path)[:512],
            'source_id': _text(chapter.get('chapter_id') or chapter.get('group_id'))[:160],
            'title': title[:200], 'description': description[:1000],
            'notes': [note[:200] for note in notes[:4]],
            'is_excerpt': len(title) > 200 or len(description) > 1000 or
                          len(notes) > 4 or any(len(note) > 200 for note in notes[:4])}


def _annotation_references(tables, path):
    """Resolve notes only through the chapter's own image memberships."""
    images = {image.get('image_id'): image for image in tables.get('images', [])
              if isinstance(image, dict) and isinstance(image.get('image_id'), str)}
    memberships = {}
    links = [link for link in tables.get('chapter_images', []) if isinstance(link, dict)]
    # A missing position is ordered last; IDs are stable tie-breakers only.
    def order(link):
        position = link.get('position')
        return (position if type(position) is int else float('inf'), str(link.get('image_id', '')))
    for link in sorted(links, key=order):
        memberships.setdefault(link.get('chapter_id'), []).append(link.get('image_id'))
    rows = []
    for group in tables.get('scene_groups', tables.get('groups', [])):
        row = _reference('annotated_theme_group', path, group, [], description_key='description')
        if row:
            rows.append(row)
    for chapter in tables.get('chapters', []):
        notes = [images.get(iid, {}).get('note') for iid in memberships.get(chapter.get('chapter_id'), [])]
        row = _reference('annotated_chapter', path, chapter, notes)
        if row:
            rows.append(row)
    return rows


def prompt_reference(catalog, *, max_characters=5000):
    """Bound the serialized references array, including source and row overhead.

    Every supported source enters a round-robin pool. This is source coverage,
    not semantic retrieval or a claim that every example fits one request.
    """
    if type(max_characters) is not int or max_characters < 2:
        raise ValueError('Reference budget must fit an empty JSON array')
    pools = []
    for database in catalog.get('annotation_databases', []):
        pools.append(_annotation_references(database['tables'], database.get('path')))
    for export in catalog.get('annotation_exports', []):
        pools.append(_annotation_references(export['data'], export.get('path')))
    for export in catalog.get('exports', []):
        pool = []
        for chapter in export.get('chapters', []):
            row = _reference('historical_editorial_reference', export.get('path'), chapter,
                [image.get('note') for image in chapter.get('images', [])])
            if row:
                pool.append(row)
        pools.append(pool)
    rows, seen = [], set()
    for batch in zip_longest(*pools):
        for row in batch:
            if row is None:
                continue
            signature = json.dumps({key: row[key] for key in ('title', 'description', 'notes')},
                                   ensure_ascii=False, sort_keys=True)
            if signature in seen:
                continue
            seen.add(signature)
            if len(json.dumps(rows + [row], ensure_ascii=False)) <= max_characters:
                rows.append(row)
    return {'policy': POLICY, 'references': rows, 'is_user_evidence': False,
            'selection_policy': 'CHAPTER_EXAMPLE_SOURCE_ROUND_ROBIN_V02',
            'reference_characters': len(json.dumps(rows, ensure_ascii=False)),
            'source_pool_count': len(pools),
            'full_catalog_document_count': len(catalog.get('documents', [])), 'prompt_is_bounded_subset': True,
            'rule': 'Reference editing quality only. Never copy places, activities or emotions into current user facts.'}
