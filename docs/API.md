# Glance hub API (contract v1)

The hub is a small service on a computer you own. The iPhone app and its widgets talk only to the hub, never to
Home Assistant, the TV or your calendar directly. The phone holds one secret: the hub token. Write your own hub in
any language if you like: this file is the whole contract, and `fixtures/` has an example of every state.

- Base URL on the phone: `http://<computer>.<tailnet>.ts.net:8493` (plain HTTP inside a Tailscale network, which
  encrypts it; see the README for why the name and not the 100.x address).
- Auth: `Authorization: Bearer <token>` on everything except `/v1/health`. Wrong or missing token: `401`.
- JSON, UTF-8. Timestamps are ISO 8601 with offset (`2026-12-03T18:05:00-05:00`). Colors are `#RRGGBB`.
- Every section carries `ok` and `as_of`. A section that cannot be read is `{"ok": false, "reason": "<short code>",
  "as_of": <last good time or null>}`: the hub never invents a value and never fails the whole response because one
  source is down.
- Clients must ignore unknown fields and treat every field except `ok` as optional. The hub may add fields; it may
  not rename or remove one without bumping `v`.
- `GET /v1/state` must answer in under 1.5 s (a widget refresh gets only a few seconds). Slow sources are cached and
  refreshed in the background; the response carries each section's own `as_of`.

## GET /v1/health

No auth. `{"ok": true, "v": 1, "mock": false}`.

## GET /v1/state

```json
{
  "v": 1,
  "generated_at": "2026-12-03T14:10:00-05:00",
  "tz": "America/New_York",
  "weather": {
    "ok": true, "as_of": "2026-12-03T14:05:00-05:00",
    "place": "Riverside", "temp_f": 53, "condition": "cloudy", "high_f": 55, "low_f": 41
  },
  "today": {
    "ok": true, "as_of": "2026-12-03T14:09:00-05:00",
    "event": {
      "id": "abc123",
      "title": "Book Club Social",
      "start": "2026-12-03T19:00:00-05:00",
      "end": "2026-12-03T21:00:00-05:00",
      "place_name": "The Lantern Room",
      "place_area": "Harbor District",
      "leave_by": "2026-12-03T18:05:00-05:00",
      "travel": {
        "mode": "transit",
        "minutes": 50,
        "legs": [
          {"kind": "subway", "line": "G", "color": "#2E9E4F", "to": "Central"},
          {"kind": "subway", "line": "B", "color": "#2F6FD6", "to": "Harbor Sq"}
        ]
      },
      "maps_url": "https://www.google.com/maps/dir/..."
    },
    "after": {"title": "Saturday run club", "start": "2026-12-05T09:30:00-05:00"}
  },
  "needs_you": {
    "ok": true, "as_of": "2026-12-03T14:09:00-05:00",
    "count": 0,
    "items": [],
    "stewards_working": 4,
    "url": "https://example.com/tasks"
  },
  "scenes": {
    "ok": true, "as_of": "2026-12-03T14:10:00-05:00",
    "lights_on": true,
    "active": "evening_relax",
    "items": [
      {"id": "evening_relax", "name": "Evening Relax", "kind": "solid",  "color": "#FF8C32"},
      {"id": "movie_night",   "name": "Movie Night",   "kind": "dim",    "color": "#FFF1E0"},
      {"id": "chill_gaming",  "name": "Chill Gaming",  "kind": "effect", "color": "#28AAD2"},
      {"id": "cyberpunk",     "name": "Cyberpunk",     "kind": "effect", "color": "#00C8FF",
       "effect_colors": ["#00C8FF", "#FF2D95", "#7A5CFF"]}
    ]
  },
  "tv": {
    "ok": true, "as_of": "2026-12-03T14:10:00-05:00",
    "name": "Living room TV",
    "power": "on",
    "app": "YouTube",
    "title": null,
    "playing": true,
    "volume": 25,
    "muted": false
  },
  "reading": {
    "ok": true, "as_of": "2026-12-03T13:40:00-05:00",
    "source": "kindle",
    "title": "Moby-Dick",
    "author": "Herman Melville",
    "percent": 42,
    "open_url": "kindle://"
  },
  "out": {
    "ok": true, "as_of": "2026-12-03T14:09:00-05:00", "researched_at": "2026-12-03T09:04:00-05:00",
    "items": [
      {"id": "3f2a9c01be", "title": "Velvet Static", "start": "2026-12-05T20:00:00-05:00",
       "venue": "The Northside Hall", "area": "Northside", "why": "...", "category": "music",
       "price_from": null, "hot": true, "url": "https://..."}
    ]
  },
  "expiring": {
    "ok": true, "as_of": "2026-12-03T14:09:00-05:00", "count": 4, "due_count": 0,
    "items": [
      {"id": "gym-credit", "label": "Gym store credit", "amount": "$75 this quarter",
       "deadline": "2026-12-31", "days_left": 28, "due": false, "how": "..."}
    ]
  },
  "daisy": {
    "ok": true, "as_of": "2026-12-03T14:09:00-05:00",
    "items": [
      {"id": "16dfdfb7f6e248dd", "from": "2026-12-03T07:00:00-05:00", "taken": "2024-12-24",
       "url": "/v1/daisy/photo/16dfdfb7f6e248dd.jpg",
       "asset": {"uuid": "0A1B2C3D-4E5F-4061-8273-94A5B6C7D8E9",
                 "cloud_id": "11111111-2222-4333-8444-555555555555:001:AAAAexampleAAAAAAAAAAAAAAA",
                 "taken_at": "2024-12-24T07:52:29-05:00", "filename": "IMG_0001.HEIC", "width": 3024, "height": 4032}}
    ]
  }
}
```

