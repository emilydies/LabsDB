---
department: 42
teacher: А.В. Бржезовский
teacher_title: канд. техн. наук, доцент
theme: "Индексация данных"
number: 1
discipline: Методы и средства проектирования информационных систем и технологий
group: 4328
student: Д.М. Онопричук
year: 2026
---

# Постановка задачи

## Цель и задачи работы

Произвести генерацию и вставку тестовых данных в БД; выполнить запросы из ЛР 3..5 [1] или аналогичные им, зафиксировать планы и время выполнения запросов; создать систему индексов для ускорения выполнения запросов, исходя из рекомендаций в п. 9.2; повторно выполнить запросы, зафиксировать планы и время выполнения.

С помощью указаний (hints) в операторе select задать оптимизатору решения относительно использования индексов, алгоритмов соединения таблиц и др. операций, сравнить планы выполнения с созданными оптимизатором.

Источник — СБД2УП2024, п. 9.6. Вариант 7, автобусные маршруты.

# Ход работы

## Подготовка данных

Из busroutes выгружены 12 маршрутов, 35 связей с остановками, 20 остановок и 9 перевозчиков. Для эксперимента восстановлены нужные столбцы и первичные ключи. Полная схема с триггерами не переносилась. К копии добавлены 30 000 маршрутов по десять остановок и 10 000 остановок. Тестовой остановке 102 присвоено название «Дворцовая площадь». Для Q6 продолжительность задана в минутах искусственно, поскольку в route отсутствует время прибытия.

## Выбор индексов

1. Для поиска по компании создан B-tree carrier. Поля INCLUDE позволяют получить номер, идентификатор и продолжительность из самого индекса.
2. Для поиска по названию используется names. Затем by_stop находит маршруты остановки.
3. Обратный порядок столбцов в by_route нужен при известном маршруте. Оба порядка увеличивают расходы на вставку связей.

## Три серии измерений

Файл queries.sql содержит девять запросов варианта 7. Скрипт test.sql выполняет этот файл три раза с EXPLAIN ANALYZE. В первых двух сериях указания внутри комментариев не обрабатываются.

1. BEFORE — исходные ключи без дополнительных индексов.
2. AFTER — созданы четыре индекса, план выбирает PostgreSQL.
3. HINTS — подключён pg_hint_plan 1.8.1. Теперь подсказки внутри SELECT определяют способ чтения или соединения. Применённые указания перечислены в used hint.

Исходники модуля находятся в vendor/pg_hint_plan. Скрипт собирает его с помощью make во временной папке. В таблице приведён Execution Time одного прогона без сброса кэша. Время подготовки плана в него не входит.

| Запрос | До, мс | После, мс | С подсказками, мс |
|---|---:|---:|---:|
| Q1. Маршруты компании | 0.939 | 0.231 | 2.672 |
| Q2. Дворцовая площадь | 9.723 | 0.073 | 22.162 |
| Q3. Пары с общей остановкой | 1321.521 | 1418.893 | 1266.468 |
| Q4. Число маршрутов по компаниям | 4.561 | 4.415 | 2.959 |
| Q5. Лидеры по числу маршрутов | 2.423 | 2.394 | 2.069 |
| Q6. Среднее время ниже среднего по компаниям | 5.958 | 5.358 | 4.366 |
| Q7. Компании без Дворцовой площади | 8.989 | 0.226 | 0.089 |
| Q8. Компании без коротких маршрутов | 194.744 | 7.697 | 8.012 |
| Q9. Все остановки первого маршрута | 16.287 | 0.030 | 0.040 |

## Сопоставление планов

В Q1 поиск по company_id вместо полного просмотра использует Index Only Scan по carrier. Для 3336 строк Heap Fetches равен нулю. Подсказка SeqScan(route) вернула полный просмотр, который отбросил 26 676 строк.

В Q2 names находит Дворцовую площадь, by_stop возвращает 30 связей. Вложенный цикл использует эти ключи для поиска маршрутов. При HashJoin(b s) пришлось снова читать большую таблицу связей. В Q7 запрет хеш-соединения привёл к Merge Anti Join для отбора компаний без этой остановки.

В Q3 обе стратегии обрабатывают 4 350 022 пары до исключения повторов. Вложенные циклы после индексации оказались медленнее исходного хеш-соединения. Подсказка HashJoin вернула исходный алгоритм.

В Q4 вложенный цикл читает диапазоны carrier по каждой компании. В Q5 и Q6 принудительное чтение carrier даёт строки в порядке группировки, поэтому используется GroupAggregate. Для Q8 поиск по маршруту ускоряет подсчёт остановок. Дополнительный запрет последовательного чтения для маленького списка компаний выигрыша не дал. В Q9 проверяется, совпадает ли число найденных разных остановок с числом остановок маршрута 1. Основной Nested Loop сохранился и после запрета хеш-соединений.

# Проверка результата

![Индексный поиск маршрутов компании](imgs/result.png)

Для повторения опыта в каталоге работы выполняется команда `LIVE=1 bash run.sh`. Скрипт запускает PostgreSQL 18 из Postgres.app через отдельный Unix-сокет. После выхода из psql командой `\q` временный кластер удаляется. Протокол сохраняется в каталоге `results`.

# Вывод

В этом прогоне наибольшее относительное ускорение получил Q9 — примерно в 543 раза (с 16,287 до 0,030 мс). Больше всего времени в миллисекундах сэкономил Q8 — 187,047 мс (с 194,744 до 7,697 мс). В Q3 добавление индексов увеличило время. По результатам трёх серий выбор способа чтения зависит от объёма обрабатываемых данных.

# Приложение. Код

## base.sql

