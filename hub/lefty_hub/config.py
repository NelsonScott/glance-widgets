"""Hub settings, all from the environment (an env file next to the unit, or your shell). See hub/hub.env.example.

Every source is optional. A source with no settings reports `{"ok": false, "reason": "not_configured"}` and the
widget that uses it says so quietly. Tests build a Config directly.
"""

from __future__ import annotations

import ipaddress
import os
from dataclasses import dataclass, field
from pathlib import Path

HUB = Path(__file__).resolve().parent.parent
REPO = HUB.parent
# Kept for the tests' imports.
BACKEND = HUB


class ConfigError(Exception):
    pass


def check_bind(host: str) -> str:
    """Loopback and Tailscale (100.64.0.0/10, fd7a:115c:a1e0::/48) only: never your LAN or the internet."""
    try:
        ip = ipaddress.ip_address(host)
    except ValueError:
        raise ConfigError(f"LEFTY_BIND: {host!r} is not an IP address") from None
    tailnet = ip in ipaddress.ip_network("100.64.0.0/10") if ip.version == 4 else ip in ipaddress.ip_network("fd7a:115c:a1e0::/48")
    if not (ip.is_loopback or tailnet):
        raise ConfigError(f"LEFTY_BIND: {host} is not loopback or a Tailscale address")
    return host


@dataclass
class Config:
    token: str = ""
    mock: bool = False
    binds: list[str] = field(default_factory=lambda: ["127.0.0.1"])
    port: int = 8493
    fixtures: Path = REPO / "fixtures"
    tz: str = "America/New_York"
    # weather: Open-Meteo, no key. Unset latitude = not configured.
    lat: float | None = None
    lon: float | None = None
    place: str = ""
    weather_url: str = "https://api.open-meteo.com/v1/forecast"
    # Home Assistant scenes and lights
    ha_url: str = ""
    ha_token: str = ""
    scenes_file: Path = HUB / "config/scenes.json"
    # a Roku TV (ECP on port 8060, no key)
    roku_url: str = ""
    tv_name: str = "TV"
    # today, needs_you, reading, out, expiring: one JSON file each, written by any script you like
    data_dir: Path = HUB / "data"
    # the photo widget: square JPEGs in <photos_dir>/pool/, optional pool.json
    daisy_dir: Path = HUB / "data/photos"
    # refresh in the background at all (tests switch it off and call refresh by hand)
    background: bool = True

    def check(self) -> None:
        if not self.mock and len(self.token) < 16:
            raise ConfigError("LEFTY_TOKEN is missing or shorter than 16 characters "
                              "(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')")
        for b in self.binds:
            check_bind(b)


def _float(e, name):
    v = e.get(name, "").strip()
    if not v:
        return None
    try:
        return float(v)
    except ValueError:
        raise ConfigError(f"{name} is not a number") from None


def from_env(check: bool = True) -> Config:
    e = os.environ
    c = Config()
    c.token = e.get("LEFTY_TOKEN", "").strip()
    c.mock = e.get("LEFTY_MOCK", "") == "1"
    if c.mock and not c.token:
        c.token = "mock-token-not-secret"   # mock mode serves fixtures only; anyone may know this token
    c.binds = [b.strip() for b in e.get("LEFTY_BIND", "127.0.0.1").split(",") if b.strip()]
    try:
        c.port = int(e.get("LEFTY_PORT", "8493"))
    except ValueError:
        raise ConfigError("LEFTY_PORT is not a number") from None
    c.tz = e.get("LEFTY_TZ", c.tz).strip() or c.tz
    c.lat, c.lon = _float(e, "LEFTY_LAT"), _float(e, "LEFTY_LON")
    c.place = e.get("LEFTY_PLACE", "").strip()
    c.ha_token = e.get("HA_TOKEN", "").strip()
    c.tv_name = e.get("LEFTY_TV_NAME", c.tv_name).strip() or c.tv_name
    for attr, var in [("ha_url", "LEFTY_HA_URL"), ("roku_url", "LEFTY_ROKU_URL"), ("weather_url", "LEFTY_WEATHER_URL")]:
        if e.get(var):
            setattr(c, attr, e[var].strip().rstrip("/"))
    for attr, var in [("scenes_file", "LEFTY_SCENES_FILE"), ("fixtures", "LEFTY_FIXTURES"),
                      ("data_dir", "LEFTY_DATA_DIR"), ("daisy_dir", "LEFTY_PHOTOS_DIR")]:
        if e.get(var):
            setattr(c, attr, Path(e[var]).expanduser())
    if e.get("LEFTY_DATA_DIR") and not e.get("LEFTY_PHOTOS_DIR"):
        c.daisy_dir = c.data_dir / "photos"
    if check:
        c.check()
    return c
