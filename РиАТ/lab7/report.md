---
department: 42
teacher: А.В. Бржезовский
teacher_title: канд. техн. наук, доцент
theme: "Интерфейс пользователя и слой доступа к данным. Прокат автомобилей"
number: 7
discipline: Разработка и анализ требований
group: 4328
student: Д.М. Онопричук
year: 2026
variant: 21
---

# Постановка задачи

**Вариант 21.** Автоматизированная информационная система фирмы по прокату автомобилей.

## Цель работы

Реализовать формы, слой доступа к данным и обработку операций проката в PostgreSQL.

# Ход работы

## Архитектура

![Запрос от браузера до рабочей базы и реплики](imgs/arch.png)

Браузер загружает index.html. Функция show получает данные и строит активную форму. Номер запроса seq предотвращает замену новой формы запоздавшим ответом. Функция post передаёт действие и запрашивает новое состояние после сохранения.

Модуль server.py обрабатывает HTTP и проверяет продолжительность периода для поиска. Модуль db.py выбирает фиксированную SQL-команду и передаёт значения как переменные psql с экранированием литералов. Каждая команда записи выполняется отдельной транзакцией. Повторный запуск psql для каждой выборки допустим на учебном объёме. Для большого числа одновременных запросов понадобится пул соединений.

| Запрос | Поля | Обработчик и результат |
| --- | --- | --- |
| GET /data | start, end | data возвращает cars, clients, orders, summary, events |
| POST /customer | name, phone | act добавляет клиента |
| POST /book | car, customer, start, end | act вызывает процедуру book |
| POST /state | id, state | act меняет статус, триггер проверяет переход |

GET возвращает 400 при недопустимых датах. POST принимает application/json, для другого типа возвращается 415. Отказ записи приводит к 409 с текстом для пользователя. Успешная запись возвращает 200. Выборки формы выполняются раздельно, поэтому при параллельной работе перед выдачей нужно проверять актуальное состояние.

## Зависимости и пример обмена


![Модули запуска, проверки и обработки запросов](imgs/modules.png)

Для нового заказа браузер передаёт идентификаторы машины и клиента и две даты. Пример запроса к локальному серверу при свободном Polo приведён ниже.

```http
POST /book HTTP/1.1
Host: 127.0.0.1:8765
Content-Type: application/json

{"car":1,"customer":1,"start":"2026-07-01","end":"2026-07-04"}
```

Ответ 200 содержит строку «Сохранено». Для повторения пересекающегося заказа сервер возвращает 409. Текст отказа остаётся у формы. Пример чтения после операции — `GET /data?start=2026-07-01&end=2026-07-04`. Успешная бронь исключает автомобиль из cars, а в orders появляется запись с суммой 7200.

## Запуск стенда

