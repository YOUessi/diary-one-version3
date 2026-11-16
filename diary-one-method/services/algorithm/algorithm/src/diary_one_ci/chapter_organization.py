"""Region chapters and thematic galleries over image-verified media only.

Classification is a model judgment, never a new observation. GPS comes only
from source metadata. Import order and video-relative timestamps are not GPS
or an activity identity. No five-image display cap is introduced here.
"""
from copy import deepcopy
from datetime import datetime
import hashlib
import json
import math

POLICY = 'REGION_ACTIVITY_THEMATIC_GROUPS_V03_VISUAL_PLACE_GPS'
PLACE_GROUP = 'RECOGNIZED_PLACE'
PROMPT = '''为已核验的Chapter素材给出组织标签，不生成事实或最终文案。
每个asset_id恰好出现一次。环境分URBAN/NATURE/OTHER/UNKNOWN。
城市素材可依据画面明确识别的地标命名；有拍摄GPS时同时考虑拍摄区域和可见地标。远眺、近景描述所见，不推断入内或到访。
自然场景按同一次活动合章，林间、溪泉、湖泊作为章内主题，不拆为不同Chapter。
activity_key仅用于有依据的同次活动；同一类别、同一日期、相似景色不能证明同次活动。
无从确认跨章同次活动时，activity_key使用原source_chapter_id。
章内按风貌主题组织，不按导入时间。theme_key相同表示同一风貌主题。
theme_fact_ids只引用所提供的已选画面事实，不能跨素材或借用同一视频其他画面的事实。
按已选画面的主角和独特事件归组，背景不能自动决定主题。
具体地标必须已有事实明确支持，未知物种、地点、人物关系不能补写。
主题描述由程序从引用事实提取。返回标签只用于组织，不当作事实写入用户记忆。
范例是人工编辑参考，不是用户当前事实，也不沿用范例旧版时间分章规则。'''


def digest(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True, ensure_ascii=False,
                                    separators=(',', ':')).encode()).hexdigest()[:24]


def classification_context(chapters, facts):
    """Classify displayed frames, not every observation in their source video.

    Chapter evidence can span multiple frames of an asset. Media choices are
    already frame-validated upstream; keep only that binding here so a lake
    later in a video cannot classify its selected forest frame as a lake.
    This does not remove the chapter's other evidence or mark it unselected.
    """
    rows = []
    for chapter in chapters:
        for aid in chapter['selected_asset_ids']:
            choices = [c for c in chapter['media_choices'] if c['asset_id'] == aid]
            if len(choices) != 1:
                raise ValueError('Organization requires one selected frame per asset')
            choice = choices[0]
            refs = [fid for fid in chapter['fact_ids'] if fid in choice['fact_ids']
                    and facts[fid]['asset_id'] == aid
                    and ('evidence_frame_ids' not in facts[fid]
                         or choice['frame_id'] in facts[fid]['evidence_frame_ids'])]
            if not refs:
                raise ValueError('Organization frame has no supported chapter facts')
            rows.append({'asset_id': aid, 'source_chapter_id': chapter['id'],
                         'frame_id': choice['frame_id'],
                         'experience_kind': chapter['selection_focus']['experience_kind'],
                         'facts': [{'id': fid, 'text': facts[fid]['text']} for fid in refs]})
    return rows


def classification_schema(rows):
    return {'type': 'object', 'additionalProperties': False, 'required': ['assets'],
            'properties': {'assets': {'type': 'array', 'minItems': len(rows), 'maxItems': len(rows),
                'items': {'type': 'object', 'additionalProperties': False,
                    'required': ['asset_id', 'environment', 'activity_key', 'theme_key', 'theme_fact_ids'],
                    'properties': {'asset_id': {'enum': [r['asset_id'] for r in rows]},
                        'environment': {'enum': ['URBAN', 'NATURE', 'OTHER', 'UNKNOWN']},
                        'activity_key': {'type': 'string', 'minLength': 1, 'maxLength': 160},
                        'theme_key': {'type': 'string', 'minLength': 1, 'maxLength': 160},
                        'theme_fact_ids': {'type': 'array', 'minItems': 1, 'uniqueItems': True,
                                          'items': {'enum': [f['id'] for r in rows for f in r['facts']]}}}}}}}


