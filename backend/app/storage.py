"""Thread-safe JSON-backed storage for ClipFlow clip jobs and files."""

from __future__ import annotations

import json
import threading
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Optional

from .models import ClipJob, ClipStatus


class JobStore:
    def __init__(self, data_dir: Path) -> None:
        self.data_dir = data_dir
        self.clips_dir = data_dir / "clips"
        self.cache_dir = data_dir / "cache"
        self.registry_path = data_dir / "jobs.json"
        self._lock = threading.RLock()
        self._jobs: dict[str, ClipJob] = {}

        self.clips_dir.mkdir(parents=True, exist_ok=True)
        self.cache_dir.mkdir(parents=True, exist_ok=True)
        self._load()

    def _load(self) -> None:
        if not self.registry_path.exists():
            return
        try:
            raw = json.loads(self.registry_path.read_text(encoding="utf-8"))
            for item in raw:
                job = ClipJob.model_validate(item)
                # Jobs left mid-flight when process stopped cannot resume cleanly.
                if job.status in (ClipStatus.QUEUED, ClipStatus.DOWNLOADING, ClipStatus.PROCESSING):
                    job.status = ClipStatus.FAILED
                    job.status_message = "Interrumpido al reiniciar el servidor"
                    job.error_message = "El servidor se reinició mientras se procesaba el clip."
                self._jobs[job.id] = job
        except (OSError, ValueError):
            self._jobs = {}

    def _save(self) -> None:
        payload = [job.model_dump(mode="json") for job in self.list_jobs()]
        tmp_path = self.registry_path.with_suffix(".tmp")
        tmp_path.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
        tmp_path.replace(self.registry_path)

    def clip_path(self, job_id: str) -> Path:
        return self.clips_dir / f"{job_id}.mp4"

    def add(self, job: ClipJob) -> ClipJob:
        with self._lock:
            self._jobs[job.id] = job
            self._save()
            return job

    def get(self, job_id: str) -> Optional[ClipJob]:
        with self._lock:
            job = self._jobs.get(job_id)
            return job.model_copy(deep=True) if job else None

    def list_jobs(self) -> list[ClipJob]:
        with self._lock:
            jobs = sorted(self._jobs.values(), key=lambda j: j.created_at, reverse=True)
            return [job.model_copy(deep=True) for job in jobs]

    def update(self, job_id: str, **changes) -> Optional[ClipJob]:
        with self._lock:
            job = self._jobs.get(job_id)
            if job is None:
                return None
            changes["updated_at"] = datetime.now(timezone.utc)
            updated = job.model_copy(update=changes)
            self._jobs[job_id] = updated
            self._save()
            return updated.model_copy(deep=True)

    def delete(self, job_id: str) -> bool:
        with self._lock:
            job = self._jobs.pop(job_id, None)
            if job is None:
                return False
            path = self.clip_path(job_id)
            if path.exists():
                path.unlink(missing_ok=True)
            self._save()
            return True

    def cleanup_expired(self, retention_hours: int) -> int:
        cutoff = datetime.now(timezone.utc) - timedelta(hours=retention_hours)
        removed = 0
        with self._lock:
            expired_ids = [
                job_id
                for job_id, job in self._jobs.items()
                if job.updated_at < cutoff
                and job.status in (ClipStatus.COMPLETED, ClipStatus.FAILED)
            ]
            for job_id in expired_ids:
                self._jobs.pop(job_id, None)
                self.clip_path(job_id).unlink(missing_ok=True)
                removed += 1
            if removed:
                self._save()

        # Remove stale cached downloads older than retention window
        cutoff_ts = cutoff.timestamp()
        for cached in self.cache_dir.glob("*"):
            if cached.is_file() and cached.stat().st_mtime < cutoff_ts:
                cached.unlink(missing_ok=True)

        return removed
