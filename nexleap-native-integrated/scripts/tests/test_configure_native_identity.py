import importlib.util
import plistlib
from pathlib import Path
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / 'configure_native_identity.py'
SPEC = importlib.util.spec_from_file_location('configure_native_identity', SCRIPT)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class NativeIdentityConfigurationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        marker = self.root / 'DiaryOneProductIntegration/V4NativeRuntime.swift'
        marker.parent.mkdir()
        marker.write_text('integration marker', encoding='utf-8')
        self.plist = self.root / 'Configurations/NexleapLaunchInfo.plist'
        self.plist.parent.mkdir()
        self.original = {'DiaryOneBFFBaseURL': 'https://bff.diary.luxe',
                         'CFBundleURLTypes': [{'CFBundleURLName': 'existing', 'CFBundleURLSchemes': ['keep-me']}]}
        self.plist.write_bytes(plistlib.dumps(self.original))

    def tearDown(self):
        self.temp.cleanup()

    def test_google_configuration_preserves_existing_schemes_and_can_be_disabled(self):
        MODULE.configure(self.root, {'google_ios_client_id': '123-public.apps.googleusercontent.com'})
        data = plistlib.loads(self.plist.read_bytes())
        self.assertEqual(data['CFBundleURLTypes'][0], self.original['CFBundleURLTypes'][0])
        self.assertEqual(data['CFBundleURLTypes'][1]['CFBundleURLSchemes'], ['com.googleusercontent.apps.123-public'])
        MODULE.configure(self.root, {'google_ios_client_id': '123-public.apps.googleusercontent.com'})
        self.assertEqual(len(plistlib.loads(self.plist.read_bytes())['CFBundleURLTypes']), 2)
        MODULE.configure(self.root, {})
        data = plistlib.loads(self.plist.read_bytes())
        self.assertNotIn('GIDClientID', data)
        self.assertEqual(data['CFBundleURLTypes'], self.original['CFBundleURLTypes'])

    def test_bad_input_changes_neither_plist_nor_build_settings(self):
        original = self.plist.read_bytes()
        for data in [{'apple_enabled': 'true'}, {'google_ios_client_id': 'bad\nCONFIG=bad'}, {'api_key': 'not-accepted'}]:
            with self.assertRaises(ValueError): MODULE.configure(self.root, data)
            self.assertEqual(self.plist.read_bytes(), original)
            self.assertFalse((self.plist.parent / 'NativeIdentity.generated.xcconfig').exists())

    def test_original_frontend_without_integration_marker_is_rejected(self):
        (self.root / 'DiaryOneProductIntegration/V4NativeRuntime.swift').unlink()
        original = self.plist.read_bytes()
        with self.assertRaises(ValueError): MODULE.configure(self.root, {'apple_enabled': True})
        self.assertEqual(self.plist.read_bytes(), original)

    def test_apple_signing_entitlement_is_opt_in(self):
        MODULE.configure(self.root, {})
        generated = self.plist.parent / 'NativeIdentity.generated.xcconfig'
        self.assertNotIn('CODE_SIGN_ENTITLEMENTS', generated.read_text())
        MODULE.configure(self.root, {'apple_enabled': True})
        self.assertTrue(plistlib.loads(self.plist.read_bytes())['DiaryOneAppleSignInEnabled'])
        self.assertIn('NativeIdentity.entitlements', generated.read_text())


if __name__ == '__main__': unittest.main()
