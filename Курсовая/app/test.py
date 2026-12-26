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
