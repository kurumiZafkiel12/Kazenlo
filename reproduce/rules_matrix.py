"""Local-only routing regression. Optional input is an anonymized JSON list of rule strings."""
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import build_opener, ProxyHandler

exe = Path(sys.argv[1]).resolve()
opener = build_opener(ProxyHandler({}))

def check(rules, probes, inactive, files=(), extra=""):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        for source, name in files:
            shutil.copyfile(source, root / name)
        (root/'provider.yaml').write_text("payload: ['provider.invalid']")
        path = root / 'rules.yaml'
        path.write_text(extra + 'mixed-port: 0\nexternal-controller: 127.0.0.1:0\nmode: rule\nrules:\n'
                        + ''.join('  - ' + json.dumps(row) + '\n' for row in rules), encoding='utf8')
        with subprocess.Popen([exe, path], cwd=root, stdout=subprocess.PIPE,
                              encoding='utf8', errors='replace') as proc:
            try:
                for _ in range(8):
                    line = proc.stdout.readline()
                    if line.startswith('API '):
                        base = line.strip().split(' ', 1)[1]
                        break
                    if not line:
                        raise RuntimeError('controller failed to start')
                def get(url):
                    with opener.open(base + url, timeout=15) as response:
                        return json.load(response)
                snap = get('/rules')
                print('declared', len(rules), 'served', len(snap['rules']), 'active',
                      snap['active'], 'inactive', snap['inactive'], snap['reasons'])
                for index, (row, line) in enumerate(zip(snap['rules'], rules, strict=True), 1):
                    assert row['index'] == index
                    if not row['active']:
                        assert row['raw'] == line and row['reason']
                        continue
                    assert set(row) == {'index','type','payload','proxy','active'}
                    fields = line.split(',')
                    if fields[-1].lower() == 'no-resolve':
                        fields.pop()
                    kind = fields[0].replace('-', '').upper()
                    assert row['type'].replace('-', '').upper() == ('MATCH' if kind=='FINAL' else kind)
                    assert row['proxy'] == fields[-1]
                    assert row['payload'].lower() == ','.join(fields[1:-1]).lower()
                assert snap['inactive'] == inactive and snap['active'] + inactive == len(rules)
                for host, port, network, index, target in probes:
                    result = get('/rules/diagnose?' + urlencode(dict(host=host,port=port,network=network)))
                    assert (result['index'], result['target']) == (index, target), (host, result)
                if probes:
                    print(f'PASS: {len(probes)}/{len(probes)}')
            finally:
                proc.terminate()

check(['DOMAIN,exact.invalid,REJECT','DOMAIN,priority.suffix.invalid,DIRECT',
       'DOMAIN-SUFFIX,suffix.invalid,Proxy','DOMAIN-KEYWORD,magic,Proxy',
       r'DOMAIN-REGEX,^regex[0-9]+\.invalid$,Proxy','IP-CIDR,203.0.113.0/24,REJECT,no-resolve',
       'IP-CIDR6,2001:db8::/32,REJECT,no-resolve','DST-PORT,8443,Proxy',
       'AND,((NETWORK,UDP),(DST-PORT,443)),REJECT','MATCH,DIRECT'], [
    ('exact.invalid',80,'tcp',1,'REJECT'), ('priority.suffix.invalid',80,'tcp',2,'DIRECT'),
    ('a.b.suffix.invalid',80,'tcp',3,'Proxy'), ('magic.invalid',80,'tcp',4,'Proxy'),
    ('regex42.invalid',80,'tcp',5,'Proxy'), ('203.0.113.5',80,'tcp',6,'REJECT'),
    ('2001:db8::1',80,'tcp',7,'REJECT'), ('port.invalid',8443,'tcp',8,'Proxy'),
    ('port.invalid',443,'udp',9,'REJECT'), ('other.invalid',80,'tcp',10,'DIRECT')], 0)
provider = 'rule-providers: {cn: {type: file, behavior: domain, path: provider.yaml}}\n'
selector = ['GEOSITE,cn,DIRECT','MATCH,REJECT']
check(selector,[('provider.invalid',80,'tcp',1,'DIRECT')],0,extra=provider)
check(['AND,((DST-PORT,invalid)),REJECT','MATCH,DIRECT'],
      [('bad.invalid',80,'tcp',2,'DIRECT')],1)
