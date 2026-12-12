import subprocess
import sys
import tempfile
from pathlib import Path

from smoke import http_request

with tempfile.TemporaryDirectory() as directory:
    config = Path(directory) / "headers.toml"
    config.write_text('socks5 = "127.0.0.1:0"\nhttp_connect = "127.0.0.1:0"\ndefault_action = "reject"\n')
    with subprocess.Popen([sys.argv[1], str(config)], stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, text=True) as proc:
        try:
            assert proc.stdout.readline().startswith("AvenRoute ")
            assert proc.stdout.readline().startswith("SOCKS5")
            http = ("127.0.0.1", int(proc.stdout.readline().rsplit(":", 1)[1]))
            for _ in range(100):
                http_request(http, b"CONNECT example.com:443 HTTP/1.1\r\nX-Long: " + b"x" * 16384 + b"\r\n\r\n", 431)
            print("PASS: 100/100 HTTP 431 responses")
        finally:
            proc.terminate()
