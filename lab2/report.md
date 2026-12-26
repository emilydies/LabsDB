---
department: 42
teacher: А.В. Бржезовский
teacher_title: канд. техн. наук, доцент
theme: "Транзакции и блокировки"
number: 2
discipline: Методы и средства проектирования информационных систем и технологий
group: 4328
student: Д.М. Онопричук
year: 2026
---

# Постановка задачи

## Цель и задачи работы

Смоделировать в БД грязное чтение, неповторяемое чтение, фантомы, изменяя уровень изоляции транзакций продемонстрировать их исключение, сформировать отчеты о блокировках, пояснить их содержание. Смоделировать в БД тупик (взаимную блокировку), получить с помощью приложения SQL Server Profiler или его аналога отчет о тупике, пояснить его содержание.

Источник — СБД2УП2024, п. 10.5. Вариант 7, автобусные маршруты.

# Ход работы

## Чтение маршрутов первой компании

Из busroutes перенесены 12 строк таблицы route. В сеансе A повторяется один запрос.

```sql
SELECT route_number FROM route WHERE company_id=1 ORDER BY route_id;
```

Сеанс B в одной транзакции меняет номер 101 на 101X и добавляет NEW. В A запрос выполняется до изменений, после изменений до фиксации и после COMMIT сеанса B. Для следующего опыта исходные строки восстанавливаются.

| Изоляция A       | Начало        | До COMMIT B   | После COMMIT B      |
| ---------------- | ------------- | ------------- | ------------------- |
| READ UNCOMMITTED | 101, 118, 150 | 101, 118, 150 | 101X, 118, 150, NEW |
| READ COMMITTED   | 101, 118, 150 | 101, 118, 150 | 101X, 118, 150, NEW |
| REPEATABLE READ  | 101, 118, 150 | 101, 118, 150 | 101, 118, 150       |
| SERIALIZABLE     | 101, 118, 150 | 101, 118, 150 | 101, 118, 150       |

На первых двух уровнях каждый запрос получает свежий снимок. После фиксации изменилось значение той же строки (неповторяемое чтение) и появилась дополнительная строка NEW (фантом). На старших уровнях исходная выборка сохраняется. В PostgreSQL READ UNCOMMITTED работает как READ COMMITTED.

## Взаимная блокировка

Сеанс A блокирует строку 1 через FOR UPDATE, а B — строку 2. Затем каждый запрашивает строку другого. Monitor получает сведения из pg_locks и pg_stat_activity. В данном прогоне процесс 8676 удерживал ExclusiveLock на своей транзакции 766 и ждал ShareLock на 767. Процесс 8682 ждал 766, удерживая 767. Встречные ссылки pg_blocking_pids показывают цикл. Значение f в поле granted означает ожидание. Обе табличные блокировки RowShareLock совместимы.

Сервер прервал транзакцию процесса 8676 с кодом 40P01, второй процесс получил строку 1. В конце скрипт откатил транзакции. При следующем запуске номера процессов и выбор жертвы могут измениться.

## Контрольный опыт с грязным чтением и откатом

Для наблюдения самой аномалии в SQLite открыты два подключения к одной базе в памяти с общим кэшем. Загружены идентификаторы и номера из той же выгрузки route. Сеанс B меняет 101 на 101X и затем отменяет транзакцию. Между UPDATE и ROLLBACK сеанс A запрашивает номер.

| Настройка читателя SQLite | До отката B          | После отката B |
| ------------------------- | -------------------- | -------------- |
| read_uncommitted = 1      | 101X                 | 101            |
| read_uncommitted = 0      | Чтение заблокировано | 101            |

В первом случае A использовал значение, которое так и не стало частью подтверждённых данных. Во втором случае SQLite вернул ошибку блокировки таблицы, после отката запрос повторён. PostgreSQL в основном опыте позволяет читать старую подтверждённую версию 101 без ожидания завершения B. Скрипт dirty.py и отдельный протокол приведены в приложениях.

# Проверка результата

![Цикл ожидания транзакций](imgs/result.png)

Для повторения опыта в каталоге работы выполняется команда `LIVE=1 bash run.sh`. Скрипт запускает PostgreSQL 18 из Postgres.app через отдельный Unix-сокет. После выхода из psql командой `\q` временный кластер удаляется. Протокол сохраняется в каталоге `results`.

# Вывод

Стабильный снимок исключил обе наблюдаемые аномалии. Для предотвращения тупика обеим транзакциям следует захватывать строки в порядке возрастания route_id. После 40P01 требуется откат и повтор всей транзакции.

# Приложение. Код

## base.sql

```sql
CREATE TABLE route(route_id int PRIMARY KEY, route_number text UNIQUE,
 company_id int, license_id int, description text);
```

## dirty.py

