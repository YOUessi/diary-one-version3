"""Offline CPU image query demo. Runtime reuses phone vectors instead of this encoder."""
import argparse
import hashlib
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'src'))
from diary_one_ci.visual_references import rank_groups, _read_index
from build_mobileclip_reference_index import Encoder, letterbox


def main():
    from PIL import Image, ImageOps
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--index', type=Path, required=True)
    parser.add_argument('--model', type=Path, required=True)
    parser.add_argument('--image', type=Path, required=True)
    parser.add_argument('--evidence-letterbox', action='store_true')
    args = parser.parse_args()
    path = args.index.resolve()
    stat = path.stat()
    index, digest = _read_index(str(path), stat.st_mtime_ns, stat.st_size)
    with Image.open(args.image) as opened:
        if opened.width * opened.height > 20_000_000:
            parser.error('Image exceeds 20 MP')
        image = ImageOps.exif_transpose(opened).convert('RGB')
    if args.evidence_letterbox:
        image = letterbox(image)
    groups = rank_groups(Encoder(args.model).vector(image), index,
                         exclude_hashes=[hashlib.sha256(args.image.read_bytes()).hexdigest()])
    policy = index['retrieval_policy']
    results = []
    for kind, ranked in groups.items():
        passes = bool(len(ranked) >= 2 and ranked[0]['distinct_images'] >= 2 and
                      ranked[0]['score'] >= policy['min_score'] and
                      ranked[0]['score'] - ranked[1]['score'] >= policy['min_margin'])
        results.append({'entity_type': kind, 'status': 'CANDIDATE_NEEDS_VISUAL_VERIFICATION' if passes else 'UNKNOWN',
            'ranked': [{'entity_id': r['entity_id'], 'name': r['references'][0]['name'], 'score': r['score']}
                       for r in ranked[:3]]})
    print(json.dumps({'index_sha256': digest, 'identity_confirmed': False, 'scene_confirmed': False,
        'runtime_gpu_required': False, 'groups': results}, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
