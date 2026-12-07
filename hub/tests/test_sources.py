"""weather (Open-Meteo's shape) and the file sections, from canned inputs (no network)."""

import datetime as dt
import json
import os
import time

import pytest

from lefty_hub.sources import files, weather
from lefty_hub.util import SourceError

OPEN_METEO = {
    "current": {"temperature_2m": 52.6, "apparent_temperature": 47.2, "weather_code": 3},
    "daily": {"temperature_2m_max": [57.1], "temperature_2m_min": [36.8], "precipitation_probability_max": [20]},
}


def test_weather_shape():
    w = weather.shape(OPEN_METEO, "Riverside")
    assert w == {"place": "Riverside", "temp_f": 53, "condition": "cloudy", "desc": "Overcast", "high_f": 57,
                 "low_f": 37, "feels_f": 47, "precip_pct": 20}
    assert weather.shape({"current": {"temperature_2m": 70, "weather_code": 99}}, "")["condition"] == "thunder"
    with pytest.raises(SourceError):
        weather.shape({"current": {}}, "x")


def test_weather_not_configured(cfg):
    with pytest.raises(SourceError) as e:
        weather.read(cfg)
    assert e.value.reason == "not_configured"


def test_file_section_states(cfg):
    with pytest.raises(SourceError) as e:
        files.read(cfg, "today")
    assert e.value.reason == "not_configured"
    cfg.data_dir.mkdir(parents=True)
    p = cfg.data_dir / "reading.json"
    p.write_text("[1, 2]")
    with pytest.raises(SourceError) as e:
        files.read(cfg, "reading")
    assert e.value.reason == "bad_data"
    p.write_text(json.dumps({"ok": True, "source": "kindle", "title": "Moby-Dick", "author": "Herman Melville",
                             "percent": 12, "open_url": "kindle://"}))
    body = files.read(cfg, "reading")
    assert body["title"] == "Moby-Dick" and "ok" not in body and body["_as_of"]


def test_file_section_passes_its_own_as_of_and_goes_stale(cfg):
    cfg.data_dir.mkdir(parents=True)
    p = cfg.data_dir / "today.json"
    p.write_text(json.dumps({"as_of": "2026-12-03T14:09:00-05:00", "event": None, "after": None}))
    assert files.read(cfg, "today")["_as_of"].startswith("2026-12-03T14:09:00")
    with pytest.raises(SourceError) as e:
        files.read(cfg, "today", max_age=3600)
    assert e.value.reason == "stale"
    p.write_text(json.dumps({"event": None, "after": None}))
    old = time.time() - 7200
    os.utime(p, (old, old))
    with pytest.raises(SourceError):
        files.read(cfg, "today", max_age=3600)
    assert files.read(cfg, "today")["event"] is None
