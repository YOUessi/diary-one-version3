"""Read-only deployment prerequisites for the native V08 integration.

No login, uploads, generation, credential files or TLS bypass are used.
Passing these checks does not replace a real account/media acceptance run.
"""
import argparse
import json
import urllib.error
import urllib.request
from pathlib import Path

BASE = 'https://bff.diary.luxe'
POLICY = 'EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08'
SCHEMA = 'DIARY_ONE_X02_PRODUCT_PREVIEW_V01'
REVISION = 'REGION_ACTIVITY_THEME_GROUPS_V08_R6_06'
CAPACITY = {'max_assets': 240, 'max_frames': 512, 'max_windows': 320,
            'max_feature_bytes': 8 * 1024 * 1024, 'max_request_bytes': 128 * 1024 * 1024}


def capacity_matches(value):
    return (isinstance(value, dict) and value.get('version') == 'NATIVE_SINGLE_JOB_V2' and
            all(type(value.get(key)) is int and value[key] >= count for key, count in CAPACITY.items()))


def read_endpoint(path):
    request = urllib.request.Request(BASE + path, headers={'Accept': 'application/json'})
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            data = response.read(1024 * 1024 + 1)
            if len(data) > 1024 * 1024:
                return {'status': response.status, 'error': 'ResponseTooLarge'}
            return {'status': response.status, 'body': json.loads(data)}
    except urllib.error.HTTPError as error:
        # A status alone is sufficient for the unauthenticated session probe.
        return {'status': error.code, 'error': 'HTTPError'}
    except (OSError, ValueError) as error:
        return {'status': None, 'error': type(error).__name__}


def evaluate(probes, expected_revision, require_visual_references=False):
    health = probes.get('health', {})
    body = health.get('body')
    body = body if isinstance(body, dict) else {}
    x02 = body.get('x02')
    x02 = x02 if isinstance(x02, dict) else {}
    ready = probes.get('ready', {})
    readiness = ready.get('body')
    readiness = readiness if isinstance(readiness, dict) else {}
    dependencies = readiness.get('checks')
    dependencies = dependencies if isinstance(dependencies, dict) else {}
    recap = body.get('recap_capacity')
    recap = recap if isinstance(recap, dict) else {}
    references = x02.get('visualReferences')
    references = references if isinstance(references, dict) else {}
    reference_ready = (references.get('ready') is True and
                       type(references.get('reference_vectors')) is int and references['reference_vectors'] > 0)
    reference_confirmed_names = references.get('confirmation_enabled') is True
    checks = {
        'health_http_ok': health.get('status') == 200 and body.get('service') == 'diary-one-bff',
        'expected_deployment_revision': bool(expected_revision) and body.get('deployment_revision') == expected_revision,
        'real_model_ready': x02.get('reachable') is True and x02.get('modelReady') is True,
        'native_editor_policy': x02.get('editorPolicy') == POLICY,
        'native_output_schema': x02.get('schemaVersion') == SCHEMA,
        'native_algorithm_revision': x02.get('editorRevision') == REVISION,
        'native_algorithm_entry': x02.get('previewPath') == '/x02/v0.4.1/preview',
        'bff_upload_capacity': capacity_matches(body.get('upload_capacity')),
        'algorithm_upload_capacity': capacity_matches(x02.get('uploadCapacity')),
        'recap_render_capacity': body.get('ffmpeg_available') is True and
            recap.get('version') == 'NATIVE_RECAP_V2' and
            type(recap.get('max_slides')) is int and recap['max_slides'] >= 30,
        'mock_disabled': body.get('allow_mock_preview') is False,
        'otp_not_exposed': body.get('expose_otp_in_response') is False,
        'email_delivery_configured': body.get('smtp_configured') is True,
        'dependencies_ready': ready.get('status') == 200 and readiness.get('status') == 'ready' and
            all(dependencies.get(key) is True for key in ('database', 'storage', 'algorithm', 'worker')),
        'native_session_route_requires_authentication': probes.get('session', {}).get('status') == 401,
    }
    if require_visual_references:
        checks['visual_reference_index_ready'] = reference_ready
        checks['visual_reference_confirmation_enabled'] = reference_confirmed_names
    return {'status': 'passed' if all(checks.values()) else 'failed', 'checks': checks,
            'expected_revision': expected_revision,
            'observed_revision': body.get('deployment_revision'),
            'visual_reference_state': {'index_ready': reference_ready,
                'confirmation_enabled': reference_confirmed_names,
                'required_for_this_check': require_visual_references,
                'recognition_quality_verified': False},
            'http_status': {key: value.get('status') for key, value in probes.items()},
            'transport_errors': {key: value['error'] for key, value in probes.items()
                                 if value.get('status') is None and 'error' in value},
            'cloud_prerequisites_verified': all(checks.values()),
            'live_account_media_chain_verified': False, 'testflight_published': False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--expected-revision', required=True)
    parser.add_argument('--output', type=Path)
    parser.add_argument('--require-visual-references', action='store_true',
                        help='Also require an available CPU index and visual confirmation for named retrieval.')
    args = parser.parse_args()
    probes = {name: read_endpoint(path) for name, path in
              [('health', '/health'), ('ready', '/ready'), ('session', '/v1/auth/session')]}
    report = evaluate(probes, args.expected_revision, args.require_visual_references)
    encoded = json.dumps(report, ensure_ascii=False, indent=2) + '\n'
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(encoded, encoding='utf-8')
    print(encoded, end='')
    raise SystemExit(0 if report['status'] == 'passed' else 1)


if __name__ == '__main__':
    main()
