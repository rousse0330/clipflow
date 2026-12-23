@echo off
cd /d "%~dp0backend"

if not exist ".venv" (
    python -m venv .venv
    .venv\Scripts\pip install --upgrade pip
    .venv\Scripts\pip install -r requirements.txt
)

if not exist ".env" (
    if exist ".env.example" copy .env.example .env
)

echo Iniciando ClipFlow API en http://0.0.0.0:8000 ...
echo Salud del servidor: http://localhost:8000/health
echo Documentacion interactiva: http://localhost:8000/docs
.venv\Scripts\uvicorn app.main:app --host 0.0.0.0 --port 8000
