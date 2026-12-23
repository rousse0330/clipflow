"""Unit and real-ffmpeg integration tests for the ClipFlow backend."""

from __future__ import annotations

import json
import subprocess
import time
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from app.main import create_app
from app.models import AspectRatioPreset, ClipStatus, QualityPreset
from app.service import ClipFlowError, build_ffmpeg_command, extract_youtube_id


@pytest.mark.parametrize(
    "raw_url,expected_id",
    [
        ("https://www.youtube.com/watch?v=dQw4w9WgXcQ", "dQw4w9WgXcQ"),
        ("https://youtu.be/dQw4w9WgXcQ?t=42", "dQw4w9WgXcQ"),
        ("https://m.youtube.com/shorts/abc123DEF45", "abc123DEF45"),
        ("https://www.youtube.com/live/xyz987_-ABC?feature=share", "xyz987_-ABC"),
        ("youtube.com/watch?v=dQw4w9WgXcQ", "dQw4w9WgXcQ"),
    ],
)
def test_extract_youtube_id_valid(raw_url: str, expected_id: str) -> None:
    vid, canonical = extract_youtube_id(raw_url)
    assert vid == expected_id
    assert canonical == f"https://www.youtube.com/watch?v={expected_id}"


@pytest.mark.parametrize(
    "bad_url",
    [
        "",
        "https://evil.example.com/watch?v=dQw4w9WgXcQ",
        "https://www.youtube.com/channel/UC123",
        "https://www.youtube.com/watch?v=short",
        "https://www.youtube.com/watch?v=dQw4w9WgXcQ;rm -rf /",
    ],
)
def test_extract_youtube_id_invalid(bad_url: str) -> None:
    with pytest.raises(ClipFlowError):
        extract_youtube_id(bad_url)


def _create_sample_video(path: Path) -> None:
    subprocess.run(
        [
            "ffmpeg",
            "-y",
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            "testsrc=duration=6:size=1280x720:rate=30",
            "-f",
            "lavfi",
            "-i",
            "sine=frequency=440:duration=6",
            "-c:v",
            "libx264",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
            str(path),
        ],
        check=True,
    )


