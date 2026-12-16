---
department: 42
teacher: А.В. Бржезовский
teacher_title: канд. техн. наук, доцент
theme: "Репликация транзакций"
number: 3
discipline: Методы и средства проектирования информационных систем и технологий
group: 4328
student: Д.М. Онопричук
year: 2026
---

# Постановка задачи

## Цель и задачи работы

Реализовать в БД репликацию транзакций, выполнить вставку, модификацию, удаление данных, иллюстрирующие работу репликации.

Источник — СБДРУП2025, п. 1.6. Вариант 21, автоматизированная информационная система фирмы по прокату автомобилей.

# Ход работы

## Передача данных о машинах

Офис проката ведёт таблицу car. В пункте выдачи хранится её копия. Поле id служит первичным ключом, model содержит модель, rate — суточный тариф в рублях.

1. В office создана таблица с одной машиной Polo. Публикация fleet передаёт изменения car. Для баз одного кластера слот mirror создан заранее на издателе.
2. В desk создана такая же таблица и подписка mirror с использованием готового слота. После начального копирования в обеих базах видна Polo.
3. В office добавлена Rio. На обоих узлах выполнен ALTER TABLE для столбца branch, начиная с получателя. Встроенная логическая репликация передаёт изменения строк, поэтому структуру согласуем вручную.
4. В office изменены тариф и филиал Rio, затем Rio удалена. Каждая отдельная команда изменения данных автоматически фиксируется в psql.

## Сравнение таблиц

| Этап | office | desk |
|---|---|---|
| COPY | Polo 2400 | Polo 2400 |
| INSERT | Polo 2400, Rio 3000 | Polo 2400, Rio 3000 |
| UPDATE | Polo 2400, Rio 3200, Центр | Polo 2400, Rio 3200, Центр |
| DELETE | Polo 2400 | Polo 2400 |

Передача асинхронная. После каждого действия функция show в run.sh сравнивает содержимое таблиц в порядке id и выводит обе выборки при совпадении. Если данные не совпадают после 100 попыток, скрипт завершается с ошибкой.

# Проверка результата

![Тариф Rio на подписчике](imgs/result.png)

Для повторения опыта в каталоге работы выполняется команда `LIVE=1 bash run.sh`. Скрипт запускает PostgreSQL 18 из Postgres.app через отдельный Unix-сокет. После выхода из psql командой `\q` временный кластер удаляется. Протокол сохраняется в каталоге `results`.

# Вывод

Подписчик получил исходную запись, вставку, изменение и удаление Rio. Запросы изменения строк выполнялись только в офисе. Столбец branch добавлен отдельно в каждой базе.

# Приложение. Код

## desk.sql

```sql
\ir schema.sql
CREATE SUBSCRIPTION mirror CONNECTION :'conn'
PUBLICATION fleet WITH (create_slot=false);
```


## office.sql

```sql
\ir schema.sql
INSERT INTO car VALUES(1,'Polo',2400);
CREATE PUBLICATION fleet FOR TABLE car;
-- Обе базы в одном кластере, поэтому слот создаём заранее.
SELECT pg_create_logical_replication_slot('mirror','pgoutput');
```


## schema.sql

```sql
CREATE TABLE car(id int PRIMARY KEY, model text NOT NULL, rate int CHECK(rate>0));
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
```

# Приложение. Протокол эксперимента

```text
COPY
office
 id | model | rate
----+-------+------
  1 | Polo  | 2400
(1 row)

desk
 id | model | rate
----+-------+------
  1 | Polo  | 2400
(1 row)

INSERT INTO car VALUES(2,'Rio',3000)
INSERT 0 1
INSERT
office
 id | model | rate
----+-------+------
  1 | Polo  | 2400
  2 | Rio   | 3000
(2 rows)

desk
 id | model | rate
----+-------+------
  1 | Polo  | 2400
  2 | Rio   | 3000
(2 rows)

ALTER TABLE car ADD branch text
ALTER TABLE
ALTER TABLE car ADD branch text
ALTER TABLE
UPDATE car SET rate=3200,branch='Центр' WHERE id=2
UPDATE 1
UPDATE
office
 id | model | rate | branch
----+-------+------+--------
  1 | Polo  | 2400 |
  2 | Rio   | 3200 | Центр
(2 rows)

desk
 id | model | rate | branch
----+-------+------+--------
  1 | Polo  | 2400 |
  2 | Rio   | 3200 | Центр
(2 rows)

DELETE FROM car WHERE id=2
DELETE 1
DELETE
office
 id | model | rate | branch
----+-------+------+--------
  1 | Polo  | 2400 |
(1 row)

desk
 id | model | rate | branch
----+-------+------+--------
  1 | Polo  | 2400 |
(1 row)
```

