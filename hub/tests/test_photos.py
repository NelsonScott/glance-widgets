"""The photo widget's source (slots, picks, the pool folder) and the photo endpoint, from canned inputs."""

import datetime as dt
import hashlib
import json

import pytest
from conftest import AUTH, REPO
from fastapi.testclient import TestClient

from lefty_hub.app import create_app, sections
from lefty_hub.cache import Hub
from lefty_hub.sources import daisy
from lefty_hub.util import TZ, SourceError

NOW = dt.datetime(2026, 12, 4, 16, 0, tzinfo=TZ)

# ---------------------------------------------------------------- daisy slots

def at(day, hm):
    h, m = map(int, hm.split(":"))
    return dt.datetime(2026, 12, day, h, m, tzinfo=TZ)


def froms(t):
    return [s.isoformat() for _, s in daisy.slot_starts(t)]


def test_slots_from_the_one_showing_now():
    f = froms(at(4, "12:30"))
    assert len(f) == 8 and f[0] == "2026-12-04T12:00:00-05:00" and f[-1] == "2026-12-06T07:00:00-05:00"
    assert froms(at(4, "07:00"))[0] == "2026-12-04T07:00:00-05:00"
    assert froms(at(4, "21:59"))[:2] == ["2026-12-04T21:00:00-05:00", "2026-12-05T07:00:00-05:00"]


def test_slots_before_seven_start_with_yesterdays_nine_pm():
    f = froms(at(4, "06:59"))
    assert f[0] == "2026-12-03T21:00:00-05:00" and f[1] == "2026-12-04T07:00:00-05:00"
    assert froms(at(4, "00:00"))[0] == "2026-12-03T21:00:00-05:00"
    assert froms(at(4, "06:59")) == froms(at(3, "23:59"))         # across midnight: the same list


def test_slot_numbers_are_consecutive_across_midnight_and_dst():
    for t in (at(4, "06:00"), dt.datetime(2027, 3, 13, 22, 0, tzinfo=TZ), dt.datetime(2027, 11, 6, 22, 0, tzinfo=TZ)):
        ns = [n for n, _ in daisy.slot_starts(t)]
        assert ns == list(range(ns[0], ns[0] + 8))
    assert [s.hour for _, s in daisy.slot_starts(dt.datetime(2027, 3, 13, 22, 0, tzinfo=TZ))][:5] == [21, 7, 12, 17, 21]


def test_pick_is_deterministic_and_never_repeats_within_a_cycle():
    ids = [f"p{i:02d}" for i in range(10)]
    assert daisy.pick(ids, 1234) == daisy.pick(list(reversed(ids)), 1234)
    for c in range(3):
        assert sorted(daisy.pick(ids, c * 10 + k) for k in range(10)) == ids
    assert [daisy.pick(["only"], n) for n in range(3)] == ["only"] * 3


def test_build_same_photo_for_the_same_slot_whenever_asked():
    pool = [{"id": f"p{i:02d}", "taken": "2025-01-0" + str(i % 9 + 1)} for i in range(20)]
    a, b = daisy.build(pool, at(4, "12:01")), daisy.build(pool, at(4, "16:59"))
    assert a == b and len(a) == 8
    c = daisy.build(pool, at(4, "17:00"))
    assert c[:7] == a[1:]                                              # the list moves on by one slot
    assert a[0]["url"] == f"/v1/daisy/photo/{a[0]['id']}.jpg" and a[0]["taken"].startswith("2025-01-")
    assert daisy.build([], NOW) == []


def put_pool(d, n=3, taken="2026-10-22"):
    (d / "pool").mkdir(parents=True, exist_ok=True)
    entries = []
    for i in range(n):
        data = b"\xff\xd8\xff" + bytes([i]) * 40
        pid = hashlib.sha256(data).hexdigest()[:16]
        (d / "pool" / f"{pid}.jpg").write_bytes(data)
        entries.append({"id": pid, "taken": taken, "uuid": f"U{i}"})
    (d / "pool.json").write_text(json.dumps(entries))
    return entries


def test_daisy_read_states(cfg):
    with pytest.raises(SourceError) as e:
        daisy.read(cfg)
    assert e.value.reason == "not_configured"
    cfg.daisy_dir.mkdir(parents=True)
    assert daisy.read(cfg) == {"items": []}                            # dir but no pool yet: ok, empty
    entries = put_pool(cfg.daisy_dir)
    (cfg.daisy_dir / "pool" / f"{entries[0]['id']}.jpg").unlink()      # listed but missing: never offered
    items = daisy.read(cfg)["items"]
    assert len(items) == 8 and {i["id"] for i in items} == {entries[1]["id"], entries[2]["id"]}


