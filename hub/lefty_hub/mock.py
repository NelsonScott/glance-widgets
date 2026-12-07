"""Mock mode (LEFTY_MOCK=1): serve fixtures/<scenario>.json, touch nothing real.

Each scenario gets its own in-memory copy on first use; actions change that copy (running a scene sets `active`,
power_off sets `tv.power`, ...) so buttons can be tested end to end. Restarting the hub resets every copy.
"""

from __future__ import annotations

import copy
import json
import re
import threading
from pathlib import Path

SCENARIO = re.compile(r"^[a-z0-9_]{1,40}$")


class MockStore:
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
                p = self.dir / f"{scenario}.json"
                try:
                    data = json.loads(p.read_text())
                except (OSError, ValueError):
                    return None
                self.originals[scenario] = data
                self.states[scenario] = copy.deepcopy(data)
            return self.states[scenario]

    def scene_ids(self, scenario: str) -> list[str]:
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
                orig = (self.originals[scenario].get("tv") or {})
                if tv.get("power") != "on":
                    on = orig.get("power") == "on"
                    tv.update(power="on", app=orig.get("app") if on else "Home", title=orig.get("title") if on else None,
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
