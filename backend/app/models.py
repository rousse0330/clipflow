"""Pydantic schemas and domain enums for ClipFlow."""

from __future__ import annotations

from datetime import datetime
from enum import Enum
from typing import Optional

from pydantic import BaseModel, Field, field_validator


class AspectRatioPreset(str, Enum):
    ORIGINAL = "original"
    VERTICAL_CROP = "vertical_crop"
    VERTICAL_BLUR = "vertical_blur"
    SQUARE = "square"


class QualityPreset(str, Enum):
    Q480 = "480p"
    Q720 = "720p"
    Q1080 = "1080p"


class ClipStatus(str, Enum):
    QUEUED = "queued"
    DOWNLOADING = "downloading"
    PROCESSING = "processing"
    COMPLETED = "completed"
    FAILED = "failed"


class ChapterInfo(BaseModel):
    title: str
    start_seconds: float
    end_seconds: float


class VideoInfoRequest(BaseModel):
    url: str = Field(..., min_length=10, max_length=500)


class VideoInfoResponse(BaseModel):
    video_id: str
    url: str
    title: str
    channel: str
    duration_seconds: float
    thumbnail_url: Optional[str] = None
    chapters: list[ChapterInfo] = Field(default_factory=list)
    available_qualities: list[str] = Field(default_factory=lambda: ["480p", "720p", "1080p"])


class ClipSegment(BaseModel):
    title: Optional[str] = Field(default=None, max_length=120)
    start_seconds: float = Field(..., ge=0)
    end_seconds: float = Field(..., gt=0)
    aspect_ratio: AspectRatioPreset = AspectRatioPreset.VERTICAL_BLUR
    quality: QualityPreset = QualityPreset.Q720

    @field_validator("end_seconds")
    @classmethod
    def validate_range(cls, end: float, info) -> float:
        start = info.data.get("start_seconds")
        if start is not None and end <= start:
            raise ValueError("El tiempo final debe ser mayor que el inicial.")
        return end


class CreateClipRequest(ClipSegment):
    url: str = Field(..., min_length=10, max_length=500)
    rights_confirmed: bool = Field(
        default=True,
        description="Confirmación del usuario de que tiene permiso para recortar el contenido.",
    )


class BatchClipRequest(BaseModel):
    url: str = Field(..., min_length=10, max_length=500)
    clips: list[ClipSegment] = Field(..., min_length=1, max_length=15)
    rights_confirmed: bool = True


class ClipJob(BaseModel):
    id: str
    video_id: str
    url: str
    title: str
    start_seconds: float
    end_seconds: float
    duration_seconds: float
    aspect_ratio: AspectRatioPreset
    quality: QualityPreset
    status: ClipStatus = ClipStatus.QUEUED
    progress: float = Field(default=0.0, ge=0.0, le=100.0)
    status_message: str = "En cola..."
    error_message: Optional[str] = None
    file_size_bytes: Optional[int] = None
    thumbnail_url: Optional[str] = None
    created_at: datetime
    updated_at: datetime
    download_url: Optional[str] = None
    preview_url: Optional[str] = None


class HealthResponse(BaseModel):
    status: str
    ffmpeg_available: bool
    ffmpeg_version: Optional[str] = None
    yt_dlp_available: bool
    yt_dlp_version: Optional[str] = None
    max_clip_seconds: int
    auth_required: bool
