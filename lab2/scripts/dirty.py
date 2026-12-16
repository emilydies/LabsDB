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
