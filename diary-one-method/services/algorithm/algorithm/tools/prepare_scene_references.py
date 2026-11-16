"""Acquire a bounded, attributed Wikimedia reference pool. Search labels need human review.

Only public references are fetched. No user album, identity, or private location is used.
The importer records authors, licenses and source pages; it does not grant additional rights.
"""
import argparse
import hashlib
import html
import http.client
import json
from pathlib import Path
import re
import time
import urllib.error
import urllib.parse
import urllib.request

API = 'https://commons.wikimedia.org/w/api.php'
AGENT = 'DiaryOneReferenceResearch/0.1 (public-image research; bounded serial requests)'

# Exact identity, generic place, domestic setting and visible sport remain separate.
CATALOG = [
    ('great-wall', '长城', 'LANDMARK', 'Great Wall China photograph'),
    ('taj-mahal', '泰姬陵', 'LANDMARK', 'Taj Mahal exterior photograph'),
    ('colosseum', '罗马斗兽场', 'LANDMARK', 'Colosseum exterior photograph'),
    ('statue-of-liberty', '自由女神像', 'LANDMARK', 'Statue Liberty New York photograph'),
    ('kitchen', '厨房', 'HOME_SCENE', 'kitchen interior photograph -painting -drawing'),
    ('living-room', '客厅', 'HOME_SCENE', 'living room interior photograph -painting -drawing'),
    ('bedroom', '卧室', 'HOME_SCENE', 'bedroom interior photograph -painting -drawing'),
    ('dining-room', '室内用餐空间', 'HOME_SCENE', 'home dining room interior -painting -drawing'),
    ('home-desk', '居家书桌区域', 'HOME_SCENE', 'home office desk interior -painting -drawing'),
    ('cooking', '烹饪场景', 'HOME_SCENE', 'person cooking kitchen photograph -painting -drawing'),
    ('cafe', '咖啡馆', 'PLACE_SCENE', 'cafe interior photograph -painting -drawing'),
    ('restaurant', '餐馆', 'PLACE_SCENE', 'restaurant interior tables photograph -painting -drawing'),
    ('park', '公园', 'PLACE_SCENE', 'park path trees photograph'),
    ('beach', '海滩', 'PLACE_SCENE', 'sandy beach coast photograph'),
    ('airport', '机场候机区域', 'PLACE_SCENE', 'airport departure lounge interior'),
    ('railway-station', '火车站站台', 'PLACE_SCENE', 'railway station platform train'),
    ('supermarket', '超市', 'PLACE_SCENE', 'supermarket interior aisles'),
    ('library', '图书馆', 'PLACE_SCENE', 'library interior bookshelves photograph'),
    ('museum', '博物馆展厅', 'PLACE_SCENE', 'museum gallery interior exhibits photograph'),
    ('office', '办公室', 'PLACE_SCENE', 'office workspace desks interior photograph'),
    ('running', '跑步场景', 'SPORT_SCENE', 'runners running race photograph'),
    ('cycling', '骑行场景', 'SPORT_SCENE', 'cyclist riding bicycle photograph'),
    ('swimming', '游泳场景', 'SPORT_SCENE', 'swimmer swimming pool photograph'),
    ('basketball', '篮球运动场景', 'SPORT_SCENE', 'basketball players game photograph'),
    ('football', '足球运动场景', 'SPORT_SCENE', 'association football players match photograph'),
    ('tennis', '网球运动场景', 'SPORT_SCENE', 'tennis player court photograph'),
    ('badminton', '羽毛球运动场景', 'SPORT_SCENE', 'badminton players court photograph'),
    ('yoga', '瑜伽练习场景', 'SPORT_SCENE', 'yoga practice people photograph'),
    ('gym', '健身房训练场景', 'SPORT_SCENE', 'gym weight training people photograph'),
    ('hiking', '徒步场景', 'SPORT_SCENE', 'hikers walking trail mountain photograph'),
    ('skiing', '滑雪场景', 'SPORT_SCENE', 'skiers skiing snow photograph'),
]

