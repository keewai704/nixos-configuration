import os
import socket
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(os.environ["CITRUS_WAKE_PORT"])
MAC = bytes.fromhex(os.environ["CITRUS_MAC"].replace(":", ""))
BROADCAST = os.environ["CITRUS_LAN_BROADCAST"]


def send_magic_packet():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
        sock.sendto(b"\xff" * 6 + MAC * 16, (BROADCAST, 9))


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def respond(self, status, body):
        self.send_response(status)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def wake(self):
        if self.path != "/wake":
            self.respond(404, b"not found\n")
            return
        send_magic_packet()
        self.respond(202, b"Wake-on-LAN packet sent to citrus\n")

    def do_GET(self):
        self.wake()

    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length", 0)))
        self.wake()


ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
