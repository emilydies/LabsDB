#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export PATH="/Applications/Postgres.app/Contents/Versions/18/bin:$PATH"
export PGHOST=$(mktemp -d /tmp/guap.XXXXXXXX) PGPORT=55442 PGDATABASE=postgres PGUSER="$USER"
unset PGSERVICE
initdb -D "$PGHOST/data" -A trust -E UTF8 --locale=C >/dev/null
trap 'pg_ctl -D "$PGHOST/data" -m immediate stop >/dev/null || true; rm -rf "$PGHOST"' EXIT
pg_ctl -D "$PGHOST/data" -l "$PGHOST/log" -o "-k $PGHOST -h '' -p $PGPORT -c wal_level=logical -c jit=off" start
sql(){ psql -X -v ON_ERROR_STOP=1 -P pager=off "$@"; }
sql -f scripts/base.sql
for t in route route_stop bus_stop transport_company; do
  sql -c "COPY $t FROM STDIN" < "scripts/$t.tsv"
done
cp -R vendor/pg_hint_plan "$PGHOST/hints"
make -s -C "$PGHOST/hints" USE_PGXS=1 PG_CFLAGS=-Wno-cast-function-type-strict pg_hint_plan.dylib
sql -v module="$PGHOST/hints/pg_hint_plan.dylib" -f scripts/test.sql 2>&1 | tee results/plans.txt
if [[ ${LIVE:-0} == 1 ]]; then
  echo "Для завершения введите \q"
  psql -X -P pager=off -v module="$PGHOST/hints/pg_hint_plan.dylib"
fi
