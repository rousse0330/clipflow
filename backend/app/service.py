"""Core YouTube validation, metadata fetching, downloading, and ffmpeg clipping logic."""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import threading
import uuid
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from pathlib import Path
from typing import Optional
from urllib.parse import parse_qs, urlparse

from .models import (
    AspectRatioPreset,
    ChapterInfo,
    ClipJob,
    ClipSegment,
    ClipStatus,
    QualityPreset,
    VideoInfoResponse,
)
from .storage import JobStore

ALLOWED_YOUTUBE_HOSTS = {
    "youtube.com",
    "www.youtube.com",
    "m.youtube.com",
    "music.youtube.com",
    "youtu.be",
    "www.youtu.be",
}

VIDEO_ID_RE = re.compile(r"^[A-Za-z0-9_-]{11}$")


class ClipFlowError(Exception):
    """Domain error with user-facing message."""

    def __init__(self, message: str, status_code: int = 400) -> None:
        super().__init__(message)
        self.message = message
        self.status_code = status_code


def extract_youtube_id(raw_url: str) -> tuple[str, str]:
    """Validate URL belongs to YouTube and return (video_id, canonical_url)."""
    cleaned = raw_url.strip()
    if not cleaned:
        raise ClipFlowError("Pega un enlace válido de YouTube.")

    if not cleaned.startswith(("http://", "https://")):
        cleaned = f"https://{cleaned}"

    parsed = urlparse(cleaned)
    host = (parsed.hostname or "").lower()
    if host not in ALLOWED_YOUTUBE_HOSTS:
        raise ClipFlowError(
            "Solo se admiten enlaces oficiales de YouTube (youtube.com o youtu.be)."
        )

    video_id: Optional[str] = None
    if host in ("youtu.be", "www.youtu.be"):
        video_id = parsed.path.strip("/").split("/")[0]
    elif parsed.path == "/watch":
        video_id = parse_qs(parsed.query).get("v", [None])[0]
    else:
        parts = [p for p in parsed.path.split("/") if p]
        if len(parts) >= 2 and parts[0] in ("shorts", "live", "embed", "v"):
            video_id = parts[1]

    if not video_id or not VIDEO_ID_RE.match(video_id):
        raise ClipFlowError(
            "No pudimos identificar el ID del video. Verifica que el enlace sea de un video de YouTube."
        )

    return video_id, f"https://www.youtube.com/watch?v={video_id}"


def quality_height(quality: QualityPreset) -> int:
    return {
        QualityPreset.Q480: 480,
        QualityPreset.Q720: 720,
        QualityPreset.Q1080: 1080,
    }[quality]


def build_ffmpeg_command(
    input_path: Path,
    output_path: Path,
    start_seconds: float,
    end_seconds: float,
    aspect_ratio: AspectRatioPreset,
    quality: QualityPreset,
) -> list[str]:
    """Build a safe, mobile-compatible ffmpeg command (H.264/AAC/yuv420p/+faststart)."""
    duration = max(0.2, end_seconds - start_seconds)
    height = quality_height(quality)

    cmd = [
        "ffmpeg",
        "-y",
        "-hide_banner",
        "-loglevel",
        "error",
        "-ss",
        f"{start_seconds:.3f}",
        "-i",
        str(input_path),
        "-t",
        f"{duration:.3f}",
    ]

    if aspect_ratio == AspectRatioPreset.ORIGINAL:
        vf = f"scale=-2:'min({height},ih)',pad=ceil(iw/2)*2:ceil(ih/2)*2"
        cmd.extend(["-vf", vf])
    elif aspect_ratio == AspectRatioPreset.VERTICAL_CROP:
        target_w = 1080 if height == 1080 else (720 if height == 720 else 480)
        target_h = int(target_w * 16 / 9)
        target_h += target_h % 2
        vf = (
            f"scale={target_w}:{target_h}:force_original_aspect_ratio=increase,"
            f"crop={target_w}:{target_h},setsar=1"
        )
        cmd.extend(["-vf", vf])
    elif aspect_ratio == AspectRatioPreset.SQUARE:
        target_s = 1080 if height == 1080 else (720 if height == 720 else 480)
        vf = (
            f"scale={target_s}:{target_s}:force_original_aspect_ratio=increase,"
            f"crop={target_s}:{target_s},setsar=1"
        )
        cmd.extend(["-vf", vf])
    elif aspect_ratio == AspectRatioPreset.VERTICAL_BLUR:
        target_w = 1080 if height == 1080 else (720 if height == 720 else 480)
        target_h = int(target_w * 16 / 9)
        target_h += target_h % 2
        filter_complex = (
            f"[0:v]split=2[bg][fg];"
            f"[bg]scale={target_w}:{target_h}:force_original_aspect_ratio=increase,"
            f"crop={target_w}:{target_h},boxblur=20:10,eq=brightness=-0.08[bgblur];"
            f"[fg]scale={target_w}:{target_h}:force_original_aspect_ratio=decrease[fgfit];"
            f"[bgblur][fgfit]overlay=(W-w)/2:(H-h)/2,setsar=1[outv]"
        )
        cmd.extend(["-filter_complex", filter_complex, "-map", "[outv]", "-map", "0:a?"])

    cmd.extend(
        [
            "-c:v",
            "libx264",
            "-preset",
            "veryfast",
            "-crf",
            "23",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
            "-b:a",
            "128k",
            "-ac",
            "2",
            "-movflags",
            "+faststart",
            str(output_path),
        ]
    )
    return cmd


