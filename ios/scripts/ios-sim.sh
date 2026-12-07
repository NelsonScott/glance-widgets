#!/bin/sh
# Glance in the iOS simulator. Runs on a Mac with Xcode, xcodegen and jq (brew install xcodegen jq).
# Run from another machine (Linux), it copies ios/ (with the repo's fixtures/ as real files) to the Mac named by
# LEFTY_MAC at ~/.cache/glance-widgets/ios, runs there over ssh, and brings the pictures back to ios/qa/out/.
#
#   ios-sim.sh build [Debug|Release]  xcodegen, build for the simulator, install (default Debug)
#   ios-sim.sh run [Debug|Release]    build, then launch with the LEFTY_* switches
#   ios-sim.sh launch                 relaunch without building
#   ios-sim.sh demo [Debug|Release]   build, then launch in demo mode (LEFTY_DEMO=1): invented data, no hub
#   ios-sim.sh hub start|stop|reset|log
#                                     the fake hub (qa/fake_hub.py) on the Mac, 127.0.0.1:18493: fixtures only,
#                                     nothing real. log prints what the simulator asked for.
#   ios-sim.sh gallery                every widget x every state x both sizes as PNG, to qa/out/gallery/
#   ios-sim.sh test [T...]            xcodebuild test, -only-testing T (default LeftyTests)
#   ios-sim.sh widgets [T]            real WidgetKit: UI test T (default WidgetHomeScreenTests) adds the widgets to the
#                                     simulator's Home Screen, screenshots them to qa/out/widgets/, presses a button
#   ios-sim.sh shot NAME              screenshot of the simulator to qa/out/NAME.png
#   ios-sim.sh appearance light|dark
#   ios-sim.sh udid | shutdown
#
# Simulator by name: SIM_NAME (default "Glance iPhone 16 iOS18"), created on first use as an iPhone 16 on the newest
# iOS 18 runtime. No other simulator is touched, and if another one is booted this waits for it to shut down instead
# of booting a second (16 GB Mac). Always finish with `ios-sim.sh shutdown`.
# Every LEFTY_* variable reaches the app as SIMCTL_CHILD_LEFTY_* (UI tests: TEST_RUNNER_LEFTY_*):
#   LEFTY_SETUP_SERVER  LEFTY_SETUP_TOKEN   the hub (default here: the fake hub and its token)
#   LEFTY_SCENARIO      the fake hub's fixture ("-" clears it)      LEFTY_QA_CLOCK=1  draw by the fixture's clock
#   LEFTY_RESET=1       forget the cached state                     LEFTY_SCREEN=gallery
# Script settings, not passed to the app: LEFTY_MAC (ssh host, default mac), LEFTY_MAC_DIR (Mac copy of ios/).
set -eu

q() { printf "'%s'" "$(printf %s "$1" | sed "s/'/'\\\\''/g")"; }   # quote one word for a remote shell
app_vars() { env | sed -n 's/^\(LEFTY_[A-Za-z0-9_]*\)=.*/\1/p' | grep -v -e '^LEFTY_MAC$' -e '^LEFTY_MAC_DIR$' || true; }

if [ "$(uname)" != Darwin ]; then
  HOST=${LEFTY_MAC:-mac}
  IOS=$(cd "$(dirname "$0")/.." && pwd)
  R=${LEFTY_MAC_DIR:-.cache/glance-widgets/ios}
  ssh "$HOST" "mkdir -p $R" || { echo "FAIL: ssh $HOST"; exit 1; }
  # build/ and the generated .xcodeproj stay on the Mac (excluded, so --delete leaves them alone). Fixtures is a
  # link out of ios/ to the repo's fixtures/: --copy-unsafe-links sends the files themselves.
  rsync -a --delete --copy-unsafe-links --exclude=build/ --exclude='*.xcodeproj' --exclude=Config/Local.xcconfig \
    --exclude=qa/out/ --exclude=__pycache__/ "$IOS/" "$HOST:$R/" || { echo "FAIL: copying ios/ to $HOST:$R"; exit 1; }
  ENVS=""
  for n in $(app_vars) SIM_NAME SIM_RUNTIME SIM_DEVICE QA_HUB_BIND QA_HUB_URL; do
    eval "v=\${$n-}"; eval "set_=\${$n+x}"
    [ -n "$set_" ] && ENVS="$ENVS $n=$(q "$v")"
  done
  ARGS=""
  for a in "$@"; do ARGS="$ARGS $(q "$a")"; done
  RC=0
  ssh "$HOST" "cd $R && env$ENVS sh scripts/ios-sim.sh$ARGS" || RC=$?
  case "${1:-}" in gallery|widgets|shot)
    mkdir -p "$IOS/qa/out"
    rsync -a "$HOST:/tmp/glance-sim-qa/" "$IOS/qa/out/" 2>/dev/null || echo "note: nothing to fetch from $HOST:/tmp/glance-sim-qa"
    echo "pictures: $IOS/qa/out/" ;;
  esac
  exit $RC
