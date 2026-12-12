"""Exercise the Windows TUN preflight with no driver in the isolated package."""
from pathlib import Path
from tempfile import TemporaryDirectory
import shutil
import subprocess
import sys

with TemporaryDirectory() as tmp:
    core = Path(tmp)/'AvenRoute.exe'
    shutil.copyfile(sys.argv[1], core)
    path = Path(tmp)/'geo.yaml'
    path.write_text("""mixed-port: 0
tun: {enable: true, auto-route: true, route-address: [10.2.0.0/16]}
rules: ['GEOIP,CN,DIRECT','MATCH,REJECT']
""")
    p = subprocess.run([core, path], cwd=tmp, capture_output=True, encoding='utf8', timeout=10)
    print(p.stderr)
    assert '[warn] 无法静态校验 GEOIP/GEOSITE→DIRECT 与捕获网段的冲突（已启用出站绑定）' in p.stderr
    assert p.returncode and 'wintun.dll' in p.stderr.lower()
