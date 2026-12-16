---
department: 42
teacher: А.В. Бржезовский
teacher_title: канд. техн. наук, доцент
theme: "Репликация слиянием"
number: 4
discipline: Методы и средства проектирования информационных систем и технологий
group: 4328
student: Д.М. Онопричук
year: 2026
---

# Постановка задачи

## Цель и задачи работы

Реализовать в БД репликацию слиянием, осуществив фрагментацию, адекватную задачам, решаемым в предметной области в соответствии с вариантом задания. Смоделировать конфликт репликации и произвести его устранение.

Источник — СБДРУП2025, п. 2.5. Вариант 21, автоматизированная информационная система фирмы по прокату автомобилей.

# Ход работы

## Горизонтальная фрагментация

В центральной базе postgres таблица fleet хранит весь парк. Северный филиал north получает Polo и Rio, южный south — Focus. Отбор по site соответствует месту выдачи автомобиля. Филиалы хранят отдельные таблицы car и могут менять тарифы до следующего обмена. Центральная база обращается к ним через postgres_fdw.

## Правила слияния

Реализован прикладной аналог репликации слиянием для изменения тарифов существующих машин. На время обмена редактирование в филиалах приостанавливается по условиям опыта. Для каждой машины base хранит последнюю согласованную цену.

1. Если изменилась только локальная цена, она переносится в центр.
2. Если изменилась только центральная цена, она передаётся филиалу.
3. Если обе стороны назначили разные новые цены, исходное и оба новых значения записываются в conflicts. Приоритет получает офис, поскольку он утверждает единый тариф.
4. После синхронизации base принимает согласованное значение. Совпадающие изменения не создают конфликт.

## Эксперимент

| Машина | База сравнения, руб. | Офис | Филиал | Итог | Причина |
|---|---:|---:|---:|---:|---|
| Polo | 2400 | 2600 | 2800 | 2600 | Конфликт, приоритет офиса |
| Rio | 3000 | 3100 | 3000 | 3100 | Изменение в офисе |
| Focus | 3300 | 3300 | 3600 | 3600 | Изменение на юге |

Для Polo обе цены отличаются от 2400 и друг от друга. Журнал сохранил локальную цену 2800, затем северный филиал получил 2600. Во втором цикле представление changes не возвращает строк, все четыре UPDATE затронули ноль строк, в журнале осталась одна запись.

## Проверка распределения и повторного слияния

Представление branches объединяет таблицы филиалов с помощью UNION ALL. Представление changes показывает машины, для которых хотя бы одна цена отличается от base. В начале слияния эта выборка содержит три строки, при повторе она пуста.

Запрос check.sql сопоставляет офис и филиалы по паре (site, id) и выводит только расхождения. В обоих циклах получено ноль строк. В журнале конфликтов после каждого автоматического цикла ровно одна запись.

## Повторение опыта вручную

После автоматического запуска у Polo согласован тариф 2600 рублей. При ручной проверке северный филиал назначил 2900, а офис — 2700 рублей. После выполнения `scripts/merge.sql` обе стороны показали 2700. В журнале стало две записи, по одной на каждый самостоятельный конфликт. При повторном слиянии без новых правок третья запись не появилась. Запрос `scripts/check.sql` вернул ноль расхождений. Протокол в приложении относится к автоматической части опыта.

# Проверка результата

![Состояние филиалов после повторного слияния](imgs/result.png)

Для повторения опыта в каталоге работы выполняется команда `LIVE=1 bash run.sh`. Скрипт запускает PostgreSQL 18 из Postgres.app через отдельный Unix-сокет. После выхода из psql командой `\q` временный кластер удаляется. Протокол сохраняется в каталоге `results`.

# Вывод

Обмен передал независимые изменения в обоих направлениях и разрешил конфликт по заданному правилу. Сценарий ограничен тарифами фиксированного парка. Вставки, удаления и смена филиала после начальной загрузки в него не входят.

# Приложение. Код

## branches.sql

```sql
CREATE VIEW branches AS
SELECT 'north' AS site, * FROM north.car
UNION ALL
SELECT 'south', * FROM south.car;

CREATE VIEW changes AS
SELECT id, base, fleet.rate AS central, branches.rate AS local_rate
FROM fleet JOIN branches USING(site,id)
WHERE fleet.rate<>base OR branches.rate<>base;
```


## check.sql

```sql
-- При совпадении всех строк результат пуст.
SELECT * FROM fleet FULL JOIN branches USING(site,id)
WHERE fleet.id IS NULL OR branches.id IS NULL
   OR fleet.rate IS DISTINCT FROM branches.rate
   OR fleet.model IS DISTINCT FROM branches.model
   OR fleet.rate<>base;
```


## hub.sql