def resolve_binary(binary: str) -> Optional[str]:
    found = shutil.which(binary)
    if found:
        return found
    candidate = Path(sys.executable).parent / binary
    if candidate.exists() and os.access(candidate, os.X_OK):
        return str(candidate)
    return None


def check_tool_version(binary: str, flag: str = "--version") -> tuple[bool, Optional[str]]:
    resolved = resolve_binary(binary)
    if resolved is None:
        return False, None
    try:
        res = subprocess.run(
            [resolved, flag],
            capture_output=True,
            text=True,
            timeout=10,
            check=False,
        )
        output = (res.stdout or res.stderr).strip().splitlines()
        return res.returncode == 0, (output[0] if output else "available")
    except Exception:
        return False, None


class ClipService:
    def __init__(
        self,
        store: JobStore,
        max_clip_seconds: int = 600,
        max_concurrent_jobs: int = 2,
    ) -> None:
        self.store = store
        self.max_clip_seconds = max_clip_seconds
        self.executor = ThreadPoolExecutor(max_workers=max(1, max_concurrent_jobs))
        self._download_locks_guard = threading.Lock()
        self._download_locks: dict[str, threading.Lock] = {}

    def _get_download_lock(self, key: str) -> threading.Lock:
        with self._download_locks_guard:
            lock = self._download_locks.get(key)
            if lock is None:
                lock = threading.Lock()
                self._download_locks[key] = lock
            return lock

    def fetch_video_info(self, raw_url: str) -> VideoInfoResponse:
        video_id, canonical_url = extract_youtube_id(raw_url)
        yt_dlp = resolve_binary("yt-dlp")
        if yt_dlp is None:
            raise ClipFlowError(
                "yt-dlp no está instalado en el servidor.", status_code=503
            )

        cmd = [
            yt_dlp,
            "--no-playlist",
            "--dump-single-json",
            "--skip-download",
            "--no-warnings",
            "--",
            canonical_url,
        ]
        try:
            res = subprocess.run(
                cmd,
                capture_output=True,
                text=True,
                timeout=45,
                check=False,
            )
        except subprocess.TimeoutExpired as exc:
            raise ClipFlowError(
                "El servidor tardó demasiado en consultar YouTube. Intenta de nuevo.",
                status_code=504,
            ) from exc

        if res.returncode != 0:
            err = (res.stderr or "Error desconocido").strip().splitlines()[-1]
            raise ClipFlowError(f"No se pudo leer el video de YouTube: {err}", status_code=422)

        data = json.loads(res.stdout)
        duration = float(data.get("duration") or 0)
        if duration <= 0:
            raise ClipFlowError(
                "Este video no tiene duración disponible (por ejemplo, una transmisión en vivo activa).",
                status_code=422,
            )

        chapters: list[ChapterInfo] = []
        for ch in data.get("chapters") or []:
            start_s = float(ch.get("start_time") or 0)
            end_s = float(ch.get("end_time") or duration)
            if end_s > start_s:
                chapters.append(
                    ChapterInfo(
                        title=str(ch.get("title") or "Capítulo"),
                        start_seconds=round(start_s, 1),
                        end_seconds=round(end_s, 1),
                    )
                )

        heights = {
            int(f["height"])
            for f in (data.get("formats") or [])
            if f.get("height") and f.get("vcodec") != "none"
        }
        available = [q for q, h in (("480p", 480), ("720p", 720), ("1080p", 1080)) if any(vh >= h - 40 for vh in heights)]
        if not available:
            available = ["720p"]

        return VideoInfoResponse(
            video_id=video_id,
            url=canonical_url,
            title=str(data.get("title") or "Video de YouTube"),
            channel=str(data.get("uploader") or data.get("channel") or "Canal de YouTube"),
            duration_seconds=round(duration, 1),
            thumbnail_url=data.get("thumbnail") or f"https://i.ytimg.com/vi/{video_id}/hqdefault.jpg",
            chapters=chapters[:40],
            available_qualities=available,
        )

    def _validate_segment(self, segment: ClipSegment) -> None:
        clip_len = segment.end_seconds - segment.start_seconds
        if clip_len < 1.0:
            raise ClipFlowError("El clip debe durar al menos 1 segundo.")
        if clip_len > self.max_clip_seconds:
            raise ClipFlowError(
                f"El clip no puede superar {self.max_clip_seconds} segundos."
            )

    def enqueue_clip(self, raw_url: str, segment: ClipSegment) -> ClipJob:
        video_id, canonical_url = extract_youtube_id(raw_url)
        self._validate_segment(segment)

        job_id = uuid.uuid4().hex[:12]
        now = datetime.now(timezone.utc)
        title = (segment.title or "").strip() or f"Clip {video_id} ({int(segment.start_seconds)}s-{int(segment.end_seconds)}s)"
        job = ClipJob(
            id=job_id,
            video_id=video_id,
            url=canonical_url,
            title=title,
            start_seconds=round(segment.start_seconds, 2),
            end_seconds=round(segment.end_seconds, 2),
            duration_seconds=round(segment.end_seconds - segment.start_seconds, 2),
            aspect_ratio=segment.aspect_ratio,
            quality=segment.quality,
            status=ClipStatus.QUEUED,
            progress=5.0,
            status_message="En cola...",
            thumbnail_url=f"https://i.ytimg.com/vi/{video_id}/hqdefault.jpg",
            created_at=now,
            updated_at=now,
            download_url=f"/api/clips/{job_id}/download",
            preview_url=f"/api/clips/{job_id}/preview",
        )
        self.store.add(job)
        self.executor.submit(self._run_job, job_id)
        return job

    def enqueue_batch(self, raw_url: str, segments: list[ClipSegment]) -> list[ClipJob]:
        extract_youtube_id(raw_url)
        for segment in segments:
            self._validate_segment(segment)
        return [self.enqueue_clip(raw_url, seg) for seg in segments]

    def _download_source(self, video_id: str, canonical_url: str, quality: QualityPreset) -> Path:
        height = quality_height(quality)
        target = self.store.cache_dir / f"{video_id}_{height}.mp4"
        lock = self._get_download_lock(f"{video_id}_{height}")
        with lock:
            if target.exists() and target.stat().st_size > 10_000:
                return target

            tmp_template = str(self.store.cache_dir / f"{video_id}_{height}.%(ext)s")
            fmt = (
                f"bestvideo[height<={height}][ext=mp4]+bestaudio[ext=m4a]/"
                f"bestvideo[height<={height}]+bestaudio/"
                f"best[height<={height}][ext=mp4]/best[height<={height}]/best"
            )
            yt_dlp = resolve_binary("yt-dlp")
            if yt_dlp is None:
                raise RuntimeError("yt-dlp no está instalado en el servidor.")
            cmd = [
                yt_dlp,
                "--no-playlist",
                "--no-warnings",
                "--merge-output-format",
                "mp4",
                "-f",
                fmt,
                "-o",
                tmp_template,
                "--",
                canonical_url,
            ]
            res = subprocess.run(
                cmd,
                capture_output=True,
                text=True,
                timeout=300,
                check=False,
            )
            if res.returncode != 0 or not target.exists():
                err = (res.stderr or "Fallo la descarga").strip().splitlines()[-1]
                raise RuntimeError(f"Error al descargar el video: {err}")
            return target

    def _run_job(self, job_id: str) -> None:
        job = self.store.get(job_id)
        if job is None:
            return

        try:
            self.store.update(
                job_id,
                status=ClipStatus.DOWNLOADING,
                progress=20.0,
                status_message="Descargando video de origen...",
            )
            source_path = self._download_source(job.video_id, job.url, job.quality)

            self.store.update(
                job_id,
                status=ClipStatus.PROCESSING,
                progress=65.0,
                status_message="Recortando y adaptando formato...",
            )
            output_path = self.store.clip_path(job_id)
            cmd = build_ffmpeg_command(
                input_path=source_path,
                output_path=output_path,
                start_seconds=job.start_seconds,
                end_seconds=job.end_seconds,
                aspect_ratio=job.aspect_ratio,
                quality=job.quality,
            )
            res = subprocess.run(
                cmd,
                capture_output=True,
                text=True,
                timeout=300,
                check=False,
            )
            if res.returncode != 0 or not output_path.exists():
                err = (res.stderr or "ffmpeg devolvió un error").strip().splitlines()[-1]
                raise RuntimeError(f"Error al generar el clip: {err}")

            size = output_path.stat().st_size
            self.store.update(
                job_id,
                status=ClipStatus.COMPLETED,
                progress=100.0,
                status_message="Clip listo",
                file_size_bytes=size,
                error_message=None,
            )
        except Exception as exc:
            self.store.update(
                job_id,
                status=ClipStatus.FAILED,
                progress=0.0,
                status_message="No se pudo completar",
                error_message=str(exc),
            )

    def shutdown(self) -> None:
        self.executor.shutdown(wait=False, cancel_futures=True)


def load_env_config() -> dict:
    return {
        "api_key": os.getenv("CLIPFLOW_API_KEY", "").strip(),
        "data_dir": Path(os.getenv("CLIPFLOW_DATA_DIR", "./data")),
        "max_clip_seconds": int(os.getenv("CLIPFLOW_MAX_CLIP_SECONDS", "600")),
        "retention_hours": int(os.getenv("CLIPFLOW_RETENTION_HOURS", "24")),
        "max_concurrent_jobs": int(os.getenv("CLIPFLOW_MAX_CONCURRENT_JOBS", "2")),
        "cors_origins": [
            origin.strip()
            for origin in os.getenv("CLIPFLOW_CORS_ORIGINS", "*").split(",")
            if origin.strip()
        ],
    }
