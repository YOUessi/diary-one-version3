"""Apply public provider configuration to the integration copy only.

No credentials, Developer Portal changes or backend deployment are performed.
"""
import argparse
import json
import plistlib
import re
from pathlib import Path


def configure(project: Path, config: dict):
    project = project.resolve()
    if not (project / 'DiaryOneProductIntegration/V4NativeRuntime.swift').is_file():
        raise ValueError('Not the native integration copy; original frontend is not a target')
    if set(config) - {'apple_enabled', 'google_ios_client_id'}:
        raise ValueError('Unknown configuration fields; do not supply secrets')
    apple = config.get('apple_enabled', False)
    google = config.get('google_ios_client_id', '')
    if type(apple) is not bool or not isinstance(google, str):
        raise ValueError('apple_enabled must be boolean and google_ios_client_id must be text')
    if google and not re.fullmatch(r'[A-Za-z0-9-]+\.apps\.googleusercontent\.com', google):
        raise ValueError('Invalid public Google iOS client ID')
    path = project / 'Configurations/NexleapLaunchInfo.plist'
    info = plistlib.loads(path.read_bytes())
    urls = info.get('CFBundleURLTypes', [])
    if not isinstance(urls, list) or any(not isinstance(item, dict) for item in urls):
        raise ValueError('Invalid existing URL scheme configuration')
    urls = [item for item in urls if item.get('CFBundleURLName') != 'DiaryOneGoogleSignIn']
    info['DiaryOneAppleSignInEnabled'] = apple
    info.pop('GIDClientID', None)
    if google:
        info['GIDClientID'] = google
        reverse = 'com.googleusercontent.apps.' + google.removesuffix('.apps.googleusercontent.com')
        urls.append({'CFBundleURLName': 'DiaryOneGoogleSignIn', 'CFBundleURLSchemes': [reverse]})
    if urls:
        info['CFBundleURLTypes'] = urls
    else:
        info.pop('CFBundleURLTypes', None)
    generated = '// Generated public native identity settings. No secrets.\n'
    if apple:
        generated += 'CODE_SIGN_ENTITLEMENTS = $(SRCROOT)/Configurations/NativeIdentity.entitlements\n'
    # Complete all validation/serialization before touching either file.
    encoded = plistlib.dumps(info, sort_keys=False)
    draft = path.with_suffix('.plist.tmp')
    draft.write_bytes(encoded)
    draft.replace(path)
    settings = project / 'Configurations/NativeIdentity.generated.xcconfig'
    settings.write_text(generated, encoding='utf-8')
    return {'apple_enabled': apple, 'google_configured': bool(google),
            'backend_configuration_required': True, 'provider_access_verified': False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--config', type=Path, required=True)
    args = parser.parse_args()
    project = Path(__file__).resolve().parents[1]
    print(json.dumps(configure(project, json.loads(args.config.read_text(encoding='utf-8'))), indent=2))


if __name__ == '__main__':
    main()
