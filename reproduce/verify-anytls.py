import hashlib
import http.server
import json
import socket
import ssl
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

core = Path(sys.argv[1]).resolve()
reference = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else None
def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]

class Probe(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/slow":
            time.sleep(1.0)
        self.send_response(204)
        self.end_headers()
    def log_message(self,*args):
        pass

def read_exact(sock, n):
    buf = b""
    while len(buf) < n:
        part = sock.recv(n - len(buf))
        if not part:
            raise EOFError
        buf += part
    return buf

def send_frame(sock, command, stream, body=b""):
    sock.sendall(struct.pack("!BIH", command, stream, len(body)) + body)

def fake_server(listener, ssl_ctx, exit_event):
    def session(sock):
        try:
            with ssl_ctx.wrap_socket(sock, server_side=True) as conn:
                conn.settimeout(10)
                auth, count = struct.unpack("!32sH", read_exact(conn, 34))
                read_exact(conn, count)
                if auth != hashlib.sha256(b"test-only").digest():
                    send_frame(conn, 5, 0, b"authentication rejected")
                    return
                opened = {}
                while not exit_event.is_set():
                    command, stream, size = struct.unpack("!BIH", read_exact(conn, 7))
                    body = read_exact(conn, size)
                    if command == 4:
                        assert body.startswith(b"v=2\n")
                        send_frame(conn, 10, 0, b"v=2")
                    elif command == 1:
                        opened[stream] = None
                    elif command == 2 and opened[stream] is None:
                        assert body[0] == 1 and body[1:5] == b"\x7f\x00\x00\x01", body
                        target = ("127.0.0.1", int.from_bytes(body[5:7], "big"))
                        opened[stream] = socket.create_connection(target, 1)
                        send_frame(conn, 7, stream)
                    elif command == 2:
                        with opened.pop(stream) as upstream:
                            upstream.sendall(body)
                            response = b""
                            while b"\r\n\r\n" not in response:
                                response += upstream.recv(4096)
                        send_frame(conn, 2, stream, response)
                        send_frame(conn, 3, stream)
        except (EOFError, OSError):
            pass
    listener.settimeout(0.2)
    with listener:
        while not exit_event.is_set():
            try:
                sock, _ = listener.accept()
            except TimeoutError:
                continue
            threading.Thread(target=session, args=(sock,), daemon=True).start()

with tempfile.TemporaryDirectory(prefix="kazenlo-ref-") as tmp:
    base = Path(tmp)
    http = http.server.ThreadingHTTPServer(("127.0.0.1",0), Probe)
    Thread = threading.Thread(target=http.serve_forever, daemon=True)
    Thread.start()
    proxy_port, control_port = free_port(), free_port()
    flag = threading.Event()
    fixture = None
    if reference:
        fixture = subprocess.Popen([str(reference), "-l", f"127.0.0.1:{proxy_port}", "-p", "test-only"], cwd=base, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(0.6)
        assert fixture.poll() is None, "reference server exited"
    else:
        import shutil
        openssl = shutil.which("openssl")
        if not openssl:
            raise SystemExit("OpenSSL not found. Add the Windows directory containing openssl.exe to PATH.")
        try:
            subprocess.run([openssl, "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", "key.pem", "-out", "cert.pem", "-subj", "/CN=localhost", "-days", "1"], cwd=base, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except (OSError, subprocess.CalledProcessError) as error:
            raise SystemExit(f"Cannot run OpenSSL at {openssl}. Check PATH and execute permissions: {error}") from error
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(base/"cert.pem", base/"key.pem")
        listener = socket.socket()
        listener.bind(("127.0.0.1", proxy_port))
        listener.listen()
        threading.Thread(target=fake_server,args=(listener,ctx,flag),daemon=True).start()
    yaml = base/"proxy.yaml"
    yaml.write_text(f"""mixed-port: {free_port()}
external-controller: 127.0.0.1:{control_port}
secret: test-controller
proxies:
  - {{name: local-anytls, type: anytls, server: 127.0.0.1, port: {proxy_port}, password: test-only, sni: localhost, skip-cert-verify: true}}
  - {{name: rejected, type: anytls, server: 127.0.0.1, port: {proxy_port}, password: wrong, sni: localhost, skip-cert-verify: true}}
  - {{name: bad-cert, type: anytls, server: 127.0.0.1, port: {proxy_port}, password: test-only, sni: localhost}}
proxy-groups:
  - {{name: local-group, type: select, proxies: [local-anytls, DIRECT]}}
mode: rule
rules:
  - MATCH,local-group
""",encoding="utf-8")
    marker = base/"shutdown.stop"
    import os
    with (base/"stdout").open("w+") as stdout, (base/"stderr").open("w+") as stderr:
        child=subprocess.Popen([str(core), str(yaml)], env={**os.environ,"AVENROUTE_STOP_FILE":str(marker)}, stdout=stdout,stderr=stderr)
        try:
            for _ in range(60):
                if child.poll() is not None:
                    stderr.seek(0)
                    raise RuntimeError(stderr.read())
                try:
                    with socket.create_connection(("127.0.0.1", control_port),0.2):
                        break
                except OSError:
                    time.sleep(0.1)
            def delay(name, path="/", timeout=2500):
                url=f"http://127.0.0.1:{control_port}/proxies/{name}/delay"
                query=urllib.parse.urlencode({"url":f"http://127.0.0.1:{http.server_port}{path}","timeout":timeout})
                req=urllib.request.Request(f"{url}?{query}",headers={"Authorization":"Bearer test-controller"})
                try:
                    with urllib.request.urlopen(req,timeout=4) as response:
                        return json.load(response)
                except urllib.error.HTTPError as err:
                    return json.load(err)
            for name in ("DIRECT", "local-anytls", "local-anytls", "local-group"):
                result=delay(name)
                assert isinstance(result.get("delay"),int), (name,result)
                print(name,result)
            rejected=delay("rejected")
            assert "message" in rejected, rejected
            result=delay("bad-cert")
            assert "cert" in result["message"].lower(),result
            print("wrong credential and bad certificate:",rejected,result)
            result=delay("local-anytls","/slow",300)
            assert "waiting for HTTP response" in result["message"], result
            print("stalled response:",result)
            marker.touch()
            assert child.wait(5) == 0
            print("stop marker clean exit, local backend:", "AnyTLS-Go reference" if reference else "independent TLS wire fixture")
        finally:
            if child.poll() is None:
                child.kill()
                child.wait()
            if fixture and fixture.poll() is None:
                fixture.terminate()
                fixture.wait()
            flag.set()
            http.shutdown()
