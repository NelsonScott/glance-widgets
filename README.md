# Glance widgets

My own widgets for the iPhone's left screen (the Today View, one swipe right from the first home screen page). One
small app, seven widgets, fed by a little server on a computer at home that I call the hub. The phone side of
[Glance](https://github.com/NelsonScott/glance), my at-a-glance dashboard.

![The widgets in demo mode](docs/public/screenshots/home-demo.png)

| Widget | Size | Shows | Buttons |
|---|---|---|---|
| Today | large | when to leave for the next event, a day line, the route, what needs you | none (taps open Maps or your list) |
| Home scenes | medium | which light scene is on, four scenes | each scene, All on, All off |
| TV | medium | what the TV is doing | volume, mute, play or pause, power |
| Reading | small | the book you are in | none (a tap opens the book) |
| Out this week | medium | the next three things to go out to | none (each row opens its page) |
| Photo | small | a photo that changes four times a day (mine is my dog, Daisy) | none (a tap opens the original) |
| Use it or lose it | small | the credit or trial that runs out next | none |

## Install

You need a Mac with Xcode 16 or newer and [xcodegen](https://github.com/yonaskolb/XcodeGen).

```
git clone https://github.com/NelsonScott/glance-widgets.git
cd glance-widgets/ios
brew install xcodegen jq
xcodegen generate
open Lefty.xcodeproj
```

Run the `Lefty` scheme on a simulator and turn on **Demo data** in the app. Then add the widgets: swipe right to
the left screen, hold an empty spot, Edit, Add Widget, Glance. Demo data is invented and the buttons change only
the demo.

<img src="docs/public/screenshots/simulator-demo.png" width="300" alt="Demo mode in the simulator">

`scripts/ios-sim.sh demo` does the same from the command line, in a simulator of its own.

On your own iPhone: create `ios/Config/Local.xcconfig` (git-ignored) with your ids, run `xcodegen generate` again,
pick the phone in Xcode and Run.

```
APP_BUNDLE_ID = com.yourname.glance
APP_GROUP_ID = group.com.yourname.glance
DEVELOPMENT_TEAM = ABCDE12345
```

## The hub

The widgets never talk to Home Assistant, your TV or your calendar directly. They talk to the hub over
[Tailscale](https://tailscale.com), which gives them one JSON answer (`GET /v1/state`). The contract is in
[docs/API.md](docs/API.md) and `fixtures/` has an example of every state, so you can use the hub here or write
your own.

```
cd hub
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
./run.sh --mock                  # serves the demo fixtures, token "mock-token-not-secret"
cp hub.env.example hub.env       # then fill in what you have
./run.sh
```

Every section is optional (one with no settings says "not set up" on its widget):

| Section | Source |
|---|---|
| weather | [Open-Meteo](https://open-meteo.com) for `LEFTY_LAT` / `LEFTY_LON`, no key |
| scenes | Home Assistant scripts listed in `hub/config/scenes.json`, `LEFTY_HA_URL` + `HA_TOKEN` |
| tv | a Roku TV on your network, `LEFTY_ROKU_URL` |
| today, needs_you, reading, out, expiring | one JSON file each in `LEFTY_DATA_DIR`, written by any script you like (`hub/examples/data/` has one of each) |
| photos | square JPEGs in `LEFTY_DATA_DIR/photos/pool/` |

Mine fills the file sections from scripts I already had running; yours can be a ten line script that reads an ICS feed.

In the app, the hub address is `http://<computer>.<tailnet>.ts.net:8493` plus the token from `hub.env`. Use the
Tailscale name, not the 100.x address: iOS blocks plain HTTP to that range. The hub listens only on loopback and
Tailscale, needs the token for everything but `/v1/health`, and buttons need an unlocked phone.
`hub/systemd/glance-hub.service` is an example user unit for Linux.

## Layout

```
ios/        the app and the widget extension (SwiftUI, WidgetKit, App Intents; no third-party code)
hub/        the reference hub (Python, FastAPI)
fixtures/   every state the hub can be in (invented data, photos of Daisy), used by the mock hub, the demo and the tests
docs/       API.md (the contract) and the screenshots
```

Developer notes: [ios/README.md](ios/README.md). Tests: `cd hub && .venv/bin/pip install -r requirements-dev.txt
&& .venv/bin/python -m pytest`, and `scripts/ios-sim.sh test` in `ios/`.

Built with help from Claude (like most things these days).

MIT licence.
