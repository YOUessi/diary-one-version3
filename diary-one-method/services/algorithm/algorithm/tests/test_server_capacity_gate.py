import http.client
import json
import threading

import pytest

from diary_one_ci.x01_server import make_server


def test_algorithm_busy_rejected_before_multipart_materialization(tmp_path):
    try:
        server = make_server(
            "127.0.0.1", 0, adapter_name="fixture", max_concurrent_runs=1,
            run_audit_dir=tmp_path / "x01", x02_run_audit_dir=tmp_path / "x02",
        )
    except PermissionError:
        pytest.skip("local sockets are disabled by this test sandbox")
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    assert server.RequestHandlerClass.execution_slots.acquire(blocking=False)
    try:
        connection = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=5)
        try:
            connection.request(
                "POST", "/x02/v0.4.1/preview", body=b"not-read",
                headers={"Content-Type": "multipart/form-data; boundary=busy-test"},
            )
            response = connection.getresponse()
            payload = json.loads(response.read())
            assert response.status == 429
            assert response.getheader("Retry-After") == "1"
            assert payload == {"error": "algorithm_busy", "retryAfterSeconds": 1}
            assert not (tmp_path / "x02").exists()
        finally:
            connection.close()
    finally:
        server.RequestHandlerClass.execution_slots.release()
        server.shutdown()
        server.server_close()
        thread.join(timeout=5)


@pytest.mark.parametrize("value", [0, 65])
def test_algorithm_concurrency_configuration_is_bounded(value):
    with pytest.raises(ValueError, match="between 1 and 64"):
        make_server("127.0.0.1", 0, adapter_name="fixture", max_concurrent_runs=value)