# ---------------------------------------------------------------- the photo endpoint

def test_photo_endpoint_real_mode(cfg):
    entries = put_pool(cfg.daisy_dir)
    hub = Hub(sections(cfg))
    hub.sections["daisy"].refresh()
    with TestClient(create_app(cfg, hub=hub)) as c:
        st = c.get("/v1/state", headers=AUTH).json()
        assert st["daisy"]["ok"] and len(st["daisy"]["items"]) == 8
        url = st["daisy"]["items"][0]["url"]
        r = c.get(url, headers=AUTH)
        assert r.status_code == 200 and r.headers["content-type"] == "image/jpeg"
        assert r.headers["cache-control"] == "private, max-age=31536000, immutable"
        assert hashlib.sha256(r.content).hexdigest()[:16] == url.split("/")[-1][:-4]
        assert c.get(url).status_code == 401
        assert c.get("/v1/daisy/photo/0123456789abcdef.jpg", headers=AUTH).status_code == 404
        for bad in ("..%2Fpool", "ABC", "a.b", "x" * 41, "%2e%2e"):
            assert c.get(f"/v1/daisy/photo/{bad}.jpg", headers=AUTH).status_code == 404, bad
    assert entries


def test_photo_endpoint_mock_mode(mock_cfg):
    with TestClient(create_app(mock_cfg)) as c:
        st = c.get("/v1/state", headers=AUTH).json()
        for it in st["daisy"]["items"]:
            r = c.get(it["url"], headers=AUTH)
            assert r.status_code == 200 and r.content == (REPO / "fixtures/daisy" / f"{it['id']}.jpg").read_bytes()
        assert c.get("/v1/daisy/photo/gone.jpg", headers=AUTH).status_code == 404     # daisy_missing_file's id
        assert c.get("/v1/daisy/photo/fixa.jpg").status_code == 401



# ---------------------------------------------------------------- the asset fields (the phone finds the original)

U0 = "0A1B2C3D-4E5F-4061-8273-94A5B6C7D8E9"
GOOD_ASSET = {"uuid": U0, "cloud_id": "11111111-2222-4333-8444-555555555555:001:AAAAexampleAAAAAAAAAAAAAAA",
              "taken_at": "2026-11-21T07:52:29-05:00", "filename": "IMG_0001.HEIC", "width": 3024, "height": 4032}


def test_clean_asset_keeps_good_values_and_nulls_odd_ones():
    assert daisy.clean_asset(GOOD_ASSET) == GOOD_ASSET
    odd = {"uuid": "nope", "cloud_id": "", "taken_at": "2026-11-21T07:52", "filename": "../x.jpg",
           "width": True, "height": -3}
    assert daisy.clean_asset(odd, U0) == {"uuid": U0, "cloud_id": None, "taken_at": None, "filename": None,
                                             "width": None, "height": None}
    assert daisy.clean_asset(None) is None and daisy.clean_asset({"width": 0}) is None
    assert daisy.clean_asset({"taken_at": "2024-01-02T03:04:05Z"})["taken_at"] == "2024-01-02T03:04:05Z"


def test_daisy_items_carry_the_asset(cfg):
    entries = put_pool(cfg.daisy_dir, n=2)
    entries[0]["asset"] = dict(GOOD_ASSET)
    (cfg.daisy_dir / "pool.json").write_text(json.dumps(entries))   # entry 1: an old pool entry, no asset, odd uuid
    items = daisy.read(cfg)["items"]
    by = {i["id"]: i["asset"] for i in items}
    assert by[entries[0]["id"]] == GOOD_ASSET and by[entries[1]["id"]] is None


def test_mock_daisy_items_have_the_asset_field(mock_cfg):
    with TestClient(create_app(mock_cfg)) as c:
        items = c.get("/v1/state", headers=AUTH).json()["daisy"]["items"]
        assert items and all("asset" in it for it in items)
        assert any(it["asset"] and it["asset"].get("cloud_id") for it in items)
        assert any(it["asset"] is None or it["asset"].get("cloud_id") is None for it in items)


def test_pool_without_a_list_is_every_jpeg_in_the_folder(cfg):
    pool = cfg.daisy_dir / "pool"
    pool.mkdir(parents=True)
    for name in ("a1.jpg", "b2.jpg", "Not-Valid.jpg", "c3.png"):
        (pool / name).write_bytes(b"\xff\xd8\xff" + name.encode())
    items = daisy.read(cfg)["items"]
    assert {i["id"] for i in items} == {"a1", "b2"} and all(i["taken"] is None and i["asset"] is None for i in items)
