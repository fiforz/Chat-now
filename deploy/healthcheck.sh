#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEPLOY_DIR="$ROOT_DIR/deploy"
ENV_FILE="$DEPLOY_DIR/.env"

if [ ! -f "$ENV_FILE" ]; then
  echo "[fif-im:health] missing $ENV_FILE"
  exit 1
fi

set -a
# shellcheck disable=SC1090
. "$ENV_FILE"
set +a

PROJECT_NAME="${PROJECT_NAME:-fif-im}"
BACKEND_PORT="${BACKEND_PORT:-8000}"
BIND_HOST="${BIND_HOST:-127.0.0.1}"
CHECK_HOST="${HEALTHCHECK_HOST:-$BIND_HOST}"
if [ "$CHECK_HOST" = "0.0.0.0" ]; then
  CHECK_HOST="127.0.0.1"
fi
BASE_URL="http://${CHECK_HOST}:${BACKEND_PORT}"

echo "[fif-im:health] checking backend API"
curl -fsS "$BASE_URL/health" >/dev/null

echo "[fif-im:health] checking database"
docker compose --env-file "$ENV_FILE" -p "$PROJECT_NAME" -f "$DEPLOY_DIR/docker-compose.yml" \
  exec -T postgres pg_isready -U "$POSTGRES_USER" -d "$POSTGRES_DB" >/dev/null

echo "[fif-im:health] checking redis"
docker compose --env-file "$ENV_FILE" -p "$PROJECT_NAME" -f "$DEPLOY_DIR/docker-compose.yml" \
  exec -T redis redis-cli ping | grep -q PONG

echo "[fif-im:health] checking websocket TCP reachability"
python3 - "$CHECK_HOST" "$BACKEND_PORT" <<'PY'
import socket
import sys

host = sys.argv[1]
port = int(sys.argv[2])
with socket.create_connection((host, port), timeout=3):
    pass
PY

if [ -n "${HEALTHCHECK_WS_TOKEN:-}" ]; then
  echo "[fif-im:health] checking authenticated websocket handshake"
  python3 - "$CHECK_HOST" "$BACKEND_PORT" "$HEALTHCHECK_WS_TOKEN" <<'PY'
import base64
import os
import socket
import sys

host, port, token = sys.argv[1], int(sys.argv[2]), sys.argv[3]
key = base64.b64encode(os.urandom(16)).decode()
request = (
    f"GET /ws?token={token} HTTP/1.1\r\n"
    f"Host: {host}:{port}\r\n"
    "Upgrade: websocket\r\n"
    "Connection: Upgrade\r\n"
    f"Sec-WebSocket-Key: {key}\r\n"
    "Sec-WebSocket-Version: 13\r\n\r\n"
)
with socket.create_connection((host, port), timeout=3) as sock:
    sock.sendall(request.encode())
    response = sock.recv(512).decode(errors="ignore")
if "101 Switching Protocols" not in response:
    raise SystemExit(response.splitlines()[0] if response else "no response")
PY
else
  echo "[fif-im:health] websocket auth handshake skipped; set HEALTHCHECK_WS_TOKEN to test /ws fully"
fi

echo "[fif-im:health] ok"
