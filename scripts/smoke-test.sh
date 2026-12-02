#!/usr/bin/env bash
# Builds the image, starts Paperclip with Postgres (docker-compose.yml) and checks
# what a template user depends on: the API needs a login, the generated admin can
# sign in, a stranger who signs up can't claim the instance or see companies, the
# admin can create a company, and everything survives a restart.
# Used locally and by CI. Needs docker, curl and openssl.
set -euo pipefail

cd "$(dirname "$0")/.."
PORT="${SMOKE_PORT:-39400}"
BASE="http://localhost:$PORT"
EMAIL=admin@example.com
export SMOKE_PORT="$PORT" SMOKE_ADMIN_EMAIL="$EMAIL"
export SMOKE_ADMIN_PASSWORD="smoke-$(openssl rand -hex 12)"
export SMOKE_AUTH_SECRET="$(openssl rand -hex 32)"
export SMOKE_SIGNING_SECRET="$(openssl rand -hex 32)"
WORK="$(mktemp -d)"
# Git Bash on Windows: native curl needs C:/ paths, docker needs unconverted paths.
if command -v cygpath >/dev/null; then WORK="$(cygpath -m "$WORK")" && export MSYS_NO_PATHCONV=1; fi

compose() { docker compose -p paperclip-smoke -f docker-compose.yml "$@"; }

cleanup() {
  compose down -v --remove-orphans >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

fail() {
  echo "FAIL: $*" >&2
  compose logs --tail 80 paperclip >&2 || true
  exit 1
}

start() {
  compose up -d >/dev/null 2>&1 || { compose logs --tail 60 >&2; fail "containers did not start"; }
  for _ in $(seq 1 240); do
    [ "$(status /api/health)" = 200 ] && return 0
    sleep 1
  done
  fail "server did not answer /api/health"
}

# Usage: status [curl options] <path>. Prints the HTTP status code; the body is in $WORK/body.
status() {
  local path="${!#}" opts=("${@:1:$#-1}")
  curl -s -o "$WORK/body" -w '%{http_code}' ${opts[@]+"${opts[@]}"} "$BASE$path" 2>/dev/null || true
}
# Usage: api <cookie jar> <method> <path> [json body]. Prints the HTTP status code.
api() {
  local jar="$1" method="$2" path="$3" body="${4:-}"
  local opts=(-b "$jar" -c "$jar" -X "$method" -H "Origin: $BASE" -H 'Accept: application/json')
  [ -n "$body" ] && opts+=(-H 'Content-Type: application/json' --data "$body")
  status "${opts[@]}" "$path"
}
sign_in() { api "$1" POST /api/auth/sign-in/email "{\"email\":\"$2\",\"password\":\"$3\"}"; }
server_user() {
  compose exec -T paperclip sh -c \
    'for p in /proc/[0-9]*; do [ "$(cat "$p/comm" 2>/dev/null)" = node ] && grep -qa dist-runtime "$p/cmdline" && stat -c %U "$p" && break; done'
}

ADMIN="$WORK/admin.jar"
STRANGER="$WORK/stranger.jar"

if [ -z "${SKIP_BUILD:-}" ]; then
  compose build paperclip
fi
compose down -v --remove-orphans >/dev/null 2>&1 || true

echo "== first boot"
start
echo "Paperclip $(compose exec -T paperclip cat /app/.paperclip-version)"
[ "$(server_user)" = node ] || fail "server is not running as the unprivileged user"
compose logs paperclip | grep -q "Created the admin user $EMAIL" || fail "the admin user was not created"
[ "$(status /)" = 200 ] && grep -qi '<html' "$WORK/body" || fail "the web app did not load"

echo "== the API needs a login"
code="$(status /api/companies)"
case "$code" in 401 | 403) ;; *) fail "/api/companies answered $code without a login" ;; esac
code="$(api "$WORK/anon.jar" POST /api/companies '{"name":"Anon Co"}')"
case "$code" in 401 | 403) ;; *) fail "creating a company without a login answered $code" ;; esac
[ "$(status -H 'Host: stranger.example.com' /api/health)" = 403 ] || fail "an unknown hostname was not refused"

echo "== sign in"
code="$(sign_in "$WORK/wrong.jar" "$EMAIL" wrong-password-123)"
[ "$code" != 200 ] || fail "a wrong password was accepted"
[ "$(sign_in "$ADMIN" "$EMAIL" "$SMOKE_ADMIN_PASSWORD")" = 200 ] || fail "sign-in with the generated password failed: $(cat "$WORK/body")"
[ "$(api "$ADMIN" GET /api/companies)" = 200 ] || fail "the admin can't list companies"

echo "== a stranger can't claim the instance"
[ "$(api "$STRANGER" POST /api/auth/sign-up/email '{"email":"stranger@example.com","password":"stranger-password-123","name":"Stranger"}')" = 200 ] \
  || fail "sign-up failed: $(cat "$WORK/body")"
[ "$(api "$STRANGER" POST /api/bootstrap/claim '{}')" = 409 ] || fail "a stranger could claim the instance: $(cat "$WORK/body")"
code="$(api "$STRANGER" POST /api/companies '{"name":"Stranger Co"}')"
[ "$code" = 403 ] || fail "a stranger could create a company (HTTP $code)"

echo "== the admin creates a company"
code="$(api "$ADMIN" POST /api/companies '{"name":"Smoke Co"}')"
case "$code" in 200 | 201) ;; *) fail "creating a company failed (HTTP $code): $(cat "$WORK/body")" ;; esac
[ "$(api "$ADMIN" GET /api/companies)" = 200 ] && grep -q '"Smoke Co"' "$WORK/body" || fail "the new company is not listed"
[ "$(api "$STRANGER" GET /api/companies)" = 200 ] && ! grep -q '"Smoke Co"' "$WORK/body" || fail "a stranger can see the company"

echo "== restart keeps the data"
compose down >/dev/null 2>&1
start
compose logs paperclip | grep -q "An admin exists" || fail "the admin check did not run after restart"
[ "$(api "$ADMIN" GET /api/companies)" = 200 ] && grep -q '"Smoke Co"' "$WORK/body" || fail "the session or the company is gone after restart"
rm -f "$ADMIN"
[ "$(sign_in "$ADMIN" "$EMAIL" "$SMOKE_ADMIN_PASSWORD")" = 200 ] || fail "sign-in failed after restart"
compose exec -T paperclip test -d /paperclip/instances/default || fail "the volume holds no instance data"

echo "PASS"