def checked_labels(rows, response):
    allowed = {r['asset_id']: {f['id'] for f in r['facts']} for r in rows}
    if not isinstance(response, dict) or set(response) != {'assets'} or not isinstance(response['assets'], list):
        raise ValueError('Invalid organization response')
    labels = {}
    for label in response['assets']:
        if not isinstance(label, dict) or set(label) != {'asset_id', 'environment', 'activity_key', 'theme_key', 'theme_fact_ids'}:
            raise ValueError('Invalid organization label')
        aid = label['asset_id']
        refs = label['theme_fact_ids']
        if aid not in allowed or aid in labels or label['environment'] not in ('URBAN', 'NATURE', 'OTHER', 'UNKNOWN'):
            raise ValueError('Unknown or repeated organization asset')
        if any(not isinstance(label[k], str) or not label[k].strip() or len(label[k]) > 160
               for k in ('activity_key', 'theme_key')):
            raise ValueError('Invalid activity/theme key')
        if not isinstance(refs, list) or not refs or any(not isinstance(f, str) for f in refs) or len(set(refs)) != len(refs) or not set(refs) <= allowed[aid]:
            raise ValueError('Theme references outside asset evidence')
        labels[aid] = deepcopy(label)
    if set(labels) != set(allowed):
        raise ValueError('Missing organization assets')
    return labels


def capture_position(asset):
    metadata = asset.get('capture_metadata') or {}
    location = metadata.get('location')
    if not isinstance(location, dict) or location.get('coordinate_system') != 'WGS84' or location.get('source') not in ('PHOTOS', 'EMBEDDED', 'DEVICE_GPS'):
        return None
    lat, lon, accuracy = (location.get(k) for k in ('latitude', 'longitude', 'accuracy_m'))
    if (type(lat) not in (float, int) or type(lon) not in (float, int)
            or not math.isfinite(lat) or not math.isfinite(lon) or not -90 <= lat <= 90 or not -180 <= lon <= 180):
        return None
    if accuracy is not None and (type(accuracy) not in (float, int) or not math.isfinite(accuracy) or accuracy < 0):
        return None
    return float(lat), float(lon), None if accuracy is None else float(accuracy)


def coordinates(asset):
    """Only a sufficiently precise capture can anchor a camera region."""
    point = capture_position(asset)
    if point and point[2] is not None and point[2] <= 100:
        return point
    return None


def distance(a, b):
    x, y = math.radians(a[0]), math.radians(b[0])
    h = math.sin((y-x)/2)**2 + math.cos(x)*math.cos(y)*math.sin(math.radians(b[1]-a[1])/2)**2
    return 12_742_000 * math.asin(min(1, math.sqrt(h)))


def regions(asset_ids, assets, radius_m=800):
    """Complete-link clusters prevent a chain of nearby points merging a city.

    Radius is a configurable engineering hypothesis, not an administrative
    district boundary. Uncertain points are deliberately not attached.
    """
    if not math.isfinite(radius_m) or radius_m <= 0:
        raise ValueError('Invalid region radius')
    clusters, result = [], {}
    for aid in sorted(asset_ids, key=lambda key: assets[key]['asset_id']):
        point = coordinates(assets[aid])
        if point is None:
            continue
        found = next((cluster for cluster in clusters if all(
            distance(point, coordinates(assets[peer])) + point[2] + coordinates(assets[peer])[2] <= radius_m
            for peer in cluster)), None)
        if found is None:
            found = []
            clusters.append(found)
        found.append(aid)
    for cluster in clusters:
        rid = 'region-' + digest(sorted(assets[aid]['asset_id'] for aid in cluster))
        result.update({aid: rid for aid in cluster})
    return result


def places_in_selected_frames(rows, facts):
    """A video may show several places. Only identities on its chosen frame count."""
    places = {}
    for row in rows:
        frame = row['frame_id']
        identities = {}
        for evidence in row['facts']:
            fact = facts[evidence['id']]
            for place in fact.get('visual_places', [fact.get('visual_place')]):
                if place and frame in place['frame_ids']:
                    identities.setdefault(place['id'], place['name'])
            ref = fact.get('reference_identity') or {}
            if (ref.get('frame_id') == frame and ref.get('entity_type') == 'LANDMARK'
                    and ref.get('depiction') == 'REAL_SCENE'):
                identities.setdefault(ref['entity_id'], ref['name'])
        places[row['asset_id']] = identities
    return places


def captured_time(asset):
    metadata = asset.get('capture_metadata') or {}
    value = metadata.get('captured_at_utc')
    if metadata.get('time_source') not in ('PHOTOS', 'EMBEDDED', 'DEVICE') or not isinstance(value, str):
        return None
    try:
        dt = datetime.fromisoformat(value.replace('Z', '+00:00'))
    except ValueError:
        return None
    return dt if dt.utcoffset() is not None else None