```python
"""Два подключения к одной временной базе SQLite с общим кэшем."""
import sqlite3
from pathlib import Path

def connect():
    return sqlite3.connect("file:routes?mode=memory&cache=shared",
                           uri=True, isolation_level=None)

a, b = connect(), connect()
a.execute("CREATE TABLE route(id INTEGER PRIMARY KEY, number TEXT)")
rows = [line.split("\t")[:2] for line in Path("scripts/route.tsv").read_text().splitlines()]
a.executemany("INSERT INTO route VALUES(?,?)", rows)
for mode in (1, 0):
    a.execute(f"PRAGMA read_uncommitted={mode}")
    print("A read_uncommitted =", mode)
    b.execute("BEGIN")
    b.execute("UPDATE route SET number='101X' WHERE id=1")
    query = "SELECT number FROM route WHERE id=1"
    try:
        value = a.execute(query).fetchone()[0]
        print("A before rollback:", value)
        assert mode == 1 and value == "101X"
    except sqlite3.OperationalError as error:
        print("A before rollback:", error)
        assert mode == 0 and "locked" in str(error)
    b.rollback()
    value = a.execute(query).fetchone()[0]
    print("A after rollback:", value)
    assert value == "101"
a.close()
b.close()
```

## demo.py

```python
import subprocess as sp
import time

def connect(name):
    p=sp.Popen(['psql','-X','-qAt','-v','VERBOSITY=verbose'],
               stdin=sp.PIPE,stdout=sp.PIPE,stderr=sp.STDOUT,text=True)
    p.name=name
    run(p,"SET application_name='"+name+"'; SET statement_timeout='8s'")
    return p

def send(p,q):
    print(p.name+'>',q)
    p.stdin.write(q+';\n\\echo END\n')
    p.stdin.flush()

def read(p,expected=''):
    lines=[]
    for line in p.stdout:
        if line.strip()=='END': break
        lines.append(line.rstrip())
    else: raise RuntimeError('connection lost')
    result='\n'.join(lines)
    if result: print(result)
    if 'ERROR' in result and not (expected and expected in result):
        raise RuntimeError(result)
    return result

def run(p,q):
    send(p,q)
    return read(p)

a,b,m=map(connect,['A','B','Monitor'])
query="SELECT route_number FROM route WHERE company_id=1 ORDER BY route_id"
for level in ['READ UNCOMMITTED','READ COMMITTED','REPEATABLE READ','SERIALIZABLE']:
    print('\n---',level)
    run(a,'BEGIN ISOLATION LEVEL '+level)
    initial=run(a,query)
    run(b,"BEGIN; UPDATE route SET route_number='101X' WHERE route_id=1")
    run(b,"INSERT INTO route VALUES(99,'NEW',1,1,'Тест')")
    before=run(a,query)
    run(b,'COMMIT')
    after=run(a,query)
    assert before==initial
    if level in ['READ COMMITTED','READ UNCOMMITTED']:
        assert after.splitlines()==['101X','118','150','NEW']
    else:
        assert after==initial
    run(a,'COMMIT')
    run(b,"DELETE FROM route WHERE route_id=99; UPDATE route SET route_number='101' WHERE route_id=1")

lock="SELECT route_id FROM route WHERE route_id={} FOR UPDATE"
for p,i in [(a,1),(b,2)]:
    run(p,"SET deadlock_timeout='2s'; BEGIN; "+lock.format(i))
send(a,lock.format(2))
time.sleep(.2)
send(b,lock.format(1))
time.sleep(.25)
run(m,"""SELECT application_name,pid,wait_event,pg_blocking_pids(pid)
FROM pg_stat_activity WHERE application_name IN ('A','B') ORDER BY 1""")
run(m,"""SELECT application_name,pid,locktype,relation::regclass,transactionid,mode,granted
FROM pg_locks JOIN pg_stat_activity USING(pid)
WHERE application_name IN ('A','B') AND (relation='route'::regclass
OR locktype='transactionid') ORDER BY 1,3,7""")
errors=[read(a,'40P01'),read(b,'40P01')]
assert '40P01' in ''.join(errors)
for p in a,b,m:
    run(p,'ROLLBACK' if p!=m else 'SELECT count(*) FROM route')
    p.stdin.close()
    p.wait()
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
sql -c "COPY route FROM STDIN" < scripts/route.tsv
LC_ALL=C python3 scripts/demo.py | tee results/locks.txt
python3 scripts/dirty.py | tee results/dirty.txt
if [[ ${LIVE:-0} == 1 ]]; then
  echo "Для завершения введите \q"
  psql -X -P pager=off
fi
```

# Приложение. Протокол эксперимента

