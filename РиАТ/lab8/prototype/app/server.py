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
