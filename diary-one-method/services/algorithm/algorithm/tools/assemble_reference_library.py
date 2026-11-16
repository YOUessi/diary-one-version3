"""Merge source pools under one root and apply explicit human review IDs.

Only accepted rows enter the later encoder. Rejected and pending rows stay auditable.
"""
import argparse
import hashlib
import json
from pathlib import Path


def assemble(root, sources, reviews):
    rows, accepted, excluded, negatives = {}, set(), {}, set()
    for source_path in sources:
        source_path = source_path.resolve()
        if not source_path.is_relative_to(root.resolve()):
            raise ValueError('Source manifests must be within the shared reference root')
        source = json.loads(source_path.read_text(encoding='utf-8'))
        for row in source['references']:
            relative = row['image']
            if '\\' in relative or ':' in relative or any(x in ('', '.', '..') for x in relative.split('/')):
                raise ValueError('Invalid source image path')
            image = (source_path.parent / relative).resolve()
            if not image.is_relative_to(root.resolve()) or not image.is_file():
                raise ValueError('Source image missing or outside root')
            digest = hashlib.sha256(image.read_bytes()).hexdigest()
            rid = row['reference_id']
            if rid in rows and rows[rid]['image_sha256'] != digest:
                raise ValueError('Conflicting bytes for same source ID')
            rows[rid] = {**row, 'image': image.relative_to(root.resolve()).as_posix(), 'image_sha256': digest}
    for review_path in reviews:
        review = json.loads(review_path.read_text(encoding='utf-8'))
        # Legacy GLDv2 review IDs omitted the prefix.
        def full(key):
            return key if key in rows else 'gldv2-index-' + key
        accepted.update(full(x) for x in review['accepted'])
        excluded.update({full(k): v for k, v in review.get('excluded', {}).items()})
        negatives.update(full(x) for x in review.get('negative_controls', []))
    if accepted & excluded.keys():
        raise ValueError('Same reference is accepted and excluded')
    if accepted - rows.keys() or negatives - rows.keys():
        raise ValueError('Reviewed source ID does not exist')
    if not negatives <= excluded.keys():
        raise ValueError('Negative controls must have explicit exclusion reasons')
    for rid, row in rows.items():
        row['review_status'] = 'VISUALLY_REVIEWED' if rid in accepted else 'EXCLUDED' if rid in excluded else 'PENDING_VISUAL_REVIEW'
        if row['entity_id'] == 'dining-room':
            row['name'] = '室内用餐空间'
    return ({'schema_version': 'DIARY_ONE_REFERENCE_SOURCES_V1', 'references': list(rows.values()),
             'purpose': 'PUBLIC_PILOT_REFERENCE_LIBRARY_NOT_PRODUCTION_CALIBRATED'},
            {'accepted': sorted(accepted), 'excluded': excluded, 'negative_controls': sorted(negatives),
             'review_method': 'Contact-sheet and source-description review; near duplicates removed',
             'split_policy': 'Whole photos held out; no alternate crop of a held-out photo is indexed'})


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--root', type=Path, required=True)
    p.add_argument('--sources', type=Path, nargs='+', required=True)
    p.add_argument('--reviews', type=Path, nargs='+', required=True)
    p.add_argument('--name', default='scene-library-v1')
    args = p.parse_args()
    if not args.name or any(c not in 'abcdefghijklmnopqrstuvwxyz0123456789-' for c in args.name):
        p.error('Name must be lowercase letters, digits and hyphens')
    sources, review = assemble(args.root, args.sources, args.reviews)
    for suffix, data in [('sources', sources), ('curation', review)]:
        (args.root / (args.name + '-' + suffix + '.json')).write_text(
            json.dumps(data, ensure_ascii=False, indent=2), encoding='utf-8')
    print(json.dumps({'source_images': len(sources['references']), 'accepted': len(review['accepted']),
                      'negative_controls': len(review['negative_controls'])}))


if __name__ == '__main__':
    main()