```sql
CREATE TABLE fleet(id int PRIMARY KEY,site text NOT NULL,model text,
 rate int NOT NULL CHECK(rate>0),base int NOT NULL);
INSERT INTO fleet VALUES
 (1,'north','Polo',2400,2400),(2,'north','Rio',3000,3000),
 (3,'south','Focus',3300,3300);
CREATE TABLE conflicts(id int,base int,central int,local_rate int,winner text);
```


## merge.sql

```sql
BEGIN;
TABLE changes;
INSERT INTO conflicts
SELECT *, 'office' FROM changes
WHERE central<>base AND local_rate<>base AND central<>local_rate;
-- Если офис не менял цену, принимаем тариф филиала.
UPDATE fleet SET rate=changes.local_rate
FROM changes WHERE fleet.id=changes.id AND changes.central=changes.base;

-- Раздаём итоговые тарифы и запоминаем их для следующего сравнения.
UPDATE north.car l SET rate=f.rate FROM fleet f
WHERE f.site='north' AND l.id=f.id AND l.rate<>f.rate;
UPDATE south.car l SET rate=f.rate FROM fleet f
WHERE f.site='south' AND l.id=f.id AND l.rate<>f.rate;
UPDATE fleet SET base=rate WHERE base<>rate;
COMMIT;
```


## state.sql

```sql
SELECT * FROM fleet ORDER BY id;
TABLE north.car;
TABLE south.car;
TABLE conflicts;
```


## run.sh

```bash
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
```

# Приложение. Протокол эксперимента

```text
SELECT * FROM fleet ORDER BY id;
 id | site  | model | rate | base
----+-------+-------+------+------
  1 | north | Polo  | 2400 | 2400
  2 | north | Rio   | 3000 | 3000
  3 | south | Focus | 3300 | 3300
(3 rows)

TABLE north.car;
 id | model | rate
----+-------+------
  1 | Polo  | 2400
  2 | Rio   | 3000
(2 rows)

TABLE south.car;
 id | model | rate
----+-------+------
  3 | Focus | 3300
(1 row)

TABLE conflicts;
 id | base | central | local_rate | winner
----+------+---------+------------+--------
(0 rows)

UPDATE car SET rate=2800 WHERE id=1
UPDATE 1
UPDATE car SET rate=3600 WHERE id=3
UPDATE 1
UPDATE fleet SET rate=2600 WHERE id=1; UPDATE fleet SET rate=3100 WHERE id=2
UPDATE 1
UPDATE 1
SELECT * FROM fleet ORDER BY id;
 id | site  | model | rate | base
----+-------+-------+------+------
  1 | north | Polo  | 2600 | 2400
  2 | north | Rio   | 3100 | 3000
  3 | south | Focus | 3300 | 3300
(3 rows)

TABLE north.car;
 id | model | rate
----+-------+------
  2 | Rio   | 3000
  1 | Polo  | 2800
(2 rows)

TABLE south.car;
 id | model | rate
----+-------+------
  3 | Focus | 3600
(1 row)

TABLE conflicts;
 id | base | central | local_rate | winner
----+------+---------+------------+--------
(0 rows)

MERGE 1
BEGIN
 id | base | central | local_rate
----+------+---------+------------
  2 | 3000 |    3100 |       3000
  1 | 2400 |    2600 |       2800
  3 | 3300 |    3300 |       3600
(3 rows)

INSERT 0 1
UPDATE 1
UPDATE 2
UPDATE 0
UPDATE 3
COMMIT
 id | site  | model | rate | base
----+-------+-------+------+------
  1 | north | Polo  | 2600 | 2600
  2 | north | Rio   | 3100 | 3100
  3 | south | Focus | 3600 | 3600
(3 rows)

 id | model | rate
----+-------+------
  2 | Rio   | 3100
  1 | Polo  | 2600
(2 rows)

 id | model | rate
----+-------+------
  3 | Focus | 3600
(1 row)

 id | base | central | local_rate | winner
----+------+---------+------------+--------
  1 | 2400 |    2600 |       2800 | office
(1 row)

 site | id | model | rate | base | model | rate
------+----+-------+------+------+-------+------
(0 rows)

MERGE 2
BEGIN
 id | base | central | local_rate
----+------+---------+------------
(0 rows)

INSERT 0 0
UPDATE 0
UPDATE 0
UPDATE 0
UPDATE 0
COMMIT
 id | site  | model | rate | base
----+-------+-------+------+------
  1 | north | Polo  | 2600 | 2600
  2 | north | Rio   | 3100 | 3100
  3 | south | Focus | 3600 | 3600
(3 rows)

 id | model | rate
----+-------+------
  2 | Rio   | 3100
  1 | Polo  | 2600
(2 rows)

 id | model | rate
----+-------+------
  3 | Focus | 3600
(1 row)

 id | base | central | local_rate | winner
----+------+---------+------------+--------
  1 | 2400 |    2600 |       2800 | office
(1 row)

 site | id | model | rate | base | model | rate
------+----+-------+------+------+-------+------
(0 rows)
```

