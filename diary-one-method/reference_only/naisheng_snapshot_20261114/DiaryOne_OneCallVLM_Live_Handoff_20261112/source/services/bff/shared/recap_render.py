"""Daily Recap — slideshow MP4 via ffmpeg (9:16, Ken Burns + crossfade)."""
from __future__ import annotations

import shutil
import subprocess
import uuid
from pathlib import Path

RECAP_WIDTH = 1080
RECAP_HEIGHT = 1920
VIDEO_MAXRATE = "6M"
VIDEO_BUFSIZE = "12M"


def _video_encoding_args() -> list[str]:
    # 6 Mbit/s keeps the longest accepted 80-second render below the public
    # 64 MiB response cap while retaining a useful 1080x1920 quality ceiling.
    return ["-c:v", "libx264", "-preset", "veryfast", "-crf", "23",
            "-maxrate", VIDEO_MAXRATE, "-bufsize", VIDEO_BUFSIZE,
            "-pix_fmt", "yuv420p"]


def ffmpeg_available() -> bool:
    return shutil.which("ffmpeg") is not None


def _slide_filter(index: int, fps: int, frames: int) -> str:
    w, h = RECAP_WIDTH, RECAP_HEIGHT
    return (
        f"[{index}:v]scale={w}:{h}:force_original_aspect_ratio=decrease,"
        f"pad={w}:{h}:(ow-iw)/2:(oh-ih)/2:color=black,"
        f"zoompan=z='min(zoom+0.00035,1.06)':x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)'"
        f":d={frames}:s={w}x{h}:fps={fps},trim=duration={frames/fps:.6f},"
        f"setpts=PTS-STARTPTS,format=yuv420p[v{index}]"
    )


def _render_simple_slideshow(
    ffmpeg: str,
    slide_paths: list[Path],
    output_path: Path,
    *,
    fps: int,
    slide_duration_sec: float,
) -> None:
    work = output_path.parent / f"_recap_simple_{uuid.uuid4().hex}"
    work.mkdir(parents=True, exist_ok=True)
    try:
        for i, src in enumerate(slide_paths):
            dest = work / f"slide_{i:03d}.jpg"
            dest.write_bytes(src.read_bytes())
        framerate = 1.0 / slide_duration_sec
        vf = (
            f"scale={RECAP_WIDTH}:{RECAP_HEIGHT}:force_original_aspect_ratio=decrease,"
            f"pad={RECAP_WIDTH}:{RECAP_HEIGHT}:(ow-iw)/2:(oh-ih)/2:color=black,fps={fps}"
        )
        cmd = [
            ffmpeg,
            "-y",
            "-hide_banner",
            "-loglevel",
            "error",
            "-framerate",
            str(framerate),
            "-start_number",
            "0",
            "-i",
            str(work / "slide_%03d.jpg"),
            "-vf",
            vf,
            *_video_encoding_args(),
            "-movflags",
            "+faststart",
            str(output_path),
        ]
        proc = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                              timeout=120)
        if proc.returncode != 0:
            raise RuntimeError("ffmpeg_failed")
    finally:
        shutil.rmtree(work, ignore_errors=True)


def render_slideshow_mp4(
    slide_paths: list[Path],
    output_path: Path,
    *,
    fps: int = 24,
    slide_duration_sec: float = 2.5,
    crossfade_sec: float = 0.45,
) -> None:
    if not slide_paths:
        raise ValueError("no_slides")
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        raise RuntimeError("ffmpeg_not_installed")

    n = len(slide_paths)
    fps = max(1, min(int(fps), 60))
    slide_duration_sec = max(0.8, min(float(slide_duration_sec), 10.0))
    crossfade_sec = max(0.0, min(float(crossfade_sec), slide_duration_sec * 0.4))
    frames = max(1, int(round(slide_duration_sec * fps)))
    fade = max(0.0, crossfade_sec)

    # A single image-sequence decoder avoids thirty simultaneous full-HD
    # zoompan inputs. Original audio is still muxed against the same slots.
    if n > 8 and fade == 0:
        _render_simple_slideshow(ffmpeg, slide_paths, output_path,
            fps=fps, slide_duration_sec=slide_duration_sec)
        return

    work = output_path.parent / f"_recap_work_{uuid.uuid4().hex}"
    work.mkdir(parents=True, exist_ok=True)
    staged: list[Path] = []
    try:
        for i, src in enumerate(slide_paths):
            dest = work / f"slide_{i:03d}.jpg"
            dest.write_bytes(src.read_bytes())
            staged.append(dest)

        cmd: list[str] = [ffmpeg, "-y", "-hide_banner", "-loglevel", "error"]
        hold = slide_duration_sec + (fade if n > 1 else 0.0)
        for p in staged:
            cmd.extend(["-loop", "1", "-t", f"{hold:.3f}", "-i", str(p)])

        if n == 1:
            vf = _slide_filter(0, fps, frames).replace("[v0]", "[out]")
            cmd.extend(["-filter_complex", vf, "-map", "[out]"])
        elif fade == 0:
            parts = [_slide_filter(i, fps, frames) for i in range(n)]
            parts.append("".join(f"[v{i}]" for i in range(n)) + f"concat=n={n}:v=1:a=0[out]")
            cmd.extend(["-filter_complex", ";".join(parts), "-map", "[out]"])
        else:
            parts = [_slide_filter(i, fps, frames) for i in range(n)]
            chain = "v0"
            step = slide_duration_sec - fade
            for i in range(1, n):
                nxt = "out" if i == n - 1 else f"xf{i}"
                offset = step * i
                parts.append(
                    f"[{chain}][v{i}]xfade=transition=fade:duration={fade:.3f}:offset={offset:.3f}[{nxt}]"
                )
                chain = nxt
            cmd.extend(["-filter_complex", ";".join(parts), "-map", "[out]"])

        cmd.extend(
            [
                *_video_encoding_args(),
                "-movflags",
                "+faststart",
                str(output_path),
            ]
        )
        proc = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                              timeout=180)
        if proc.returncode != 0:
            raise RuntimeError("ffmpeg_failed")
    except RuntimeError:
        _render_simple_slideshow(
            ffmpeg,
            slide_paths,
            output_path,
            fps=fps,
            slide_duration_sec=slide_duration_sec,
        )
    finally:
        shutil.rmtree(work, ignore_errors=True)
