# FIF IM Backend

FastAPI backend for the FIF IM MVP. It provides registration, login, profiles, friend requests, one-to-one conversations, message history, and `/ws` WebSocket messaging.

## Local Run

```bash
cd backend
python -m venv .venv
. .venv/bin/activate
pip install -r requirements-dev.txt
pip install -e .
cp .env.example .env
python scripts/migrate.py
uvicorn fif_im.main:app --reload --host 0.0.0.0 --port 8000
```

Swagger UI: `http://127.0.0.1:8000/docs`

## Tests

```bash
cd backend
pytest
```
