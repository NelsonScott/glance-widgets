"""Real mode against a fake Home Assistant and a fake Roku: state shape, actions, the 4 s budget, isolation."""

import time

import pytest
from conftest import AUTH, FakeHA, ha_states
from fastapi.testclient import TestClient

from lefty_hub.app import create_app, sections
from lefty_hub.cache import Hub
from lefty_hub.sources import scenes


@pytest.fixture
def app_hub(cfg):
    hub = Hub(sections(cfg))
    for s in hub.sections.values():
        s.refresh()
    app = create_app(cfg, hub=hub)
    with TestClient(app) as c:
        yield c, hub


def test_state_shape_and_down_sources(app_hub):
    c, _ = app_hub
    st = c.get("/v1/state", headers=AUTH).json()
    assert st["v"] == 1 and st["tz"] == "America/New_York" and st["generated_at"]
    assert st["scenes"]["ok"] and st["scenes"]["active"] == "evening_relax" and st["scenes"]["lights_on"]
    assert [i["id"] for i in st["scenes"]["items"]] == ["evening_relax", "movie_night", "chill_gaming", "cyberpunk"]
    assert st["tv"] == {**st["tv"], "ok": True, "power": "on", "app": "YouTube", "playing": True, "title": None,
                        "volume": None, "muted": None}
    # no weather point and no data files in the test config: each section is down on its own
    for name in ("weather", "today", "needs_you", "reading"):
        assert st[name]["ok"] is False and st[name]["reason"] and st[name]["as_of"] is None, name
    assert st["reading"]["reason"] == "not_configured"


def test_scene_run_calls_the_script_and_returns_scenes(app_hub, fake_ha):
    c, _ = app_hub
    r = c.post("/v1/scenes/cyberpunk/run", headers=AUTH).json()
    assert r["ok"] and "scenes" in r
    assert fake_ha.posts() == [("/api/services/script/turn_on", b'{"entity_id": "script.scene_neon"}')]
    assert c.post("/v1/scenes/aurora/run", headers=AUTH).status_code == 404
    assert len(fake_ha.posts()) == 1


def test_all_off_and_on_use_the_light_group_and_the_kitchen_switch(app_hub, fake_ha):
    c, _ = app_hub
    c.post("/v1/lights/off", headers=AUTH)
    c.post("/v1/lights/on", headers=AUTH)
    assert fake_ha.posts() == [
        ("/api/services/light/turn_off", b'{"entity_id": ["light.all_lights"]}'),
        ("/api/services/switch/turn_off", b'{"entity_id": ["switch.kitchen_light"]}'),
        ("/api/services/light/turn_on", b'{"entity_id": ["light.all_lights"]}'),
        ("/api/services/switch/turn_on", b'{"entity_id": ["switch.kitchen_light"]}')]


@pytest.mark.parametrize("action,key", [("vol_up", "VolumeUp"), ("vol_down", "VolumeDown"), ("mute", "VolumeMute"),
                                        ("play_pause", "Play"), ("power_off", "PowerOff")])
def test_tv_keys(app_hub, fake_roku, action, key):
    c, _ = app_hub
    r = c.post(f"/v1/tv/{action}", headers=AUTH).json()
    assert r["ok"] and r["tv"]["ok"]
    assert fake_roku.posts() == [(f"/keypress/{key}", b"")]


def test_power_off_then_buttons_refuse_without_calling_the_tv(app_hub, fake_roku):
    c, _ = app_hub
    r = c.post("/v1/tv/power_off", headers=AUTH).json()
    assert r["tv"]["power"] == "off" and r["tv"]["app"] is None
    r = c.post("/v1/tv/vol_up", headers=AUTH).json()
    assert r == {**r, "ok": False, "error": "tv_off"}
    assert fake_roku.posts() == [("/keypress/PowerOff", b"")]
    r = c.post("/v1/tv/power_on", headers=AUTH).json()
    assert r["ok"] and r["tv"]["power"] == "on"


