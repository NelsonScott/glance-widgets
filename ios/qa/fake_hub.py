#!/usr/bin/env python3
"""A fake Lefty hub for the simulator: docs/API.md's mock mode, standard library only.

It serves the repo's fixtures and touches nothing real: no Home Assistant, no TV, no network. The rules are the
hub's own mock rules (backend/lefty_hub/mock.py), kept in step by ios/qa/test_fake_hub.py:

  GET  /v1/health                    no token: {"ok": true, "v": 1, "mock": true}
  GET  /v1/state?scenario=<name>     fixtures/<name>.json (default "default"), as changed by actions since start
  GET  /v1/daisy/photo/<id>.jpg      fixtures/daisy/<id>.jpg, image/jpeg, cached for a year (immutable); id must
                                     match [a-z0-9]{1,40}, else or when there is no such file: 404
  POST /v1/scenes/<id>/run           sets scenes.active, lights_on        -> {"ok": true, "scenes": {...}}
  POST /v1/lights/on | off           sets lights_on (off clears active)   -> {"ok": true, "scenes": {...}}
  POST /v1/tv/<action>               vol_up vol_down mute play_pause power_on power_off -> {"ok": ..., "tv": {...}}
  Unknown scene or action: 404. Missing or wrong token: 401. A section that is ok:false answers
  {"ok": false, "error": "unreachable"}; volume, mute and play with the TV off answer {"ok": false, "error": "tv_off"}.

Only here, for QA:
  POST /qa/reset                     every scenario back to its file
  --log FILE                         one JSON line per request (time, method, path, scenario, status): what the
                                     phone really asked for

  python3 ios/qa/fake_hub.py [--port 18493] [--bind 127.0.0.1] [--fixtures DIR] [--log FILE]

Token: $LEFTY_TOKEN, else "mock-token-not-secret" (not a secret: this server only reads fixtures).
"""

from __future__ import annotations

import argparse
import copy
import json
import os
import re
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

SCENARIO = re.compile(r"^[a-z0-9_]{1,40}$")
PHOTO = re.compile(r"/v1/daisy/photo/([^/]+)\.jpg")
PHOTO_ID = re.compile(r"^[a-z0-9]{1,40}$")
TV_ACTIONS = ("vol_up", "vol_down", "mute", "play_pause", "power_on", "power_off")


class Store:
    def __init__(self, fixtures: Path):
        self.dir = fixtures
        self.states: dict[str, dict] = {}
        self.originals: dict[str, dict] = {}
        self.lock = threading.Lock()

    def get(self, scenario: str) -> dict | None:
        if not SCENARIO.match(scenario or ""):
            return None
        with self.lock:
            if scenario not in self.states:
                try:
                    data = json.loads((self.dir / f"{scenario}.json").read_text())
                except (OSError, ValueError):
                    return None
                self.originals[scenario] = data
                self.states[scenario] = copy.deepcopy(data)
            return self.states[scenario]

    def reset(self) -> None:
        with self.lock:
            self.states.clear()
            self.originals.clear()

    def scene_ids(self, scenario: str) -> list:
        st = self.get(scenario) or {}
        return [i.get("id") for i in (st.get("scenes") or {}).get("items") or []]

    def run_scene(self, scenario: str, scene_id: str) -> dict:
        with self.lock:
            sc = self.states[scenario]["scenes"]
            if not sc.get("ok"):
                return {"ok": False, "error": "unreachable"}
            sc["active"], sc["lights_on"] = scene_id, True
            return {"ok": True}

    def lights(self, scenario: str, on: bool) -> dict:
        with self.lock:
            sc = self.states[scenario]["scenes"]
            if not sc.get("ok"):
                return {"ok": False, "error": "unreachable"}
            sc["lights_on"] = on
            if not on:
                sc["active"] = None
            return {"ok": True}

    def tv(self, scenario: str, action: str) -> dict:
        with self.lock:
            tv = self.states[scenario]["tv"]
            if not tv.get("ok"):
                return {"ok": False, "error": "unreachable"}
            if action == "power_off":
                tv.update(power="off", app=None, title=None, playing=None)
                return {"ok": True}
            if action == "power_on":
                orig = self.originals[scenario].get("tv") or {}
                if tv.get("power") != "on":
                    on = orig.get("power") == "on"
                    tv.update(power="on", app=orig.get("app") if on else "Home",
                              title=orig.get("title") if on else None,
                              playing=orig.get("playing") if on else False,
                              volume=tv.get("volume") if tv.get("volume") is not None else orig.get("volume"),
                              muted=tv.get("muted") if tv.get("muted") is not None else orig.get("muted"))
                return {"ok": True}
            if tv.get("power") != "on":
                return {"ok": False, "error": "tv_off"}
            if action in ("vol_up", "vol_down") and tv.get("volume") is not None:
                tv["volume"] = max(0, min(100, tv["volume"] + (1 if action == "vol_up" else -1)))
                if action == "vol_up":
                    tv["muted"] = False if tv.get("muted") is not None else None
            elif action == "mute" and tv.get("muted") is not None:
                tv["muted"] = not tv["muted"]
            elif action == "play_pause" and tv.get("playing") is not None:
                tv["playing"] = not tv["playing"]
            return {"ok": True}


