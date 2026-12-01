#!/usr/bin/env bash
set -euo pipefail

# --- preflight: check prerequisites before running ---
require() {
    if ! command -v "$1" >/dev/null 2>&1; then
        echo "error: '$1' is required but not installed" >&2
        exit 1
    fi
}

require docker
require sqlx

# --- configuration ---
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${ENV_FILE:-$PROJECT_ROOT/.env}"
MIGRATIONS_DIR="${MIGRATIONS_DIR:-$PROJECT_ROOT/migrations}"

DB_USER="${POSTGRES_USER:=postgres}"
DB_PASSWORD="${POSTGRES_PASSWORD:=password}"
DB_NAME="${POSTGRES_DB:=newsletter}"
DB_PORT="${POSTGRES_PORT:=5432}"
DB_HOST="${POSTGRES_HOST:=localhost}"
DATABASE_URL="postgres://${DB_USER}:${DB_PASSWORD}@${DB_HOST}:${DB_PORT}/${DB_NAME}"

CONTAINER_NAME="${POSTGRES_CONTAINER:=zero2prod-postgres}"
IMAGE="${POSTGRES_IMAGE:-postgres:17}"
VOLUME="${POSTGRES_VOLUME:-zero2prod-postgres-data}"

# --- launch (idempotent) ---
if docker container inspect "$CONTAINER_NAME" >/dev/null 2>&1; then
    if ! docker start "$CONTAINER_NAME" >/dev/null; then
        docker rm -f "$CONTAINER_NAME" >/dev/null 2>&1 || true
        echo "error: could not start ${CONTAINER_NAME} — is port ${DB_PORT} already in use?" >&2
        exit 1
    fi
else
    if ! docker run -d \
        --name "$CONTAINER_NAME" \
        -e POSTGRES_USER="$DB_USER" \
        -e POSTGRES_PASSWORD="$DB_PASSWORD" \
        -e POSTGRES_DB="$DB_NAME" \
        -p "127.0.0.1:${DB_PORT}:5432" \
        --health-cmd "pg_isready -U $DB_USER -d $DB_NAME" \
        --health-interval 2s \
        --health-timeout 2s \
        --health-retries 30 \
        -v "${VOLUME}:/var/lib/postgresql/data" \
        "$IMAGE" \
        -N 1000 >/dev/null; then
        docker rm -f "$CONTAINER_NAME" >/dev/null 2>&1 || true
        echo "error: could not start ${CONTAINER_NAME} — is port ${DB_PORT} already in use?" >&2
        exit 1
    fi
fi

# --- wait until it accepts connections ---
until docker exec "$CONTAINER_NAME" pg_isready -U "$DB_USER" -d "$DB_NAME" >/dev/null 2>&1; do
    sleep 0.5
done

# --- publish the connection string for sqlx and the app ---
printf 'DATABASE_URL=%s\n' "$DATABASE_URL" > "$ENV_FILE"

echo "postgres ready: ${DATABASE_URL}"
sqlx database setup -D "$DATABASE_URL" --source "$MIGRATIONS_DIR"
sqlx migrate info -D "$DATABASE_URL" --source "$MIGRATIONS_DIR"