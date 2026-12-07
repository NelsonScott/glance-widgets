"""One cached section per source, refreshed in the background so GET /v1/state never waits on a source.

Each section keeps its last good value and the time it was read (`as_of`). A failed refresh keeps serving the last
good value while it is younger than `keep_for` (its old `as_of` says how old it is); after that, or when there has
never been a good read, the section is `{"ok": false, "reason": ..., "as_of": <last good time or null>}`.
"""

from __future__ import annotations

import asyncio
import logging
import threading
import time
from dataclasses import dataclass, field
from typing import Callable

from .util import SourceError, iso, now

log = logging.getLogger("lefty")


@dataclass
class Section:
    name: str
    read: Callable[[], dict]        # blocking; returns the section body without ok/as_of, or raises
    every: float                    # seconds between background refreshes
    keep_for: float                 # seconds the last good value is served after failures
    timeout: float = 30.0
    value: dict | None = None
    as_of: float | None = None      # epoch of the last good read
    as_of_override: str | None = None   # a source that knows its own read time (the hourly reading job)
    reason: str = "starting"
    lock: threading.Lock = field(default_factory=threading.Lock)

    def refresh(self) -> dict:
        """Read the source now (blocking). Never raises."""
        with self.lock:
            try:
                body = self.read()
                at = body.pop("_as_of", None) if isinstance(body, dict) else None
                self.value, self.as_of, self.as_of_override, self.reason = body, time.time(), at, ""
            except SourceError as e:
                self._fail(e.reason, str(e))
            except Exception as e:  # a bug in a reader must not take the hub down
                self._fail("error", f"{type(e).__name__}: {e}")
            return self.snapshot()

    def _fail(self, reason: str, detail: str) -> None:
        if reason != self.reason:
            log.warning("section %s: %s (%s)", self.name, reason, detail[:200])
        self.reason = reason

    def snapshot(self) -> dict:
        import datetime as dt
        good_at = self.as_of_override or (iso(dt.datetime.fromtimestamp(self.as_of).astimezone()) if self.as_of else None)
        if self.value is not None and (not self.reason or time.time() - self.as_of <= self.keep_for):
            return {"ok": True, "as_of": good_at, **self.value}
        return {"ok": False, "reason": self.reason or "stale", "as_of": good_at}


class Hub:
    def __init__(self, sections: list[Section]):
        self.sections = {s.name: s for s in sections}
        self._tasks: list[asyncio.Task] = []

    async def start(self) -> None:
        for s in self.sections.values():
            self._tasks.append(asyncio.create_task(self._loop(s), name=f"refresh-{s.name}"))

    async def stop(self) -> None:
        for t in self._tasks:
            t.cancel()
        for t in self._tasks:
            try:
                await t
            except (asyncio.CancelledError, Exception):
                pass
        self._tasks.clear()

    async def _loop(self, s: Section) -> None:
        while True:
            try:
                await asyncio.wait_for(asyncio.to_thread(s.refresh), timeout=s.timeout)
            except asyncio.TimeoutError:
                s._fail("timeout", f"no answer in {s.timeout:.0f} s")
            await asyncio.sleep(s.every)

    async def refresh(self, name: str, timeout: float) -> dict:
        """Refresh one section now (after an action); on timeout answer with what is cached."""
        s = self.sections[name]
        try:
            return await asyncio.wait_for(asyncio.to_thread(s.refresh), timeout=timeout)
        except asyncio.TimeoutError:
            return s.snapshot()

    def state(self, tz: str) -> dict:
        out = {"v": 1, "generated_at": iso(now()), "tz": tz}
        for name, s in self.sections.items():
            out[name] = s.snapshot()
        return out
