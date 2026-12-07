"""today, needs_you, reading, out, expiring: one JSON file per section in LEFTY_DATA_DIR, written by anything you like
(a cron job, a shortcut, a script that reads your calendar). The hub only reads them.

`<data_dir>/<section>.json` holds the section's body as docs/API.md describes it, without `ok`. If the file has an
`as_of` the hub passes it on (so a job that ran an hour ago says so); otherwise the file's modification time is used.
No file: the section is `not_configured`. A file that is not a JSON object: `bad_data`. A file older than
`max_age` seconds (if the section has one): `stale`, so a dead job never looks like fresh news.
"""

from __future__ import annotations

import datetime as dt
import json

from ..util import TZ, SourceError, iso, parse_iso

SECTIONS = ("today", "needs_you", "reading", "out", "expiring")


def read(cfg, section: str, max_age: float | None = None) -> dict:
    p = cfg.data_dir / f"{section}.json"
    try:
        raw = p.read_text()
        mtime = p.stat().st_mtime
    except FileNotFoundError:
        raise SourceError("not_configured", f"no {p.name}") from None
    except OSError:
        raise SourceError("unreadable", p.name) from None
    try:
        body = json.loads(raw)
    except ValueError:
        raise SourceError("bad_data", f"{p.name} is not JSON") from None
    if not isinstance(body, dict):
        raise SourceError("bad_data", f"{p.name} is not an object")
    body.pop("ok", None)
    at = parse_iso(body.pop("as_of", None)) if isinstance(body.get("as_of"), str) else None
    body.pop("as_of", None)
    at = at or dt.datetime.fromtimestamp(mtime, TZ)
    if max_age is not None and (dt.datetime.now(TZ) - at).total_seconds() > max_age:
        raise SourceError("stale", f"{p.name} is older than {max_age:.0f} s")
    body["_as_of"] = iso(at)
    return body
