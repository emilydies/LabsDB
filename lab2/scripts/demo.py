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
