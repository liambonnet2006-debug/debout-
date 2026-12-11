#!/usr/bin/env bash
# Teste la migration dans un PostgreSQL local jetable.
# Usage : supabase/tests/run.sh   (nécessite PostgreSQL ≥ 14 : initdb, pg_ctl, psql)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
bindir="$(ls -d /usr/lib/postgresql/*/bin 2>/dev/null | sort -V | tail -1)"
pgbin() { if [ -n "$bindir" ]; then echo "$bindir/$1"; else command -v "$1"; fi; }
INITDB="$(pgbin initdb)"; PGCTL="$(pgbin pg_ctl)"
work="$(mktemp -d)"
trap '"$PGCTL" -D "$work/data" stop -m immediate >/dev/null 2>&1 || true; rm -rf "$work"' EXIT

run() { if [ "$(id -u)" = 0 ]; then su postgres -c "$*"; else bash -c "$*"; fi; }
[ "$(id -u)" = 0 ] && chown postgres "$work"

run "$INITDB -D '$work/data' -A trust -U postgres >/dev/null"
run "$PGCTL -D '$work/data' -o '-k $work -p 54329 -c listen_addresses=' -l '$work/log' start -w >/dev/null"
psql_() { psql -h "$work" -p 54329 -U postgres -v ON_ERROR_STOP=1 -q "$@"; }
psql_ -c 'create database debout_test'
psql_ -d debout_test -f "$here/auth_stub.sql"
for m in "$here"/../migrations/*.sql; do psql_ -d debout_test -f "$m"; done
for t in "$here"/scenario_test.sql "$here"/v2_test.sql "$here"/hardening_test.sql; do [ -f "$t" ] && psql_ -d debout_test -f "$t"; done
