"""scenes: your scene scripts and lights in Home Assistant (REST API, a long-lived access token in HA_TOKEN).
The list of scenes, their colors and the "all lights" entities are in config/scenes.json (see scenes.example.json).

Reading is GET /api/states only. Actions (run a scene, all on, all off) are service calls; they are only ever made
from the action endpoints, never from a refresh.

`active` = the listed scene whose script ran last (or is running now), provided no other scene-like script ran
after it and the lights it sets are still on in its color (config `check`). Anything else is null: lights off, a
scene from somewhere else, or lights changed by hand since.
"""

from __future__ import annotations

import json
import os
import threading

from ..util import SourceError, get_json, http, parse_iso

_lock = threading.Lock()
_cache: dict = {"mtime": None, "path": None, "data": None}


def load_config(path) -> dict:
    """The scene list (config/scenes.json), reread when the file changes."""
    with _lock:
        try:
            mtime = os.stat(path).st_mtime
        except OSError:
            raise SourceError("not_configured", f"no {path}") from None
        if _cache["path"] != str(path) or _cache["mtime"] != mtime:
            try:
                data = json.loads(open(path).read())
                assert isinstance(data.get("scenes"), list)
            except (OSError, ValueError, AssertionError):
                raise SourceError("bad_config", str(path)) from None
            _cache.update(mtime=mtime, path=str(path), data=data)
        return _cache["data"]


def _headers(cfg) -> dict:
    if not cfg.ha_url or not cfg.ha_token:
        raise SourceError("not_configured", "no LEFTY_HA_URL / HA_TOKEN")
    return {"Authorization": "Bearer " + cfg.ha_token, "Content-Type": "application/json"}


def states(cfg) -> dict:
    data = get_json(cfg.ha_url + "/api/states", headers=_headers(cfg), timeout=4)
    if not isinstance(data, list):
        raise SourceError("bad_data", "states")
    return {s.get("entity_id"): s for s in data if isinstance(s, dict)}


def _close(rgb, want, tol=30) -> bool:
    try:
        return all(abs(int(a) - int(b)) <= tol for a, b in zip(rgb, want, strict=True))
    except (TypeError, ValueError):
        return False


def _ran(st) -> float:
    t = parse_iso(((st or {}).get("attributes") or {}).get("last_triggered"))
    return t.timestamp() if t else 0.0


def build(conf: dict, st: dict) -> dict:
    al = conf.get("all_lights") or {}
    group = list(al.get("lights") or []) + list(al.get("switches") or [])
    known = [st[e] for e in group if e in st]
    if not known or all(s.get("state") in ("unavailable", "unknown") for s in known):
        raise SourceError("lights_unavailable", "none of the all-lights entities report a state")
    lights_on = any(s.get("state") == "on" for s in known)

    scenes = conf["scenes"]
    # the script that ran last (a running script counts as just run)
    def when(eid):
        s = st.get(eid)
        return float("inf") if (s or {}).get("state") == "on" else _ran(s)
    candidates = [(when(sc["script"]), sc["id"]) for sc in scenes]
    candidates += [(when(e), None) for e in conf.get("other_scripts") or []]
    candidates = [c for c in candidates if c[0] > 0]
    active = None
    if lights_on and candidates:
        t, sid = max(candidates, key=lambda c: c[0])
        sc = next((s for s in scenes if s["id"] == sid), None)
        if sc is not None:
            running = t == float("inf")
            ok = all((st.get(e) or {}).get("state") == "on"
                     and _close(((st.get(e) or {}).get("attributes") or {}).get("rgb_color"), rgb)
                     for e, rgb in (sc.get("check") or {}).items())
            active = sc["id"] if (running or ok) else None
    items = []
    for sc in scenes:
        it = {k: sc[k] for k in ("id", "name", "kind", "color") if k in sc}
        if sc.get("effect_colors"):
            it["effect_colors"] = sc["effect_colors"]
        it["available"] = (st.get(sc["script"]) or {}).get("state") not in (None, "unavailable")
        items.append(it)
    return {"lights_on": lights_on, "active": active, "items": items}


def read(cfg) -> dict:
    conf = load_config(cfg.scenes_file)
    return build(conf, states(cfg))


# ---------------------------------------------------------------- actions (real Home Assistant calls)

def _call(cfg, domain: str, service: str, data: dict, timeout: float) -> None:
    http("POST", f"{cfg.ha_url}/api/services/{domain}/{service}", headers=_headers(cfg),
         body=json.dumps(data).encode(), timeout=timeout)


def run_scene(cfg, scene_id: str, timeout: float = 3.0) -> None:
    conf = load_config(cfg.scenes_file)
    sc = next((s for s in conf["scenes"] if s["id"] == scene_id), None)
    if sc is None:
        raise KeyError(scene_id)
    # script.turn_on starts the script and returns at once (the scene scripts run ~6 s of delays and repeats)
    _call(cfg, "script", "turn_on", {"entity_id": sc["script"]}, timeout)


def all_lights(cfg, on: bool, timeout: float = 3.0) -> None:
    al = load_config(cfg.scenes_file).get("all_lights") or {}
    svc = "turn_on" if on else "turn_off"
    if al.get("lights"):
        _call(cfg, "light", svc, {"entity_id": al["lights"]}, timeout)
    if al.get("switches"):
        _call(cfg, "switch", svc, {"entity_id": al["switches"]}, timeout)