```text
A> SET application_name='A'; SET statement_timeout='8s'
B> SET application_name='B'; SET statement_timeout='8s'
Monitor> SET application_name='Monitor'; SET statement_timeout='8s'

--- READ UNCOMMITTED
A> BEGIN ISOLATION LEVEL READ UNCOMMITTED
A> SELECT route_number FROM route WHERE company_id=1 ORDER BY route_id
101
118
150
B> BEGIN; UPDATE route SET route_number='101X' WHERE route_id=1
B> INSERT INTO route VALUES(99,'NEW',1,1,'Тест')
A> SELECT route_number FROM route WHERE company_id=1 ORDER BY route_id
101
118
150
B> COMMIT
A> SELECT route_number FROM route WHERE company_id=1 ORDER BY route_id
101X
118
150
NEW
A> COMMIT
B> DELETE FROM route WHERE route_id=99; UPDATE route SET route_number='101' WHERE route_id=1

--- READ COMMITTED
A> BEGIN ISOLATION LEVEL READ COMMITTED
A> SELECT route_number FROM route WHERE company_id=1 ORDER BY route_id
101
118
150
B> BEGIN; UPDATE route SET route_number='101X' WHERE route_id=1
B> INSERT INTO route VALUES(99,'NEW',1,1,'Тест')
A> SELECT route_number FROM route WHERE company_id=1 ORDER BY route_id
101
118
150
B> COMMIT
A> SELECT route_number FROM route WHERE company_id=1 ORDER BY route_id
101X
118
150
NEW
A> COMMIT
B> DELETE FROM route WHERE route_id=99; UPDATE route SET route_number='101' WHERE route_id=1

--- REPEATABLE READ
A> BEGIN ISOLATION LEVEL REPEATABLE READ
A> SELECT route_number FROM route WHERE company_id=1 ORDER BY route_id
101
118
150
B> BEGIN; UPDATE route SET route_number='101X' WHERE route_id=1
B> INSERT INTO route VALUES(99,'NEW',1,1,'Тест')
A> SELECT route_number FROM route WHERE company_id=1 ORDER BY route_id
101
118
150
B> COMMIT
A> SELECT route_number FROM route WHERE company_id=1 ORDER BY route_id
101
118
150
A> COMMIT
B> DELETE FROM route WHERE route_id=99; UPDATE route SET route_number='101' WHERE route_id=1

--- SERIALIZABLE
A> BEGIN ISOLATION LEVEL SERIALIZABLE
A> SELECT route_number FROM route WHERE company_id=1 ORDER BY route_id
101
118
150
B> BEGIN; UPDATE route SET route_number='101X' WHERE route_id=1
B> INSERT INTO route VALUES(99,'NEW',1,1,'Тест')
A> SELECT route_number FROM route WHERE company_id=1 ORDER BY route_id
101
118
150
B> COMMIT
A> SELECT route_number FROM route WHERE company_id=1 ORDER BY route_id
101
118
150
A> COMMIT
B> DELETE FROM route WHERE route_id=99; UPDATE route SET route_number='101' WHERE route_id=1
A> SET deadlock_timeout='2s'; BEGIN; SELECT route_id FROM route WHERE route_id=1 FOR UPDATE
1
B> SET deadlock_timeout='2s'; BEGIN; SELECT route_id FROM route WHERE route_id=2 FOR UPDATE
2
A> SELECT route_id FROM route WHERE route_id=2 FOR UPDATE
B> SELECT route_id FROM route WHERE route_id=1 FOR UPDATE
Monitor> SELECT application_name,pid,wait_event,pg_blocking_pids(pid)
FROM pg_stat_activity WHERE application_name IN ('A','B') ORDER BY 1
A|8676|transactionid|{8682}
B|8682|transactionid|{8676}
Monitor> SELECT application_name,pid,locktype,relation::regclass,transactionid,mode,granted
FROM pg_locks JOIN pg_stat_activity USING(pid)
WHERE application_name IN ('A','B') AND (relation='route'::regclass
OR locktype='transactionid') ORDER BY 1,3,7
A|8676|relation|route||RowShareLock|t
A|8676|transactionid||767|ShareLock|f
A|8676|transactionid||766|ExclusiveLock|t
A|8676|tuple|route||AccessExclusiveLock|t
B|8682|relation|route||RowShareLock|t
B|8682|transactionid||766|ShareLock|f
B|8682|transactionid||767|ExclusiveLock|t
B|8682|tuple|route||AccessExclusiveLock|t
ERROR:  40P01: deadlock detected
DETAIL:  Process 8676 waits for ShareLock on transaction 767; blocked by process 8682.
Process 8682 waits for ShareLock on transaction 766; blocked by process 8676.
HINT:  See server log for query details.
CONTEXT:  while locking tuple (0,2) in relation "route"
LOCATION:  DeadLockReport, deadlock.c:1138
1
A> ROLLBACK
B> ROLLBACK
Monitor> SELECT count(*) FROM route
12

SQLite
A read_uncommitted = 1
A before rollback: 101X
A after rollback: 101
A read_uncommitted = 0
A before rollback: database table is locked: route
A after rollback: 101
```
