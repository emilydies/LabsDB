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