def _probe_video(path: Path) -> tuple[int, int, float]:
    res = subprocess.run(
        [
            "ffprobe",
            "-v",
            "error",
            "-select_streams",
            "v:0",
            "-show_entries",
            "stream=width,height:format=duration",
            "-of",
            "json",
            str(path),
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    info = json.loads(res.stdout)
    stream = info["streams"][0]
    duration = float(info["format"]["duration"])
    return int(stream["width"]), int(stream["height"]), duration


@pytest.mark.parametrize(
    "aspect,expected_w,expected_h",
    [
        (AspectRatioPreset.ORIGINAL, 1280, 720),
        (AspectRatioPreset.VERTICAL_CROP, 720, 1280),
        (AspectRatioPreset.VERTICAL_BLUR, 720, 1280),
        (AspectRatioPreset.SQUARE, 720, 720),
    ],
)
def test_ffmpeg_clip_all_aspect_ratios(
    tmp_path: Path,
    aspect: AspectRatioPreset,
    expected_w: int,
    expected_h: int,
) -> None:
    src = tmp_path / "source.mp4"
    out = tmp_path / f"clip_{aspect.value}.mp4"
    _create_sample_video(src)

    cmd = build_ffmpeg_command(
        input_path=src,
        output_path=out,
        start_seconds=1.0,
        end_seconds=3.5,
        aspect_ratio=aspect,
        quality=QualityPreset.Q720,
    )
    subprocess.run(cmd, check=True)
    assert out.exists() and out.stat().st_size > 1000

    w, h, duration = _probe_video(out)
    assert (w, h) == (expected_w, expected_h)
    assert 2.2 <= duration <= 2.9


def test_api_end_to_end_clip_lifecycle(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    sample_video = tmp_path / "sample.mp4"
    _create_sample_video(sample_video)

    app = create_app(
        {
            "api_key": "secret-key",
            "data_dir": tmp_path / "data",
            "max_clip_seconds": 120,
            "retention_hours": 24,
            "max_concurrent_jobs": 2,
            "cors_origins": ["*"],
        }
    )

    monkeypatch.setattr(
        app.state.service,
        "_download_source",
        lambda _vid, _url, _quality: sample_video,
    )

    with TestClient(app) as client:
        # Health works without auth
        health = client.get("/health")
        assert health.status_code == 200
        assert health.json()["ffmpeg_available"] is True
        assert health.json()["auth_required"] is True

        # Protected endpoint rejects missing key
        assert client.get("/api/clips").status_code == 401

        headers = {"X-API-Key": "secret-key"}

        # Create batch of 2 clips
        resp = client.post(
            "/api/clips/batch",
            headers=headers,
            json={
                "url": "https://youtu.be/dQw4w9WgXcQ",
                "rights_confirmed": True,
                "clips": [
                    {
                        "title": "Intro vertical",
                        "start_seconds": 0.5,
                        "end_seconds": 2.5,
                        "aspect_ratio": "vertical_blur",
                        "quality": "480p",
                    },
                    {
                        "title": "Clip original",
                        "start_seconds": 2.0,
                        "end_seconds": 4.0,
                        "aspect_ratio": "original",
                        "quality": "720p",
                    },
                ],
            },
        )
        assert resp.status_code == 202
        jobs = resp.json()
        assert len(jobs) == 2

        # Wait for jobs to complete with real ffmpeg
        deadline = time.time() + 20
        completed_ids = set()
        while time.time() < deadline and len(completed_ids) < 2:
            for j in jobs:
                status_resp = client.get(f"/api/clips/{j['id']}", headers=headers)
                assert status_resp.status_code == 200
                body = status_resp.json()
                assert body["status"] != ClipStatus.FAILED.value, body.get("error_message")
                if body["status"] == ClipStatus.COMPLETED.value:
                    completed_ids.add(j["id"])
            if len(completed_ids) < 2:
                time.sleep(0.25)

        assert len(completed_ids) == 2

        # Download & preview work
        first_id = jobs[0]["id"]
        dl = client.get(f"/api/clips/{first_id}/download", headers=headers)
        assert dl.status_code == 200
        assert dl.headers["content-type"] == "video/mp4"
        assert len(dl.content) > 1000

        # Query token also works (handy for mobile video players)
        prev = client.get(f"/api/clips/{first_id}/preview?token=secret-key")
        assert prev.status_code == 200

        # Delete removes clip
        deleted = client.delete(f"/api/clips/{first_id}", headers=headers)
        assert deleted.status_code == 200
        assert client.get(f"/api/clips/{first_id}", headers=headers).status_code == 404


def test_pwa_routes_served(tmp_path: Path) -> None:
    app = create_app(
        {
            "api_key": "",
            "data_dir": tmp_path / "data",
            "max_clip_seconds": 120,
            "retention_hours": 24,
            "max_concurrent_jobs": 1,
            "cors_origins": ["*"],
        }
    )
    with TestClient(app) as client:
        index = client.get("/")
        assert index.status_code == 200
        assert "apple-mobile-web-app-capable" in index.text
        assert "ClipFlow" in index.text

        manifest = client.get("/manifest.webmanifest")
        assert manifest.status_code == 200
        assert "application/manifest+json" in manifest.headers["content-type"]
        assert manifest.json()["short_name"] == "ClipFlow"

        sw = client.get("/sw.js")
        assert sw.status_code == 200
        assert "clipflow-shell-v1" in sw.text

        assert client.get("/styles.css").status_code == 200
        assert client.get("/app.js").status_code == 200
        assert client.get("/icons/apple-touch-icon.png").status_code == 200
        assert client.get("/icons/icon-192.png").status_code == 200
        assert client.get("/icons/icon-512.png").status_code == 200