fi

export PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin
export GIT_CONFIG_GLOBAL=/dev/null LANG=en_US.UTF-8
cd "$(dirname "$0")/.."
NAME=${SIM_NAME:-Glance iPhone 16 iOS18}
BUNDLE=$(sed -n 's/^APP_BUNDLE_ID *= *//p' Config/App.xcconfig)
DD=build/sim
QA=/tmp/glance-sim-qa
HUB_PORT=18493
# QA_HUB_BIND / QA_HUB_URL: the fake hub on another of the Mac's addresses, to try the app's network rules against
# a Tailscale name (QA_HUB_BIND=<the Mac's 100.x address> QA_HUB_URL=http://<mac>.<tailnet>.ts.net:18493).
HUB_BIND=${QA_HUB_BIND:-127.0.0.1}
HUB=${QA_HUB_URL:-http://127.0.0.1:$HUB_PORT}
MOCK_TOKEN=mock-token-not-secret
mkdir -p build "$QA"

udid() {
  xcrun simctl list devices -j | jq -r --arg n "$NAME" \
    '[.devices[][] | select(.name == $n and (.isAvailable // true))][0].udid // empty'
}
U=$(udid)
if [ -z "$U" ]; then
  RT=${SIM_RUNTIME:-$(xcrun simctl list runtimes -j | jq -r '[.runtimes[] | select(.platform == "iOS" and .isAvailable)]
    | (map(select(.version | startswith("18."))) | last) // last | .identifier')}
  U=$(xcrun simctl create "$NAME" "com.apple.CoreSimulator.SimDeviceType.${SIM_DEVICE:-iPhone-16}" "$RT")
  echo "created simulator $NAME ($U) on $RT"
fi

config() { case "${1:-Debug}" in r*|R*) echo Release ;; *) echo Debug ;; esac; }
others_booted() {
  xcrun simctl list devices -j | jq -r --arg u "$U" '[.devices[][] | select(.state == "Booted" and .udid != $u) | .name] | join(", ")'
}
boot() {
  k=0
  while O=$(others_booted); [ -n "$O" ]; do
    k=$((k + 1)); [ $k -gt 60 ] && { echo "FAIL: another simulator is still booted after 30 min: $O"; exit 1; }
    [ $k = 1 ] && echo "another simulator is booted ($O): waiting for it to shut down, not booting a second one"
    sleep 30
  done
  xcrun simctl boot "$U" 2>/dev/null || true
  xcrun simctl bootstatus "$U" -b >/dev/null
}
gen() { xcodegen generate --quiet >/dev/null || { echo "FAIL: xcodegen generate"; exit 1; }; }
# Ad-hoc signed ("sign to run locally"): no keychain or Apple account needed over ssh, and the simulator still gets
# the App Group entitlement.
xb() {
  C=$1; shift
  xcodebuild -project Lefty.xcodeproj -scheme Lefty -configuration "$C" -destination "id=$U" \
    -derivedDataPath "$DD" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= "$@"
}
build() {
  C=$(config "${1:-}")
  gen; boot
  LOG=build/sim-build-$C.log
  if ! xb "$C" build > "$LOG" 2>&1; then
    grep -E '(^|: )error:|\*\* BUILD FAILED' "$LOG" | sed "s|$(pwd)/||" | sort -u | head -40
    echo "FAIL: simulator $C build (full log: $(pwd)/$LOG)"; exit 1
  fi
  grep -E ': warning:' "$LOG" | sed "s|$(pwd)/||" | grep -v 'appintentsmetadataprocessor' | sort -u | head -20 || true
  xcrun simctl install "$U" "$DD/Build/Products/$C-iphonesimulator/Lefty.app"
  echo "built $C and installed on $NAME ($U)"
}
launch() {
  boot
  xcrun simctl terminate "$U" "$BUNDLE" 2>/dev/null || true
  # The fake hub unless told otherwise.
  export SIMCTL_CHILD_LEFTY_SETUP_SERVER="${LEFTY_SETUP_SERVER:-$HUB}"
  export SIMCTL_CHILD_LEFTY_SETUP_TOKEN="${LEFTY_SETUP_TOKEN:-$MOCK_TOKEN}"
  SW=""
  for n in $(app_vars); do
    eval "v=\${$n}"
    export "SIMCTL_CHILD_$n=$v"
    case "$n" in *TOKEN*) SW="$SW $n=(set)" ;; *) SW="$SW $n=$v" ;; esac
  done
  xcrun simctl launch "$U" "$BUNDLE" >/dev/null
  echo "launched on $NAME with${SW:- no switches}"
}
container() { xcrun simctl get_app_container "$U" "$BUNDLE" data; }
hub() {
  PIDF=$QA/hub.pid
  case "${1:-start}" in
    start)
      if curl -fsS -m 2 "$HUB/v1/health" >/dev/null 2>&1; then echo "fake hub already up on $HUB"; return 0; fi
      nohup python3 qa/fake_hub.py --port $HUB_PORT --bind "$HUB_BIND" --fixtures Fixtures --log "$QA/hub.log" > "$QA/hub.out" 2>&1 &
      echo $! > "$PIDF"
      k=0; until curl -fsS -m 2 "$HUB/v1/health" >/dev/null 2>&1; do
        k=$((k + 1)); [ $k -gt 25 ] && { echo "FAIL: fake hub did not start: $(cat "$QA/hub.out")"; exit 1; }; sleep 0.2
      done
      echo "fake hub up on $HUB (log $QA/hub.log)" ;;
    stop) [ -f "$PIDF" ] && kill "$(cat "$PIDF")" 2>/dev/null; rm -f "$PIDF"; echo "fake hub stopped" ;;
    reset) curl -fsS -m 3 -X POST "$HUB/qa/reset" >/dev/null && echo "fake hub reset" ;;
    log) tail -${2:-40} "$QA/hub.log" 2>/dev/null || echo "no requests yet" ;;
    *) echo "hub start|stop|reset|log"; exit 2 ;;
  esac
}

