"""weather: Open-Meteo (free, no key) for one point, LEFTY_LAT / LEFTY_LON, named LEFTY_PLACE on the widget."""

from __future__ import annotations

import urllib.parse

from ..util import SourceError, get_json

# WMO weather code -> one short condition word (documented in docs/API.md).
CONDITIONS = [
    ({0, 1}, "clear"), ({2}, "partly_cloudy"), ({3}, "cloudy"), ({45, 48}, "fog"),
    ({51, 53, 55, 56, 57}, "drizzle"), ({61, 63, 65, 66, 67, 80, 81, 82}, "rain"),
    ({71, 73, 75, 77, 85, 86}, "snow"), ({95, 96, 99}, "thunder"),
]
WORDS = {"clear": "Clear", "partly_cloudy": "Partly cloudy", "cloudy": "Overcast", "fog": "Fog", "drizzle": "Drizzle",
         "rain": "Rain", "snow": "Snow", "thunder": "Thunderstorm"}


def condition(code) -> str | None:
    for codes, word in CONDITIONS:
        if code in codes:
            return word
    return None


def _first(xs):
    return xs[0] if isinstance(xs, list) and xs else None


def _round(v):
    return round(v) if isinstance(v, (int, float)) else None


def shape(w: dict, place: str) -> dict:
    cur = (w or {}).get("current") or {}
    daily = (w or {}).get("daily") or {}
    if cur.get("temperature_2m") is None:
        raise SourceError("bad_data", "weather: no temperature")
    cond = condition(cur.get("weather_code"))
    return {"place": place or None, "temp_f": _round(cur.get("temperature_2m")), "condition": cond,
            "desc": WORDS.get(cond), "high_f": _round(_first(daily.get("temperature_2m_max"))),
            "low_f": _round(_first(daily.get("temperature_2m_min"))), "feels_f": _round(cur.get("apparent_temperature")),
            "precip_pct": _round(_first(daily.get("precipitation_probability_max")))}


def read(cfg) -> dict:
    if cfg.lat is None or cfg.lon is None:
        raise SourceError("not_configured", "no LEFTY_LAT / LEFTY_LON")
    q = urllib.parse.urlencode({
        "latitude": cfg.lat, "longitude": cfg.lon, "timezone": "auto", "forecast_days": 1,
        "temperature_unit": "fahrenheit",
        "current": "temperature_2m,apparent_temperature,weather_code",
        "daily": "temperature_2m_max,temperature_2m_min,precipitation_probability_max",
    })
    return shape(get_json(f"{cfg.weather_url}?{q}", timeout=10), cfg.place)