def separate_known_revisits(keys, assets):
    """An evidenced intervening episode separates two timed views of the same place."""
    timed = {}
    for aid in keys:
        time = captured_time(assets[aid])
        if time is not None:
            timed.setdefault(time, []).append(aid)
    runs, previous = {}, set()
    for time in sorted(timed):
        # Photos can share a timestamp. Their IDs give no evidence of order.
        current = {keys[aid] for aid in timed[time]}
        for key in current - previous:
            runs[key] = runs.get(key, 0) + 1
        for aid in timed[time]:
            key = keys[aid]
            if key[0] == PLACE_GROUP:
                keys[aid] = (*key, runs[key])
        previous = current
    # With one timed episode an untimed view can share its identity. When the
    # same place has multiple known episodes, its visit cannot be determined.
    for aid, key in keys.items():
        if key[0] == PLACE_GROUP and len(key) == 3 and runs.get(key) == 1:
            keys[aid] = (*key, 1)


def organization_keys(source, assets, labels, geo, places):
    # One frame may depict several named objects. The reviewed primary
    # subject groups the experience; other visible names remain available.
    primary = {aid: next(iter(ids)) for aid, ids in places.items()
               if ids and (labels[aid]['environment'] != 'NATURE'
                           or labels[aid]['activity_key'] == source[aid]['id'])}
    anchored = {}
    for aid, pid in primary.items():
        if aid in geo:
            anchored.setdefault(pid, set()).add(geo[aid])
    keys = {}
    for aid, chapter in source.items():
        label = labels[aid]
        environment = label['environment']
        pid = primary.get(aid)
        region = geo.get(aid)
        if pid:
            anchors = anchored.get(pid, set())
            if region is None and len(anchors) == 1 and capture_position(assets[aid]) is None:
                region = next(iter(anchors))
            keys[aid] = (PLACE_GROUP, region, pid)
        elif environment == 'URBAN':
            keys[aid] = (environment, region or 'unknown-' + chapter['id'])
        elif environment == 'NATURE':
            keys[aid] = (environment, label['activity_key'])
        else:
            keys[aid] = (environment, chapter['id'])
    separate_known_revisits(keys, assets)
    return keys


def organize(chapters, facts, assets, labels, *, radius_m=800):
    source = {aid: chapter for chapter in chapters for aid in chapter['selected_asset_ids']}
    if len(source) != sum(len(c['selected_asset_ids']) for c in chapters):
        raise ValueError('Repeated source asset across chapters')
    rows = classification_context(chapters, facts)
    labels = checked_labels(rows, {'assets': list(labels.values())})
    places = places_in_selected_frames(rows, facts)
    # Geography describes where a capture was taken; the visual ID describes its subject.
    environments = {}
    for aid in source:
        environment = labels[aid]['environment']
        cluster_scope = PLACE_GROUP if places[aid] or environment == 'URBAN' else environment
        environments.setdefault(cluster_scope, []).append(aid)
    geo = {}
    for aids in environments.values():
        geo.update(regions(aids, assets, radius_m))
    keys = organization_keys(source, assets, labels, geo, places)
    buckets = {}
    for aid, key in keys.items():
        buckets.setdefault(key, []).append(aid)
    organized, audit = [], []
    for key, members in buckets.items():
        thematic = {}
        for aid in members:
            thematic.setdefault(labels[aid]['theme_key'], []).append(aid)
        # Order themes by opaque semantic key, never by timestamps or filename.
        groups = []
        for theme, aids in sorted(thematic.items()):
            refs = list(dict.fromkeys(fid for aid in aids for fid in labels[aid]['theme_fact_ids']))
            groups.append({'id': 'group-' + digest([key, theme, sorted(assets[a]['asset_id'] for a in aids)]),
                'theme_key': theme, 'asset_ids': aids, 'fact_ids': refs,
                'description': '；'.join(dict.fromkeys(facts[fid]['text'] for fid in refs)),
                'description_basis': 'EXTRACTIVE_VERIFIED_FACTS'})
        ordered = [aid for group in groups for aid in group['asset_ids']]
        fids = [fid for fid, fact in facts.items() if fact['asset_id'] in members
                and any(fid in source[aid]['fact_ids'] for aid in members)]
        recognized = {pid: name for aid in ordered for pid, name in places[aid].items()}
        primary = key[2] if key[0] == PLACE_GROUP else None
        place_ids = [primary] if primary else []
        place_ids.extend(pid for pid in recognized if pid != primary)
        recognized_places = [{'id': pid, 'name': recognized[pid]} for pid in place_ids]
        camera_regions = {geo[aid] for aid in members if aid in geo}
        gps_missing = [aid for aid in members if capture_position(assets[aid]) is None]
        has_gps = len(gps_missing) < len(members)
        if has_gps:
            location_basis = 'GPS_AND_VISUAL_ID' if recognized else 'GPS'
        else:
            location_basis = 'VISUAL_ID' if recognized else 'UNKNOWN'
        region_id = next(iter(camera_regions)) if len(camera_regions) == 1 else None
        if not has_gps:
            region_id = primary or (place_ids[0] if len(place_ids) == 1 else None)
        first = source[ordered[0]]
        item = deepcopy(first)
        # Keep references stable when the new policy does not split or merge
        # the original chapter. Changed memberships receive a new identity.
        unchanged = set(members) == set(first['selected_asset_ids']) and all(source[a]['id'] == first['id'] for a in members)
        item['id'] = first['id'] if unchanged else 'C-' + digest([key, sorted(assets[aid]['asset_id'] for aid in members)])
        choices = {choice['asset_id']: choice for aid in members for choice in source[aid]['media_choices']}
        item.update(fact_ids=fids, selected_asset_ids=ordered,
                    media_choices=[deepcopy(choices[aid]) for aid in ordered],
                    theme_groups=groups, organization_basis=key[0], region_id=region_id,
                    location_basis=location_basis, recognized_places=recognized_places)
        hero = next((source[aid]['hero_asset_id'] for aid in ordered if source[aid]['hero_asset_id'] in members), ordered[0])
        item['hero_asset_id'] = hero
        item['hero_frame_id'] = choices[hero]['frame_id']
        # A merge can inherit several PRIMARY choices; a split can inherit
        # none. Align only the primary marker, preserving DETAIL/CONTEXT.
        for choice in item['media_choices']:
            if choice['asset_id'] == hero:
                choice['role'] = 'PRIMARY'
            elif choice['role'] == 'PRIMARY':
                choice['role'] = 'SUPPORT'
        focus_ids = [f for f in first['selection_focus']['fact_ids'] if f in fids]
        source_ids = sorted({source[aid]['id'] for aid in members})
        if len(source_ids) > 1 and primary:
            # A shared landmark is the new subject. The first source's focus
            # alone can erase a distinct view when its chapter is merged.
            item['theme'] = item['selection_focus']['focus'] = recognized[primary]
            focus_ids = list(dict.fromkeys(fid for group in groups for fid in group['fact_ids']))
        elif set(focus_ids) != set(first['selection_focus']['fact_ids']):
            # A geographic split cannot carry the old chapter's place/title
            # hints into a subset that no longer contains their evidence.
            focus_ids = focus_ids or groups[0]['fact_ids']
            item['selection_focus']['focus'] = '；'.join(dict.fromkeys(facts[f]['text'] for f in focus_ids))
            item['theme'] = item['selection_focus']['focus']
        item['selection_focus']['fact_ids'] = focus_ids
        item['grouping_reason'] = POLICY + ':' + key[0]
        organized.append(item)
        audit.append({'chapter_id': item['id'], 'basis': key[0], 'region_id': item['region_id'],
                      'location_basis': location_basis, 'recognized_places': recognized_places,
                      'source_chapter_ids': source_ids,
                      'gps_missing_asset_ids': gps_missing})
    return organized, {'policy': POLICY, 'radius_m': radius_m, 'region_rule': 'GPS_COMPLETE_LINK_NOT_ADMIN_BOUNDARY',
                       'chapters': audit, 'classification_status': 'MODEL_JUDGMENT_REFERENCE_VALIDATED'}


