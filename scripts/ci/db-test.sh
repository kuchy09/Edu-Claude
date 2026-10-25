#!/usr/bin/env bash
# Applies every migration to a SCRATCH PostgreSQL (with Supabase auth stand-ins)
# and runs supabase/tests/*_test.sql. It WIPES the public and auth schemas.
#
#   DATABASE_URL=postgres://postgres:postgres@localhost:5432/postgres scripts/ci/db-test.sh
set -euo pipefail

: "${DATABASE_URL:?Set DATABASE_URL to a scratch database (it will be wiped!)}"

# Safety: never wipe a hosted Supabase database.
case "$DATABASE_URL" in
  *supabase.co*|*supabase.com*|*pooler.*)
    echo "Refusing to run against a hosted Supabase database." >&2; exit 1 ;;
esac
case "$DATABASE_URL" in
  *localhost*|*127.0.0.1*|*host=/*|*@postgres:*) ;;
  *) [ "${I_UNDERSTAND_THIS_WIPES_THE_DATABASE:-}" = "yes" ] || {
       echo "DATABASE_URL is not local. Set I_UNDERSTAND_THIS_WIPES_THE_DATABASE=yes to continue." >&2
       exit 1
     } ;;
esac

run() { psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -q "$@"; }

echo "==> Resetting scratch database"
run -c "drop schema if exists public cascade; drop schema if exists auth cascade; create schema public;"
run -f supabase/tests/support/supabase_stub.sql

echo "==> Applying migrations"
for f in $(ls supabase/migrations/*.sql | sort); do
  echo "    $f"
  run -f "$f"
done

echo "==> Running SQL tests"
shopt -s nullglob
for f in supabase/tests/*_test.sql; do
  echo "    $f"
  run -f "$f"
done
echo "==> OK"
