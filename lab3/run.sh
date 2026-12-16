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
createdb desk
sql -d office -f scripts/office.sql
sql -d desk -v conn="host=$PGHOST port=$PGPORT dbname=office user=$PGUSER" -f scripts/desk.sql

# Ждём совпадения всех строк, поскольку подписка асинхронная.
show(){
  echo "$1"
  for n in {1..100}; do
    if [[ $(sql -d office -Atc 'SELECT * FROM car ORDER BY id') == "$(sql -d desk -Atc 'SELECT * FROM car ORDER BY id')" ]]; then
      for db in office desk; do
        echo "$db"
        sql -d "$db" -c 'SELECT * FROM car ORDER BY id'
      done
      return
    fi
    sleep .1
  done
  return 1
}
{
  show COPY
  sql -d office -ec "INSERT INTO car VALUES(2,'Rio',3000)"
  show INSERT
  sql -d desk -ec "ALTER TABLE car ADD branch text"
  sql -d office -ec "ALTER TABLE car ADD branch text"
  sql -d office -ec "UPDATE car SET rate=3200,branch='Центр' WHERE id=2"
  show UPDATE
  sql -d office -ec "DELETE FROM car WHERE id=2"
  show DELETE
} | tee results/replica.txt
if [[ ${LIVE:-0} == 1 ]]; then
  echo "Для завершения введите \q"
  psql -X -P pager=off
fi
