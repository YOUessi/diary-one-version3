import hashlib
import importlib.util
import plistlib
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SCRIPT = Path(__file__).resolve().parents[1] / 'native_package_preflight.py'
SPEC = importlib.util.spec_from_file_location('native_package_preflight', SCRIPT)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class NativePackagePreflightTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.assets = {'image_encoder.onnx': b'synthetic-model', 'prompts.f32.bin': b'synthetic-prompts'}
        self.patch = patch.object(MODULE, 'EXPECTED_ASSETS', {
            name: hashlib.sha256(data).hexdigest() for name, data in self.assets.items()})
        self.patch.start()
        self.addCleanup(self.patch.stop)
        self.write('DiaryOneProductIntegration/V4NativeRuntime.swift', b'runtime')
        self.write('DiaryOneInternal/DiaryOneInternalApp.swift', b'V4IntegratedRoot()')
        self.info = {'DiaryOneBFFBaseURL': MODULE.BFF, 'DiaryOneCloudImportEnabled': True}
        self.write('Configurations/NexleapLaunchInfo.plist', plistlib.dumps(self.info))
        self.write('Podfile', b"platform :ios, '17.0'\n")
        self.write('DiaryOne.xcodeproj/project.pbxproj', b'IPHONEOS_DEPLOYMENT_TARGET = 17.0;')
        self.write('DiaryOne.xcodeproj/xcshareddata/xcschemes/DiaryOneNativeIntegrated.xcscheme', b'''
<Scheme><BuildAction><BuildActionEntries><BuildActionEntry>
<BuildableReference BlueprintName="DiaryOneInternal" /></BuildActionEntry></BuildActionEntries></BuildAction>
<TestAction><Testables><TestableReference><BuildableReference BlueprintName="DiaryOneTests" />
</TestableReference></Testables></TestAction></Scheme>''')
        for mode in ('Debug', 'Release'):
            self.write(f'Configurations/NativeIntegrated{mode}.xcconfig',
                       f'Pods-DiaryOneInternal.{mode.lower()}.xcconfig'.encode())
        for name, data in self.assets.items():
            self.write('DiaryOneProductIntegration/MobileCLIPModel/' + name, data)
        self.lock = b'GoogleSignIn (8.0.0)\nonnxruntime-objc (1.20.0)\n'
        self.write('Podfile.lock', self.lock)
        self.write('Pods/Manifest.lock', self.lock)
        self.write('DiaryOne.xcworkspace/contents.xcworkspacedata', b'<Workspace/>')

    def write(self, relative, data):
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        return path

    def archive(self):
        root = self.root / 'output.xcarchive'
        app = root / 'Products/Applications/DiaryOneInternal.app'
        app.mkdir(parents=True)
        info = {**self.info, 'CFBundleIdentifier': 'com.nexleap.diaryone.internal',
                'CFBundleExecutable': 'DiaryOneInternal', 'CFBundlePackageType': 'APPL',
                'DTPlatformName': 'iphoneos'}
        (app / 'Info.plist').write_bytes(plistlib.dumps(info))
        (app / 'DiaryOneInternal').write_bytes(b'synthetic-executable-not-an-ios-build')
        for name, data in self.assets.items():
            (app / name).write_bytes(data)
        return root, app

    def test_source_and_matching_dependencies_pass_without_claiming_compilation(self):
        result = MODULE.inspect(self.root, require_pods=True)
        self.assertEqual(result['status'], 'passed')
        self.assertFalse(result['swift_compilation_verified'])
        self.assertFalse(result['live_cloud_verified'])

    def test_stale_pods_lock_fails(self):
        self.write('Pods/Manifest.lock', b'old dependencies')
        self.assertEqual(MODULE.inspect(self.root, require_pods=True)['status'], 'failed')

    def test_mismatched_minimum_ios_fails(self):
        self.write('Podfile', b"platform :ios, '18.0'\n")
        self.assertEqual(MODULE.inspect(self.root)['status'], 'failed')

    def test_corrupt_or_missing_source_model_fails(self):
        for data in (b'wrong-model', None):
            with self.subTest(data=data):
                path = self.root / 'DiaryOneProductIntegration/MobileCLIPModel/image_encoder.onnx'
                if data is None:
                    path.unlink()
                else:
                    path.write_bytes(data)
                self.assertEqual(MODULE.inspect(self.root)['status'], 'failed')

    def test_archive_preserves_real_service_configuration_and_assets(self):
        archive, _ = self.archive()
        result = MODULE.inspect(self.root, require_pods=True, archive=archive)
        self.assertEqual(result['status'], 'passed')
        self.assertTrue(result['archive_checked'])
        self.assertFalse(result['signing_verified'])

    def test_wrong_cloud_bundle_or_simulator_archive_fails(self):
        archive, app = self.archive()
        original = plistlib.loads((app / 'Info.plist').read_bytes())
        for key, value in [('DiaryOneBFFBaseURL', 'http://localhost'),
                           ('DiaryOneCloudImportEnabled', False),
                           ('CFBundleIdentifier', 'demo.app'), ('DTPlatformName', 'iphonesimulator')]:
            with self.subTest(key=key):
                (app / 'Info.plist').write_bytes(plistlib.dumps({**original, key: value}))
                self.assertEqual(MODULE.inspect(self.root, archive=archive)['status'], 'failed')

    def test_archive_model_must_match_and_cannot_be_duplicated(self):
        archive, app = self.archive()
        (app / 'image_encoder.onnx').write_bytes(b'wrong model')
        self.assertEqual(MODULE.inspect(self.root, archive=archive)['status'], 'failed')
        (app / 'image_encoder.onnx').write_bytes(self.assets['image_encoder.onnx'])
        (app / 'duplicate').mkdir()
        (app / 'duplicate/image_encoder.onnx').write_bytes(self.assets['image_encoder.onnx'])
        self.assertEqual(MODULE.inspect(self.root, archive=archive)['status'], 'failed')

    def test_archive_build_number_must_match_the_requested_build(self):
        archive, app = self.archive()
        info = plistlib.loads((app / 'Info.plist').read_bytes())
        info['CFBundleVersion'] = '1110.1'
        (app / 'Info.plist').write_bytes(plistlib.dumps(info))
        self.assertEqual(MODULE.inspect(self.root, archive=archive, build_number='1110.1')['status'], 'passed')
        self.assertEqual(MODULE.inspect(self.root, archive=archive, build_number='1110.2')['status'], 'failed')


if __name__ == '__main__':
    unittest.main()
