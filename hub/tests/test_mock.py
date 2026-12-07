"""Mock mode: fixtures served as they are, actions change an in-memory copy, nothing real touched."""

import json

import pytest
from conftest import AUTH, REPO
from fastapi.testclient import TestClient

from lefty_hub.app import create_app

SCENARIOS = sorted(p.stem for p in (REPO / "fixtures").glob("*.json"))


@pytest.fixture
def client(mock_cfg):
    with TestClient(create_app(mock_cfg)) as c:
        yield c


def test_health_needs_no_token_and_says_mock(client):
    assert client.get("/v1/health").json() == {"ok": True, "v": 1, "mock": True}


@pytest.mark.parametrize("path", ["/v1/state", "/v1/scenes/cyberpunk/run", "/v1/tv/mute", "/v1/lights/off"])
def test_everything_else_needs_the_token(client, path):
    m = client.get if path == "/v1/state" else client.post
    assert m(path).status_code == 401
    assert m(path, headers={"Authorization": "Bearer wrong-token-xxxxxxxxx"}).status_code == 401
    assert m(path, headers={"Authorization": "Basic " + AUTH["Authorization"][7:]}).status_code == 401


@pytest.mark.parametrize("name", SCENARIOS)
def test_every_fixture_is_served_exactly(client, name):
    r = client.get(f"/v1/state?scenario={name}", headers=AUTH)
    assert r.status_code == 200
    assert r.json() == json.loads((REPO / "fixtures" / f"{name}.json").read_text())


def test_default_scenario_and_unknown_one(client):
    assert client.get("/v1/state", headers=AUTH).json()["scenes"]["active"] == "evening_relax"
    assert client.get("/v1/state?scenario=nope", headers=AUTH).status_code == 404
    assert client.get("/v1/state?scenario=../etc", headers=AUTH).status_code == 404


def test_scene_round_trip(client):
    r = client.post("/v1/scenes/cyberpunk/run?scenario=lights_off", headers=AUTH).json()
    assert r["ok"] and r["scenes"]["active"] == "cyberpunk" and r["scenes"]["lights_on"] is True
    assert client.get("/v1/state?scenario=lights_off", headers=AUTH).json()["scenes"]["active"] == "cyberpunk"
    # other scenarios keep their own copy
    assert client.get("/v1/state", headers=AUTH).json()["scenes"]["active"] == "evening_relax"
    assert client.post("/v1/scenes/disco/run", headers=AUTH).status_code == 404


def test_lights_off_then_on(client):
    r = client.post("/v1/lights/off", headers=AUTH).json()
    assert r["ok"] and r["scenes"]["lights_on"] is False and r["scenes"]["active"] is None
    r = client.post("/v1/lights/on", headers=AUTH).json()
    assert r["scenes"]["lights_on"] is True and r["scenes"]["active"] is None
    assert client.post("/v1/lights/dim", headers=AUTH).status_code == 404


def test_tv_round_trip(client):
    r = client.post("/v1/tv/mute", headers=AUTH).json()
    assert r["ok"] and r["tv"]["muted"] is True
    r = client.post("/v1/tv/vol_up", headers=AUTH).json()
    assert r["tv"]["volume"] == 26 and r["tv"]["muted"] is False
    r = client.post("/v1/tv/play_pause", headers=AUTH).json()
    assert r["tv"]["playing"] is False
    r = client.post("/v1/tv/power_off", headers=AUTH).json()
    assert r["tv"]["power"] == "off" and r["tv"]["app"] is None and r["tv"]["playing"] is None
    r = client.post("/v1/tv/vol_up", headers=AUTH).json()
    assert r["ok"] is False and r["error"] == "tv_off"
    r = client.post("/v1/tv/power_on", headers=AUTH).json()
    assert r["tv"]["power"] == "on" and r["tv"]["app"] == "YouTube"
    assert client.post("/v1/tv/reboot", headers=AUTH).status_code == 404


def test_tv_off_fixture_powers_on_to_home(client):
    r = client.post("/v1/tv/power_on?scenario=tv_off", headers=AUTH).json()
    assert r["tv"]["power"] == "on" and r["tv"]["app"] == "Home" and r["tv"]["title"] is None


def test_actions_on_a_down_section_fail_cleanly(client):
    r = client.post("/v1/scenes/cyberpunk/run?scenario=all_down", headers=AUTH).json()
    assert r["ok"] is False and r["scenes"]["ok"] is False
    r = client.post("/v1/tv/mute?scenario=all_down", headers=AUTH).json()
    assert r["ok"] is False


def test_fixture_files_are_never_written(client):
    before = {p.name: p.read_bytes() for p in (REPO / "fixtures").glob("*.json")}
    client.post("/v1/tv/power_off", headers=AUTH)
    client.post("/v1/lights/off", headers=AUTH)
    assert before == {p.name: p.read_bytes() for p in (REPO / "fixtures").glob("*.json")}
