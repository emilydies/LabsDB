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
sql -f scripts/hub.sql
for site in north south; do
  createdb "$site"
  sql -d "$site" -c "CREATE TABLE car(id int PRIMARY KEY, model text, rate int CHECK(rate>0))"
  sql <<SQL
CREATE EXTENSION IF NOT EXISTS postgres_fdw;
CREATE SERVER $site FOREIGN DATA WRAPPER postgres_fdw
 OPTIONS(host '$PGHOST',port '$PGPORT',dbname '$site');
CREATE USER MAPPING FOR CURRENT_USER SERVER $site OPTIONS(user '$PGUSER');
CREATE SCHEMA $site;
IMPORT FOREIGN SCHEMA public LIMIT TO (car) FROM SERVER $site INTO $site;
INSERT INTO $site.car SELECT id,model,rate FROM fleet WHERE site='$site';
SQL
done
sql -f scripts/branches.sql
{
sql -af scripts/state.sql
sql -d north -ec "UPDATE car SET rate=2800 WHERE id=1"
sql -d south -ec "UPDATE car SET rate=3600 WHERE id=3"
sql -ec "UPDATE fleet SET rate=2600 WHERE id=1; UPDATE fleet SET rate=3100 WHERE id=2"
sql -af scripts/state.sql
for round in 1 2; do
  echo "MERGE $round"
  sql -f scripts/merge.sql
  sql -f scripts/state.sql
  sql -f scripts/check.sql
done
} | tee results/merge.txt
if [[ ${LIVE:-0} == 1 ]]; then
  echo "Для завершения введите \q"
  psql -X -P pager=off
fi
