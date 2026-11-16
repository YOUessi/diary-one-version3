import json

from shared.integration_inventory import MANIFEST, discovery


def test_every_mounted_route_worker_and_algorithm_path_has_integration_decision():
    actual = discovery()
    decisions = json.loads(MANIFEST.read_text(encoding='utf-8'))
    for category, entries in actual.items():
        assert set(entries) == set(decisions[category]), (category, set(entries) ^ set(decisions[category]))
