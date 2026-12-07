import sys
from pathlib import Path

import pytest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))

from fakes import FakeHA, FakeRoku, ent  # noqa: E402
from lefty_hub.config import BACKEND, REPO, Config  # noqa: E402

TOKEN = "test-token-0123456789abcdef"


def ha_states(last="script.scene_evening", lamp_rgb=(255, 140, 50), lights="on", running=None):
    def script(eid, t):
        return ent(eid, "on" if eid == running else "off", last_triggered=t)
    times = {"script.scene_evening": "2026-11-30T02:50:54+00:00", "script.scene_movie": "2026-08-30T02:09:59+00:00",
             "script.scene_gaming": "2026-11-11T03:24:32+00:00", "script.scene_neon": "2026-11-09T00:25:20+00:00",
             "script.scene_aurora": "2026-10-19T03:19:49+00:00", "script.palette_rotate": "2026-05-23T03:00:37+00:00"}
    if last:
        times[last] = "2026-12-03T20:00:00+00:00"
    out = [script(e, t) for e, t in times.items()]
    out += [ent("light.all_lights", lights), ent("switch.kitchen_light", "off"),
            ent("light.living_room_lamp", lights, rgb_color=list(lamp_rgb)),
            ent("light.tv_backlight", lights, rgb_color=[255, 241, 224]),
            ent("script.all_lights_on", "unavailable", restored=True)]
    return out


@pytest.fixture
def fake_ha():
    f = FakeHA(ha_states())
    yield f
    f.close()


@pytest.fixture
def fake_roku():
    f = FakeRoku()
    yield f
    f.close()


@pytest.fixture
def cfg(tmp_path, fake_ha, fake_roku):
    """Real-mode config pointed only at fakes and temp dirs. Background refresh off: tests refresh by hand."""
    return Config(token=TOKEN, mock=False, ha_url=fake_ha.url, ha_token=FakeHA.TOKEN, roku_url=fake_roku.url,
                  tv_name="Living room TV", scenes_file=HERE / "scenes_test.json", data_dir=tmp_path / "data",
                  daisy_dir=tmp_path / "data/photos", background=False)


@pytest.fixture
def mock_cfg(tmp_path):
    return Config(token=TOKEN, mock=True, fixtures=REPO / "fixtures", data_dir=tmp_path / "data", background=False,
                  ha_url="http://127.0.0.1:9", roku_url="http://127.0.0.1:9")


AUTH = {"Authorization": "Bearer " + TOKEN}
