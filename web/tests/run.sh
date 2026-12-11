#!/usr/bin/env bash
# Test de bout en bout du site d'invitation : vraie base (migrations), vrai navigateur.
# Usage : web/tests/run.sh [dossier_captures]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; root="$here/../.."
bindir="$(ls -d /usr/lib/postgresql/*/bin 2>/dev/null | sort -V | tail -1)"
work="$(mktemp -d)"; chmod 755 "$work"
run() { if [ "$(id -u)" = 0 ]; then su postgres -c "$*"; else bash -c "$*"; fi; }
[ "$(id -u)" = 0 ] && chown postgres "$work"
cleanup() { kill "${server:-0}" 2>/dev/null || true; run "$bindir/pg_ctl -D '$work/data' stop -m immediate" >/dev/null 2>&1 || true; rm -rf "$work"; }
trap cleanup EXIT

run "$bindir/initdb -D '$work/data' -A trust -U postgres >/dev/null"
run "$bindir/pg_ctl -D '$work/data' -o '-k $work -p 54330 -c listen_addresses=' -l '$work/log' start -w >/dev/null"
export PGHOST="$work" PGPORT=54330 PGUSER=postgres PGDATABASE=debout_web
psql -X -q -d postgres -c 'create database debout_web'
psql -X -q -v ON_ERROR_STOP=1 -f "$root/supabase/tests/auth_stub.sql"
for m in "$root"/supabase/migrations/*.sql; do psql -X -q -v ON_ERROR_STOP=1 -f "$m"; done
psql -X -q -v ON_ERROR_STOP=1 -v outfile="$work/codes.json" -f "$here/fixtures.sql" >/dev/null

DEBOUT_TEAM_ID=ABCDE12345 DEBOUT_BUNDLE_ID=com.test.debout SUPABASE_HOST=mock.supabase.test \
SUPABASE_ANON_KEY=eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.sig DEBOUT_APP_STORE_ID=1234567890 \
DEBOUT_CONTACT_EMAIL=contact@exemple.fr OUT_DIR="$work/dist" node "$root/web/build.mjs" >/dev/null

node "$here/serve.mjs" "$work/dist" 8799 >/dev/null & server=$!
for _ in $(seq 50); do curl -s -o /dev/null http://127.0.0.1:8799/ && break; sleep 0.1; done
BASE_URL=http://127.0.0.1:8799 CODES_FILE="$work/codes.json" SHOTS_DIR="${1:-}" \
  NODE_PATH="$(npm root -g)" node "$here/invite.spec.mjs"
