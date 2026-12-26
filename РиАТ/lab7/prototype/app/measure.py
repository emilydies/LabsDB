"""Локальная проверка QT-5 на отдельном чистом стенде."""
from threading import Thread
from urllib.request import urlopen
from time import perf_counter
from json import load
from server import Handler, ThreadingHTTPServer
from db import sql

sql("""INSERT INTO rental(car_id,customer_id,start_on,end_on,price)
 SELECT 1,1,date '2020-01-01'+n,date '2020-01-02'+n,2400
 FROM generate_series(0,999) n""")

class Quiet(Handler):
    def log_message(self,*args): pass

with ThreadingHTTPServer(('127.0.0.1',0),Quiet) as http:
    Thread(target=http.serve_forever,daemon=True).start()
    url=f'http://127.0.0.1:{http.server_port}/data?start=2026-07-01&end=2026-07-04'
    times=[]
    try:
        for i in range(100):
            start=perf_counter()
            with urlopen(url,timeout=10) as response:
                data=load(response)
            times.append((perf_counter()-start)*1000)
            assert len(data['orders'])==1000 and len(data['cars'])==3
    finally:
        http.shutdown()
passed=sum(t<=2000 for t in times)
print(f'QT-5: {passed}/100 <= 2000 ms; p95={sorted(times)[94]:.1f} ms; max={max(times):.1f} ms')
assert passed>=95
