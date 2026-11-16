"""Local real ffmpeg proof with synthetic media; never calls a cloud service."""
import argparse
import io
import json
import math
from pathlib import Path
import shutil
import struct
import subprocess
import wave

from fastapi import FastAPI
from fastapi.testclient import TestClient
from PIL import Image

from bff.routes import share_recap


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    share_recap.DATA = args.output / 'route-work'
    app = FastAPI()
    app.include_router(share_recap.router)
    app.dependency_overrides[share_recap.require_bearer] = lambda: None
    slides = []
    for index, color in enumerate(('red', 'green', 'blue')):
        stream = io.BytesIO()
        Image.new('RGB', (768, 1024), color).save(stream, 'JPEG')
        slides.append((f'slide_{index}', (f'{index}.jpg', stream.getvalue(), 'image/jpeg')))
    sound = io.BytesIO()
    with wave.open(sound, 'wb') as writer:
        writer.setparams((1, 2, 48000, 0, 'NONE', 'not compressed'))
        writer.writeframes(b''.join(struct.pack('<h', round(5000 * math.sin(2 * math.pi * 440 * i / 48000))) for i in range(96000)))
    response = TestClient(app).post('/v1/share/daily-recap/render',
        data={'slide_count': '3', 'fps': '24', 'slide_duration_sec': '10', 'audio_start_1': '0'},
        files=[*slides, ('audio_1', ('synthetic.wav', sound.getvalue(), 'audio/wav'))])
    assert response.status_code == 200, response.text[:200]
    video = args.output / 'synthetic-native-recap.mp4'
    video.write_bytes(response.content)
    probe = subprocess.run([shutil.which('ffprobe'), '-v', 'error', '-show_entries',
        'format=duration:stream=codec_type,width,height', '-of', 'json', str(video)], capture_output=True, text=True, check=True, timeout=20)
    measured = json.loads(probe.stdout)
    assert abs(float(measured['format']['duration']) - 30) < 0.5, measured
    assert any(row.get('codec_type') == 'video' and row.get('width') == 1080 and row.get('height') == 1920 for row in measured['streams'])
    assert any(row.get('codec_type') == 'audio' for row in measured['streams'])
    assert response.headers['X-Recap-Has-Audio'] == 'true'
    # The synthetic input belongs to slide 1 (seconds 10..12). Verify it is not
    # shifted to the start of the recap and is silent outside its actual length.
    decoded = subprocess.run([shutil.which('ffmpeg'), '-v', 'error', '-i', str(video), '-vn',
        '-ac', '1', '-ar', '8000', '-f', 's16le', '-'], capture_output=True, check=True, timeout=30).stdout
    samples = struct.unpack('<' + 'h' * (len(decoded) // 2), decoded)
    rms = lambda a, b: math.sqrt(sum(x*x for x in samples[a*8000:b*8000]) / ((b-a)*8000))
    assert rms(10, 11) > 500 and rms(0, 1) < 10 and rms(15, 16) < 10
    report = {'synthetic_inputs_only': True, 'real_ffmpeg_executed': True, 'cloud_called': False,
        'duration': measured['format']['duration'], 'streams': measured['streams'],
        'audio_only_in_matching_slide_verified': True, 'native_app_executed': False}
    (args.output / 'verification.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    print(json.dumps(report, ensure_ascii=False))


if __name__ == '__main__':
    main()
