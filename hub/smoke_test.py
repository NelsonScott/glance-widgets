"""Smoke test of the LIVE hub. GET only: it never calls an action, so nothing real is switched.

    hub/.venv/bin/python hub/smoke_test.py [--url http://127.0.0.1:8493] [--env-file hub/hub.env]
                                                   [--calls 20]

Checks: /v1/health without a token; /v1/state refuses a missing and a wrong token (401); with the token, every
section is present with `ok` and `as_of` and the fields the contract names when ok; N consecutive /v1/state calls
all answer under 1.5 s (prints min / median / max). The token is read from the env file inside this process and is
never printed. Exit 0 = pass.
"""

from __future__ import annotations

import argparse
import json
import statistics
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

FIELDS = {
    "weather": ["place", "temp_f", "condition", "high_f", "low_f"],
    "today": ["event", "after"],
    "needs_you": ["count", "items", "stewards_working", "url"],
    "scenes": ["lights_on", "active", "items"],
    "tv": ["name", "power", "app", "title", "playing", "volume", "muted"],
    "reading": ["source", "title", "author", "percent", "open_url"],
    "out": ["researched_at", "items"],
    "expiring": ["count", "due_count", "items"],
    "daisy": ["items"],
}


def jpeg_size(b: bytes):
    """(width, height) from a JPEG's SOF marker, or None."""
    i = 2
    while i + 9 < len(b) and b[i] == 0xFF:
        m, n = b[i + 1], int.from_bytes(b[i + 2:i + 4], "big")
        if m in (0xC0, 0xC1, 0xC2):
            return int.from_bytes(b[i + 7:i + 9], "big"), int.from_bytes(b[i + 5:i + 7], "big")
        i += 2 + n
    return None


def get_raw(url, token=None, timeout=5):
    req = urllib.request.Request(url, headers={"Authorization": "Bearer " + token} if token else {})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, dict(r.headers), r.read()
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers), b""


def get(url, token=None, timeout=5):
    req = urllib.request.Request(url, headers={"Authorization": "Bearer " + token} if token else {})
    t0 = time.monotonic()
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, json.loads(r.read()), time.monotonic() - t0
    except urllib.error.HTTPError as e:
        return e.code, None, time.monotonic() - t0


def read_token(path: Path) -> str:
    for line in path.read_text().splitlines():
        if line.startswith("LEFTY_TOKEN="):
            return line.split("=", 1)[1].strip()
    raise SystemExit(f"no LEFTY_TOKEN in {path}")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--url", default="http://127.0.0.1:8493")
    ap.add_argument("--env-file", default=str(Path(__file__).resolve().parent / "hub.env"))
    ap.add_argument("--calls", type=int, default=20)
    a = ap.parse_args()
    token = read_token(Path(a.env_file).expanduser())
    fails = []

    def check(cond, msg):
        print(("PASS  " if cond else "FAIL  ") + msg)
        if not cond:
            fails.append(msg)

    code, body, _ = get(a.url + "/v1/health")
    check(code == 200 and body.get("ok") is True and body.get("v") == 1, f"/v1/health -> {code} {body}")
    mock = bool(body and body.get("mock"))
    check(get(a.url + "/v1/state")[0] == 401, "/v1/state without a token -> 401")
    check(get(a.url + "/v1/state", "wrong-" + "x" * 20)[0] == 401, "/v1/state with a wrong token -> 401")

    code, st, _ = get(a.url + "/v1/state", token)
    check(code == 200 and st and st.get("v") == 1 and st.get("generated_at") and st.get("tz"), f"/v1/state -> {code}")
    for name, fields in FIELDS.items():
        sec = (st or {}).get(name)
        if not isinstance(sec, dict) or "ok" not in sec or "as_of" not in sec:
            check(False, f"{name}: missing, or no ok/as_of")
            continue
        if sec["ok"]:
            missing = [f for f in fields if f not in sec]
            check(not missing, f"{name}: ok, as_of {sec['as_of']}" + (f", MISSING {missing}" if missing else ""))
        else:
            # a source being down is reported, not a smoke failure; the shape must still be right
            check(bool(sec.get("reason")), f"{name}: down, reason {sec.get('reason')!r}, last good {sec['as_of']}")

    items = ((st or {}).get("daisy") or {}).get("items") or []
    if items:
        url = a.url + items[0]["url"]
        code, h, body = get_raw(url, token)
        size = jpeg_size(body) if body[:3] == b"\xff\xd8\xff" else None
        check(code == 200 and h.get("content-type") == "image/jpeg" and size and size[0] == size[1] <= 600,
              f"daisy photo {items[0]['url']} -> {code} {h.get('content-type')} {size} {len(body)} bytes")
        check(h.get("cache-control") == "private, max-age=31536000, immutable", f"daisy photo cache-control: {h.get('cache-control')}")
        check(get_raw(url)[0] == 401, "daisy photo without a token -> 401")
    else:
        print("note  daisy has no items: photo checks skipped")
    check(get_raw(a.url + "/v1/daisy/photo/doesnotexist0000.jpg", token)[0] == 404, "unknown daisy photo id -> 404")
    check(get_raw(a.url + "/v1/daisy/photo/..%2F..%2Fhub.jpg", token)[0] == 404, "daisy photo path trick -> 404")

    times = []
    for _ in range(a.calls):
        code, _, dt = get(a.url + "/v1/state", token)
        times.append(dt)
        if code != 200:
            check(False, f"/v1/state -> {code} during the timing run")
            break
    times.sort()
    check(times and times[-1] < 1.5, f"{len(times)} x /v1/state: min {times[0]*1000:.0f} ms, median "
          f"{statistics.median(times)*1000:.0f} ms, max {times[-1]*1000:.0f} ms (limit 1500)")
    print(f"== smoke {'PASS' if not fails else 'FAIL (' + str(len(fails)) + ')'}{' (mock hub)' if mock else ''}")
    return 0 if not fails else 1


if __name__ == "__main__":
    sys.exit(main())
