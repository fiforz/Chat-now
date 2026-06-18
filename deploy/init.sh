#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEPLOY_DIR="$ROOT_DIR/deploy"
ENV_FILE="$DEPLOY_DIR/.env"
ENV_EXAMPLE="$DEPLOY_DIR/.env.example"

log() {
  printf '[fif-im:init] %s\n' "$*"
}

need_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    log "missing command: $1"
    return 1
  fi
}

check_port() {
  local port="$1"
  if command -v ss >/dev/null 2>&1; then
    ss -ltn "sport = :$port" | awk 'NR>1 {print}' | grep -q .
  elif command -v lsof >/dev/null 2>&1; then
    lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1
  else
    return 2
  fi
}

log "current user: $(whoami)"
log "project root: $ROOT_DIR"

need_command docker
if docker compose version >/dev/null 2>&1; then
  log "docker compose: $(docker compose version --short)"
elif command -v docker-compose >/dev/null 2>&1; then
  log "docker-compose: $(docker-compose --version)"
else
  log "missing docker compose"
  exit 1
fi

if [ ! -f "$ENV_FILE" ]; then
  cp "$ENV_EXAMPLE" "$ENV_FILE"
  log "created $ENV_FILE from example; edit secrets before production use"
else
  log "$ENV_FILE already exists; not overwriting"
fi

set -a
# shellcheck disable=SC1090
. "$ENV_FILE"
set +a

for port in "${BACKEND_PORT:-8000}" "${POSTGRES_PORT:-5432}" "${REDIS_PORT:-6379}"; do
  if check_port "$port"; then
    log "port $port is occupied; choose another value in deploy/.env before starting"
    exit 1
  fi
  log "port $port is free"
done

mkdir -p "$ROOT_DIR/backups"
log "created required local directories"
log "rollback: remove generated deploy/.env if it was just created, and remove $ROOT_DIR/backups if unused"
log "verify: docker compose --env-file deploy/.env -f deploy/docker-compose.yml config"

