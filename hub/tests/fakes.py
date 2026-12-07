"""Fake Home Assistant and fake Roku for the tests: real HTTP servers on 127.0.0.1, random ports, recording every
request. Nothing in the tests ever reaches the real ones."""

from __future__ import annotations

import json
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Fake:
    def __init__(self):
        self.calls: list[tuple[str, str, bytes]] = []
        self.delay = 0.0
        self.fail: int | None = None
        outer = self

        class H(BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def _go(self, method):
                n = int(self.headers.get("content-length") or 0)
                body = self.rfile.read(n) if n else b""
                outer.calls.append((method, self.path, body))
                if outer.delay:
                    time.sleep(outer.delay)
                if outer.fail:
                    self.send_response(outer.fail)
                    self.end_headers()
                    return
                code, ctype, out = outer.answer(method, self.path, body, self.headers)
                self.send_response(code)
                self.send_header("content-type", ctype)
                self.send_header("content-length", str(len(out)))
                self.end_headers()
                try:
                    self.wfile.write(out)
                except (BrokenPipeError, ConnectionResetError):
                    pass   # the hub gave up waiting (the timeout tests do this on purpose)

            def do_GET(self):
                self._go("GET")

            def do_POST(self):
                self._go("POST")

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), H)
        self.url = f"http://127.0.0.1:{self.server.server_address[1]}"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def close(self):
        self.server.shutdown()
        self.server.server_close()

    def posts(self):
        return [(p, b) for m, p, b in self.calls if m == "POST"]


def ent(eid, state, **attrs):
    return {"entity_id": eid, "state": state, "attributes": attrs}


class FakeHA(Fake):
    TOKEN = "fake-ha-token"

    def __init__(self, states: list[dict]):
        self.states = {s["entity_id"]: s for s in states}
        super().__init__()

    def answer(self, method, path, body, headers):
        if headers.get("authorization") != "Bearer " + self.TOKEN:
            return 401, "application/json", b'{"message":"401"}'
        if method == "GET" and path == "/api/states":
            return 200, "application/json", json.dumps(list(self.states.values())).encode()
        if method == "POST" and path.startswith("/api/services/"):
            return 200, "application/json", b"[]"
        return 404, "application/json", b'{"message":"Resource not found"}'


class FakeRoku(Fake):
    def __init__(self, power="PowerOn", app=("YouTube", "appl"), player="play"):
        self.power, self.app, self.player = power, app, player
        super().__init__()

    def answer(self, method, path, body, headers):
        x = "text/xml"
        if path == "/query/device-info":
            return 200, x, f"<device-info><power-mode>{self.power}</power-mode></device-info>".encode()
        if path == "/query/active-app":
            name, typ = self.app
            return 200, x, f'<active-app><app id="1" type="{typ}">{name}</app></active-app>'.encode()
        if path == "/query/media-player":
            return 200, x, f'<player state="{self.player}" error="false"/>'.encode()
        if method == "POST" and path.startswith("/keypress/"):
            key = path.split("/")[-1]
            if key == "PowerOff":
                self.power = "Ready"
            elif key == "PowerOn":
                self.power = "PowerOn"
            return 200, x, b""
        return 404, x, b""
