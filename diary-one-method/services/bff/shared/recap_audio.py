"""Original sound stays inside the corresponding slide's time slot."""
from __future__ import annotations

import json
import math
import shutil
import subprocess
from pathlib import Path
from shared.share_inputs import bounded_field

MAX_AUDIO_BYTES = 64 * 1024 * 1024


async def read_audio_uploads(form, work: Path, count: int) -> list[tuple[int, Path, float]]:
    clips = []
    total = 0
    for index in range(count):
        part = form.get(f"audio_{index}")
        if part is None:
            continue
        if not hasattr(part, "read"):
            raise ValueError("invalid_audio_upload")
        data = await part.read(MAX_AUDIO_BYTES + 1)
        total += len(data)
        if not data or total > MAX_AUDIO_BYTES:
            raise ValueError("audio_upload_too_large_or_empty")
        try:
            start = float((await bounded_field(form.get(f"audio_start_{index}"), 64)).decode("utf-8") or "0")
        except (TypeError, ValueError, UnicodeError) as exc:
            raise ValueError("invalid_audio_start") from exc
        if not math.isfinite(start) or start < 0 or start > 86400:
            raise ValueError("invalid_audio_start")
        path = work / f"audio_{index}.media"
        path.write_bytes(data)
        clips.append((index, path, start))
    return clips


def mux_original_audio(video: Path, clips: list[tuple[int, Path, float]], *, count: int, duration: float) -> bool:
    if not clips:
        return False
    ffmpeg, ffprobe = shutil.which("ffmpeg"), shutil.which("ffprobe")
    if not ffmpeg or not ffprobe:
        raise RuntimeError("audio_tools_not_installed")
    usable = []
    for index, path, start in clips:
        probe = subprocess.run([ffprobe, "-v", "error", "-select_streams", "a:0",
            "-show_entries", "stream=index:format=duration", "-of", "json", str(path)],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=20)
        if probe.returncode:
            raise ValueError("invalid_audio_media")
        info = json.loads(probe.stdout)
        length = float(info.get("format", {}).get("duration", 0))
        if info.get("streams") and length > start:
            usable.append((index, path, start))
    if not usable:
        return False
    total = count * duration
    command = [ffmpeg, "-y", "-v", "error", "-i", str(video)]
    for _, path, start in usable:
        command += ["-ss", str(start), "-t", str(duration), "-i", str(path)]
    filters = [f"anullsrc=r=48000:cl=stereo,atrim=duration={total}[silence]"]
    for input_index, (slide_index, _, _) in enumerate(usable, 1):
        delay = round(slide_index * duration * 1000)
        filters.append(f"[{input_index}:a:0]atrim=duration={duration},asetpts=PTS-STARTPTS,"
            f"aresample=48000,aformat=channel_layouts=stereo,adelay={delay}|{delay}[a{input_index}]")
    inputs = "[silence]" + "".join(f"[a{i}]" for i in range(1, len(usable) + 1))
    filters.append(f"{inputs}amix=inputs={len(usable)+1}:duration=first:normalize=0[out]")
    output = video.with_name("with_audio.mp4")
    command += ["-filter_complex", ";".join(filters), "-map", "0:v:0", "-map", "[out]",
        "-c:v", "copy", "-c:a", "aac", "-t", str(total), "-movflags", "+faststart", str(output)]
    result = subprocess.run(command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                            timeout=180)
    if result.returncode:
        raise RuntimeError("recap_audio_mux_failed")
    output.replace(video)
    return True
