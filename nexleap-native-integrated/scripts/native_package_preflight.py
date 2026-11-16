"""Read-only checks for the integrated source and a produced iPhone archive.

This does not compile Swift, sign, upload, or certify server availability.
Only public configuration and known asset hashes are reported.
"""
import argparse
import hashlib
import json
import plistlib
import re
import xml.etree.ElementTree as ET
from pathlib import Path

EXPECTED_ASSETS = {
    'image_encoder.onnx': '7ea0ab32ddbbd1c51b6158f12ccb669968de37125dd7455f04b6e1988cb9a141',
    'prompts.f32.bin': 'c70ffd4cd11c8ac42f8b36c0d15e352da92bffc3b83f60f5c0acae16e86bef45',
}
BFF = 'https://bff.diary.luxe'


def digest(path):
    value = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            value.update(block)
    return value.hexdigest()


def inspect(root, *, require_pods=False, archive=None, bundle_id='com.nexleap.diaryone.internal', build_number=None):
    root = Path(root).resolve()
    checks = []

    def check(name, operation):
        try:
            passed = bool(operation())
        except (OSError, ValueError, KeyError, TypeError, ET.ParseError, plistlib.InvalidFileException):
            passed = False
        checks.append({'name': name, 'passed': passed})

    def info_valid(info):
        return info.get('DiaryOneBFFBaseURL') == BFF and info.get('DiaryOneCloudImportEnabled') is True

    check('integration_runtime_present', lambda: (root / 'DiaryOneProductIntegration/V4NativeRuntime.swift').is_file())
    check('live_app_entry', lambda: 'V4IntegratedRoot()' in
          (root / 'DiaryOneInternal/DiaryOneInternalApp.swift').read_text(encoding='utf-8'))
    check('source_cloud_configuration', lambda: info_valid(plistlib.loads(
          (root / 'Configurations/NexleapLaunchInfo.plist').read_bytes())))
    check('pod_platform_matches_ios17_project', lambda:
          re.search(r"platform\s*:ios,\s*['\"]17\.0['\"]", (root / 'Podfile').read_text()) is not None and
          set(re.findall(r'IPHONEOS_DEPLOYMENT_TARGET = ([0-9.]+);',
              (root / 'DiaryOne.xcodeproj/project.pbxproj').read_text())) == {'17.0'})
    scheme_path = root / 'DiaryOne.xcodeproj/xcshareddata/xcschemes/DiaryOneNativeIntegrated.xcscheme'

    def scheme_valid():
        scheme = ET.parse(scheme_path).getroot()
        builds = scheme.findall('./BuildAction/BuildActionEntries/BuildActionEntry/BuildableReference')
        tests = scheme.findall('./TestAction/Testables/TestableReference/BuildableReference')
        return ([b.get('BlueprintName') for b in builds] == ['DiaryOneInternal'] and
                [t.get('BlueprintName') for t in tests] == ['DiaryOneTests'])

    check('integrated_scheme_target_and_tests', scheme_valid)
    for name, expected in EXPECTED_ASSETS.items():
        check('source_asset_' + name, lambda name=name, expected=expected:
              digest(root / 'DiaryOneProductIntegration/MobileCLIPModel' / name) == expected)
    for mode in ('Debug', 'Release'):
        check('pods_configuration_' + mode.lower(), lambda mode=mode:
              f'Pods-DiaryOneInternal.{mode.lower()}.xcconfig' in
              (root / f'Configurations/NativeIntegrated{mode}.xcconfig').read_text())
    if require_pods:
        def pods_valid():
            lock = (root / 'Podfile.lock').read_bytes()
            return (lock == (root / 'Pods/Manifest.lock').read_bytes() and
                    b'GoogleSignIn (8.0.0)' in lock and b'onnxruntime-objc (1.20.0)' in lock and
                    (root / 'DiaryOne.xcworkspace/contents.xcworkspacedata').is_file())
        check('installed_pods_match_lock', pods_valid)
    if archive is not None:
        archive = Path(archive).resolve()
        apps = list((archive / 'Products/Applications').glob('*.app'))
        check('archive_has_one_application', lambda: len(apps) == 1)
        if len(apps) == 1:
            app = apps[0]

            def app_valid():
                info = plistlib.loads((app / 'Info.plist').read_bytes())
                executable = info.get('CFBundleExecutable')
                return (info_valid(info) and info.get('CFBundleIdentifier') == bundle_id and
                        (build_number is None or info.get('CFBundleVersion') == build_number) and
                        info.get('CFBundlePackageType') == 'APPL' and info.get('DTPlatformName') == 'iphoneos' and
                        isinstance(executable, str) and bool(executable) and Path(executable).name == executable and
                        (app / executable).is_file())

            check('archive_iphone_app_and_cloud_configuration', app_valid)
            for name, expected in EXPECTED_ASSETS.items():
                def asset_valid(name=name, expected=expected):
                    paths = list(app.rglob(name))
                    return len(paths) == 1 and digest(paths[0]) == expected
                check('archive_asset_' + name, asset_valid)
    return {'status': 'passed' if all(c['passed'] for c in checks) else 'failed', 'checks': checks,
            'pods_required': require_pods, 'archive_checked': archive is not None,
            'swift_compilation_verified': False, 'signing_verified': False,
            'live_cloud_verified': False, 'testflight_published': False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--require-pods', action='store_true')
    parser.add_argument('--archive', type=Path)
    parser.add_argument('--bundle-id', default='com.nexleap.diaryone.internal')
    parser.add_argument('--build-number')
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    report = inspect(Path(__file__).resolve().parents[1], require_pods=args.require_pods,
                     archive=args.archive, bundle_id=args.bundle_id, build_number=args.build_number)
    encoded = json.dumps(report, ensure_ascii=False, indent=2) + '\n'
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(encoded, encoding='utf-8')
    print(encoded, end='')
    raise SystemExit(0 if report['status'] == 'passed' else 1)


if __name__ == '__main__':
    main()
