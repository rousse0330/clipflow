# ClipFlow — App móvil de clipping (iOS y Android)

**ClipFlow** es una solución completa para crear clips de video a partir de enlaces de YouTube desde el celular (**iOS y Android** con Flutter), respaldada por un backend real en **FastAPI + yt-dlp + ffmpeg**.

## Características principales

- **Entrada rápida por enlace**: Pega enlaces de `youtube.com/watch`, `youtu.be`, `shorts` o `live` con validación instantánea, vista previa y lista de recientes.
- **Editor de clips táctil**:
  - Vista previa integrada de YouTube (carga perezosa con WebView).
  - Línea de tiempo dual (`Inicio` / `Fin`) con ajuste fino (`-5s`, `-1s`, `+1s`, `+5s`) y edición manual `MM:SS` / `HH:MM:SS`.
  - Selección rápida por **capítulos de YouTube** cuando el video los incluye.
  - **Cola por lote**: agrega múltiples recortes del mismo video y procésalos en un solo envío (`/api/clips/batch`).
- **Formatos listos para redes**:
  - `9:16` Vertical con **fondo difuminado** (ideal para TikTok, Reels y Shorts).
  - `9:16` Vertical con **recorte centrado**.
  - `16:9` Original.
  - `1:1` Cuadrado.
- **Biblioteca en vivo**: Seguimiento automático de progreso, reproductor MP4 integrado, guardar en galería (`gal`), compartir (`share_plus`) y eliminar clips.
- **Backend listo para producción**: Validación estricta de URLs, caché por video para lotes, limpieza automática de archivos temporales, autenticación opcional por `X-API-Key`, `Dockerfile` y `docker-compose.yml`.

## Estructura del proyecto

```text
clipflow/
├── backend/              # API FastAPI + yt-dlp + ffmpeg + pytest
├── mobile/               # App Flutter (iOS + Android)
├── .github/workflows/    # CI para compilar Android (APK/AAB) e iOS
├── STORE_CHECKLIST.md    # Guía para App Store y Google Play
└── README.md
```

## 1. Levantar el backend

Requisitos: Python 3.11+ y `ffmpeg` (o Docker).

### Opción A: Local (Python)

```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
uvicorn app.main:app --host 0.0.0.0 --port 8000 --reload
```

### Opción B: Docker

```bash
cd backend
cp .env.example .env
docker compose up -d --build
```

Comprueba el estado abriendo `http://localhost:8000/health` (o `http://localhost:8000/docs` para Swagger UI).

## 2. Ejecutar pruebas del backend

```bash
cd backend
.venv/bin/pytest -v
```

Las pruebas verifican la validación de URLs de YouTube, el recorte real con `ffmpeg` en los 4 formatos (`original`, `vertical_crop`, `vertical_blur`, `square`) y el ciclo completo de la API (autenticación, lote, descarga, vista previa y eliminación).

## 3. Ejecutar la app móvil (Android e iOS)

Requisitos: Flutter 3.50+ (con Android Studio / Xcode para iOS).

```bash
cd mobile
flutter pub get
flutter run
```

En la pestaña **Ajustes** de la app, indica la dirección de tu backend:
- **Emulador Android**: `http://10.0.2.2:8000`
- **Simulador iOS**: `http://127.0.0.1:8000`
- **Celular físico en la misma Wi-Fi**: `http://TU_IP_LOCAL:8000`
- **Producción**: `https://tu-servidor.com`

## 4. Publicar en Google Play y App Store

Consulta [STORE_CHECKLIST.md](STORE_CHECKLIST.md) para la firma de release, archivos `.aab` / `.ipa`, y las consideraciones importantes sobre las políticas de YouTube, Apple App Store y Google Play.