def test_unknown_tv_action_404(app_hub):
    c, _ = app_hub
    assert c.post("/v1/tv/input_hdmi1", headers=AUTH).status_code == 404


def test_action_answers_within_4s_when_ha_hangs(app_hub, fake_ha):
    c, _ = app_hub
    fake_ha.delay = 10
    t0 = time.monotonic()
    r = c.post("/v1/scenes/evening_relax/run", headers=AUTH).json()
    took = time.monotonic() - t0
    fake_ha.delay = 0
    assert took < 4.0, took
    assert r["ok"] is False and r["error"] in ("timeout", "unreachable") and "scenes" in r


def test_state_stays_fast_when_sources_hang(cfg, fake_ha, fake_roku):
    """Background refresh on, HA and Roku hanging: /v1/state still answers from cache, well under 1.5 s."""
    cfg.background = True
    fake_ha.delay = fake_roku.delay = 5
    app = create_app(cfg)
    with TestClient(app) as c:
        worst = 0.0
        for _ in range(20):
            t0 = time.monotonic()
            r = c.get("/v1/state", headers=AUTH)
            worst = max(worst, time.monotonic() - t0)
            assert r.status_code == 200
        st = r.json()
    fake_ha.delay = fake_roku.delay = 0
    assert worst < 1.5, worst
    assert st["scenes"]["ok"] is False and st["tv"]["ok"] is False   # never read yet: down, not invented


def test_last_good_value_is_kept_then_dropped(cfg, fake_roku):
    hub = Hub(sections(cfg))
    s = hub.sections["tv"]
    assert s.refresh()["ok"]
    good_at = s.snapshot()["as_of"]
    fake_roku.fail = 500
    snap = s.refresh()
    assert snap["ok"] and snap["as_of"] == good_at           # within keep_for: last good, with its own time
    s.as_of -= s.keep_for + 1                               # now older than keep_for
    snap = s.snapshot()
    assert snap["ok"] is False and snap["reason"] == "http_500" and snap["as_of"]   # the last good time, no value
    assert set(snap) == {"ok", "reason", "as_of"}


# ---------------------------------------------------------------- active scene logic

def conf():
    return scenes.load_config(__import__("pathlib").Path(__file__).parent / "scenes_test.json")


@pytest.mark.parametrize("kw,active", [
    ({}, "evening_relax"),
    ({"lamp_rgb": (255, 168, 90)}, None),                    # changed by hand since
    ({"lights": "off"}, None),                                # lights off
    ({"last": "script.scene_aurora"}, None),                  # a scene that is not a button ran last
    ({"last": "script.scene_neon", "lamp_rgb": (0, 200, 255)}, "cyberpunk"),
    ({"last": "script.scene_gaming", "lamp_rgb": (40, 170, 210)}, "chill_gaming"),
    ({"last": "script.scene_movie"}, "movie_night"),    # TV backlight warm white
    ({"last": "script.scene_neon", "running": "script.scene_neon", "lamp_rgb": (1, 1, 1)}, "cyberpunk"),
])
def test_active(kw, active):
    st = {s["entity_id"]: s for s in ha_states(**kw)}
    assert scenes.build(conf(), st)["active"] == active


def test_lights_unavailable_is_an_error_not_off():
    from lefty_hub.util import SourceError
    st = {s["entity_id"]: s for s in ha_states(lights="unavailable")}
    st["switch.kitchen_light"]["state"] = "unavailable"
    with pytest.raises(SourceError):
        scenes.build(conf(), st)


def test_wrong_ha_token_is_a_clean_error(cfg):
    cfg.ha_token = "nope"
    s = Hub(sections(cfg)).sections["scenes"].refresh()
    assert s == {"ok": False, "reason": "http_401", "as_of": None}
    assert FakeHA.TOKEN not in str(s)