В Терминале macOS перейдите в каталог prototype. Нужны Postgres.app 18, Python 3 и свободный порт 8765. Выполните `bash run.sh`, затем откройте [локальную страницу](http://127.0.0.1:8765). Для завершения нажмите Ctrl+C. Стенд удаляет только созданный им временный кластер. В следующий раз загрузятся исходные данные. Для независимого тестового прогона выполните `bash run.sh test`. Протокол сохраняется в results/tests.txt. Для измерения QT-5 выполните `bash run.sh measure` на отдельном стенде. Результат записывается в results/measure.txt.

## Физическая ER-модель PostgreSQL

![Таблицы, типы столбцов, первичные и внешние ключи](imgs/physical.png)

## Целостность и индексы

Первичные и уникальные ключи обеспечивают идентификацию машин и клиентов. Ссылки из rental запрещают заказ несуществующей машины или клиента. Полуоткрытый диапазон [start_on, end_on) позволяет повторную бронь в день возврата. Ограничение EXCLUDE использует GiST и btree_gist для сравнения номера автомобиля и пересечения дат. Даже если два оператора видели один свободный автомобиль, пересекающиеся активные заказы не будут сохранены одновременно.

Частичный уникальный индекс one_out защищает от двойной выдачи по смежным заказам. Индекс client_history предназначен для поиска истории по клиенту и дате. В штатном прототипе нет прямого редактирования начальных тарифов или удаления заказов.

## Серверные операции

Процедура book получает два ключа и две даты. Тариф считывается из car, поле amount генерируется сервером. BEFORE-триггер guard проверяет переход. AFTER-триггер log создаёт событие в той же транзакции. При отказе записи в журнал откатывается и операция заказа. Представление summary соединяет весь парк с закрытыми заказами через LEFT JOIN. Фильтр статуса размещён в ON, поэтому видны машины с нулевым результатом.

## Репликация

Скрипт run.sh создаёт office и mirror в одном временном кластере с wal_level=logical. Сначала schema.sql выполняется с обеих сторон. Начальные данные, процедуры, триггеры и представление создаются только в office. Публикация park включает четыре таблицы. Слот park_sub создаётся до подписки, поэтому используется create_slot=false. После начального копирования подписчик применяет изменения строк асинхронно.

TC-16 сопоставляет строки всех таблиц в порядке ключей после изменений. На подписчике не выполняются пользовательские записи. Последовательности и изменение схемы не синхронизируются этим опытом. Копия служит для сверки и не является независимым резервным сервером.

## Контрольный пример

Через браузер зарегистрирован клиент № 3. Для Polo выполнены бронирование, выдача и возврат. Повторный заказ отменён. В отчёте после первой операции показаны 7200 рублей.

![Поиск по датам](imgs/cars.png)


![Созданная бронь](imgs/orders.png)


![Сводка руководителя](imgs/summary.png)


![Отмена второй заявки](imgs/cancel.png)


![Сообщение при отклонённой операции](imgs/duplicate.png)

# Приложение. Код прототипа

## app/schema.sql

```sql
CREATE EXTENSION btree_gist;
CREATE TABLE car(
 id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 plate text UNIQUE NOT NULL, model text NOT NULL,
 rate int NOT NULL CHECK(rate BETWEEN 1 AND 100000));
CREATE TABLE customer(
 id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 name text NOT NULL CHECK(length(trim(name)) BETWEEN 2 AND 60),
 phone text UNIQUE NOT NULL CHECK(phone ~ '^[0-9]{11}$'));
CREATE TABLE rental(
 id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 car_id int NOT NULL REFERENCES car, customer_id int NOT NULL REFERENCES customer,
 start_on date NOT NULL, end_on date NOT NULL,
 CHECK(end_on-start_on BETWEEN 1 AND 30),
 price int NOT NULL CHECK(price BETWEEN 1 AND 100000),
 amount int GENERATED ALWAYS AS ((end_on-start_on)*price) STORED,
 state text NOT NULL DEFAULT 'Бронь' CHECK(state IN ('Бронь','Выдан','Закрыт','Отмена')),
 EXCLUDE USING gist(car_id WITH =, daterange(start_on,end_on,'[)') WITH &&)
 WHERE (state IN ('Бронь','Выдан')));
CREATE UNIQUE INDEX one_out ON rental(car_id) WHERE state='Выдан';
CREATE INDEX client_history ON rental(customer_id,start_on);
CREATE TABLE event_log(
 id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 rental_id int NOT NULL REFERENCES rental, state text NOT NULL,
 at_time timestamptz NOT NULL DEFAULT now());
```


## app/logic.sql

```sql
INSERT INTO car(plate,model,rate) VALUES
 ('А101АА','Volkswagen Polo',2400),('В202ВВ','Kia Rio',3000),('С303СС','Ford Focus',3300);
INSERT INTO customer(name,phone) VALUES ('Клиент 01','70000000001'),('Клиент 02','70000000002');

CREATE FUNCTION guard_state() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='INSERT' THEN
   IF NEW.state<>'Бронь' THEN RAISE EXCEPTION 'Начните с брони'; END IF;
 ELSIF NOT ((OLD.state='Бронь' AND NEW.state IN ('Выдан','Отмена'))
          OR (OLD.state='Выдан' AND NEW.state='Закрыт')) THEN
   RAISE EXCEPTION 'Переход запрещён';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER guard BEFORE INSERT OR UPDATE OF state ON rental
 FOR EACH ROW EXECUTE FUNCTION guard_state();

CREATE FUNCTION log_state() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 INSERT INTO event_log(rental_id,state) VALUES(NEW.id,NEW.state);
 RETURN NEW;
END $$;
CREATE TRIGGER log AFTER INSERT OR UPDATE OF state ON rental
 FOR EACH ROW EXECUTE FUNCTION log_state();

CREATE PROCEDURE book(c int,u int,a date,b date) LANGUAGE plpgsql AS $$
BEGIN
 INSERT INTO rental(car_id,customer_id,start_on,end_on,price)
 VALUES(c,u,a,b,(SELECT rate FROM car WHERE id=c));
END $$;
CREATE VIEW summary AS
 SELECT c.id,c.model,count(r.id) AS trips,coalesce(sum(r.amount),0) AS revenue
 FROM car c LEFT JOIN rental r ON c.id=r.car_id AND r.state='Закрыт'
 GROUP BY c.id;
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
```


## app/db.py

```python
import subprocess,json

def sql(statement,db='office',**values):
    cmd=['psql','-XqAt','-v','ON_ERROR_STOP=1','-d',db]
    for key,value in values.items():
        cmd.extend(['-v',key+'='+str(value)])
    p=subprocess.run(cmd,input=statement+';\n',text=True,capture_output=True)
    if p.returncode:
        raise ValueError(p.stderr)
    return p.stdout.strip()

def rows(query,**args):
    return json.loads(sql("SELECT coalesce(json_agg(t),'[]') FROM ("+query+") t",**args))

def act(action,d):
    if action=='customer':
        sql("INSERT INTO customer(name,phone) VALUES(trim(:'n'),:'p')",n=d['name'],p=d['phone'])
    elif action=='book':
        sql("CALL book(:'c',:'u',:'a',:'b')",c=d['car'],u=d['customer'],a=d['start'],b=d['end'])
    elif action=='state':
        result=sql("UPDATE rental SET state=:'s' WHERE id=:'i' RETURNING id",s=d['state'],i=d['id'])
        if not result: raise ValueError('Нет заказа')
    else: raise ValueError('Нет операции')

def data(a,b):
    return dict(cars=rows("""SELECT * FROM car WHERE NOT EXISTS(
      SELECT FROM rental WHERE car_id=car.id AND state IN ('Бронь','Выдан')
      AND start_on<:'b'::date AND end_on>:'a'::date) ORDER BY id""",a=a,b=b),
      clients=rows('SELECT * FROM customer ORDER BY id DESC'),
      orders=rows("""SELECT r.*,c.model,u.name FROM rental r JOIN car c ON c.id=r.car_id
        JOIN customer u ON u.id=r.customer_id ORDER BY r.id DESC"""),
      summary=rows('SELECT * FROM summary ORDER BY id'),
      events=rows("SELECT rental_id,state,to_char(at_time,'DD.MM.YYYY HH24:MI') AS stamp FROM event_log ORDER BY id DESC"))
```


## app/server.py

```python
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from urllib.parse import urlsplit,parse_qs
from pathlib import Path
from datetime import date
import json,db

class Handler(BaseHTTPRequestHandler):
    def reply(self,obj,status=200,html=False):
        body=obj if html else json.dumps(obj).encode()
        self.send_response(status)
        self.send_header('Content-Type',('text/html' if html else 'application/json')+'; charset=utf-8')
        self.end_headers()
        self.wfile.write(body)
    def do_GET(self):
        if self.path=='/':
            return self.reply(Path(__file__).with_name('index.html').read_bytes(),html=True)
        if urlsplit(self.path).path!='/data': return self.reply({},404)
        try:
            q=parse_qs(urlsplit(self.path).query)
            a,b=[date.fromisoformat(q[k][0]) for k in ('start','end')]
            if not 1<=(b-a).days<=30: raise ValueError()
            self.reply(db.data(a,b))
        except (ValueError,KeyError): self.reply('Срок проката от 1 до 30 суток',400)
    def do_POST(self):
        if self.headers.get_content_type()!='application/json': return self.reply({},415)
        try:
            db.act(self.path[1:],json.loads(self.rfile.read(int(self.headers['Content-Length']))))
            self.reply('Сохранено')
        except (TypeError,KeyError,ValueError) as e:
            msg={'/book':'Проверьте срок, клиента и доступность машины',
                 '/state':'Переход запрещён или машина уже выдана',
                 '/customer':'Проверьте имя и уникальность телефона из 11 цифр'}
            self.reply(msg.get(self.path,'Проверьте данные'),409)

if __name__=='__main__':
    print('http://127.0.0.1:8765',flush=True)
    ThreadingHTTPServer(('127.0.0.1',8765),Handler).serve_forever()
```


## app/index.html

```html
<!doctype html><html lang="ru"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Пробег · Прокат</title>
<style>
*{box-sizing:border-box}
body{margin:0;background:#f8f6f0;color:#302b24;font:15px/1.5 Arial,sans-serif;display:grid;grid-template-columns:215px minmax(0,1fr)}
header{background:#fffcf6;border-right:1px solid #e6dfd3;padding:36px 18px;min-height:100vh}
header b,nav button{display:flex;align-items:center;gap:12px}
header b{font-size:27px;letter-spacing:-1px;margin-left:12px}
header b:before{content:"";width:33px;height:26px;background:repeating-linear-gradient(90deg,#c74420 0 8px,transparent 8px 12px);transform:skew(-22deg)}
small{display:block;color:#867660;font-size:11px;letter-spacing:1.6px;margin:6px 12px 40px}
button,input,select{font:inherit;border:1px solid #dcd5c9;border-radius:10px;padding:11px 14px;max-width:100%;color:inherit;background:white}
button{cursor:pointer;background:#b93d19;color:white;border:0;font-weight:600}
button:hover{background:#932e10}
nav button{background:transparent;color:#665d52;width:100%;margin-bottom:6px;padding:14px}
nav button:hover,td button+button:hover{background:#f4ede3}
nav .on{background:#ffe5d4;color:#a3300e}
nav svg{width:21px;height:21px}
:focus-visible{outline:3px solid #e18143;outline-offset:3px}
main{width:93%;max-width:1140px;margin:42px auto;min-width:0}
h1{font-size:clamp(26px,3vw,36px);letter-spacing:-1.3px;margin:0 0 4px;line-height:1.2}
p,label{color:#706656}p{margin-top:8px}
section,form,article{background:#fffefa;border:1px solid #e7e1d7;border-radius:18px;overflow:auto}
section,form{margin:24px 0;padding:20px}
form{display:flex;align-items:end;gap:16px;flex-wrap:wrap}
label{flex:1 1 155px;font-size:14px}
label:has(select){flex-basis:200px}
input,select{display:block;width:100%;margin-top:6px;color:#302b24;font-size:15px;height:45px}
form button{padding-inline:30px;height:45px;background:#38322c}
[hidden]{display:none!important}
.fleet{background:none;border:0;padding:0;display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,274px),1fr));gap:18px}
.fleet h2{grid-column:1/-1;font-size:19px;margin:6px 0 -4px}
.fleet h2 span{float:right;color:#746654;font-size:14px;font-weight:400}
article{overflow:hidden;padding-bottom:18px}
article svg{display:block;width:100%}
h3{margin:16px 18px 4px;font-size:21px;letter-spacing:-.6px}
article p{margin:0 18px 14px;font-size:14px}
article div{margin:0 18px 14px;border-top:1px dashed #ded4c5;padding-top:13px;display:flex;align-items:center;justify-content:space-between}
article button{width:calc(100% - 36px);margin:0 18px}
b{font-size:22px}
table{width:100%;border-collapse:collapse;white-space:nowrap;font-variant-numeric:tabular-nums}
td,th{text-align:left;padding:14px 8px;border-bottom:1px solid #eee8df}
th{font-size:13px;color:#746654}
tr:last-child td{border:0}td button{margin:2px;padding:8px 10px}
td button+button{background:#f9e5d7;color:#86321b}
em{background:#ffe5af;color:#673c0e;padding:6px 10px;border-radius:20px;font-style:normal}
em[data-state="Выдан"]{background:#ffd8bf;color:#7b3016}
em[data-state="Закрыт"]{background:#e8e9c9;color:#474919}
em[data-state="Отмена"]{background:#eee3de;color:#60483c}
output:not(:empty){display:block;color:#942915;background:#ffe5d4;padding:12px 16px;margin-bottom:16px;border-radius:10px}
output.ok{color:#465323;background:#e6eed5}
@media(max-width:900px){
 body{display:block}header{min-height:0;padding:10px 3%;border-bottom:1px solid #ded4c5}
 header b{font-size:21px}small{display:none}nav{display:flex;margin-top:8px}
 nav button{flex-direction:column;gap:3px;font-size:12px;padding:7px 0;margin:0}
 main{margin:24px auto}form,section{padding:14px}form{gap:10px}form button{flex:auto}
}
</style>
<header><b>Пробег</b><small>ПУНКТ ПРОКАТА</small><nav aria-label="Разделы"></nav></header>
<main><output role="status"></output><div id="view"></div></main>
<script>
const $=s=>document.querySelector(s), tabs=['Подбор','Клиенты','Заказы','Отчёт','Журнал']
let tab=0,start='2026-07-01',end='2026-07-04',client=1,seq=0
const esc=x=>String(x).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;')
const money=n=>n.toLocaleString('ru-RU')+' ₽'
const icons=[
 'M3 11l2-6h14l2 6v8h-3v-2H6v2H3z M3 11h18 M6 14h2m8 0h2',
 'M15 8a4 4 0 1 1-8 0 4 4 0 1 1 8 0 M3 21a8 7 0 0 1 16 0 M18 5q6 4 0 7m1 3q3 1 3 5',
 'M5 5h14v16H5z M9 3h6v4H9z M9 12h6m-6 4h4',
 'M3 3v18h18 M8 16v-4m5 4V6m5 10V9',
 'M3 11a9 9 0 1 1 2 7 M3 5v6h6 M12 7v6l4 2'
]
function illustration(id){
 const [sky,hill,paint]=[['#fae2c6','#edb381','#ce522e'],['#e3eadc','#aebda3','#4c7671'],['#f5e8c9','#ddbd84','#dc942a']][(id-1)%3]
 return `<svg viewBox="0 0 320 154" aria-hidden="true">
 <rect width="320" height="154" fill="${sky}"/><circle cx="${id===2?245:76}" cy="51" r="32" fill="#fff9dd"/>
 <path fill="${hill}" d="M0 85L62 59 125 82 226 42 320 70V154H0Z"/>
 <path fill="#fff" opacity=".42" d="M0 77Q55 75 153 94T320 72V154H0Z"/>
 <ellipse cx="160" cy="127" rx="131" ry="6" fill="#49352c" opacity=".2"/>
 <g transform="translate(11 22) scale(.94)" stroke-linejoin="round">
 <path fill="${paint}" d="M21 91L22 73Q23 68 29 67 ${id===3?'L39 66 53 51Q60 37 68 38':'L52 62Q77 39 88 38'} Q124 34 162 38Q178 39 214 63L258 69Q281 72 282 94L274 99H26Z"/>
 <path fill="#303438" d="M58 62${id===3?'L68 43':'L89 43'}H118V61ZM126 43H160Q175 45 202 61H126Z"/>
 <path fill="#fff" opacity=".23" d="M68 61L102 43H114L81 61ZM134 61L161 44 173 48 148 61Z"/>
 <path fill="#422b22" opacity=".26" d="M21 89H281V98H21Z"/>
 <path stroke="#342e28" stroke-width="3" stroke-linecap="round" d="M129 69h11m-54 0h10"/>
 <path fill="#fff8d3" d="M250 72L272 74 279 81H259Z"/><path fill="#962d1b" d="M23 72H44L38 79H22Z"/>
 ${[65,233].map(x=>`<circle cx="${x}" cy="94" r="22" fill="#302e2b"/><circle cx="${x}" cy="94" r="13" fill="#f3ede1"/><circle cx="${x}" cy="94" r="6" fill="#89837c"/>`).join('')}
 </g></svg>`
}
function grid(head,rows){
 return '<section><table><tr>'+head.split('|').map(v=>'<th>'+v+'</th>').join('')+'</tr>'+
 rows.map(row=>'<tr>'+row.map(v=>'<td>'+v+'</td>').join('')+'</tr>').join('')+
 '</table>'+(!rows.length?'Нет записей':'')+'</section>'
}
async function post(path,obj,next){
 const res=await fetch('/'+path,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(obj)})
 if(res.ok) await show(next)
 $('output').classList.toggle('ok',res.ok)
 $('output').textContent=await res.json()
}
function step(id,state){post('state',{id,state},2)}
function actions(o){
 let opts={'Бронь':[['Выдать','Выдан'],['Отменить','Отмена']],'Выдан':[['Принять','Закрыт']]}
 return (opts[o.state]||[]).map(([label,s])=>`<button onclick="step(${o.id},'${s}')">${label}</button>`).join('')
}
async function show(i){
 let request=++seq
 $('output').className=''
 $('output').textContent=''
 let res=await fetch('/data?start='+start+'&end='+end), d=await res.json()
 if(request!==seq)return
 if(!res.ok){$('output').textContent=d;return}
 tab=i
 $('nav').innerHTML=tabs.map((t,n)=>`<button class="${i===n?'on':''}" onclick="show(${n})" aria-current="${i===n?'page':'false'}"><svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="${icons[n]}"/></svg>${t}</button>`).join('')
 const days=(Date.parse(end)-Date.parse(start))/86400000
 let title=['Свободные автомобили','Клиенты','Заказы','Начисления за прокат','Журнал операций'][i]
 let body='<h1>'+title+'</h1>'
 if(i===0)body+=`<p>День возврата не оплачивается. Срок аренды от 1 до 30 суток.</p>
 <form id="find"><label>Начало<input required type="date" name="a" value="${start}"></label>
 <label>Возврат<input required type="date" name="b" value="${end}"></label>
 <label>Клиент<select onchange="client=Number(this.value)">${d.clients.map(u=>`<option value="${u.id}" ${client===u.id?'selected':''}>${esc(u.name)} · №${u.id}</option>`).join('')}</select></label>
 <button>Найти</button></form>
 <section class="fleet"><h2>Доступно · ${d.cars.length}<span>Срок аренды · ${days} сут.</span></h2>
 ${d.cars.map(c=>`<article>${illustration(c.id)}
 <h3>${esc(c.model)}</h3><p>${esc(c.plate)} · ${money(c.rate)} за сутки</p>
 <div>За ${days} сут. <b>${money(c.rate*days)}</b></div>
 <button onclick="post('book',{car:${c.id},customer:client,start,end},2)">Забронировать</button>
 </article>`).join('')||'Нет записей'}</section>`
 if(i===1)body+='<form id="new"><label>Имя<input name="name" required minlength="2" maxlength="60"></label><label>Телефон · 11 цифр<input name="phone" required pattern="[0-9]{11}"></label><button>Добавить</button></form>'+grid('Код|Имя|Телефон',d.clients.map(u=>[u.id,esc(u.name),esc(u.phone)]))
 if(i===2)body+=grid('№|Клиент|Модель|Период|Сумма|Статус|Действие',d.orders.map(o=>[o.id,esc(o.name),esc(o.model),o.start_on+' — '+o.end_on,money(o.amount),'<em data-state="'+o.state+'">'+o.state+'</em>',actions(o)]))
 if(i===3)body+='<p>Закрытые заказы за всё время</p>'+grid('Модель|Прокаты|Начислено',d.summary.map(s=>[esc(s.model),s.trips,money(s.revenue)]))+'<b>Итого '+money(d.summary.reduce((a,b)=>a+b.revenue,0))+'</b>'
 if(i===4)body+=grid('Заказ|Статус|Время сервера',d.events.map(e=>[e.rental_id,e.state,e.stamp]))
 $('#view').innerHTML=body
 if(i===0){
 let f=$('#find')
 f.oninput=e=>{if(e.target.type==='date')$('#view section').hidden=true}
 f.onsubmit=e=>{e.preventDefault();let x=new FormData(f),a=x.get('a'),b=x.get('b'),n=(Date.parse(b)-Date.parse(a))/86400000
 if(n<1||n>30){$('output').className='';$('output').textContent='Допустимо от 1 до 30 суток';return}
 start=a;end=b;show(0)}
 }
 if(i===1)$('#new').onsubmit=e=>{e.preventDefault();post('customer',Object.fromEntries(new FormData(e.target)),1)}
}
show(0)
</script></html>
```

## app/measure.py

```python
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
```

## app/test.py

```python
import db,time
from concurrent.futures import ThreadPoolExecutor
from db import sql,act,rows
A,B,C='2026-07-01','2026-07-04','2026-07-05'
book=dict(car=1,customer=1,start=A,end=B)
def check(i,ok,msg):
    if not ok: raise AssertionError(msg)
    print(f'TC-{i:02} PASS  {msg}')
def reject(action,d,token):
    try: act(action,d)
    except ValueError as e:
        if token not in str(e): raise
        return True
    return False
def state(s,i=1): act('state',dict(id=i,state=s))
def cars(): return len(db.data(A,B)['cars'])
client=dict(name='Клиент 03',phone='70000000003')
check(1,cars()==3,'Доступно 3 автомобиля')
act('customer',client)
check(2,sql('SELECT count(*) FROM customer')=='3','Добавлен клиент')
check(3,reject('customer',client,'customer_phone_key'),'Повтор телефона отклонён')
act('book',book)
check(4,sql('SELECT amount FROM rental')=='7200' and cars()==2,'3 суток по 2400 = 7200, осталось 2 машины')
check(5,reject('book',dict(book,start='2026-07-02',end=C),'exclusion'),'Пересечение отклонено')
check(6,reject('book',dict(book,end=A),'check'),'Нулевой срок отклонён')
act('book',dict(book,start=B,end=C))
adj=int(sql('SELECT max(id) FROM rental'))
check(7,sql('SELECT amount FROM rental ORDER BY id DESC LIMIT 1')=='2400','Смежный день принят')
check(8,reject('state',dict(id=1,state='Закрыт'),'Переход'),'Закрытие до выдачи запрещено')
state('Выдан')
check(9,sql('SELECT state FROM rental WHERE id=1')=='Выдан','Выдача выполнена')
check(10,reject('state',dict(id=adj,state='Выдан'),'one_out'),'Повторная выдача машины запрещена')
state('Отмена',adj)
check(11,len(db.data(B,C)['cars'])==3,'Отмена освобождает интервал')
check(12,sql('SELECT sum(revenue) FROM summary')=='0','Незакрытые заказы исключены')
state('Закрыт')
check(13,sql('SELECT sum(revenue) FROM summary')=='7200' and cars()==3,'Возврат, сумма 7200')
check(14,sql('SELECT count(*) FROM event_log')=='5','Пять событий без отклонённых действий')
def race(u):
    try: act('book',dict(book,customer=u))
    except ValueError as e:
        if 'exclusion' not in str(e): raise
        return 0
    return 1
with ThreadPoolExecutor(2) as pool:
    check(15,sum(pool.map(race,[1,2]))==1,'Две заявки, принята одна')
for _ in range(50):
    if all(sql('TABLE '+t+' ORDER BY id')==sql('TABLE '+t+' ORDER BY id','mirror')
           for t in ['car','customer','rental','event_log']): break
    time.sleep(.1)
else: raise AssertionError('mirror')
check(16,True,'Совпали все четыре таблицы office и mirror')
check(17,reject('book',dict(book,car=2,end='2026-08-01'),'check'),'31 сутки отклонены')
act('book',dict(book,car=2,end='2026-07-31'))
check(18,sql('SELECT amount FROM rental WHERE car_id=2')=='90000','30 суток приняты, 90000')
check(19,reject('customer',dict(name='А',phone='70000000004'),'check')
      and reject('customer',dict(name='Тест',phone='123'),'check'),
      'Имя из одной буквы и короткий телефон отклонены')
check(20,reject('state',dict(id=1,state='Закрыт'),'Переход')
      and reject('state',dict(id=adj,state='Выдан'),'Переход'),
      'Закрытый и отменённый заказы нельзя использовать повторно')
check(21,sql("SELECT state FROM event_log WHERE rental_id=1 ORDER BY id")=='Бронь\nВыдан\nЗакрыт'
      and sql("SELECT state FROM event_log WHERE rental_id=:'a' ORDER BY id",a=adj)=='Бронь\nОтмена',
      'Подтверждена последовательность событий обоих заказов')
sql('UPDATE car SET rate=2500 WHERE id=1')
check(22,sql('SELECT amount FROM rental WHERE id=1')=='7200'
      and sql('SELECT sum(revenue) FROM summary')=='7200',
      'Новый тариф не изменил начисления по закрытому заказу')
```

# Вывод

Статусы, расчёт цены и защита от наложения дат реализованы в БД. Клиент получает актуальные результаты после записи через локальный HTTP-сервис.