```sql
CREATE TABLE route(route_id int PRIMARY KEY, route_number text UNIQUE,
 company_id int, license_id int, description text);
CREATE TABLE route_stop(route_stop_id int PRIMARY KEY, route_id int,
 stop_id int, stop_order int);
CREATE TABLE bus_stop(stop_id int PRIMARY KEY, stop_name text);
CREATE TABLE transport_company(company_id int PRIMARY KEY, company_name text);
```


## queries.sql

```sql
\echo Q1
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ SeqScan(route) */ route_number FROM route WHERE company_id=1;
\echo Q2
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ HashJoin(b s) */ DISTINCT r.route_number FROM bus_stop b JOIN route_stop s USING(stop_id)
 JOIN route r USING(route_id) WHERE stop_name='Дворцовая площадь';
\echo Q3
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ HashJoin(a b) SeqScan(a) SeqScan(b) */ DISTINCT a.route_id,b.route_id FROM route_stop a JOIN route_stop b USING(stop_id)
 WHERE a.route_id<b.route_id;
\echo Q4
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ NestLoop(c r) IndexOnlyScan(r carrier) */ c.company_name,count(r.route_id) FROM transport_company c LEFT JOIN route r USING(company_id)
 GROUP BY c.company_id;
\echo Q5
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ IndexOnlyScan(route carrier) */ company_id,count(*) FROM route GROUP BY company_id ORDER BY count(*) DESC FETCH FIRST 1 ROW WITH TIES;
\echo Q6
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ IndexOnlyScan(route carrier) */ company_id,avg(duration_min) FROM route GROUP BY company_id
 HAVING avg(duration_min)<(SELECT avg(m) FROM (SELECT avg(duration_min) m FROM route GROUP BY company_id) x);
\echo Q7
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ Set(enable_hashjoin off) */ company_id FROM transport_company c WHERE NOT EXISTS
 (SELECT FROM route JOIN route_stop USING(route_id) JOIN bus_stop USING(stop_id)
 WHERE company_id=c.company_id AND stop_name='Дворцовая площадь');
\echo Q8
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ Set(enable_seqscan off) */ company_id FROM transport_company c WHERE NOT EXISTS
 (SELECT r.route_id FROM route r LEFT JOIN route_stop USING(route_id)
 WHERE r.company_id=c.company_id GROUP BY r.route_id HAVING count(stop_id)<10);
\echo Q9
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, TIMING OFF)
SELECT /*+ Set(enable_hashjoin off) */ r.route_number FROM route r JOIN (
 SELECT route_id FROM route_stop
 WHERE stop_id IN (SELECT stop_id FROM route_stop WHERE route_id=1)
 GROUP BY route_id HAVING count(DISTINCT stop_id)=
 (SELECT count(DISTINCT stop_id) FROM route_stop WHERE route_id=1)
) s USING(route_id);
```


## test.sql

```sql
ALTER TABLE route ADD duration_min int DEFAULT 30;
INSERT INTO route
SELECT i,'T'||i,1+i%9,1,'Тест',15+i%67
FROM generate_series(101,30100) i;
INSERT INTO bus_stop SELECT i,'Остановка '||i FROM generate_series(101,10100) i;
INSERT INTO route_stop
SELECT i*20+j,i,101+(i*13+j)%10000,j
FROM generate_series(101,30100) i CROSS JOIN generate_series(1,10) j;
VACUUM route; VACUUM route_stop;
UPDATE bus_stop SET stop_name='Дворцовая площадь' WHERE stop_id=102;
ANALYZE;
\echo BEFORE
\ir queries.sql
CREATE INDEX carrier ON route(company_id) INCLUDE(route_id,route_number,duration_min);
CREATE INDEX by_stop ON route_stop(stop_id,route_id);
CREATE INDEX by_route ON route_stop(route_id,stop_id);
CREATE INDEX names ON bus_stop(stop_name);
VACUUM ANALYZE route_stop;
VACUUM ANALYZE route;
\echo AFTER
\ir queries.sql
-- До LOAD подсказки в запросах являются обычными комментариями.
LOAD :'module';
SET pg_hint_plan.debug_print=on;
SET pg_hint_plan.message_level=notice;
\echo HINTS
\ir queries.sql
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
```

# Приложение. Протокол эксперимента

