#!/usr/bin/env python3
"""The fake hub against docs/API.md's mock rules. Standard library only: python3 ios/qa/test_fake_hub.py"""

import json
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import fake_hub  # noqa: E402

FIXTURES = HERE.parent.parent / "fixtures"
TOKEN = "mock-token-not-secret"


class FakeHubTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.log = Path(tempfile.mkdtemp()) / "hub.log"
        cls.server = fake_hub.serve(0, "127.0.0.1", FIXTURES, cls.log, TOKEN)
        cls.base = f"http://127.0.0.1:{cls.server.server_address[1]}"
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()

    def call(self, method, path, token=TOKEN):
        req = urllib.request.Request(self.base + path, method=method, data=b"" if method == "POST" else None)
        if token:
            req.add_header("Authorization", f"Bearer {token}")
        try:
            with urllib.request.urlopen(req, timeout=5) as r:
                return r.status, json.loads(r.read())
        except urllib.error.HTTPError as e:
            return e.code, json.loads(e.read())

    def setUp(self):
        self.call("POST", "/qa/reset")

    def test_health_needs_no_token(self):
        self.assertEqual(self.call("GET", "/v1/health", token=None), (200, {"ok": True, "v": 1, "mock": True}))

    def test_state_needs_the_token(self):
        self.assertEqual(self.call("GET", "/v1/state", token=None)[0], 401)
        self.assertEqual(self.call("GET", "/v1/state", token="wrong")[0], 401)
        self.assertEqual(self.call("POST", "/v1/lights/off", token=None)[0], 401)

    def test_every_fixture_is_served_as_it_is(self):
        names = sorted(p.stem for p in FIXTURES.glob("*.json"))
        self.assertGreaterEqual(len(names), 19)
        for name in names:
            status, body = self.call("GET", f"/v1/state?scenario={name}")
            self.assertEqual(status, 200, name)
            self.assertEqual(body, json.loads((FIXTURES / f"{name}.json").read_text()), name)
        self.assertEqual(self.call("GET", "/v1/state")[1], json.loads((FIXTURES / "default.json").read_text()))
        self.assertEqual(self.call("GET", "/v1/state?scenario=nope")[0], 404)
        self.assertEqual(self.call("GET", "/v1/state?scenario=../x")[0], 404)

    def test_scene_run_changes_the_copy_and_answers_with_the_section(self):
        status, body = self.call("POST", "/v1/scenes/cyberpunk/run")
        self.assertEqual(status, 200)
        self.assertTrue(body["ok"])
        self.assertEqual(body["scenes"]["active"], "cyberpunk")
        self.assertEqual(self.call("GET", "/v1/state")[1]["scenes"]["active"], "cyberpunk")
        # each scenario has its own copy
        self.assertEqual(self.call("GET", "/v1/state?scenario=lights_off")[1]["scenes"]["active"], None)
        self.assertEqual(self.call("POST", "/v1/scenes/nope/run")[0], 404)

    def test_lights(self):
        _, body = self.call("POST", "/v1/lights/off")
        self.assertEqual((body["ok"], body["scenes"]["lights_on"], body["scenes"]["active"]), (True, False, None))
        _, body = self.call("POST", "/v1/lights/on?scenario=lights_off")
        self.assertEqual((body["ok"], body["scenes"]["lights_on"]), (True, True))

    def test_tv(self):
        _, body = self.call("POST", "/v1/tv/vol_up")
        self.assertEqual((body["ok"], body["tv"]["volume"]), (True, 26))
        _, body = self.call("POST", "/v1/tv/mute")
        self.assertTrue(body["tv"]["muted"])
        _, body = self.call("POST", "/v1/tv/power_off")
        self.assertEqual((body["ok"], body["tv"]["power"], body["tv"]["app"]), (True, "off", None))
        status, body = self.call("POST", "/v1/tv/vol_up")
        self.assertEqual((status, body["ok"], body["error"]), (200, False, "tv_off"))
        _, body = self.call("POST", "/v1/tv/power_on")
        self.assertEqual((body["ok"], body["tv"]["power"], body["tv"]["app"]), (True, "on", "YouTube"))
        _, body = self.call("POST", "/v1/tv/power_on?scenario=tv_off")
        self.assertEqual((body["tv"]["power"], body["tv"]["app"]), ("on", "Home"))
        self.assertEqual(self.call("POST", "/v1/tv/explode")[0], 404)

    def test_a_down_section_refuses_its_buttons(self):
        for path in ("/v1/lights/on", "/v1/tv/power_on"):
            status, body = self.call("POST", path + "?scenario=all_down")
            self.assertEqual((status, body["ok"], body["error"]), (200, False, "unreachable"), path)

    def test_fixtures_are_never_written(self):
        before = {p.name: p.read_bytes() for p in FIXTURES.glob("*.json")}
        self.call("POST", "/v1/scenes/movie_night/run")
        self.call("POST", "/v1/tv/power_off")
        self.assertEqual(before, {p.name: p.read_bytes() for p in FIXTURES.glob("*.json")})

    def get_raw(self, path, token=TOKEN):
        req = urllib.request.Request(self.base + path)
        if token:
            req.add_header("Authorization", f"Bearer {token}")
        try:
            with urllib.request.urlopen(req, timeout=5) as r:
                return r.status, dict(r.headers), r.read()
        except urllib.error.HTTPError as e:
            return e.code, dict(e.headers), e.read()

    def test_daisy_photos_are_served_by_id(self):
        ids = {i["id"] for i in json.loads((FIXTURES / "default.json").read_text())["daisy"]["items"]}
        self.assertEqual(ids, {"fixa", "fixb", "fixc", "fixd"})
        for pid in sorted(ids):
            status, headers, body = self.get_raw(f"/v1/daisy/photo/{pid}.jpg")
            self.assertEqual(status, 200, pid)
            self.assertEqual(headers["Content-Type"], "image/jpeg")
            self.assertEqual(headers["Cache-Control"], "private, max-age=31536000, immutable")
            self.assertEqual(body, (FIXTURES / "daisy" / f"{pid}.jpg").read_bytes())
            self.assertEqual(body[:3], b"\xff\xd8\xff")

    def test_daisy_items_carry_the_asset(self):
        # what the app needs to find the original on the phone; some fixtures have nulls on purpose
        items = self.call("GET", "/v1/state")[1]["daisy"]["items"]
        by = {i["id"]: i["asset"] for i in items}
        self.assertEqual(by["fixa"]["filename"], "IMG_4127.JPG")
        self.assertIsNone(by["fixb"]["cloud_id"])
        self.assertIsNone(by["fixd"])
        gone = self.call("GET", "/v1/state?scenario=daisy_missing_file")[1]["daisy"]["items"][0]["asset"]
        self.assertIsNone(gone["taken_at"])

    def test_daisy_photos_need_the_token_and_a_plain_id(self):
        self.assertEqual(self.get_raw("/v1/daisy/photo/fixa.jpg", token=None)[0], 401)
        self.assertEqual(self.get_raw("/v1/daisy/photo/fixa.jpg", token="wrong")[0], 401)
        # The missing-file scenario's id has no file; ids outside [a-z0-9]{1,40} are refused.
        for bad in ("gone", "FIXA", "fix_a", "..%2Fdefault", "%2e%2e", "a" * 41):
            self.assertEqual(self.get_raw(f"/v1/daisy/photo/{bad}.jpg")[0], 404, bad)

    def test_requests_are_logged(self):
        self.call("POST", "/v1/scenes/movie_night/run?scenario=leave_soon")
        last = json.loads(self.log.read_text().strip().splitlines()[-1])
        self.assertEqual((last["method"], last["path"], last["scenario"], last["status"]),
                         ("POST", "/v1/scenes/movie_night/run", "leave_soon", 200))


if __name__ == "__main__":
    unittest.main(verbosity=1)
