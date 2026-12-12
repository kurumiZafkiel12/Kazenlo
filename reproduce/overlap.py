import sys,subprocess,tempfile,pathlib
exe=pathlib.Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory() as t:
 for prefix,section,reason in [
 ('203.0.113.0/24','proxies: [{name: node, type: anytls, server: 203.0.113.5, port: 443, password: fixture}]','代理服务器'),
 ('223.5.5.0/24','dns: {nameserver: [223.5.5.5]}','DNS'),
 ('198.18.0.0/15','','TUN IPv4'),
 ('10.2.0.0/16','rules: ["IP-CIDR,10.0.0.0/8,DIRECT"]','DIRECT')]:
  config=pathlib.Path(t)/'test.yaml'
  config.write_text(f'mixed-port: 0\nmode: rule\ntun: {{enable: true, auto-route: true, route-address: [{prefix}]}}\n{section}\n')
  v=subprocess.run([exe,config],timeout=8,capture_output=True,encoding='utf-8')
  print(v.returncode,v.stderr.strip())
  assert v.returncode and reason in v.stderr and prefix in v.stderr