```text
ALTER TABLE
INSERT 0 30000
INSERT 0 10000
INSERT 0 300000
VACUUM
VACUUM
UPDATE 1
ANALYZE
BEFORE
Q1
                   QUERY PLAN
-------------------------------------------------
 Seq Scan on route (actual rows=3336.00 loops=1)
   Filter: (company_id = 1)
   Rows Removed by Filter: 26676
   Buffers: shared hit=251
 Planning:
   Buffers: shared hit=22
 Planning Time: 0.068 ms
 Execution Time: 0.939 ms
(8 rows)

Q2
                                           QUERY PLAN
-------------------------------------------------------------------------------------------------
 Unique (actual rows=30.00 loops=1)
   Buffers: shared hit=1869
   ->  Gather Merge (actual rows=30.00 loops=1)
         Workers Planned: 1
         Workers Launched: 1
         Buffers: shared hit=1869
         ->  Sort (actual rows=15.00 loops=2)
               Sort Key: r.route_number
               Sort Method: quicksort  Memory: 25kB
               Buffers: shared hit=1869
               Worker 0:  Sort Method: quicksort  Memory: 25kB
               ->  Nested Loop (actual rows=15.00 loops=2)
                     Buffers: shared hit=1861
                     ->  Hash Join (actual rows=15.00 loops=2)
                           Hash Cond: (s.stop_id = b.stop_id)
                           Buffers: shared hit=1770
                           ->  Parallel Seq Scan on route_stop s (actual rows=150017.50 loops=2)
                                 Buffers: shared hit=1622
                           ->  Hash (actual rows=1.00 loops=2)
                                 Buckets: 1024  Batches: 1  Memory Usage: 9kB
                                 Buffers: shared hit=148
                                 ->  Seq Scan on bus_stop b (actual rows=1.00 loops=2)
                                       Filter: (stop_name = 'Дворцовая площадь'::text)
                                       Rows Removed by Filter: 10019
                                       Buffers: shared hit=148
                     ->  Index Scan using route_pkey on route r (actual rows=1.00 loops=30)
                           Index Cond: (route_id = s.route_id)
                           Index Searches: 30
                           Buffers: shared hit=91
 Planning:
   Buffers: shared hit=79 read=2
 Planning Time: 0.306 ms
 Execution Time: 9.723 ms
(33 rows)

Q3
                                 QUERY PLAN
----------------------------------------------------------------------------
 HashAggregate (actual rows=840016.00 loops=1)
   Group Key: a.route_id, b.route_id
   Batches: 33  Memory Usage: 8217kB  Disk Usage: 118792kB
   Buffers: shared hit=3244, temp read=13133 written=27514
   ->  Hash Join (actual rows=4350022.00 loops=1)
         Hash Cond: (a.stop_id = b.stop_id)
         Join Filter: (a.route_id < b.route_id)
         Rows Removed by Join Filter: 4650057
         Buffers: shared hit=3244, temp read=1030 written=1030
         ->  Seq Scan on route_stop a (actual rows=300035.00 loops=1)
               Buffers: shared hit=1622
         ->  Hash (actual rows=300035.00 loops=1)
               Buckets: 262144  Batches: 2  Memory Usage: 7891kB
               Buffers: shared hit=1622, temp written=514
               ->  Seq Scan on route_stop b (actual rows=300035.00 loops=1)
                     Buffers: shared hit=1622
 Planning Time: 0.039 ms
 Execution Time: 1321.521 ms
(18 rows)

Q4
                                  QUERY PLAN
------------------------------------------------------------------------------
 HashAggregate (actual rows=9.00 loops=1)
   Group Key: c.company_id
   Batches: 1  Memory Usage: 32kB
   Buffers: shared hit=252
   ->  Hash Right Join (actual rows=30012.00 loops=1)
         Hash Cond: (r.company_id = c.company_id)
         Buffers: shared hit=252
         ->  Seq Scan on route r (actual rows=30012.00 loops=1)
               Buffers: shared hit=251
         ->  Hash (actual rows=9.00 loops=1)
               Buckets: 1024  Batches: 1  Memory Usage: 9kB
               Buffers: shared hit=1
               ->  Seq Scan on transport_company c (actual rows=9.00 loops=1)
                     Buffers: shared hit=1
 Planning:
   Buffers: shared hit=26 read=1
 Planning Time: 0.406 ms
 Execution Time: 4.561 ms
(18 rows)

Q5
                             QUERY PLAN
--------------------------------------------------------------------
 Limit (actual rows=2.00 loops=1)
   Buffers: shared hit=254
   ->  Sort (actual rows=3.00 loops=1)
         Sort Key: (count(*)) DESC
         Sort Method: quicksort  Memory: 25kB
         Buffers: shared hit=254
         ->  HashAggregate (actual rows=9.00 loops=1)
               Group Key: company_id
               Batches: 1  Memory Usage: 32kB
               Buffers: shared hit=251
               ->  Seq Scan on route (actual rows=30012.00 loops=1)
                     Buffers: shared hit=251
 Planning:
   Buffers: shared hit=13
 Planning Time: 0.027 ms
 Execution Time: 2.423 ms
(16 rows)

Q6
                                  QUERY PLAN
------------------------------------------------------------------------------
 HashAggregate (actual rows=6.00 loops=1)
   Group Key: route.company_id
   Filter: (avg(route.duration_min) < (InitPlan 1).col1)
   Batches: 1  Memory Usage: 32kB
   Rows Removed by Filter: 3
   Buffers: shared hit=502
   InitPlan 1
     ->  Aggregate (actual rows=1.00 loops=1)
           Buffers: shared hit=251
           ->  HashAggregate (actual rows=9.00 loops=1)
                 Group Key: route_1.company_id
                 Batches: 1  Memory Usage: 32kB
                 Buffers: shared hit=251
                 ->  Seq Scan on route route_1 (actual rows=30012.00 loops=1)
                       Buffers: shared hit=251
   ->  Seq Scan on route (actual rows=30012.00 loops=1)
         Buffers: shared hit=251
 Planning:
   Buffers: shared hit=23 read=2
 Planning Time: 0.393 ms
 Execution Time: 5.958 ms
(21 rows)

Q7
                                       QUERY PLAN
-----------------------------------------------------------------------------------------
 Hash Right Anti Join (actual rows=0.00 loops=1)
   Hash Cond: (route.company_id = c.company_id)
   Buffers: shared hit=1862
   ->  Gather (actual rows=30.00 loops=1)
         Workers Planned: 1
         Workers Launched: 1
         Buffers: shared hit=1861
         ->  Nested Loop (actual rows=15.00 loops=2)
               Buffers: shared hit=1861
               ->  Hash Join (actual rows=15.00 loops=2)
                     Hash Cond: (route_stop.stop_id = bus_stop.stop_id)
                     Buffers: shared hit=1770
                     ->  Parallel Seq Scan on route_stop (actual rows=150017.50 loops=2)
                           Buffers: shared hit=1622
                     ->  Hash (actual rows=1.00 loops=2)
                           Buckets: 1024  Batches: 1  Memory Usage: 9kB
                           Buffers: shared hit=148
                           ->  Seq Scan on bus_stop (actual rows=1.00 loops=2)
                                 Filter: (stop_name = 'Дворцовая площадь'::text)
                                 Rows Removed by Filter: 10019
                                 Buffers: shared hit=148
               ->  Index Scan using route_pkey on route (actual rows=1.00 loops=30)
                     Index Cond: (route_id = route_stop.route_id)
                     Index Searches: 30
                     Buffers: shared hit=91
   ->  Hash (actual rows=9.00 loops=1)
         Buckets: 1024  Batches: 1  Memory Usage: 9kB
         Buffers: shared hit=1
         ->  Seq Scan on transport_company c (actual rows=9.00 loops=1)
               Buffers: shared hit=1
 Planning:
   Buffers: shared hit=16
 Planning Time: 0.117 ms
 Execution Time: 8.989 ms
(34 rows)

Q8
                                 QUERY PLAN
-----------------------------------------------------------------------------
 Seq Scan on transport_company c (actual rows=1.00 loops=1)
   Filter: (NOT EXISTS(SubPlan 1))
   Rows Removed by Filter: 8
   Buffers: shared hit=16858
   SubPlan 1
     ->  HashAggregate (actual rows=0.89 loops=9)
           Group Key: r.route_id
           Filter: (count(route_stop.stop_id) < 10)
           Batches: 1  Memory Usage: 345kB
           Rows Removed by Filter: 934
           Buffers: shared hit=16857
           ->  Hash Right Join (actual rows=33337.22 loops=9)
                 Hash Cond: (route_stop.route_id = r.route_id)
                 Buffers: shared hit=16857
                 ->  Seq Scan on route_stop (actual rows=300035.00 loops=9)
                       Buffers: shared hit=14598
                 ->  Hash (actual rows=3334.67 loops=9)
                       Buckets: 4096  Batches: 1  Memory Usage: 150kB
                       Buffers: shared hit=2259
                       ->  Seq Scan on route r (actual rows=3334.67 loops=9)
                             Filter: (company_id = c.company_id)
                             Rows Removed by Filter: 26677
                             Buffers: shared hit=2259
 Planning:
   Buffers: shared hit=10
 Planning Time: 0.079 ms
 Execution Time: 194.744 ms
(27 rows)

Q9
                                                 QUERY PLAN
-------------------------------------------------------------------------------------------------------------
 Nested Loop (actual rows=1.00 loops=1)
   Buffers: shared hit=4876
   ->  GroupAggregate (actual rows=1.00 loops=1)
         Group Key: route_stop.route_id
         Filter: (count(DISTINCT route_stop.stop_id) = (InitPlan 1).col1)
         Rows Removed by Filter: 3
         Buffers: shared hit=4873
         InitPlan 1
           ->  Aggregate (actual rows=1.00 loops=1)
                 Buffers: shared hit=1622
                 ->  Sort (actual rows=3.00 loops=1)
                       Sort Key: route_stop_2.stop_id
                       Sort Method: quicksort  Memory: 25kB
                       Buffers: shared hit=1622
                       ->  Gather (actual rows=3.00 loops=1)
                             Workers Planned: 1
                             Workers Launched: 1
                             Buffers: shared hit=1622
                             ->  Parallel Seq Scan on route_stop route_stop_2 (actual rows=1.50 loops=2)
                                   Filter: (route_id = 1)
                                   Rows Removed by Filter: 150016
                                   Buffers: shared hit=1622
         ->  Gather Merge (actual rows=7.00 loops=1)
               Workers Planned: 1
               Workers Launched: 1
               Buffers: shared hit=3251
               ->  Sort (actual rows=3.50 loops=2)
                     Sort Key: route_stop.route_id, route_stop.stop_id
                     Sort Method: quicksort  Memory: 25kB
                     Buffers: shared hit=3251
                     Worker 0:  Sort Method: quicksort  Memory: 25kB
                     ->  Parallel Hash Semi Join (actual rows=3.50 loops=2)
                           Hash Cond: (route_stop.stop_id = route_stop_1.stop_id)
                           Buffers: shared hit=3244
                           ->  Parallel Seq Scan on route_stop (actual rows=150017.50 loops=2)
                                 Buffers: shared hit=1622
                           ->  Parallel Hash (actual rows=1.50 loops=2)
                                 Buckets: 1024  Batches: 1  Memory Usage: 40kB
                                 Buffers: shared hit=1622
                                 ->  Parallel Seq Scan on route_stop route_stop_1 (actual rows=1.50 loops=2)
                                       Filter: (route_id = 1)
                                       Rows Removed by Filter: 150016
                                       Buffers: shared hit=1622
   ->  Index Scan using route_pkey on route r (actual rows=1.00 loops=1)
         Index Cond: (route_id = route_stop.route_id)
         Index Searches: 1
         Buffers: shared hit=3
 Planning Time: 0.120 ms
 Execution Time: 16.287 ms
(49 rows)

CREATE INDEX
CREATE INDEX
CREATE INDEX
CREATE INDEX
VACUUM
VACUUM
AFTER
Q1
                              QUERY PLAN
----------------------------------------------------------------------
 Index Only Scan using carrier on route (actual rows=3336.00 loops=1)
   Index Cond: (company_id = 1)
   Heap Fetches: 0
   Index Searches: 1
   Buffers: shared hit=1 read=18
 Planning:
   Buffers: shared hit=11
 Planning Time: 0.035 ms
 Execution Time: 0.231 ms
(9 rows)

Q2
                                         QUERY PLAN
---------------------------------------------------------------------------------------------
 HashAggregate (actual rows=30.00 loops=1)
   Group Key: r.route_number
   Batches: 1  Memory Usage: 32kB
   Buffers: shared hit=95 read=2
   ->  Nested Loop (actual rows=30.00 loops=1)
         Buffers: shared hit=95 read=2
         ->  Nested Loop (actual rows=30.00 loops=1)
               Buffers: shared hit=5 read=2
               ->  Index Scan using names on bus_stop b (actual rows=1.00 loops=1)
                     Index Cond: (stop_name = 'Дворцовая площадь'::text)
                     Index Searches: 1
                     Buffers: shared hit=1 read=2
               ->  Index Only Scan using by_stop on route_stop s (actual rows=30.00 loops=1)
                     Index Cond: (stop_id = b.stop_id)
                     Heap Fetches: 0
                     Index Searches: 1
                     Buffers: shared hit=4
         ->  Index Scan using route_pkey on route r (actual rows=1.00 loops=30)
               Index Cond: (route_id = s.route_id)
               Index Searches: 30
               Buffers: shared hit=90
 Planning:
   Buffers: shared hit=61 read=11
 Planning Time: 0.233 ms
 Execution Time: 0.073 ms
(25 rows)

Q3
                                               QUERY PLAN
--------------------------------------------------------------------------------------------------------
 Unique (actual rows=840016.00 loops=1)
   Buffers: shared hit=909927 read=1637
   ->  Incremental Sort (actual rows=4350022.00 loops=1)
         Sort Key: a.route_id, b.route_id
         Presorted Key: a.route_id
         Full-sort Groups: 27334  Sort Method: quicksort  Average Memory: 26kB  Peak Memory: 26kB
         Pre-sorted Groups: 23085  Sort Method: quicksort  Average Memory: 25kB  Peak Memory: 25kB
         Buffers: shared hit=909927 read=1637
         ->  Nested Loop (actual rows=4350022.00 loops=1)
               Buffers: shared hit=909927 read=1637
               ->  Index Only Scan using by_route on route_stop a (actual rows=300035.00 loops=1)
                     Heap Fetches: 0
                     Index Searches: 1
                     Buffers: shared hit=5 read=818
               ->  Memoize (actual rows=14.50 loops=300035)
                     Cache Key: a.route_id, a.stop_id
                     Cache Mode: binary
                     Hits: 0  Misses: 300035  Evictions: 247211  Overflows: 0  Memory Usage: 8193kB
                     Buffers: shared hit=909922 read=819
                     ->  Index Only Scan using by_stop on route_stop b (actual rows=14.50 loops=300035)
                           Index Cond: ((stop_id = a.stop_id) AND (route_id > a.route_id))
                           Heap Fetches: 0
                           Index Searches: 300035
                           Buffers: shared hit=909922 read=819
 Planning:
   Buffers: shared hit=22
 Planning Time: 0.094 ms
 Execution Time: 1418.893 ms
(28 rows)

Q4
                                  QUERY PLAN
------------------------------------------------------------------------------
 HashAggregate (actual rows=9.00 loops=1)
   Group Key: c.company_id
   Batches: 1  Memory Usage: 32kB
   Buffers: shared hit=252
   ->  Hash Right Join (actual rows=30012.00 loops=1)
         Hash Cond: (r.company_id = c.company_id)
         Buffers: shared hit=252
         ->  Seq Scan on route r (actual rows=30012.00 loops=1)
               Buffers: shared hit=251
         ->  Hash (actual rows=9.00 loops=1)
               Buckets: 1024  Batches: 1  Memory Usage: 9kB
               Buffers: shared hit=1
               ->  Seq Scan on transport_company c (actual rows=9.00 loops=1)
                     Buffers: shared hit=1
 Planning:
   Buffers: shared hit=4
 Planning Time: 0.084 ms
 Execution Time: 4.415 ms
(18 rows)

Q5
                             QUERY PLAN
--------------------------------------------------------------------
 Limit (actual rows=2.00 loops=1)
   Buffers: shared hit=251
   ->  Sort (actual rows=3.00 loops=1)
         Sort Key: (count(*)) DESC
         Sort Method: quicksort  Memory: 25kB
         Buffers: shared hit=251
         ->  HashAggregate (actual rows=9.00 loops=1)
               Group Key: company_id
               Batches: 1  Memory Usage: 32kB
               Buffers: shared hit=251
               ->  Seq Scan on route (actual rows=30012.00 loops=1)
                     Buffers: shared hit=251
 Planning:
   Buffers: shared hit=3
 Planning Time: 0.044 ms
 Execution Time: 2.394 ms
(16 rows)

Q6
                                  QUERY PLAN
------------------------------------------------------------------------------
 HashAggregate (actual rows=6.00 loops=1)
   Group Key: route.company_id
   Filter: (avg(route.duration_min) < (InitPlan 1).col1)
   Batches: 1  Memory Usage: 32kB
   Rows Removed by Filter: 3
   Buffers: shared hit=502
   InitPlan 1
     ->  Aggregate (actual rows=1.00 loops=1)
           Buffers: shared hit=251
           ->  HashAggregate (actual rows=9.00 loops=1)
                 Group Key: route_1.company_id
                 Batches: 1  Memory Usage: 32kB
                 Buffers: shared hit=251
                 ->  Seq Scan on route route_1 (actual rows=30012.00 loops=1)
                       Buffers: shared hit=251
   ->  Seq Scan on route (actual rows=30012.00 loops=1)
         Buffers: shared hit=251
 Planning:
   Buffers: shared hit=7 read=1
 Planning Time: 2.546 ms
 Execution Time: 5.358 ms
(21 rows)

Q7
                                        QUERY PLAN
-------------------------------------------------------------------------------------------
 Hash Right Anti Join (actual rows=0.00 loops=1)
   Hash Cond: (route.company_id = c.company_id)
   Buffers: shared hit=98
   ->  Nested Loop (actual rows=30.00 loops=1)
         Buffers: shared hit=97
         ->  Nested Loop (actual rows=30.00 loops=1)
               Buffers: shared hit=7
               ->  Index Scan using names on bus_stop (actual rows=1.00 loops=1)
                     Index Cond: (stop_name = 'Дворцовая площадь'::text)
                     Index Searches: 1
                     Buffers: shared hit=3
               ->  Index Only Scan using by_stop on route_stop (actual rows=30.00 loops=1)
                     Index Cond: (stop_id = bus_stop.stop_id)
                     Heap Fetches: 0
                     Index Searches: 1
                     Buffers: shared hit=4
         ->  Index Scan using route_pkey on route (actual rows=1.00 loops=30)
               Index Cond: (route_id = route_stop.route_id)
               Index Searches: 30
               Buffers: shared hit=90
   ->  Hash (actual rows=9.00 loops=1)
         Buckets: 1024  Batches: 1  Memory Usage: 9kB
         Buffers: shared hit=1
         ->  Seq Scan on transport_company c (actual rows=9.00 loops=1)
               Buffers: shared hit=1
 Planning:
   Buffers: shared hit=32
 Planning Time: 0.204 ms
 Execution Time: 0.226 ms
(29 rows)

Q8
                                           QUERY PLAN
------------------------------------------------------------------------------------------------
 Seq Scan on transport_company c (actual rows=1.00 loops=1)
   Filter: (NOT EXISTS(SubPlan 1))
   Rows Removed by Filter: 8
   Buffers: shared hit=10516 read=1
   SubPlan 1
     ->  GroupAggregate (actual rows=0.89 loops=9)
           Group Key: r.route_id
           Filter: (count(route_stop.stop_id) < 10)
           Rows Removed by Filter: 370
           Buffers: shared hit=10515 read=1
           ->  Nested Loop Left Join (actual rows=3706.78 loops=9)
                 Buffers: shared hit=10515 read=1
                 ->  Index Scan using route_pkey on route r (actual rows=372.11 loops=9)
                       Filter: (company_id = c.company_id)
                       Rows Removed by Filter: 2974
                       Index Searches: 9
                       Buffers: shared hit=358
                 ->  Index Only Scan using by_route on route_stop (actual rows=9.96 loops=3349)
                       Index Cond: (route_id = r.route_id)
                       Heap Fetches: 0
                       Index Searches: 3349
                       Buffers: shared hit=10157 read=1
 Planning:
   Buffers: shared hit=14
 Planning Time: 0.088 ms
 Execution Time: 7.697 ms
(26 rows)

Q9
                                                     QUERY PLAN
--------------------------------------------------------------------------------------------------------------------
 Nested Loop (actual rows=1.00 loops=1)
   Buffers: shared hit=21
   ->  GroupAggregate (actual rows=1.00 loops=1)
         Group Key: route_stop.route_id
         Filter: (count(DISTINCT route_stop.stop_id) = (InitPlan 1).col1)
         Rows Removed by Filter: 3
         Buffers: shared hit=18
         InitPlan 1
           ->  Aggregate (actual rows=1.00 loops=1)
                 Buffers: shared hit=4
                 ->  Index Only Scan using by_route on route_stop route_stop_2 (actual rows=3.00 loops=1)
                       Index Cond: (route_id = 1)
                       Heap Fetches: 0
                       Index Searches: 1
                       Buffers: shared hit=4
         ->  Sort (actual rows=7.00 loops=1)
               Sort Key: route_stop.route_id, route_stop.stop_id
               Sort Method: quicksort  Memory: 25kB
               Buffers: shared hit=14
               ->  Nested Loop (actual rows=7.00 loops=1)
                     Buffers: shared hit=14
                     ->  HashAggregate (actual rows=3.00 loops=1)
                           Group Key: route_stop_1.stop_id
                           Batches: 1  Memory Usage: 32kB
                           Buffers: shared hit=4
                           ->  Index Only Scan using by_route on route_stop route_stop_1 (actual rows=3.00 loops=1)
                                 Index Cond: (route_id = 1)
                                 Heap Fetches: 0
                                 Index Searches: 1
                                 Buffers: shared hit=4
                     ->  Index Only Scan using by_stop on route_stop (actual rows=2.33 loops=3)
                           Index Cond: (stop_id = route_stop_1.stop_id)
                           Heap Fetches: 0
                           Index Searches: 3
                           Buffers: shared hit=10
   ->  Index Scan using route_pkey on route r (actual rows=1.00 loops=1)
         Index Cond: (route_id = route_stop.route_id)
         Index Searches: 1
         Buffers: shared hit=3
 Planning:
   Buffers: shared hit=16
 Planning Time: 0.122 ms
 Execution Time: 0.030 ms
(43 rows)

LOAD
SET
SET
HINTS
Q1
psql:scripts/queries.sql:3: NOTICE:  pg_hint_plan:
used hint:
SeqScan(route)
not used hint:
duplication hint:
error hint:

                   QUERY PLAN
-------------------------------------------------
 Seq Scan on route (actual rows=3336.00 loops=1)
   Filter: (company_id = 1)
   Rows Removed by Filter: 26676
   Buffers: shared hit=251
 Planning Time: 0.598 ms
 Execution Time: 2.672 ms
(6 rows)

Q2
psql:scripts/queries.sql:7: NOTICE:  pg_hint_plan:
used hint:
HashJoin(b s)
not used hint:
duplication hint:
error hint:

                                             QUERY PLAN
-----------------------------------------------------------------------------------------------------
 Unique (actual rows=30.00 loops=1)
   Buffers: shared hit=1728
   ->  Gather Merge (actual rows=30.00 loops=1)
         Workers Planned: 1
         Workers Launched: 1
         Buffers: shared hit=1728
         ->  Sort (actual rows=15.00 loops=2)
               Sort Key: r.route_number
               Sort Method: quicksort  Memory: 25kB
               Buffers: shared hit=1728
               Worker 0:  Sort Method: quicksort  Memory: 25kB
               ->  Nested Loop (actual rows=15.00 loops=2)
                     Buffers: shared hit=1720
                     ->  Hash Join (actual rows=15.00 loops=2)
                           Hash Cond: (s.stop_id = b.stop_id)
                           Buffers: shared hit=1629
                           ->  Parallel Seq Scan on route_stop s (actual rows=150017.50 loops=2)
                                 Buffers: shared hit=1622
                           ->  Hash (actual rows=1.00 loops=2)
                                 Buckets: 1024  Batches: 1  Memory Usage: 9kB
                                 Buffers: shared hit=7
                                 ->  Index Scan using names on bus_stop b (actual rows=1.00 loops=2)
                                       Index Cond: (stop_name = 'Дворцовая площадь'::text)
                                       Index Searches: 2
                                       Buffers: shared hit=7
                     ->  Index Scan using route_pkey on route r (actual rows=1.00 loops=30)
                           Index Cond: (route_id = s.route_id)
                           Index Searches: 30
                           Buffers: shared hit=91
 Planning:
   Buffers: shared hit=28
 Planning Time: 1.044 ms
 Execution Time: 22.162 ms
(33 rows)

Q3
psql:scripts/queries.sql:11: NOTICE:  pg_hint_plan:
used hint:
SeqScan(a)
SeqScan(b)
HashJoin(a b)
not used hint:
duplication hint:
error hint:

                                 QUERY PLAN
----------------------------------------------------------------------------
 HashAggregate (actual rows=840016.00 loops=1)
   Group Key: a.route_id, b.route_id
   Batches: 33  Memory Usage: 8217kB  Disk Usage: 118792kB
   Buffers: shared hit=3244, temp read=13280 written=27661
   ->  Hash Join (actual rows=4350022.00 loops=1)
         Hash Cond: (a.stop_id = b.stop_id)
         Join Filter: (a.route_id < b.route_id)
         Rows Removed by Join Filter: 4650057
         Buffers: shared hit=3244, temp read=1177 written=1177
         ->  Seq Scan on route_stop a (actual rows=300035.00 loops=1)
               Buffers: shared hit=1622
         ->  Hash (actual rows=300035.00 loops=1)
               Buckets: 262144  Batches: 2  Memory Usage: 7891kB
               Buffers: shared hit=1622, temp written=514
               ->  Seq Scan on route_stop b (actual rows=300035.00 loops=1)
                     Buffers: shared hit=1622
 Planning Time: 0.166 ms
 Execution Time: 1266.468 ms
(18 rows)

Q4
psql:scripts/queries.sql:15: NOTICE:  available indexes for IndexOnlyScan(r): carrier
psql:scripts/queries.sql:15: NOTICE:  pg_hint_plan:
used hint:
IndexOnlyScan(r carrier)
NestLoop(c r)
not used hint:
duplication hint:
error hint:

                                              QUERY PLAN
-------------------------------------------------------------------------------------------------------
 GroupAggregate (actual rows=9.00 loops=1)
   Group Key: c.company_id
   Buffers: shared hit=37 read=131
   ->  Nested Loop Left Join (actual rows=30012.00 loops=1)
         Buffers: shared hit=37 read=131
         ->  Index Scan using transport_company_pkey on transport_company c (actual rows=9.00 loops=1)
               Index Searches: 1
               Buffers: shared hit=2
         ->  Index Only Scan using carrier on route r (actual rows=3334.67 loops=9)
               Index Cond: (company_id = c.company_id)
               Heap Fetches: 0
               Index Searches: 9
               Buffers: shared hit=35 read=131
 Planning:
   Buffers: shared hit=3
 Planning Time: 0.179 ms
 Execution Time: 2.959 ms
(17 rows)

Q5
psql:scripts/queries.sql:18: NOTICE:  available indexes for IndexOnlyScan(route): carrier
psql:scripts/queries.sql:18: NOTICE:  pg_hint_plan:
used hint:
IndexOnlyScan(route carrier)
not used hint:
duplication hint:
error hint:

                                       QUERY PLAN
-----------------------------------------------------------------------------------------
 Limit (actual rows=2.00 loops=1)
   Buffers: shared hit=150
   ->  Sort (actual rows=3.00 loops=1)
         Sort Key: (count(*)) DESC
         Sort Method: quicksort  Memory: 25kB
         Buffers: shared hit=150
         ->  GroupAggregate (actual rows=9.00 loops=1)
               Group Key: company_id
               Buffers: shared hit=150
               ->  Index Only Scan using carrier on route (actual rows=30012.00 loops=1)
                     Heap Fetches: 0
                     Index Searches: 1
                     Buffers: shared hit=150
 Planning Time: 0.054 ms
 Execution Time: 2.069 ms
(15 rows)

Q6
psql:scripts/queries.sql:22: NOTICE:  available indexes for IndexOnlyScan(route): carrier
psql:scripts/queries.sql:22: NOTICE:  available indexes for IndexOnlyScan(route): carrier
psql:scripts/queries.sql:22: NOTICE:  pg_hint_plan:
used hint:
IndexOnlyScan(route carrier)
not used hint:
duplication hint:
error hint:

                                            QUERY PLAN
---------------------------------------------------------------------------------------------------
 GroupAggregate (actual rows=6.00 loops=1)
   Group Key: route.company_id
   Filter: (avg(route.duration_min) < (InitPlan 1).col1)
   Rows Removed by Filter: 3
   Buffers: shared hit=300
   InitPlan 1
     ->  Aggregate (actual rows=1.00 loops=1)
           Buffers: shared hit=150
           ->  GroupAggregate (actual rows=9.00 loops=1)
                 Group Key: route_1.company_id
                 Buffers: shared hit=150
                 ->  Index Only Scan using carrier on route route_1 (actual rows=30012.00 loops=1)
                       Heap Fetches: 0
                       Index Searches: 1
                       Buffers: shared hit=150
   ->  Index Only Scan using carrier on route (actual rows=30012.00 loops=1)
         Heap Fetches: 0
         Index Searches: 1
         Buffers: shared hit=150
 Planning Time: 0.081 ms
 Execution Time: 4.366 ms
(21 rows)

Q7
psql:scripts/queries.sql:27: NOTICE:  pg_hint_plan:
used hint:
Set(enable_hashjoin off)
not used hint:
duplication hint:
error hint:

                                           QUERY PLAN
-------------------------------------------------------------------------------------------------
 Merge Anti Join (actual rows=0.00 loops=1)
   Merge Cond: (c.company_id = route.company_id)
   Buffers: shared hit=98
   ->  Sort (actual rows=9.00 loops=1)
         Sort Key: c.company_id
         Sort Method: quicksort  Memory: 25kB
         Buffers: shared hit=1
         ->  Seq Scan on transport_company c (actual rows=9.00 loops=1)
               Buffers: shared hit=1
   ->  Sort (actual rows=28.00 loops=1)
         Sort Key: route.company_id
         Sort Method: quicksort  Memory: 25kB
         Buffers: shared hit=97
         ->  Nested Loop (actual rows=30.00 loops=1)
               Buffers: shared hit=97
               ->  Nested Loop (actual rows=30.00 loops=1)
                     Buffers: shared hit=7
                     ->  Index Scan using names on bus_stop (actual rows=1.00 loops=1)
                           Index Cond: (stop_name = 'Дворцовая площадь'::text)
                           Index Searches: 1
                           Buffers: shared hit=3
                     ->  Index Only Scan using by_stop on route_stop (actual rows=30.00 loops=1)
                           Index Cond: (stop_id = bus_stop.stop_id)
                           Heap Fetches: 0
                           Index Searches: 1
                           Buffers: shared hit=4
               ->  Index Scan using route_pkey on route (actual rows=1.00 loops=30)
                     Index Cond: (route_id = route_stop.route_id)
                     Index Searches: 30
                     Buffers: shared hit=90
 Planning:
   Buffers: shared hit=32
 Planning Time: 0.244 ms
 Execution Time: 0.089 ms
(34 rows)

Q8
psql:scripts/queries.sql:32: NOTICE:  pg_hint_plan:
used hint:
Set(enable_seqscan off)
not used hint:
duplication hint:
error hint:

                                           QUERY PLAN
------------------------------------------------------------------------------------------------
 Index Only Scan using transport_company_pkey on transport_company c (actual rows=1.00 loops=1)
   Filter: (NOT EXISTS(SubPlan 1))
   Rows Removed by Filter: 8
   Heap Fetches: 9
   Index Searches: 1
   Buffers: shared hit=10518
   SubPlan 1
     ->  GroupAggregate (actual rows=0.89 loops=9)
           Group Key: r.route_id
           Filter: (count(route_stop.stop_id) < 10)
           Rows Removed by Filter: 370
           Buffers: shared hit=10516
           ->  Nested Loop Left Join (actual rows=3706.78 loops=9)
                 Buffers: shared hit=10516
                 ->  Index Scan using route_pkey on route r (actual rows=372.11 loops=9)
                       Filter: (company_id = c.company_id)
                       Rows Removed by Filter: 2974
                       Index Searches: 9
                       Buffers: shared hit=358
                 ->  Index Only Scan using by_route on route_stop (actual rows=9.96 loops=3349)
                       Index Cond: (route_id = r.route_id)
                       Heap Fetches: 0
                       Index Searches: 3349
                       Buffers: shared hit=10158
 Planning:
   Buffers: shared hit=14
 Planning Time: 0.093 ms
 Execution Time: 8.012 ms
(28 rows)

Q9
psql:scripts/queries.sql:40: NOTICE:  pg_hint_plan:
used hint:
Set(enable_hashjoin off)
not used hint:
duplication hint:
error hint:

                                                     QUERY PLAN
--------------------------------------------------------------------------------------------------------------------
 Nested Loop (actual rows=1.00 loops=1)
   Buffers: shared hit=21
   ->  GroupAggregate (actual rows=1.00 loops=1)
         Group Key: route_stop.route_id
         Filter: (count(DISTINCT route_stop.stop_id) = (InitPlan 1).col1)
         Rows Removed by Filter: 3
         Buffers: shared hit=18
         InitPlan 1
           ->  Aggregate (actual rows=1.00 loops=1)
                 Buffers: shared hit=4
                 ->  Index Only Scan using by_route on route_stop route_stop_2 (actual rows=3.00 loops=1)
                       Index Cond: (route_id = 1)
                       Heap Fetches: 0
                       Index Searches: 1
                       Buffers: shared hit=4
         ->  Sort (actual rows=7.00 loops=1)
               Sort Key: route_stop.route_id, route_stop.stop_id
               Sort Method: quicksort  Memory: 25kB
               Buffers: shared hit=14
               ->  Nested Loop (actual rows=7.00 loops=1)
                     Buffers: shared hit=14
                     ->  HashAggregate (actual rows=3.00 loops=1)
                           Group Key: route_stop_1.stop_id
                           Batches: 1  Memory Usage: 32kB
                           Buffers: shared hit=4
                           ->  Index Only Scan using by_route on route_stop route_stop_1 (actual rows=3.00 loops=1)
                                 Index Cond: (route_id = 1)
                                 Heap Fetches: 0
                                 Index Searches: 1
                                 Buffers: shared hit=4
                     ->  Index Only Scan using by_stop on route_stop (actual rows=2.33 loops=3)
                           Index Cond: (stop_id = route_stop_1.stop_id)
                           Heap Fetches: 0
                           Index Searches: 3
                           Buffers: shared hit=10
   ->  Index Scan using route_pkey on route r (actual rows=1.00 loops=1)
         Index Cond: (route_id = route_stop.route_id)
         Index Searches: 1
         Buffers: shared hit=3
 Planning:
   Buffers: shared hit=16
 Planning Time: 0.150 ms
 Execution Time: 0.040 ms
(43 rows)
```