TITLE_FILTERS = {'kitchen': 'kitchen', 'living-room': 'living room', 'bedroom': 'bedroom',
    'dining-room': 'dining room', 'home-desk': 'home office', 'cooking': 'cooking',
    'cafe': 'cafe', 'restaurant': 'restaurant', 'park': 'park', 'beach': 'beach',
    'airport': 'airport', 'railway-station': 'station', 'supermarket': 'supermarket',
    'library': 'library', 'museum': 'museum', 'office': 'office', 'running': 'running',
    'cycling': 'cycling', 'swimming': 'swimming', 'basketball': 'basketball',
    'football': 'football', 'tennis': 'tennis', 'badminton': 'badminton',
    'yoga': 'yoga', 'gym': 'gym', 'hiking': 'hiking', 'skiing': 'skiing'}
SEARCH_OVERRIDES = {
    'running': 'intitle:running runners marathon -finish -medal -award -ceremony -portrait -painting -drawing',
    'swimming': 'intitle:swimmer freestyle -statue -sculpture -painting -drawing',
    'badminton': 'intitle:badminton players match -logo -diagram',
    'basketball': 'intitle:"basketball game" -logo -diagram',
    'football': 'intitle:"football match" -american -australian -logo -diagram',
    'tennis': 'intitle:tennis forehand -table -diagram -logo',
    'hiking': 'intitle:hikers -painting -drawing -sign',
    'gym': 'intitle:"weight training" -diagram -logo -anaglyph',
    'office': 'intitle:office desks workspace -LCCN -historical -drawing -painting',
    'museum': 'intitle:museum intitle:interior -painting -drawing',
}


def plain(value):
    return html.unescape(re.sub('<[^>]*>', '', value or '')).strip()


def allowed_license(metadata):
    name = plain(metadata.get('LicenseShortName', {}).get('value', ''))
    url = metadata.get('LicenseUrl', {}).get('value', '')
    if name.lower() in ('public domain', 'cc0'):
        return name, url
    if re.fullmatch(r'CC BY(?:-SA)? [1-4]\.0', name) and url.startswith('https://creativecommons.org/'):
        return name, url
    return None


