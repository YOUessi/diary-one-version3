"""Build a CPU-only reference index using the exact shipped ONNX encoder.

Sources are local licensed images with identity metadata, never arbitrary URLs.
Works for GLDv2 landmarks or a separately prepared Met artwork sources manifest.
"""
import argparse
from collections import defaultdict
import hashlib
import json
import os
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'src'))
from diary_one_ci.visual_references import SPACE, INDEX_SCHEMA, rank_groups, contained, ENTITY_TYPES


def preprocess(image):
    """Frozen phone pixels.ts Pillow bicubic, 269 short edge, 256 center crop."""
    import numpy as np
    from PIL import Image
    w, h = image.size
    width = 269 if w <= h else int(269 * w / h)
    height = int(269 * h / w) if w <= h else 269
    image = image.resize((width, height), Image.Resampling.BICUBIC)
    left, top = round((width - 256) / 2), round((height - 256) / 2)
    image = image.crop((left, top, left + 256, top + 256))
    return np.ascontiguousarray(np.asarray(image, dtype=np.float32).transpose(2, 0, 1)[None] / 255)


def letterbox(image):
    from PIL import Image
    w, h = image.size
    factor = min(768 / w, 1024 / h)
    size = (max(1, round(w * factor)), max(1, round(h * factor)))
    result = Image.new('RGB', (768, 1024), 'black')
    result.paste(image.resize(size, Image.Resampling.LANCZOS), ((768 - size[0]) // 2, (1024 - size[1]) // 2))
    return result


class Encoder:
    def __init__(self, model):
        import onnxruntime as ort
        if hashlib.sha256(model.read_bytes()).hexdigest() != SPACE['model_sha256']:
            raise ValueError('Use the exact shipped MobileCLIP ONNX model, not another S0 checkpoint')
        options = ort.SessionOptions()
        options.intra_op_num_threads = 1
        options.inter_op_num_threads = 1
        self.session = ort.InferenceSession(str(model), options, providers=['CPUExecutionProvider'])

    def vector(self, image):
        import numpy as np
        value = self.session.run(['embedding'], {'image': preprocess(image)})[0].reshape(-1).astype(np.float32)
        if value.shape != (512,) or not np.isfinite(value).all() or np.linalg.norm(value) < 1e-9:
            raise ValueError('Invalid encoder output')
        value /= np.linalg.norm(value)
        return [round(float(v), 9) for v in value]


def main():
    from PIL import Image, ImageOps
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sources', type=Path, required=True)
    parser.add_argument('--model', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--phone-index', type=Path)
    parser.add_argument('--curation', type=Path)
    parser.add_argument('--holdout-per-entity', type=int, default=1)
    parser.add_argument('--version', default='GLDV2_PILOT_V1')
    args = parser.parse_args()
    if args.holdout_per_entity < 0:
        parser.error('Holdout must not be negative')
    source = json.loads(args.sources.read_text(encoding='utf-8'))
    rows = source['references']
    if args.curation:
        reviewed = json.loads(args.curation.read_text(encoding='utf-8'))
        accepted = set(reviewed['accepted'])
        rows = [r for r in rows if r['reference_id'] in accepted or r['reference_id'].removeprefix('gldv2-index-') in accepted]
        if len(rows) != len(accepted):
            raise ValueError('Curation references missing source images')
    grouped = defaultdict(list)
    for row in rows:
        if row.get('entity_type') not in ENTITY_TYPES:
            raise ValueError('Unsupported reference type')
        grouped[row['entity_id']].append(row)
    encoder = Encoder(args.model)
    references, queries = [], []
    args.output.mkdir(parents=True, exist_ok=True)
    seen = set()
    for entity, members in grouped.items():
        ordered = sorted(members, key=lambda r: r['reference_id'])
        # Hold out whole photos, not an alternate crop of a training image.
        holdout = min(args.holdout_per_entity, max(0, len(ordered) - 2))
        for i, row in enumerate(ordered):
            path = contained(args.sources.parent, row['image'])
            raw = path.read_bytes()
            digest = hashlib.sha256(raw).hexdigest()
            if digest in seen:
                raise ValueError('Duplicate photo across source rows')
            seen.add(digest)
            with Image.open(path) as opened:
                if opened.width * opened.height > 20_000_000:
                    raise ValueError('Reference exceeds pixel budget')
                image = ImageOps.exif_transpose(opened).convert('RGB')
            for mode, pixels in [('RAW', image), ('EVIDENCE_LETTERBOX', letterbox(image))]:
                vector = encoder.vector(pixels)
                if i >= len(ordered) - holdout:
                    queries.append({'entity_id': entity, 'reference_id': row['reference_id'],
                                    'entity_type': row['entity_type'],
                                    'view': mode, 'image_sha256': digest, 'vector': vector})
                else:
                    filename = digest[:16] + '.jpg'
                    destination = args.output / filename
                    if not destination.exists():
                        destination.write_bytes(raw)
                    references.append({**row, 'reference_id': row['reference_id'] + '-' + mode,
                        'image': filename, 'image_sha256': digest, 'vector': vector, 'view': mode})
    index = {'schema_version': INDEX_SCHEMA, 'version': args.version, 'space': SPACE,
             'calibration': 'SMALL_SAMPLE_NOT_PRODUCTION_CALIBRATED',
             'retrieval_policy': {'min_score': 0.75, 'min_margin': 0.05},
             'references': references}
    # Use atomic replace so a service never loads half an index.
    target = args.output / 'index.json'
    temp = target.with_suffix('.tmp')
    temp.write_text(json.dumps(index, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
    os.replace(temp, target)
    results = []
    for query in queries:
        ranked = rank_groups(query['vector'], index, exclude_hashes=(query['image_sha256'],))[query['entity_type']]
        results.append({k: v for k, v in query.items() if k != 'vector'} | {
            'top1_correct': bool(ranked and ranked[0]['entity_id'] == query['entity_id']),
            'ranked': [{'entity_id': r['entity_id'], 'score': r['score']} for r in ranked[:3]],
            'margin': ranked[0]['score'] - ranked[1]['score'] if len(ranked) > 1 else 0,
            'passes_candidate_gate': bool(len(ranked) > 1 and ranked[0]['distinct_images'] >= 2 and
                ranked[0]['score'] >= 0.75 and ranked[0]['score'] - ranked[1]['score'] >= 0.05)})
    negatives = []
    if args.curation:
        negative_ids = set(reviewed.get('negative_controls', reviewed.get('excluded', {})))
        for image_id, reason in reviewed.get('excluded', {}).items():
            if image_id not in negative_ids:
                continue
            source_row = next((r for r in source['references'] if r['reference_id'] == image_id or
                               r['reference_id'].removeprefix('gldv2-index-') == image_id), None)
            path = contained(args.sources.parent, source_row['image']) if source_row else args.sources.parent / (image_id + '.jpg')
            if not path.exists():
                continue
            with Image.open(path) as opened:
                image = ImageOps.exif_transpose(opened).convert('RGB')
            for mode, pixels in [('RAW', image), ('EVIDENCE_LETTERBOX', letterbox(image))]:
                groups = rank_groups(encoder.vector(pixels), index)
                # Excluded from one identity class does not mean negative for all scene classes.
                kind = source_row['entity_type'] if source_row else 'LANDMARK'
                ranked = groups.get(kind, [])
                passes = bool(len(ranked) > 1 and ranked[0]['distinct_images'] >= 2 and ranked[0]['score'] >= .75
                              and ranked[0]['score'] - ranked[1]['score'] >= .05)
                negatives.append({'image_id': image_id, 'reason': reason, 'view': mode, 'entity_type': kind,
                    'passes_candidate_gate': passes, 'top_entity': ranked[0]['entity_id'] if ranked else None,
                    'top_score': ranked[0]['score'] if ranked else None})
    report = {'space': SPACE, 'entities': len(grouped), 'reference_vectors': len(references),
              'distinct_reference_images': len({r['image_sha256'] for r in references}),
              'heldout_images': len({r['image_sha256'] for r in queries}),
              'heldout_views': len(results), 'top1_correct_views': sum(r['top1_correct'] for r in results),
              'candidate_gate_pass_views': sum(r['passes_candidate_gate'] for r in results),
              'negative_control_views': len(negatives),
              'negative_controls_rejected': sum(not r['passes_candidate_gate'] for r in negatives),
              'disclaimer': 'Small same-dataset pilot, not a production accuracy or unknown-rejection benchmark',
              'results': results, 'negative_controls': negatives}
    report['per_type'] = {kind: {'heldout_views': len(items),
        'top1_correct_views': sum(r['top1_correct'] for r in items),
        'candidate_gate_pass_views': sum(r['passes_candidate_gate'] for r in items),
        'wrong_gate_pass_views': sum(r['passes_candidate_gate'] and not r['top1_correct'] for r in items)}
        for kind in ENTITY_TYPES if (items := [r for r in results if r['entity_type'] == kind])}
    report['ranking_scope'] = 'WITHIN_ENTITY_TYPE; distinct scene types may co-occur'
    (args.output / 'heldout-report.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
    if args.phone_index:
        # Small public catalog only. Do not bundle a global or private-user index.
        # Balanced entity subset rather than chopping off the last categories.
        selected = []
        counts = defaultdict(int)
        for row in references:
            if counts[row['entity_id']] < 4:
                selected.append(row)
                counts[row['entity_id']] += 1
        if len(selected) > 256:
            raise ValueError('Select a smaller phone catalog; maximum 256 vectors')
        phone = {'schema_version': INDEX_SCHEMA, 'space': SPACE,
                 'sampling_policy': {'enabled': True, 'min_score': 0.8, 'min_margin': 0.05},
                 'references': [{k: r[k] for k in ('reference_id', 'entity_id', 'name', 'entity_type', 'image_sha256', 'vector')}
                                for r in selected]}
        args.phone_index.parent.mkdir(parents=True, exist_ok=True)
        args.phone_index.write_text(json.dumps(phone, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
    print(json.dumps({k: v for k, v in report.items() if k not in ('results', 'negative_controls')}, ensure_ascii=False))


if __name__ == '__main__':
    main()
