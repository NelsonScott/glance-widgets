"""Small shared helpers: clock, ISO times, JSON over HTTP (stdlib only, always with a timeout)."""

from __future__ import annotations

import datetime as dt
import json
import os
import urllib.error
import urllib.request
from zoneinfo import ZoneInfo

# Your time zone (LEFTY_TZ, an IANA name). Every time the hub sends carries its offset.
TZ = ZoneInfo(os.environ.get("LEFTY_TZ", "").strip() or "America/New_York")


def now() -> dt.datetime:
    return dt.datetime.now(TZ)


def iso(t: dt.datetime | None) -> str | None:
    """ISO 8601 with offset, to the second, in the hub's time zone."""
    if t is None:
        return None
    return t.astimezone(TZ).isoformat(timespec="seconds")


def parse_iso(s: str | None) -> dt.datetime | None:
    if not s:
        return None
    try:
        t = dt.datetime.fromisoformat(s.replace("Z", "+00:00"))
    except ValueError:
        return None
    return t if t.tzinfo else t.replace(tzinfo=TZ)


def hex_color(rgb) -> str | None:
    try:
        r, g, b = (max(0, min(255, int(x))) for x in rgb)
    except (TypeError, ValueError):
        return None
    return f"#{r:02X}{g:02X}{b:02X}"


class SourceError(Exception):
    """A source could not be read. `reason` is the short code the section reports."""

    def __init__(self, reason: str, detail: str = ""):
        super().__init__(f"{reason}: {detail}" if detail else reason)
        self.reason = reason


def http(method: str, url: str, *, headers: dict | None = None, body: bytes | None = None,
         timeout: float = 5.0) -> bytes:
    req = urllib.request.Request(url, data=body, method=method, headers=headers or {})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.read()
    except urllib.error.HTTPError as e:
        raise SourceError("http_" + str(e.code), url.split("?")[0]) from None
    except (urllib.error.URLError, TimeoutError, ConnectionError, OSError) as e:
        raise SourceError("unreachable", f"{url.split('?')[0]}: {e}") from None


def get_json(url: str, *, headers: dict | None = None, timeout: float = 5.0):
    raw = http("GET", url, headers=headers, timeout=timeout)
    try:
        return json.loads(raw)
    except ValueError:
        raise SourceError("bad_data", url.split("?")[0]) from None