def fetch(url, limit):
    for attempt in range(4):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers={'User-Agent': AGENT}), timeout=45) as response:
                data = response.read(limit + 1)
                if len(data) > limit:
                    raise ValueError('Response exceeds byte budget')
                return data
        except urllib.error.HTTPError as exc:
            if exc.code not in (429, 502, 503, 504) or attempt == 3:
                raise
            time.sleep(min(60, max(int(exc.headers.get('Retry-After', '0')) if exc.headers.get('Retry-After', '').isdigit() else 0, 5 * 2**attempt)))
        except (http.client.HTTPException, OSError):
            if attempt == 3:
                raise
            time.sleep(2 ** (attempt + 1))


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--output', type=Path, required=True)
    p.add_argument('--per-entity', type=int, default=5)
    p.add_argument('--entities', nargs='+')
    p.add_argument('--exclude-review', type=Path, help='Skip previously rejected source IDs when acquiring more candidates')
    p.add_argument('--cached-search-dir', type=Path, help='Reuse an existing entity-title.json search response without a new API query')
    p.add_argument('--page-ids', nargs='+', help='Acquire only these explicitly selected Wikimedia page IDs')
    args = p.parse_args()
    if not 3 <= args.per_entity <= 8:
        p.error('--per-entity must be 3..8')
    args.output.mkdir(parents=True, exist_ok=True)
    rejected = set(json.loads(args.exclude_review.read_text(encoding='utf-8')).get('excluded', {})) if args.exclude_review else set()
    cache = args.output / 'search_cache'
    cache.mkdir(exist_ok=True)
    prior = args.output / 'sources.json'
    rows = json.loads(prior.read_text(encoding='utf-8'))['references'] if prior.exists() else []
    errors = []
    for entity, name, kind, search in CATALOG:
        if args.entities and entity not in args.entities:
            continue
        try:
            title = TITLE_FILTERS.get(entity)
            if title:
                search = 'intitle:"%s" %s -painting -drawing -sketch -engraving -LCCN -"In English Homes"' % (title, search.replace(' photograph', ''))
            search = SEARCH_OVERRIDES.get(entity, search)
            query_hash = hashlib.sha256(search.encode()).hexdigest()[:10]
            path = cache / (entity + '-' + query_hash + '.json')
            if args.cached_search_dir:
                path = args.cached_search_dir / (entity + '-title.json')
                if not path.exists():
                    raise ValueError('No cached search for this entity')
            if not path.exists():
                params = dict(action='query', generator='search', gsrsearch=search+' filetype:bitmap',
                              gsrnamespace=6, gsrlimit=18, prop='imageinfo', iiprop='url|extmetadata',
                              iiurlwidth=640, format='json', maxlag=5)
                path.write_bytes(fetch(API+'?'+urllib.parse.urlencode(params), 3*1024*1024))
                time.sleep(2)
            found = json.loads(path.read_text(encoding='utf-8'))
            if 'error' in found:
                raise ValueError(str(found['error']))
            pages = sorted(found.get('query', {}).get('pages', {}).values(), key=lambda x: x.get('index', 999))
            count = 0
            for page in pages:
                if args.page_ids and str(page['pageid']) not in args.page_ids:
                    continue
                info = page.get('imageinfo', [{}])[0]
                metadata = info.get('extmetadata', {})
                permit = allowed_license(metadata)
                url = info.get('thumburl', '')
                if not permit or not url.startswith(('https://upload.wikimedia.org/', 'https://thumb.wikimedia.org/')):
                    continue
                refid = 'commons-%s-%s' % (entity, page['pageid'])
                if refid in rejected:
                    continue
                image = args.output / (refid + '.jpg')
                try:
                    if not image.exists():
                        raw = fetch(url, 3*1024*1024)
                        from PIL import Image
                        from io import BytesIO
                        with Image.open(BytesIO(raw)) as opened:
                            if opened.width * opened.height > 20_000_000 or min(opened.size) < 160:
                                raise ValueError('Unsuitable image dimensions')
                            opened.verify()
                        image.write_bytes(raw)
                        time.sleep(.5)
                    rows = [r for r in rows if r['reference_id'] != refid]
                    rows.append(dict(entity_id=entity, name=name, entity_type=kind, reference_id=refid,
                        image=image.name, image_sha256=hashlib.sha256(image.read_bytes()).hexdigest(),
                        source='Wikimedia Commons', source_url=info['descriptionurl'], download_url=url,
                        original_url=info['url'], title=page['title'], license=permit[0], license_url=permit[1],
                        author=plain(metadata.get('Artist', {}).get('value', '')),
                        credit=plain(metadata.get('Credit', {}).get('value', '')),
                        description=plain(metadata.get('ImageDescription', {}).get('value', ''))[:3000],
                        review_status='PENDING_VISUAL_REVIEW'))
                    count += 1
                    if count >= args.per_entity:
                        break
                except (OSError, ValueError, http.client.HTTPException) as exc:
                    errors.append(dict(entity_id=entity, page_id=page['pageid'], error=str(exc)[:180]))
            print(entity, count, 'downloaded candidates', flush=True)
        except (OSError, ValueError, http.client.HTTPException) as exc:
            errors.append(dict(entity_id=entity, error=str(exc)[:180]))
            print(entity, type(exc).__name__, str(exc)[:120], flush=True)
        prior.write_text(json.dumps(dict(schema_version='DIARY_ONE_REFERENCE_SOURCES_V1',
            purpose='PUBLIC_REFERENCE_CANDIDATES_REQUIRE_CURATION', references=rows, errors=errors),
            ensure_ascii=False, indent=2), encoding='utf-8')
    (args.output/'catalog.json').write_text(json.dumps([dict(entity_id=i, name=n, entity_type=t, query=q)
        for i,n,t,q in CATALOG], ensure_ascii=False, indent=2), encoding='utf-8')


if __name__ == '__main__':
    main()
