from copy import deepcopy
import importlib.util
from pathlib import Path
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / 'check_native_cloud.py'
SPEC = importlib.util.spec_from_file_location('check_native_cloud', SCRIPT)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


def probes():
    capacity = {'version': 'NATIVE_SINGLE_JOB_V2', **MODULE.CAPACITY}
    return {'health': {'status': 200, 'body': {
        'service': 'diary-one-bff', 'deployment_revision': 'native-20261110',
        'allow_mock_preview': False, 'expose_otp_in_response': False, 'smtp_configured': True,
        'upload_capacity': deepcopy(capacity),
        'ffmpeg_available': True,
        'recap_capacity': {'version': 'NATIVE_RECAP_V2', 'max_slides': 30},
        'x02': {'reachable': True, 'modelReady': True, 'editorPolicy': MODULE.POLICY,
                'editorRevision': MODULE.REVISION, 'previewPath': '/x02/v0.4.1/preview',
                'schemaVersion': MODULE.SCHEMA, 'uploadCapacity': deepcopy(capacity)}}},
        'ready': {'status': 200, 'body': {'status': 'ready', 'checks': {
            'database': True, 'storage': True, 'algorithm': True, 'worker': True}}},
        'session': {'status': 401, 'error': 'HTTPError'}}


class NativeCloudChecks(unittest.TestCase):
    def test_healthy_versioned_deployment_does_not_claim_real_media_acceptance(self):
        result = MODULE.evaluate(probes(), 'native-20261110')
        self.assertEqual(result['status'], 'passed')
        self.assertFalse(result['live_account_media_chain_verified'])
        self.assertEqual(result['transport_errors'], {})

    def test_liveness_does_not_hide_incompatible_or_unready_deployment(self):
        for fault in ('revision', 'policy', 'schema', 'mock', 'otp', 'smtp', 'worker',
                      'capacity', 'boolean_capacity', 'session_route', 'bad_body',
                      'recap_missing', 'recap_old', 'recap_bool', 'recap_small', 'ffmpeg',
                      'algorithm_revision', 'algorithm_entry'):
            with self.subTest(fault=fault):
                values = probes()
                body = values['health']['body']
                if fault == 'revision': body['deployment_revision'] = 'old'
                elif fault == 'policy': body['x02']['editorPolicy'] = 'V07'
                elif fault == 'schema': body['x02']['schemaVersion'] = 'old'
                elif fault == 'mock': body['allow_mock_preview'] = True
                elif fault == 'otp': body['expose_otp_in_response'] = True
                elif fault == 'smtp': body['smtp_configured'] = False
                elif fault == 'worker': values['ready']['body']['checks']['worker'] = False
                elif fault == 'capacity': body['upload_capacity']['max_assets'] = 128
                elif fault == 'boolean_capacity': body['x02']['uploadCapacity']['max_frames'] = True
                elif fault == 'session_route': values['session']['status'] = 404
                elif fault == 'recap_missing': body.pop('recap_capacity')
                elif fault == 'recap_old': body['recap_capacity']['version'] = 'old'
                elif fault == 'recap_bool': body['recap_capacity']['max_slides'] = True
                elif fault == 'recap_small': body['recap_capacity']['max_slides'] = 8
                elif fault == 'ffmpeg': body['ffmpeg_available'] = False
                elif fault == 'algorithm_revision': body['x02']['editorRevision'] = 'old'
                elif fault == 'algorithm_entry': body['x02']['previewPath'] = '/x01/v0.1/preview'
                else: values['health']['body'] = []
                self.assertEqual(MODULE.evaluate(values, 'native-20261110')['status'], 'failed')

    def test_transport_failure_cannot_be_marked_ready(self):
        result = MODULE.evaluate({'health': {'status': None, 'error': 'ConnectionResetError'}}, 'native-20261110')
        self.assertEqual(result['status'], 'failed')
        self.assertFalse(result['cloud_prerequisites_verified'])

    def test_missing_expected_revision_cannot_certify_unknown_deployment(self):
        self.assertEqual(MODULE.evaluate(probes(), '')['status'], 'failed')

    def test_reference_retrieval_and_confirmed_names_are_separate_prerequisites(self):
        values = probes()
        self.assertEqual(MODULE.evaluate(values, 'native-20261110')['status'], 'passed')
        self.assertFalse(MODULE.evaluate(values, 'native-20261110')['visual_reference_state']['index_ready'])
        self.assertEqual(MODULE.evaluate(values, 'native-20261110', True)['status'], 'failed')
        references = {'ready': True, 'reference_vectors': 100, 'confirmation_enabled': False}
        values['health']['body']['x02']['visualReferences'] = references
        result = MODULE.evaluate(values, 'native-20261110', True)
        self.assertTrue(result['checks']['visual_reference_index_ready'])
        self.assertFalse(result['checks']['visual_reference_confirmation_enabled'])
        references['confirmation_enabled'] = True
        self.assertEqual(MODULE.evaluate(values, 'native-20261110', True)['status'], 'passed')
        self.assertFalse(MODULE.evaluate(values, 'native-20261110', True)['visual_reference_state']['recognition_quality_verified'])
        references['reference_vectors'] = True
        self.assertEqual(MODULE.evaluate(values, 'native-20261110', True)['status'], 'failed')


if __name__ == '__main__':
    unittest.main()
