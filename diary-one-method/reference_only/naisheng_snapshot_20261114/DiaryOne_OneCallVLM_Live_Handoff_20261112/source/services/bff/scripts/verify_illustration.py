"""Generate one real illustration using server-only env; keep reviewable evidence.

Run from services/bff: python -m scripts.verify_illustration --image photo.jpg
  --style A --output /safe/review-directory
No automatic retry; each invocation can incur one image generation charge.
"""
from __future__ import annotations

import argparse
import asyncio
import hashlib
from io import BytesIO
import json
from pathlib import Path
import time

from PIL import Image

from shared.illustration_provider import generate_illustration, illustration_status, IllustrationError


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--image', type=Path, required=True)
    parser.add_argument('--style', choices=['A', 'B', 'C'], required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    report = {'configuration': illustration_status(), 'style': args.style,
              'status': 'NOT_GENERATED', 'visual_review_required': True}
    args.output.mkdir(parents=True, exist_ok=True)
    # Exclusive filenames prevent an older successful sample being mistaken for a new one.
    prefix = f'{time.time_ns()}-{args.style}'
    started = time.monotonic()
    try:
        source = args.image.read_bytes()
        result = asyncio.run(generate_illustration(source, args.style))
        with Image.open(BytesIO(result)) as image:
            report['dimensions'] = list(image.size)
        target = args.output / f'{prefix}.jpg'
        target.write_bytes(result)
        report.update(status='GENERATED', generation_verified=True, output_file=target.name,
                      input_sha256=hashlib.sha256(source).hexdigest(),
                      output_sha256=hashlib.sha256(result).hexdigest())
    except IllustrationError as error:
        report['error_code'] = str(error)
    except OSError:
        report['error_code'] = 'local_image_or_output_unavailable'
    report['elapsed_seconds'] = round(time.monotonic() - started, 2)
    (args.output / f'{prefix}.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
    print(json.dumps(report, ensure_ascii=False))
    return 0 if report['status'] == 'GENERATED' else 2


if __name__ == '__main__':
    raise SystemExit(main())