def rebind_highlights(moments, chapters):
    """Rebind only unambiguous chapter evidence; never invent an Aha instead.

    An organized chapter can have a new identity or lose the asset supporting
    a highlight. A stale parent must not survive and disappear at publication.
    Missing or ambiguous parents remain explicit held diagnostics.
    """
    rebound, ledger = [], []
    for moment in moments:
        item = deepcopy(moment)
        old_parent = item['parent_chapter_id']
        if old_parent is None:
            rebound.append(item)
            continue
        parents = [c for c in chapters if item['fact_id'] in c['fact_ids']]
        if len(parents) != 1:
            ledger.append({'id': item['id'], 'status': 'HELD',
                           'original_parent_chapter_id': old_parent,
                           'candidate_parent_chapter_ids': [c['id'] for c in parents],
                           'fact_id': item['fact_id'],
                           'reason': 'NO_CURRENT_PARENT_EVIDENCE' if not parents else 'AMBIGUOUS_CURRENT_PARENT_EVIDENCE'})
            continue
        parent = parents[0]['id']
        item['parent_chapter_id'] = parent
        # Highlights require their supported parent relation, unlike a
        # standalone Aha which needs DISTINCT judgments for every chapter.
        # Do not invent DISTINCT relations to newly organized siblings.
        item['chapter_relations'] = [{'chapter_id': parent, 'relation': 'WITHIN_CHAPTER'}]
        rebound.append(item)
        ledger.append({'id': item['id'], 'status': 'RETAINED' if parent == old_parent else 'REBOUND',
                       'original_parent_chapter_id': old_parent, 'parent_chapter_id': parent,
                       'fact_id': item['fact_id'], 'reason': 'UNIQUE_CURRENT_PARENT_EVIDENCE'})
    return rebound, ledger
