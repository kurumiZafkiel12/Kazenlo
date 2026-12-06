"""Exercise the actual listeners of a running Kazenlo instance."""
import argparse
import socket
import threading


def exact(connection, count):
    result = bytearray()
    while len(result) < count:
        data = connection.recv(count - len(result))
        if not data:
            raise AssertionError("proxy closed before sending its complete response")
        result.extend(data)
    return bytes(result)


def socks(port, target, destination):
    with socket.create_connection(("127.0.0.1", port), timeout=3) as connection:
        connection.sendall(b"\x05\x01\x00")
        assert exact(connection, 2) == b"\x05\x00", "SOCKS5 handshake"
        encoded = target.encode("ascii")
        address = b"\x03" + bytes([len(encoded)]) + encoded
        connection.sendall(b"\x05\x01\x00" + address + destination.to_bytes(2, "big"))
        reply = exact(connection, 4)
        if reply[1] != 0:
            return reply[1]
        length = {1: 4, 4: 16}.get(reply[3])
        if length is None:
            length = exact(connection, 1)[0]
        exact(connection, length + 2)
        connection.sendall(b"Kazenlo")
        assert exact(connection, 7) == b"Kazenlo", "SOCKS5 forwarding"
        return 0


def connect(port, host, destination):
    with socket.create_connection(("127.0.0.1", port), timeout=3) as connection:
        connection.sendall(f"CONNECT {host}:{destination} HTTP/1.1\r\nHost: {host}:{destination}\r\n\r\n".encode())
        response = bytearray()
        while not response.endswith(b"\r\n\r\n"):
            response.extend(exact(connection, 1))
        status = int(response.split(b" ")[1])
        if status == 200:
            connection.sendall(b"Kazenlo")
            assert exact(connection, 7) == b"Kazenlo", "HTTP CONNECT forwarding"
        return status


def echo(server):
    server.settimeout(5)
    for _ in range(2):
        with server.accept()[0] as stream:
            stream.settimeout(3)
            stream.sendall(exact(stream, 7))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--socks", type=int, default=1080)
    parser.add_argument("--http", type=int, default=8080)
    parser.add_argument("--reject-loopback", action="store_true")
    options = parser.parse_args()
    with socket.socket() as server:
        server.bind(("127.0.0.1", 0))
        server.listen()
        destination = server.getsockname()[1]
        if options.reject_loopback:
            assert socks(options.socks, "127.0.0.1", destination) == 2
            assert connect(options.http, "127.0.0.1", destination) == 403
            print("PASS: CIDR rejects loopback on both real listeners")
        else:
            worker = threading.Thread(target=echo, args=(server,), daemon=True)
            worker.start()
            assert socks(options.socks, "127.0.0.1", destination) == 0
            assert connect(options.http, "127.0.0.1", destination) == 200
            assert socks(options.socks, "example.invalid", destination) == 2
            assert connect(options.http, "test.example.invalid", destination) == 403
            worker.join(4)
            assert not worker.is_alive()
            print("PASS: SOCKS5, HTTP CONNECT, and domain suffix rejection on both real listeners")