case "${1:-run}" in
  udid) echo "$U" ;;
  build) build "${2:-}" ;;
  run) build "${2:-}"; hub start; launch ;;
  launch) hub start; launch ;;
  demo) build "${2:-}"; export LEFTY_DEMO=1; launch ;;
  hub) shift; hub "$@" ;;
  gallery)
    boot
    D=$(container)/Documents/gallery
    rm -rf "$D" "$QA/gallery"
    xcrun simctl terminate "$U" "$BUNDLE" 2>/dev/null || true
    SIMCTL_CHILD_LEFTY_GALLERY=1 SIMCTL_CHILD_LEFTY_SCREEN=gallery xcrun simctl launch "$U" "$BUNDLE" >/dev/null
    k=0; until [ -f "$D/done.txt" ]; do
      k=$((k + 1)); [ $k -gt 240 ] && { echo "FAIL: no gallery after 2 min"; exit 1; }; sleep 0.5
    done
    cp -R "$D" "$QA/gallery"
    cat "$D/done.txt"; echo ;;
  test)
    shift; gen; boot
    ONLY=""; for t in "${@:-LeftyTests}"; do ONLY="$ONLY -only-testing:$t"; done
    LOG=build/sim-test.log
    # shellcheck disable=SC2086
    if xb Debug test $ONLY > "$LOG" 2>&1; then
      grep -E "Executed [0-9]+ tests?" "$LOG" | tail -1; echo "TESTS PASS"
    else
      grep -E "error:|failed|FAILED|XCTAssert|Executed" "$LOG" | sed "s|$(pwd)/||" | sort -u | head -60
      echo "FAIL: tests (full log: $(pwd)/$LOG)"; exit 1
    fi ;;
  widgets)
    shift; gen; boot; hub start; hub reset
    rm -rf "$QA/widgets"; mkdir -p "$QA/widgets"
    # A clean Home Screen: taking the app off removes the widgets an earlier run added.
    xcrun simctl uninstall "$U" "$BUNDLE" 2>/dev/null || true
    : > "$QA/hub.log"
    LOG=build/sim-widgets.log
    ONLY=""; for t in "${@:-LeftyUITests/WidgetHomeScreenTests/testWidgetsOnTheHomeScreen}"; do ONLY="$ONLY -only-testing:$t"; done
    RC=0
    # shellcheck disable=SC2086
    TEST_RUNNER_LEFTY_SHOTS="$QA/widgets" TEST_RUNNER_LEFTY_HUB_LOG="$QA/hub.log" TEST_RUNNER_LEFTY_SETUP_SERVER="$HUB" TEST_RUNNER_LEFTY_SETUP_TOKEN="$MOCK_TOKEN" \
      TEST_RUNNER_LEFTY_SCENARIO="${LEFTY_SCENARIO:-default}" \
      xb Debug test $ONLY > "$LOG" 2>&1 || RC=$?
    grep -E "Test Case .*(passed|failed)|error:|XCTAssert|Executed [0-9]+ tests?" "$LOG" | sed "s|$(pwd)/||" | tail -40
    echo "requests the simulator made:"; jq -r '"  \(.method) \(.path) scenario=\(.scenario) -> \(.status)"' "$QA/hub.log" 2>/dev/null | sort | uniq -c
    ls "$QA/widgets" 2>/dev/null | sed 's/^/  shot: /'
    [ $RC = 0 ] && echo "WIDGETS PASS" || { echo "FAIL: widget UI test (full log: $(pwd)/$LOG)"; exit 1; } ;;
  shot) xcrun simctl io "$U" screenshot "$QA/${2:-shot}.png" >/dev/null 2>&1 && echo "$QA/${2:-shot}.png" ;;
  appearance) xcrun simctl ui "$U" appearance "${2:-light}" ;;
  shutdown) hub stop; xcrun simctl shutdown "$U" 2>/dev/null || true; echo "shut down $NAME" ;;
  *) sed -n '2,29p' "$0"; exit 2 ;;
esac
