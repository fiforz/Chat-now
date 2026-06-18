#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEPLOY_DIR="$ROOT_DIR/deploy"
ENV_FILE="$DEPLOY_DIR/.env"

if [ ! -f "$ENV_FILE" ]; then
  echo "[fif-im:backup] missing $ENV_FILE"
  exit 1
fi

set -a
# shellcheck disable=SC1090
. "$ENV_FILE"
set +a

PROJECT_NAME="${PROJECT_NAME:-fif-im}"
BACKUP_DIR="$ROOT_DIR/backups/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BACKUP_DIR"

echo "[fif-im:backup] backing up database"
docker compose --env-file "$ENV_FILE" -p "$PROJECT_NAME" -f "$DEPLOY_DIR/docker-compose.yml" \
  exec -T postgres pg_dump -U "$POSTGRES_USER" "$POSTGRES_DB" > "$BACKUP_DIR/postgres.sql"

echo "[fif-im:backup] backing up uploads volume"
docker run --rm \
  -v "${PROJECT_NAME}_uploads:/data:ro" \
  -v "$BACKUP_DIR:/backup" \
  alpine:3.20 \
  tar czf /backup/uploads.tar.gz -C /data .

echo "[fif-im:backup] backup path: $BACKUP_DIR"
echo "[fif-im:backup] restore database: cat $BACKUP_DIR/postgres.sql | sudo docker compose --env-file $ENV_FILE -p $PROJECT_NAME -f $DEPLOY_DIR/docker-compose.yml exec -T postgres psql -U $POSTGRES_USER $POSTGRES_DB"
echo "[fif-im:backup] restore uploads: sudo docker run --rm -v ${PROJECT_NAME}_uploads:/data -v $BACKUP_DIR:/backup alpine:3.20 sh -c 'cd /data && tar xzf /backup/uploads.tar.gz'"
