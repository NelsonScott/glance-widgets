#!/usr/bin/env bash
# Run the Glance hub in the foreground.
#   ./run.sh            real mode: settings from hub.env next to this script (copy hub.env.example)
#   ./run.sh --mock     the demo fixtures only, nothing real touched, loopback, token "mock-token-not-secret"
set -euo pipefail
cd "$(dirname "$0")"
PY=${PYTHON:-.venv/bin/python}
if [[ "${1:-}" == "--mock" ]]; then
  export LEFTY_MOCK=1 LEFTY_BIND="${LEFTY_BIND:-127.0.0.1}" LEFTY_PORT="${LEFTY_PORT:-8493}"
else
  ENV_FILE="${LEFTY_ENV_FILE:-hub.env}"
  [[ -f "$ENV_FILE" ]] && { set -a; source "$ENV_FILE"; set +a; }
fi
exec "$PY" -m lefty_hub