Field notes:

- `today.event`: the next event worth showing today (or within about 18 hours), else `null`. `leave_by` and `travel`
  are `null` when the event has no usable place or you do not compute travel. `leave_note` (optional) says why
  there is no leave time ("already there"). `travel.mode`: `transit`, `walk`, `bike` or `car`. `travel.legs`: for
  transit, each line with its `kind` (`subway`, `bus`, `transit`), `line` (the bullet's letter), `color`, and `to`
  (known at least for the last leg); the first leg may carry `from`. `travel.detail` is the route as one line of
  text. `maps_url` opens directions. `today.after` is the next event after that one, within 7 days, or `null`.
- `needs_you.count`: things waiting on you. `items`: at most 3, `{"title", "matter", "url"}`. `stewards_working`:
  how many things are in progress on your behalf (drawn as rings; I use it for background AI agents, but any count
  works). `url` opens the full list.
- `scenes.items`: the configured scenes in display order (the widget shows 4). `active` is the scene that is on
  now, or `null`. `kind`: `solid`, `dim` or `effect` (animated; `effect_colors` when known). `available`: false
  when Home Assistant reports the scene's script unavailable.
- `tv.power`: `on`, `off` or `unknown`. With `off`, `app`, `title`, `playing` are `null`. A Roku reports no volume,
  mute or programme title, so those are `null` from the reference hub; the widget draws them when a hub has them.
- `reading.percent`: 0 to 100 or `null`. `open_url` opens the book (`kindle://` opens the Kindle app). `source` is
  printed as "on Kindle" for `kindle`.
- `out`: things to go out to this week, soonest first, at most 6. `hot` marks the ones not to miss. `researched_at`:
  when the list was made. An empty list is a good answer.
- `expiring`: credits, trials and renewals with a deadline, soonest first, at most 6. `days_left` is whole days
  from today to `deadline`; `due` means inside its reminder window; `due_count` counts them. The widget works the
  days out again from `deadline` at every moment it draws, so a day-old answer is still right.
- `daisy`: the photo widget (named after my dog; it shows whatever photos you give it). Each item shows from its
  `from` until the next item's `from`. The reference hub uses slots at 7:00, 12:00, 17:00 and 21:00, 8 items for
  48 h, the first one the slot showing now. `id` must match `^[a-z0-9]{1,40}$` and should change when the picture
  does: the phone caches by id. `taken`: the date the photo was taken, or null.
- `daisy.items[].asset` (optional): how the phone finds the original in its own Photos library, so a tap opens it
  full size. `cloud_id` is a `PHCloudIdentifier` string (the phone maps it with `localIdentifierMappings(for:)`),
  else the photo created within a second of `taken_at`, narrowed by `filename` and `width` / `height`. Any value
  not known is null.

Section reasons (`reason` when `ok` is false): `starting`, `not_configured`, `unreachable`, `timeout`,
`http_<code>`, `bad_data`, `stale`, `lights_unavailable`, `logged_out`, `error`. The widgets say these in a few
plain words. A section whose source fails keeps its last good value for a while (its `as_of` shows the age).

## GET /v1/daisy/photo/{id}.jpg

Same bearer auth. `image/jpeg`, square, at most 600 x 600, `Cache-Control: private, max-age=31536000, immutable`.
Unknown or malformed id: `404`. Mock mode serves `fixtures/daisy/<id>.jpg`.

## Actions

All `POST`, empty body, same auth. Each returns `{"ok": true|false, "error": "<short>"?}` plus the fresh section it
changed, so the widget can redraw from the answer without a second request. Actions must answer within 4 s.

| Call | Does | Returns |
|---|---|---|
| `POST /v1/scenes/{id}/run` | runs that scene | `scenes` |
| `POST /v1/lights/on` | all lights on | `scenes` |
| `POST /v1/lights/off` | all lights off | `scenes` |
| `POST /v1/tv/{action}` | `vol_up`, `vol_down`, `mute` (toggle), `play_pause`, `power_on`, `power_off` | `tv` |

Unknown scene id or action: `404`. Errors: `timeout`, `unreachable`, `http_<code>`, `not_configured`, `tv_off`
(volume, mute or play while the TV reports off; the TV is not called).

## Mock mode

`LEFTY_MOCK=1` (`hub/run.sh --mock`) serves the fixtures and touches nothing real. The token is
`mock-token-not-secret`. `GET /v1/state?scenario=<name>` picks `fixtures/<name>.json` (default `default`); actions
take `?scenario=` too and change an in-memory copy, so buttons can be tried end to end. All the data in the
fixtures is invented. A fixture's `generated_at` is the clock for that scenario: the app's gallery and demo mode
draw it as if that were now.
