#!/usr/bin/env bash
# Runs before Paperclip's own entrypoint. It fills in the public URL, lets
# Railway's healthcheck through the hostname guard, and creates the first admin
# before the server listens.
set -euo pipefail

log() { echo "[railway-entrypoint] $*"; }

if [ -z "${PAPERCLIP_PUBLIC_URL:-}" ] && [ -n "${RAILWAY_PUBLIC_DOMAIN:-}" ]; then
  export PAPERCLIP_PUBLIC_URL="https://$RAILWAY_PUBLIC_DOMAIN"
fi
if [ -z "${PAPERCLIP_PUBLIC_URL:-}" ]; then
  log "WARNING: PAPERCLIP_PUBLIC_URL is not set. Only localhost can open Paperclip."
fi

# Paperclip answers only hostnames it knows: localhost and the public URL's host.
# Railway's healthcheck sends this Host header.
export PAPERCLIP_ALLOWED_HOSTNAMES="${PAPERCLIP_ALLOWED_HOSTNAMES:+$PAPERCLIP_ALLOWED_HOSTNAMES,}healthcheck.railway.app"

for v in DATABASE_URL BETTER_AUTH_SECRET; do
  [ -n "${!v:-}" ] || log "WARNING: $v is not set. Paperclip will not work correctly without it."
done

log "Starting Paperclip $(cat /app/.paperclip-version 2>/dev/null || echo unknown) on port ${PORT:-8080}"

# Exit code 3 means no admin exists and none could be created. Close signup
# then, so no stranger can sign up and claim the instance.
if [ -n "${DATABASE_URL:-}" ]; then
  set +e
  (cd /app/server && gosu node env HOME=/tmp ./node_modules/.bin/tsx railway-seed-admin.ts)
  seed=$?
  set -e
  case "$seed" in
    0) ;;
    3) export PAPERCLIP_AUTH_DISABLE_SIGN_UP=true ;;
    *) log "Could not prepare the database (exit $seed)."; exit "$seed" ;;
  esac
fi

exec docker-entrypoint.sh "$@"
