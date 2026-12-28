#!/usr/bin/env bash
# Builds a throwaway database, applies every migration and checks the access rules.
# Needs PostgreSQL 16 or later. Never connects to Supabase. Run it as a normal user, not root.
set -euo pipefail
cd "$(dirname "$0")/.."
BIN=${PGBIN:-$(ls -d /usr/lib/postgresql/*/bin 2>/dev/null | sort -V | tail -1)}
[ -n "$BIN" ] && PATH="$BIN:$PATH"
W=$(mktemp -d); trap 'pg_ctl -D "$W/db" -m immediate stop >/dev/null 2>&1 || true; rm -rf "$W"' EXIT
initdb -D "$W/db" -U postgres -A trust >/dev/null
pg_ctl -D "$W/db" -o "-c listen_addresses='' -k $W" -l "$W/log" -w start >/dev/null
Q=(psql -X -q -v ON_ERROR_STOP=1 -h "$W" -U postgres -d postgres)
"${Q[@]}" -f tests/local_stub.sql
for f in migrations/*.sql; do "${Q[@]}" -1 -f "$f"; done
"${Q[@]}" -f tests/access.sql | sed '/^$/d'
