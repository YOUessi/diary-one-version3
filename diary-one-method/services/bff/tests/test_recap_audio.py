from __future__ import annotations

import array
import math
import json
from pathlib import Path
import shutil
import subprocess

from PIL import Image
import pytest

from shared import recap_render
from shared.recap_audio import mux_original_audio


@pytest.mark.skipif(not shutil.which('ffmpeg') or not shutil.which('ffprobe'), reason='requires real ffmpeg/ffprobe')
def test_real_sound_only_plays_in_its_own_slide(tmp_path: Path, monkeypatch):
    monkeypatch.setattr(recap_render, 'RECAP_WIDTH', 128)
    monkeypatch.setattr(recap_render, 'RECAP_HEIGHT', 224)
    slide = tmp_path / 'slide.jpg'
    Image.new('RGB', (160, 90), 'blue').save(slide)
    video, sound = tmp_path / 'recap.mp4', tmp_path / 'source.wav'
    subprocess.run([shutil.which('ffmpeg'), '-y', '-v', 'error', '-f', 'lavfi', '-i',
        'sine=frequency=880:duration=1.5', str(sound)], check=True, timeout=30)
    recap_render.render_slideshow_mp4([slide, slide], video, fps=8, slide_duration_sec=1, crossfade_sec=0)
    probe = subprocess.run([shutil.which('ffprobe'), '-v', 'error', '-show_entries', 'format=duration',
        '-of', 'json', str(video)], capture_output=True, text=True, check=True, timeout=20)
    assert abs(float(json.loads(probe.stdout)['format']['duration']) - 2) < .15
    assert mux_original_audio(video, [(1, sound, .25)], count=2, duration=1)
    decoded = subprocess.run([shutil.which('ffmpeg'), '-v', 'error', '-i', str(video),
        '-vn', '-f', 's16le', '-ac', '1', '-ar', '8000', '-'], capture_output=True, check=True, timeout=30)
    samples = array.array('h', decoded.stdout)
    rms = lambda start, end: math.sqrt(sum(v*v for v in samples[start:end]) / (end-start))
    assert rms(1600, 6400) < 10  # photo slide is silent
    assert rms(9600, 14400) > 500  # matching video slide has actual source sound
    assert 15800 <= len(samples) <= 16600
    assert not mux_original_audio(video, [], count=2, duration=1)


@pytest.mark.skipif(not shutil.which('ffmpeg') or not shutil.which('ffprobe'), reason='requires real ffmpeg/ffprobe')
def test_source_without_audio_never_claims_audio(tmp_path: Path):
    video = tmp_path / 'silent.mp4'
    subprocess.run([shutil.which('ffmpeg'), '-y', '-v', 'error', '-f', 'lavfi', '-i',
        'color=black:s=128x224:d=1', '-an', str(video)], check=True, timeout=30)
    assert not mux_original_audio(video, [(0, video, 0)], count=1, duration=1)


@pytest.mark.skipif(not shutil.which('ffmpeg') or not shutil.which('ffprobe'), reason='requires real ffmpeg/ffprobe')
def test_thirty_slide_sequence_has_real_thirty_second_timeline(tmp_path, monkeypatch):
    monkeypatch.setattr(recap_render, 'RECAP_WIDTH', 128)
    monkeypatch.setattr(recap_render, 'RECAP_HEIGHT', 224)
    slide = tmp_path / 'source.jpg'
    Image.new('RGB', (128, 224), 'green').save(slide)
    output = tmp_path / 'thirty.mp4'
    recap_render.render_slideshow_mp4([slide] * 30, output, fps=24, slide_duration_sec=1, crossfade_sec=0)
    probe = subprocess.run([shutil.which('ffprobe'), '-v', 'error', '-show_entries', 'format=duration',
        '-of', 'json', str(output)], capture_output=True, text=True, check=True, timeout=20)
    assert abs(float(json.loads(probe.stdout)['format']['duration']) - 30) < .15
