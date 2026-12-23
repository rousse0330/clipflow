#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/backend"

if [ ! -d ".venv" ]; then
  python3 -m venv .venv
  .venv/bin/pip install --upgrade pip
  .venv/bin/pip install -r requirements.txt
fi

if [ ! -f ".env" ] && [ -f ".env.example" ]; then
  cp .env.example .env
fi

echo "Iniciando ClipFlow API en http://0.0.0.0:8000 ..."
echo "Salud del servidor: http://localhost:8000/health"
echo "Documentación interactiva: http://localhost:8000/docs"
exec .venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8000
