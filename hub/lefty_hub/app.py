"""The hub's HTTP API (docs/API.md, contract v1)."""

from __future__ import annotations

import asyncio
import contextlib
import copy
import hmac
import logging
import time

from fastapi import FastAPI, Request
from fastapi.responses import FileResponse, JSONResponse

from .cache import Hub, Section
from .config import Config
from .mock import MockStore
from .sources import daisy, files, scenes, tv, weather
from .util import SourceError

log = logging.getLogger("lefty")

ACTION_BUDGET = 3.6     # seconds: an action answers within 4 s, whatever the source does
TV_ACTIONS = set(tv.KEYS)


def sections(cfg: Config) -> list[Section]:
    # every: background refresh interval; keep_for: how long a last good value outlives failures
    return [
        Section("weather", lambda: weather.read(cfg), every=600, keep_for=3 * 3600, timeout=20),
        Section("today", lambda: files.read(cfg, "today", max_age=3 * 3600), every=30, keep_for=20 * 60, timeout=5),
        Section("needs_you", lambda: files.read(cfg, "needs_you"), every=60, keep_for=3600, timeout=5),
        Section("scenes", lambda: scenes.read(cfg), every=15, keep_for=120, timeout=8),
        Section("tv", lambda: tv.read(cfg), every=10, keep_for=60, timeout=8),
        Section("reading", lambda: files.read(cfg, "reading"), every=60, keep_for=26 * 3600, timeout=5),
        Section("out", lambda: files.read(cfg, "out"), every=300, keep_for=26 * 3600, timeout=5),
        Section("expiring", lambda: files.read(cfg, "expiring"), every=600, keep_for=26 * 3600, timeout=5),
        Section("daisy", lambda: daisy.read(cfg), every=60, keep_for=26 * 3600, timeout=5),
    ]


def create_app(cfg: Config, hub: Hub | None = None) -> FastAPI:
    mock = MockStore(cfg.fixtures) if cfg.mock else None
    hub = hub or (None if cfg.mock else Hub(sections(cfg)))
    token = cfg.token.encode()

    @contextlib.asynccontextmanager
    async def lifespan(app):
        if hub and cfg.background:
            await hub.start()
        yield
        if hub and cfg.background:
            await hub.stop()

    app = FastAPI(title="Glance hub", docs_url=None, redoc_url=None, openapi_url=None, lifespan=lifespan)
    app.state.hub = hub
    app.state.mock = mock

    @app.middleware("http")
    async def auth(request: Request, call_next):
        if request.url.path != "/v1/health":
            h = request.headers.get("authorization", "")
            given = h[7:].strip().encode() if h.lower().startswith("bearer ") else b""
            if not given or not hmac.compare_digest(given, token):
                return JSONResponse({"ok": False, "error": "unauthorized"}, status_code=401)
        return await call_next(request)

    def scenario(request: Request) -> str:
        return request.query_params.get("scenario") or "default"

    def mock_state(name: str):
        st = mock.get(name)
        if st is None:
            return None
        return copy.deepcopy(st)

    def not_found(what: str):
        return JSONResponse({"ok": False, "error": f"unknown {what}"}, status_code=404)

    @app.get("/v1/health")
    async def health():
        return {"ok": True, "v": 1, "mock": cfg.mock}

    @app.get("/v1/state")
    async def state(request: Request):
        if mock:
            st = mock_state(scenario(request))
            return st if st is not None else not_found("scenario")
        return hub.state(cfg.tz)

    @app.get("/v1/daisy/photo/{pid}.jpg")
    async def daisy_photo(pid: str):
        p = daisy.photo_path(cfg, pid)
        if p is None:
            return not_found("photo")
        return FileResponse(p, media_type="image/jpeg",
                            headers={"Cache-Control": "private, max-age=31536000, immutable"})

    async def act(section: str, fn, *args) -> dict:
        """Run a real action with the 4 s budget, then answer with the fresh section."""
        t0 = time.monotonic()
        res = {"ok": True}
        try:
            await asyncio.wait_for(asyncio.to_thread(fn, cfg, *args), timeout=ACTION_BUDGET - 1.2)
        except asyncio.TimeoutError:
            res = {"ok": False, "error": "timeout"}
        except SourceError as e:
            res = {"ok": False, "error": e.reason}
        log.info("action %s %s -> %s", fn.__name__, args, res.get("error") or "ok")
        if fn is tv.press and res["ok"]:
            await asyncio.to_thread(tv.settle, cfg, args[0], time.time() + max(0.3, ACTION_BUDGET - 0.8 - (time.monotonic() - t0)))
        left = max(0.3, ACTION_BUDGET - (time.monotonic() - t0))
        res[section] = await hub.refresh(section, timeout=left)
        return res

    @app.post("/v1/scenes/{scene_id}/run")
    async def run_scene(scene_id: str, request: Request):
        if mock:
            name = scenario(request)
            if mock.get(name) is None:
                return not_found("scenario")
            if mock.get(name)["scenes"].get("ok") and scene_id not in mock.scene_ids(name):
                return not_found("scene")
            res = mock.run_scene(name, scene_id)
            return {**res, "scenes": mock_state(name)["scenes"]}
        try:
            conf = scenes.load_config(cfg.scenes_file)
        except SourceError as e:
            return {"ok": False, "error": e.reason, "scenes": hub.sections["scenes"].snapshot()}
        if scene_id not in {s["id"] for s in conf["scenes"]}:
            return not_found("scene")
        return await act("scenes", scenes.run_scene, scene_id)

    @app.post("/v1/lights/{which}")
    async def lights(which: str, request: Request):
        if which not in ("on", "off"):
            return not_found("lights action")
        if mock:
            name = scenario(request)
            if mock.get(name) is None:
                return not_found("scenario")
            res = mock.lights(name, which == "on")
            return {**res, "scenes": mock_state(name)["scenes"]}
        return await act("scenes", scenes.all_lights, which == "on")

    @app.post("/v1/tv/{action}")
    async def tv_action(action: str, request: Request):
        if action not in TV_ACTIONS:
            return not_found("tv action")
        if mock:
            name = scenario(request)
            if mock.get(name) is None:
                return not_found("scenario")
            res = mock.tv(name, action)
            return {**res, "tv": mock_state(name)["tv"]}
        if action not in ("power_on", "power_off"):
            cur = hub.sections["tv"].snapshot()
            if cur.get("ok") and cur.get("power") == "off":
                return {"ok": False, "error": "tv_off", "tv": cur}
        return await act("tv", tv.press, action)

    return app
