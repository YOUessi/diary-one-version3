"""Single-job limits for the explicitly selected algorithm contract."""
import os


ALGORITHM_CONTRACT_MODE = os.environ.get("ALGORITHM_CONTRACT_MODE", "native_v08").strip().lower()
if ALGORITHM_CONTRACT_MODE not in {"direct_vlm", "native_v08"}:
    raise ValueError("ALGORITHM_CONTRACT_MODE must be direct_vlm or native_v08")

MAX_ASSETS = 240
MAX_FRAMES = 250 if ALGORITHM_CONTRACT_MODE == "direct_vlm" else 512
MAX_WINDOWS = 320
MAX_FEATURE_BYTES = 8 * 1024 * 1024
MAX_EVIDENCE_BYTES = (35 if ALGORITHM_CONTRACT_MODE == "direct_vlm" else 112) * 1024 * 1024
MAX_REQUEST_BYTES = (64 if ALGORITHM_CONTRACT_MODE == "direct_vlm" else 128) * 1024 * 1024
MAX_CHECKPOINT_BYTES = 16 * 1024 * 1024


def public_limits():
    return dict(version='NATIVE_SINGLE_JOB_V2', max_assets=MAX_ASSETS,
                max_frames=MAX_FRAMES, max_windows=MAX_WINDOWS,
                max_feature_bytes=MAX_FEATURE_BYTES, max_request_bytes=MAX_REQUEST_BYTES)


def supports_capacity(value, required=None):
    """Validate advertised capacity without accepting booleans as integers."""
    required = public_limits() if required is None else required
    return (isinstance(value, dict) and value.get('version') == 'NATIVE_SINGLE_JOB_V2' and
            all(type(value.get(key)) is int and value[key] >= count
                for key, count in required.items() if key != 'version'))
