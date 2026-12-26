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
createdb office
createdb mirror
sql -d office -f app/schema.sql
sql -d office -f app/logic.sql
sql -d mirror -f app/schema.sql
sql -d office -c 'CREATE PUBLICATION park FOR TABLE car,customer,rental,event_log'
sql -d office -c "SELECT pg_create_logical_replication_slot('park_sub','pgoutput')"
sql -d mirror -c "CREATE SUBSCRIPTION park_sub CONNECTION 'host=$PGHOST port=$PGPORT dbname=office user=$PGUSER' PUBLICATION park WITH(create_slot=false)"
for n in {1..150}; do
  if [[ $(sql -d mirror -Atc "SELECT count(*) FROM pg_subscription_rel WHERE srsubstate='r'") == 4 ]]; then break; fi
  sleep .1
done
export PGDATABASE=office
if [[ ${1:-} == measure ]]; then
  python3 app/measure.py | tee results/measure.txt
elif [[ ${1:-} == test ]]; then
  python3 app/test.py | tee results/tests.txt
else
  python3 app/server.py
fi