def make_handler(store: Store, token: str, log_path: Path | None):
    log_lock = threading.Lock()

    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, *_):  # the JSON log below replaces the default stderr lines
            pass

        def _log(self, status: int, scenario: str | None) -> None:
            if not log_path:
                return
            line = json.dumps({"t": round(time.time(), 3), "method": self.command, "path": urlparse(self.path).path,
                               "scenario": scenario, "status": status,
                               "agent": (self.headers.get("User-Agent") or "")[:60]})
            with log_lock, open(log_path, "a") as f:
                f.write(line + "\n")

        def _send(self, status: int, body: dict, scenario: str | None = None) -> None:
            data = json.dumps(body).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            self._log(status, scenario)

        def _send_photo(self, data: bytes) -> None:
            self.send_response(200)
            self.send_header("Content-Type", "image/jpeg")
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Cache-Control", "private, max-age=31536000, immutable")
            self.end_headers()
            self.wfile.write(data)
            self._log(200, None)

        def _authed(self) -> bool:
            return self.headers.get("Authorization") == f"Bearer {token}"

        def _scenario(self) -> str:
            return (parse_qs(urlparse(self.path).query).get("scenario") or ["default"])[0]

        def do_GET(self):
            path = urlparse(self.path).path
            if path == "/v1/health":
                return self._send(200, {"ok": True, "v": 1, "mock": True})
            if not self._authed():
                return self._send(401, {"ok": False, "error": "unauthorized"})
            if path == "/v1/state":
                name = self._scenario()
                state = store.get(name)
                if state is None:
                    return self._send(404, {"ok": False, "error": "unknown_scenario"}, name)
                return self._send(200, state, name)
            m = PHOTO.fullmatch(path)
            if m:
                pid = m.group(1)
                f = store.dir / "daisy" / f"{pid}.jpg"
                if not PHOTO_ID.match(pid) or not f.is_file():
                    return self._send(404, {"ok": False, "error": "not_found"})
                return self._send_photo(f.read_bytes())
            return self._send(404, {"ok": False, "error": "not_found"})

        def do_POST(self):
            length = int(self.headers.get("Content-Length") or 0)
            if length:
                self.rfile.read(length)
            path = urlparse(self.path).path
            if path == "/qa/reset":
                store.reset()
                return self._send(200, {"ok": True})
            if not self._authed():
                return self._send(401, {"ok": False, "error": "unauthorized"})
            name = self._scenario()
            state = store.get(name)
            if state is None:
                return self._send(404, {"ok": False, "error": "unknown_scenario"}, name)
            m = re.fullmatch(r"/v1/scenes/([^/]+)/run", path)
            if m:
                if m.group(1) not in store.scene_ids(name):
                    return self._send(404, {"ok": False, "error": "unknown_scene"}, name)
                out = store.run_scene(name, m.group(1))
                return self._send(200, {**out, "scenes": state["scenes"]}, name)
            if path in ("/v1/lights/on", "/v1/lights/off"):
                out = store.lights(name, path.endswith("/on"))
                return self._send(200, {**out, "scenes": state["scenes"]}, name)
            m = re.fullmatch(r"/v1/tv/([a-z_]+)", path)
            if m:
                if m.group(1) not in TV_ACTIONS:
                    return self._send(404, {"ok": False, "error": "unknown_action"}, name)
                out = store.tv(name, m.group(1))
                return self._send(200, {**out, "tv": state["tv"]}, name)
            return self._send(404, {"ok": False, "error": "not_found"}, name)

    return Handler


def serve(port: int, bind: str, fixtures: Path, log: Path | None, token: str) -> ThreadingHTTPServer:
    server = ThreadingHTTPServer((bind, port), make_handler(Store(fixtures), token, log))
    server.daemon_threads = True
    return server


def main() -> int:
    here = Path(__file__).resolve().parent
    default_fixtures = next((p for p in (here.parent / "Fixtures", here.parent.parent / "fixtures") if p.is_dir()),
                            here.parent / "Fixtures")
    ap = argparse.ArgumentParser(description="Fake Lefty hub: fixtures only, nothing real.")
    ap.add_argument("--port", type=int, default=18493)
    ap.add_argument("--bind", default="127.0.0.1")
    ap.add_argument("--fixtures", type=Path, default=default_fixtures)
    ap.add_argument("--log", type=Path)
    a = ap.parse_args()
    if not a.fixtures.is_dir():
        print(f"no fixtures at {a.fixtures}", file=sys.stderr)
        return 2
    server = serve(a.port, a.bind, a.fixtures, a.log, os.environ.get("LEFTY_TOKEN") or "mock-token-not-secret")
    print(f"fake hub on http://{a.bind}:{a.port} serving {a.fixtures}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