if len(sys.argv) == 5:
    sites, country = (sys.argv[2], 'geosite.dat'), (sys.argv[3], 'Country.mmdb')
    check(['GEOSITE,cn,DIRECT','GEOSITE,private,DIRECT','GEOSITE,category-ads-all,REJECT',
           'GEOSITE,geolocation-!cn,Proxy','MATCH,REJECT'],
          [('baidu.com',443,'tcp',1,'DIRECT'), ('qq.com',443,'tcp',1,'DIRECT'),
           ('localhost',80,'tcp',2,'DIRECT'),('google.com',443,'tcp',4,'Proxy')],0,[sites])
    check(selector,[('provider.invalid',80,'tcp',1,'DIRECT'),
                    ('baidu.com',80,'tcp',2,'REJECT')],0,[sites],provider)
    for key in ('geodata-path','geosite-path'):
        check(selector,[('baidu.com',80,'tcp',1,'DIRECT'),
                        ('provider.invalid',80,'tcp',2,'REJECT')],0,
              [(sites[0],'explicit.dat')],provider+key+': explicit.dat\n')
    for key in ('geodata-path: explicit.dat','dns: {geodata-path: explicit.dat}','dns: {geosite-path: explicit.dat}'):
        check(['GEOSITE,'+code+',DIRECT' for code in ('cn','private','category-ads-all','geolocation-!cn')],
              [],0,[(sites[0],'explicit.dat')],key+'\n')
    sanitized = json.loads(Path(sys.argv[4]).read_text(encoding='utf8'))
    assert len(sanitized)==371
    check(sanitized, [], 4)
    check(sanitized, [], 3, [country])
    check(sanitized, [], 1, [sites])
    check(sanitized, [], 0, [sites, country])

def wire_matrix():
    import socketserver
    import threading
    from queue import Queue
    from smoke import http_request, connect

    hits = Queue()

    class Marker(socketserver.StreamRequestHandler):
        def handle(self):
            hits.put(self.rfile.readline().split()[1].decode())
            while self.rfile.readline() not in (b'', b'\r\n'):
                pass
            self.wfile.write(b'HTTP/1.1 200 Connection Established\r\n\r\n')

    class Direct(socketserver.BaseRequestHandler):
        def handle(self):
            hits.put('DIRECT')
            self.request.settimeout(5)
            self.request.recv(1)

    with socketserver.ThreadingTCPServer(('127.0.0.1', 0), Marker) as marker, \
         socketserver.ThreadingTCPServer(('127.0.0.1', 0), Direct) as direct, \
         tempfile.TemporaryDirectory() as tmp:
        for server in (marker, direct):
            threading.Thread(target=server.serve_forever, daemon=True).start()
        path = Path(tmp) / 'wire.yaml'
        path.write_text(r'''mixed-port: 0
mode: rule
proxies:
  - {name: Proxy, type: http, server: 127.0.0.1, port: PORT}
rules:
  - DOMAIN,exact.invalid,REJECT
  - DOMAIN,localhost,DIRECT
  - DOMAIN-SUFFIX,localhost,Proxy
  - DOMAIN-SUFFIX,suffix.invalid,Proxy
  - DOMAIN-KEYWORD,magic,Proxy
  - DOMAIN-REGEX,^regex[0-9]+\.invalid$,Proxy
  - IP-CIDR,203.0.113.0/24,REJECT,no-resolve
  - IP-CIDR6,2001:db8::/32,REJECT,no-resolve
  - DST-PORT,8443,Proxy
  - MATCH,DIRECT
'''.replace('port: PORT', 'port: '+str(marker.server_address[1])))
        with subprocess.Popen([exe, path], cwd=tmp, stdout=subprocess.PIPE, text=True) as proc:
            try:
                assert proc.stdout.readline().startswith('AvenRoute ')
                mixed = proc.stdout.readline()
                assert mixed.startswith('MIXED '), mixed
                proxy = ('127.0.0.1', int(mixed.rsplit(':', 1)[1]))
                for host in ('exact.invalid', '203.0.113.5', '[2001:db8::1]'):
                    http_request(proxy, connect(host, 80), 403)
                for host, port in [('a.b.suffix.invalid',80), ('magic.invalid',80),
                                   ('regex42.invalid',80), ('port.invalid',8443)]:
                    http_request(proxy, connect(host, port), 200)
                    assert hits.get(timeout=5) == f'{host}:{port}'
                for host in ('127.0.0.1', 'localhost'):
                    http_request(proxy, connect(host, direct.server_address[1]), 200)
                    assert hits.get(timeout=5) == 'DIRECT'
                print('PASS: 9/9 live CONNECT routes')
            finally:
                proc.terminate()
                marker.shutdown()
                direct.shutdown()

wire_matrix()
