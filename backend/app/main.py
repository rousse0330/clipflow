"""FastAPI entry point for the ClipFlow backend."""

from __future__ import annotations

import hmac
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Optional

from fastapi import Depends, FastAPI, Header, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse
from fastapi.staticfiles import StaticFiles

from .models import (
    BatchClipRequest,
    ClipJob,
    ClipStatus,
    CreateClipRequest,
    HealthResponse,
    VideoInfoRequest,
    VideoInfoResponse,
)
from .service import ClipFlowError, ClipService, check_tool_version, load_env_config
from .storage import JobStore


def create_app(config: Optional[dict] = None) -> FastAPI:
    cfg = config or load_env_config()
    store = JobStore(cfg["data_dir"])
    service = ClipService(
        store=store,
        max_clip_seconds=cfg["max_clip_seconds"],
        max_concurrent_jobs=cfg["max_concurrent_jobs"],
    )
    api_key: str = cfg["api_key"]

    @asynccontextmanager
    async def lifespan(_app: FastAPI):
        store.cleanup_expired(cfg["retention_hours"])
        yield
        service.shutdown()

    app = FastAPI(
        title="ClipFlow API",
        description="Backend para consultar metadata y recortar clips de YouTube (16:9, 9:16, 1:1) para la app móvil ClipFlow.",
        version="1.0.0",
        lifespan=lifespan,
    )

    app.state.store = store
    app.state.service = service
    app.state.config = cfg

    app.add_middleware(
        CORSMiddleware,
        allow_origins=cfg["cors_origins"] or ["*"],
        allow_credentials=False,
        allow_methods=["*"],
        allow_headers=["*"],
    )

    def verify_api_key(
        x_api_key: Optional[str] = Header(default=None, alias="X-API-Key"),
        token: Optional[str] = Query(default=None),
    ) -> None:
        if not api_key:
            return
        provided = x_api_key or token or ""
        if not hmac.compare_digest(provided, api_key):
            raise HTTPException(
                status_code=401,
                detail="Clave API inválida o faltante. Configúrala en Ajustes.",
            )

    @app.get("/health", response_model=HealthResponse, tags=["Sistema"])
    def health() -> HealthResponse:
        ff_ok, ff_ver = check_tool_version("ffmpeg", "-version")
        yt_ok, yt_ver = check_tool_version("yt-dlp", "--version")
        return HealthResponse(
            status="ok" if (ff_ok and yt_ok) else "degraded",
            ffmpeg_available=ff_ok,
            ffmpeg_version=ff_ver,
            yt_dlp_available=yt_ok,
            yt_dlp_version=yt_ver,
            max_clip_seconds=cfg["max_clip_seconds"],
            auth_required=bool(api_key),
        )

    @app.post(
        "/api/info",
        response_model=VideoInfoResponse,
        dependencies=[Depends(verify_api_key)],
        tags=["Videos"],
    )
    def video_info(payload: VideoInfoRequest) -> VideoInfoResponse:
        try:
            return service.fetch_video_info(payload.url)
        except ClipFlowError as exc:
            raise HTTPException(status_code=exc.status_code, detail=exc.message) from exc

    @app.post(
        "/api/clips",
        response_model=ClipJob,
        status_code=202,
        dependencies=[Depends(verify_api_key)],
        tags=["Clips"],
    )
    def create_clip(payload: CreateClipRequest) -> ClipJob:
        if not payload.rights_confirmed:
            raise HTTPException(
                status_code=400,
                detail="Debes confirmar que tienes derecho o permiso para recortar este contenido.",
            )
        try:
            return service.enqueue_clip(payload.url, payload)
        except ClipFlowError as exc:
            raise HTTPException(status_code=exc.status_code, detail=exc.message) from exc

    @app.post(
        "/api/clips/batch",
        response_model=list[ClipJob],
        status_code=202,
        dependencies=[Depends(verify_api_key)],
        tags=["Clips"],
    )
    def create_batch(payload: BatchClipRequest) -> list[ClipJob]:
        if not payload.rights_confirmed:
            raise HTTPException(
                status_code=400,
                detail="Debes confirmar que tienes derecho o permiso para recortar este contenido.",
            )
        try:
            return service.enqueue_batch(payload.url, payload.clips)
        except ClipFlowError as exc:
            raise HTTPException(status_code=exc.status_code, detail=exc.message) from exc

    @app.get(
        "/api/clips",
        response_model=list[ClipJob],
        dependencies=[Depends(verify_api_key)],
        tags=["Clips"],
    )
    def list_clips() -> list[ClipJob]:
        return store.list_jobs()

    @app.get(
        "/api/clips/{job_id}",
        response_model=ClipJob,
        dependencies=[Depends(verify_api_key)],
        tags=["Clips"],
    )
    def get_clip(job_id: str) -> ClipJob:
        job = store.get(job_id)
        if job is None:
            raise HTTPException(status_code=404, detail="Clip no encontrado.")
        return job

    def _resolve_completed_file(job_id: str):
        job = store.get(job_id)
        if job is None:
            raise HTTPException(status_code=404, detail="Clip no encontrado.")
        if job.status != ClipStatus.COMPLETED:
            raise HTTPException(status_code=409, detail="El clip aún no está listo.")
        path = store.clip_path(job_id)
        if not path.exists():
            raise HTTPException(status_code=404, detail="El archivo del clip ya no existe.")
        return job, path

    @app.get(
        "/api/clips/{job_id}/download",
        dependencies=[Depends(verify_api_key)],
        tags=["Clips"],
    )
    def download_clip(job_id: str) -> FileResponse:
        job, path = _resolve_completed_file(job_id)
        safe_name = "".join(c if c.isalnum() or c in "-_" else "_" for c in job.title).strip("_") or f"clip_{job.id}"
        return FileResponse(
            path=path,
            media_type="video/mp4",
            filename=f"{safe_name[:60]}.mp4",
        )

    @app.get(
        "/api/clips/{job_id}/preview",
        dependencies=[Depends(verify_api_key)],
        tags=["Clips"],
    )
    def preview_clip(job_id: str) -> FileResponse:
        _, path = _resolve_completed_file(job_id)
        return FileResponse(path=path, media_type="video/mp4")

    @app.delete(
        "/api/clips/{job_id}",
        dependencies=[Depends(verify_api_key)],
        tags=["Clips"],
    )
    def delete_clip(job_id: str) -> dict:
        if not store.delete(job_id):
            raise HTTPException(status_code=404, detail="Clip no encontrado.")
        return {"deleted": True, "id": job_id}

    web_dir = Path(__file__).parent / "web"
    if web_dir.exists():
        @app.get("/", include_in_schema=False)
        def pwa_index() -> FileResponse:
            return FileResponse(web_dir / "index.html", media_type="text/html")

        @app.get("/manifest.webmanifest", include_in_schema=False)
        def pwa_manifest() -> FileResponse:
            return FileResponse(
                web_dir / "manifest.webmanifest",
                media_type="application/manifest+json",
            )

        @app.get("/sw.js", include_in_schema=False)
        def pwa_sw() -> FileResponse:
            return FileResponse(
                web_dir / "sw.js",
                media_type="application/javascript",
                headers={
                    "Cache-Control": "no-cache",
                    "Service-Worker-Allowed": "/",
                },
            )

        @app.get("/styles.css", include_in_schema=False)
        def pwa_css() -> FileResponse:
            return FileResponse(web_dir / "styles.css", media_type="text/css")

        @app.get("/app.js", include_in_schema=False)
        def pwa_js() -> FileResponse:
            return FileResponse(web_dir / "app.js", media_type="application/javascript")

        icons_dir = web_dir / "icons"
        if icons_dir.exists():
            app.mount("/icons", StaticFiles(directory=icons_dir), name="pwa-icons")

    return app


app = create_app()
