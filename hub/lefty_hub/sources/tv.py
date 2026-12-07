"""tv: a Roku TV over its own ECP API (LEFTY_ROKU_URL, e.g. http://192.168.1.50:8060; name it with LEFTY_TV_NAME) (plain HTTP on :8060, answers in ~20 ms).

Chosen over Home Assistant's media_player because ECP is where HA gets its data anyway (HA polls it), ECP answers
directly with power mode, the active app and the player state, and it keeps working when HA is down.
ECP has no volume or mute readback (the roku-cast skill notes the same), so `volume` and `muted` are null:
the hub reports only what the TV says. ECP has no programme title either, so `title` is null.

Reading is GETs only (query/*). Actions are ECP keypresses, only ever from the action endpoints.
"""

from __future__ import annotations

import time
import xml.etree.ElementTree as ET

from ..util import SourceError, http

ON_MODES = {"PowerOn"}
OFF_MODES = {"Ready", "DisplayOff", "Headless", "Suspend", "PowerOff"}
KEYS = {"vol_up": "VolumeUp", "vol_down": "VolumeDown", "mute": "VolumeMute", "play_pause": "Play",
        "power_on": "PowerOn", "power_off": "PowerOff"}


def _xml(cfg, path: str) -> ET.Element:
    if not cfg.roku_url:
        raise SourceError("not_configured", "no LEFTY_ROKU_URL")
    raw = http("GET", f"{cfg.roku_url}/{path}", timeout=2.5)
    try:
        return ET.fromstring(raw)
    except ET.ParseError:
        raise SourceError("bad_data", path) from None


def read(cfg) -> dict:
    info = _xml(cfg, "query/device-info")
    mode = (info.findtext("power-mode") or "").strip()
    if mode in ON_MODES:
        power = "on"
    elif mode in OFF_MODES:
        power = "off"
    else:
        power = "unknown"
    out = {"name": cfg.tv_name, "power": power, "app": None, "title": None, "playing": None, "volume": None, "muted": None}
    if power != "on":
        return out
    app = _xml(cfg, "query/active-app").find("app")
    if app is not None:
        out["app"] = "Home" if app.get("type") == "home" else (app.text or "").strip() or None
    player = _xml(cfg, "query/media-player")
    st = player.get("state")
    out["playing"] = True if st in ("play", "buffer", "startup") else False if st in ("pause", "stop", "close") else None
    return out


def press(cfg, action: str, timeout: float = 2.5) -> None:
    if not cfg.roku_url:
        raise SourceError("not_configured", "no LEFTY_ROKU_URL")
    http("POST", f"{cfg.roku_url}/keypress/{KEYS[action]}", body=b"", timeout=timeout)


def settle(cfg, action: str, deadline: float) -> None:
    """After power on/off, wait (until `deadline`, epoch) for the TV to report the new power mode."""
    want = {"power_on": "on", "power_off": "off"}.get(action)
    if not want:
        time.sleep(0.3)
        return
    while time.time() < deadline:
        try:
            if read(cfg)["power"] == want:
                return
        except SourceError:
            pass
        time.sleep(0.3)
