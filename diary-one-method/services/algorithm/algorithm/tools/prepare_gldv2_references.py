"""Fetch a bounded GLDv2 index sample via HTTP ranges, never an entire tar.

Official index images are CC0/Public Domain per the GLDv2 README. Archive
members are sorted by image ID. Search validates this assumption at every step.
No training images, private uploads, keys, or third-party image search are used.
"""
import argparse
import csv
import json
import re
import urllib.request
from pathlib import Path

BASE = 'https://s3.amazonaws.com/google-landmark/'
TARGETS = {
    '7905': ('sydney-opera-house', '悉尼歌剧院', 'Sydney Opera House'),
    '40333': ('eiffel-tower', '埃菲尔铁塔', 'Eiffel Tower'),
    '2247': ('tower-bridge', '伦敦塔桥', 'Tower Bridge'),
    '27282': ('metropolitan-museum-of-art', '大都会艺术博物馆', 'Metropolitan Museum of Art'),
}


class ArchiveReader:
    def __init__(self, *, max_bytes=128 * 1024 * 1024):
        self.bounds = {}
        self.used = 0
        self.max_bytes = max_bytes

    def read(self, shard, start, size):
        if self.used + size > self.max_bytes:
            raise RuntimeError('HTTP range download budget exhausted')
        url = BASE + 'index/images_%03d.tar' % shard
        request = urllib.request.Request(url, headers={
            'Range': 'bytes=%d-%d' % (start, start + size - 1),
            'User-Agent': 'DiaryOne-GLDv2-reference-builder/1.0',
        })
        with urllib.request.urlopen(request, timeout=30) as response:
            if response.status != 206:
                raise RuntimeError('Archive must support HTTP 206; refusing full download')
            raw = response.read(size + 1)
            self.used += len(raw)
            if len(raw) > size:
                raise RuntimeError('Range server returned too much data')
            total = int(response.headers['Content-Range'].rsplit('/', 1)[1])
        return raw, total

    @staticmethod
    def headers(raw, start):
        found = []
        for offset in range(0, len(raw) - 511, 512):
            h = raw[offset:offset + 512]
            name = h[:100].split(b'\0')[0]
            match = re.fullmatch(rb'(?:[0-9a-f]/){3}([0-9a-f]{16})\.jpg', name)
            if not match:
                continue
            try:
                checksum = int(h[148:156].strip(b'\0 '), 8)
                if sum(h[:148]) + 8 * 32 + sum(h[156:]) != checksum:
                    continue
                size = int(h[124:136].strip(b'\0 '), 8)
            except ValueError:
                continue
            if 0 < size <= 20 * 1024 * 1024:
                found.append((match[1].decode(), start + offset, size))
        if [r[0] for r in found] != sorted(r[0] for r in found):
            raise RuntimeError('Unsorted archive; range search is not supported')
        return found

    def first(self, shard):
        if shard not in self.bounds:
            raw, total = self.read(shard, 0, 512)
            headers = self.headers(raw, 0)
            if not headers:
                raise RuntimeError('Missing sorted JPEG archive header')
            self.bounds[shard] = (headers[0][0], total)
        return self.bounds[shard]

    def image(self, image_id):
        # Find the shard by actual first IDs; distribution is only a first guess.
        shard = min(99, int(image_id, 16) * 100 // (1 << 64))
        while self.first(shard)[0] > image_id and shard > 0:
            shard -= 1
        while shard < 99 and self.first(shard + 1)[0] <= image_id:
            shard += 1
        low, high = 0, self.first(shard)[1]
        for _ in range(22):
            start = (max(low, (low + high) // 2) // 512) * 512
            # The JPEG payload may be larger than this slice. Retry a larger
            # slice only when no valid tar header is present.
            rows = []
            for size in (262144, 1048576, 4194304):
                raw, _ = self.read(shard, start, min(size, self.first(shard)[1] - start))
                rows = self.headers(raw, start)
                if rows:
                    break
            if not rows:
                raise RuntimeError('No archive header in bounded search window')
            for name, offset, size in rows:
                if name == image_id:
                    data, _ = self.read(shard, offset + 512, size)
                    if len(data) != size or not data.startswith(b'\xff\xd8'):
                        raise RuntimeError('Truncated/non-JPEG member')
                    return data, shard
            if image_id < rows[0][0]:
                high = start
            else:
                last = [r for r in rows if r[0] < image_id][-1]
                low = last[1] + 512 + ((last[2] + 511) // 512) * 512
                following = [r for r in rows if r[0] > image_id]
                if following:
                    high = following[0][1]
            if low >= high:
                break
        raise RuntimeError('Image not found in bounded archive search: ' + image_id)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--metadata-dir', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--per-landmark', type=int, default=3)
    parser.add_argument('--max-download-mb', type=int, default=128)
    parser.add_argument('--entities', nargs='+', choices=list(TARGETS), default=list(TARGETS))
    args = parser.parse_args()
    if not 1 <= args.per_landmark <= 20:
        parser.error('--per-landmark must be 1..20')
    args.output.mkdir(parents=True, exist_ok=True)
    with (args.metadata_dir / 'index_label_to_category.csv').open(encoding='utf-8-sig') as f:
        categories = {r['landmark_id']: r['category'] for r in csv.DictReader(f)}
    with (args.metadata_dir / 'index_image_to_landmark.csv').open(encoding='utf-8-sig') as f:
        grouped = {key: [] for key in TARGETS}
        for r in csv.DictReader(f):
            if r['landmark_id'] in grouped:
                grouped[r['landmark_id']].append(r['id'])
    reader = ArchiveReader(max_bytes=args.max_download_mb * 1024 * 1024)
    prior_path = args.output / 'sources.json'
    prior = json.loads(prior_path.read_text(encoding='utf-8')) if prior_path.exists() else {}
    prior_rows = {r['reference_id']: r for r in prior.get('references', [])}
    rows = [r for r in prior.get('references', []) if r.get('gldv2_index_landmark_id') not in args.entities]
    errors = []
    for label, (entity, name, english) in TARGETS.items():
        if label not in args.entities:
            continue
        selected = sorted(grouped[label])[:args.per_landmark]
        for image_id in selected:
            path = args.output / (image_id + '.jpg')
            try:
                if not path.exists():
                    image, shard = reader.image(image_id)
                    path.write_bytes(image)
                else:
                    shard = None
                rows.append({'entity_id': entity, 'name': name, 'name_en': english,
                             'entity_type': 'LANDMARK', 'reference_id': 'gldv2-index-' + image_id,
                             'image': path.name, 'source': 'Google Landmarks Dataset v2 index',
                             'source_url': BASE + 'index/' + ('images_%03d.tar' % shard if shard is not None else ''),
                             'category_url': categories[label], 'gldv2_index_landmark_id': label,
                             'license': 'CC0_OR_PUBLIC_DOMAIN_PER_GLDV2_INDEX',
                             'license_url': 'https://github.com/cvdfoundation/google-landmark#index-image-licenses'})
                if shard is None and 'gldv2-index-' + image_id in prior_rows:
                    rows[-1]['source_url'] = prior_rows['gldv2-index-' + image_id]['source_url']
                print('Saved', entity, image_id, 'downloaded', reader.used, flush=True)
            except Exception as exc:
                errors.append({'image_id': image_id, 'error': str(exc)})
                print('Unavailable', image_id, str(exc), flush=True)
    manifest = {'schema_version': 'DIARY_ONE_REFERENCE_SOURCES_V1', 'references': rows,
                'errors': errors, 'downloaded_bytes': reader.used,
                'purpose': 'SMALL_UNCALIBRATED_DEVELOPMENT_SAMPLE_NOT_GLOBAL_COVERAGE'}
    (args.output / 'sources.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf-8')
    if not rows:
        raise SystemExit('No real reference images downloaded')


if __name__ == '__main__':
    main()
