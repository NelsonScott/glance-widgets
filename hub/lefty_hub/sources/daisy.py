"""daisy: the photo widget (named after my dog; use it for anyone or anything). Today's and tomorrow's photos from a
folder of square JPEGs: `<photos_dir>/pool/<id>.jpg`, `id` = lowercase letters and digits, at most 40.

`<photos_dir>/pool.json` is optional: a list of `{"id", "taken", "asset"}`. Without it every JPEG in `pool/` is in
the pool, with no date. `asset` (see docs/API.md) lets the app open the original from the phone's Photos library.

Slots start at 7:00, 12:00, 17:00 and 21:00 in the hub's time zone; an item shows from its `from` until the next.
The list is the slot showing now plus the next 7 (48 h; before 7:00 it starts with yesterday's 21:00 slot).
The pick per slot is deterministic: slot n uses position n mod len(pool) in a shuffle of the pool seeded by
n div len(pool), so no photo repeats until the pool is used up and every refresh agrees on the same photo.
"""

from __future__ import annotations

import datetime as dt
import json
import random
import re

from ..util import TZ, SourceError, iso, now

SLOTS = (7, 12, 17, 21)
COUNT = 8
EPOCH = dt.date(2026, 1, 1)
ID = re.compile(r"^[a-z0-9]{1,40}$")

UUID = re.compile(r"^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$")
ISO_SECOND = re.compile(r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d([+-]\d\d:\d\d|Z)$")


def clean_asset(a, uuid=None) -> dict | None:
    """The asset fields the hub may pass on, each checked; anything odd is null. None when there is nothing."""
    if not isinstance(a, dict):
        a = {}
    u = a.get("uuid") if isinstance(a.get("uuid"), str) and UUID.match(a["uuid"]) else uuid
    if not (isinstance(u, str) and UUID.match(u)):
        u = None
    def text(v, n):
        return v if isinstance(v, str) and 0 < len(v) <= n and "\n" not in v else None
    def px(v):
        return v if isinstance(v, int) and not isinstance(v, bool) and 0 < v < 100000 else None
    taken_at = a.get("taken_at") if isinstance(a.get("taken_at"), str) and ISO_SECOND.match(a["taken_at"]) else None
    filename = text(a.get("filename"), 255)
    if filename and "/" in filename:
        filename = None
    out = {"uuid": u, "cloud_id": text(a.get("cloud_id"), 300), "taken_at": taken_at, "filename": filename,
           "width": px(a.get("width")), "height": px(a.get("height"))}
    return out if any(v is not None for v in out.values()) else None


def slot_starts(at: dt.datetime, count: int = COUNT) -> list[tuple[int, dt.datetime]]:
    """(slot number, start) for the slot containing `at` and the next ones. Slot numbers count from EPOCH."""
    local = at.astimezone(TZ)
    day = local.date()
    k = max((i for i, h in enumerate(SLOTS) if local.hour >= h), default=None)
    if k is None:                      # before 7:00: yesterday's last slot is showing
        day, k = day - dt.timedelta(days=1), len(SLOTS) - 1
    out = []
    for _ in range(count):
        n = (day - EPOCH).days * len(SLOTS) + k
        out.append((n, dt.datetime(day.year, day.month, day.day, SLOTS[k], tzinfo=TZ)))
        k += 1
        if k == len(SLOTS):
            day, k = day + dt.timedelta(days=1), 0
    return out


def pick(ids: list[str], n: int) -> str:
    order = sorted(ids)
    cycle, pos = divmod(n, len(order))
    random.Random(f"daisy:{cycle}").shuffle(order)
    return order[pos]


def load_pool(daisy_dir) -> list[dict]:
    if not daisy_dir.is_dir():
        raise SourceError("not_configured", f"no {daisy_dir}")
    try:
        raw = json.loads((daisy_dir / "pool.json").read_text())
    except FileNotFoundError:
        # no list: every valid JPEG in pool/ is in the pool
        return [{"id": p.stem, "taken": None, "asset": None}
                for p in sorted((daisy_dir / "pool").glob("*.jpg")) if ID.match(p.stem)]
    except (OSError, ValueError):
        raise SourceError("bad_data", "pool.json") from None
    if not isinstance(raw, list):
        raise SourceError("bad_data", "pool.json is not a list")
    pool = []
    for e in raw:
        pid = e.get("id") if isinstance(e, dict) else None
        if isinstance(pid, str) and ID.match(pid) and (daisy_dir / "pool" / f"{pid}.jpg").is_file():
            pool.append({"id": pid, "taken": e.get("taken"), "asset": clean_asset(e.get("asset"), e.get("uuid"))})
    return pool


def build(pool: list[dict], at: dt.datetime) -> list[dict]:
    if not pool:
        return []
    by_id = {p["id"]: p for p in pool}
    items = []
    for n, start in slot_starts(at):
        pid = pick(list(by_id), n)
        items.append({"id": pid, "from": iso(start), "taken": by_id[pid].get("taken"), "url": f"/v1/daisy/photo/{pid}.jpg",
                      "asset": by_id[pid].get("asset")})
    return items


def read(cfg) -> dict:
    return {"items": build(load_pool(cfg.daisy_dir), now())}


def photo_path(cfg, pid: str):
    """The file for a photo id, or None (bad id or not in the pool dir)."""
    if not ID.match(pid or ""):
        return None
    p = (cfg.fixtures / "daisy" if cfg.mock else cfg.daisy_dir / "pool") / f"{pid}.jpg"
    return p if p.is_file() else None
