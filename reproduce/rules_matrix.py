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

def check(rules, probes, inactive, files=()):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        for source, name in files:
            shutil.copyfile(source, root / name)
        path = root / 'rules.yaml'
        path.write_text('mixed-port: 0\nexternal-controller: 127.0.0.1:0\nmode: rule\nrules:\n'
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
                assert [r['raw'] for r in snap['rules']] == rules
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
if len(sys.argv) == 5:
    sites, country = (sys.argv[2], 'geosite.dat'), (sys.argv[3], 'Country.mmdb')
    check(['GEOSITE,cn,DIRECT','GEOSITE,private,DIRECT','GEOSITE,category-ads-all,REJECT',
           'GEOSITE,geolocation-!cn,Proxy','MATCH,REJECT'],
          [('baidu.com',443,'tcp',1,'DIRECT'), ('qq.com',443,'tcp',1,'DIRECT'),
           ('localhost',80,'tcp',2,'DIRECT'),('google.com',443,'tcp',4,'Proxy')],0,[sites])
    sanitized = json.loads(Path(sys.argv[4]).read_text(encoding='utf8'))
    assert len(sanitized)==371
    check(sanitized, [], 4)
    check(sanitized, [], 3, [country])
    check(sanitized, [], 0, [sites, country])
