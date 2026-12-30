#!/bin/bash
# Pictures of every screen on the smallest and largest iPhone, in Dark and Light and at large text sizes, and the
# opening animation frame by frame. For a person to look at; run by hand or from a temporary workflow on a Mac:
#
#   bash tools/LookQA/run-ci.sh
#
# Pictures go to $QA_DIR/shots (default /tmp/lookqa) and, as small JPEGs in base64, to the output.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
qa="${QA_DIR:-/tmp/lookqa}"
bundle=com.henrydossantos.dossier.tap
mkdir -p "$qa/shots"
cd "$root/ios/DossierTap"
echo "QA cores $(sysctl -n hw.ncpu) memory $(( $(sysctl -n hw.memsize) / 1073741824 )) GB"

make_sim() {  # <name to give it> <device>...
  local runtime name="$1" udid; shift
  runtime=$(xcrun simctl list runtimes available | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*' | tail -1)
  for device in "$@"; do
    udid=$(xcrun simctl create "$name" "$device" "$runtime" 2>/dev/null) && {
      echo "QA $name: $device on $runtime" >&2; echo "$udid"; return 0; }
  done
  return 1
}
se=$(make_sim look-small "iPhone SE (3rd generation)" "iPhone 16e" "iPhone 17e") || exit 1
max=$(make_sim look-large ${LOOK_LARGE:+"$LOOK_LARGE"} "iPhone 18 Pro Max" "iPhone 17 Pro Max" "iPhone 16 Pro Max") || exit 1

cp "$root/tools/LookQA/LookQA.swift" UITests/
python3 -m venv "$qa/venv" > /dev/null && "$qa/venv/bin/pip" install -q numpy av pillow > /dev/null
if [ -z "${LOOK_BUILT:-}" ]; then  # LOOK_BUILT=1: the products of an earlier build already lie in $qa/dd
xcodegen generate > /dev/null || exit 1
# Release, like the phone, so the opening runs at its real speed.
xcodebuild -scheme DossierTap -configuration Release -destination "platform=iOS Simulator,id=$max" \
  -derivedDataPath "$qa/dd" ${QA_STACK_FLAGS:+QA_STACK_FLAGS="$QA_STACK_FLAGS"} build-for-testing > "$qa/build.log" 2>&1 || {
    grep -E "error:|error :" "$qa/build.log" | sort -u | head -n 80; tail -n 30 "$qa/build.log"; exit 1; }
grep -E "warning:" "$qa/build.log" | grep -E "Sources/(TopGlass|PageBar|DossierApp|ProgressScreen)" | sort -u | head -20
fi
[ -z "${LOOK_BUILD_ONLY:-}" ] || exit 0
app=$(find "$qa/dd/Build/Products" -maxdepth 2 -name Dossier.app -path "*Release-iphonesimulator*" | head -1)

# Each iPhone gets its own work folder (the two run side by side), so the tests start from the built products.
tests=$(find "$qa/dd/Build/Products" -maxdepth 1 -name '*.xctestrun' | head -1)

for u in $se $max; do
  [ $u = $se ] && [[ "$LOOK_RUNS" != *se:* ]] && continue
  [ $u = $max ] && [[ "$LOOK_RUNS" != *max:* ]] && continue
  xcrun simctl boot "$u"; xcrun simctl bootstatus "$u" -b > /dev/null 2>&1
  xcrun simctl status_bar "$u" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 || true
done
# A new simulator indexes and sets itself up for minutes, and tests time out meanwhile on a slow Mac. Wait for quiet.
if [ -n "${LOOK_RUNS:-}" ]; then
  for _ in $(seq "${LOOK_SETTLE:-40}"); do
    load=$(sysctl -n vm.loadavg | awk '{print int($2)}'); [ "$load" -lt 5 ] && break; sleep 15
  done
  echo "QA settled at load $load after $SECONDS s"
fi

seed() {  # <udid> <look> [new]
  local data
  xcrun simctl terminate "$1" "$bundle" 2>/dev/null
  xcrun simctl uninstall "$1" "$bundle" 2>/dev/null
  xcrun simctl install "$1" "$app"
  [ "${3:-}" = new ] && return
  data=$(xcrun simctl get_app_container "$1" "$bundle" data)
  mkdir -p "$data/Documents" "$data/Library/Application Support/Dossier"
  python3 "$root/tools/LaunchTour/make-log.py" "$data/Documents/Dossier log.txt"
  local log="$data/Documents/Dossier log.txt" goals="$data/Library/Application Support/Dossier/goals.json" qaDir="$root/tools/LookQA"
  case "${4:-}" in
    testRound6*) python3 "$qaDir/round6-log.py" "$log" ;;
    testRound7) python3 "$qaDir/round7-log.py" "$log" ;;
    testRound8) python3 "$qaDir/round8-goals.py" "$goals" ;;
    testRound9) sed -i '' -e 's/^Squats/Paused High Bar Back Squats/' "$log" ;;
    testRound12) python3 "$qaDir/round12-goals.py" "$goals" ;;
  esac
  # LOOK_LONG: a long workout name and a long exercise name.
  [ -z "${LOOK_LONG:-}" ] || sed -i '' -e 's/^Pull$/Upper Body Pull/' \
    -e 's/^Weighted Chin Ups/Single Arm Incline Dumbbell Rear Delt Rows/' "$data/Documents/Dossier log.txt"
  # These two look for the long names.
  case "${4:-}" in
    testFlight10|testRound10) python3 "$qaDir/round10-notes.py" "$log" ;;
    testRound11) python3 "$qaDir/round11-log.py" "$log" ;;
  esac
  [ -z "${LOOK_COPIES:-}" ] || python3 "$root/tools/LookQA/round5-copies.py" "$data/Documents/Dossier log.txt" "$data/Documents/Backups" /tmp/dossier-import.txt
  # A rest long enough to look at on a slow Mac.
  local rest=; case "${t:-}" in testRound9*) rest=',"restSeconds":300,"warmupSeconds":300' ;; esac
  echo "{\"onboarded\":true,\"setupDone\":true,\"tutorialSeen\":true,\"beginnerTipsSeen\":true$rest,\"appearance\":\"$2\"${LOOK_NOSUM:+,\"showSummary\":false}${LOOK_ADV:+,\"showRPE\":true,\"showOneRM\":true}${LOOK_ROWS:+,\"finishedLayout\":\"rows\",\"showRPE\":true,\"cooldownChosen\":true}}" \
    > "$data/Library/Application Support/Dossier/prefs.json"
}

# Prints pictures as small JPEGs in base64, right away, so a run that is cut off still leaves what it had.
send() {
  local f j
  for f in "$@"; do
    case "$f" in
      *.png) j="${f%.png}.jpg"; sips -Z "${LOOK_PIXELS:-1000}" -s format jpeg -s formatOptions "${LOOK_QUALITY:-45}" "$f" --out "$j" > /dev/null 2>&1 || continue ;;
      *) j="$f"; [ -f "$j" ] || continue ;;
    esac
    echo "QA IMG $(basename "$j") BEGIN"; base64 -i "$j" | tr -d '\n'; echo; echo "QA IMG $(basename "$j") END"
  done
}

# The opening: Dark, Light, and Dark with Reduce Motion, each a cold launch.
opening() {
  python3 -m venv "$qa/venv" > /dev/null && "$qa/venv/bin/pip" install -q numpy av pillow > /dev/null || return 1
  for mode in dark light reduced; do
    local look=dark rec
    [ $mode = light ] && look=light
    xcrun simctl ui "$se" appearance $look
    xcrun simctl spawn "$se" defaults write com.apple.Accessibility ReduceMotionEnabled -int $([ $mode = reduced ] && echo 1 || echo 0)
    seed "$se" $look
    # Once to warm the caches a first install fills, then the one that counts. A CI Mac can take half a minute.
    xcrun simctl launch "$se" "$bundle" > /dev/null; sleep 40
    xcrun simctl terminate "$se" "$bundle"; sleep 3
    rm -f "$qa/open-$mode.mp4" "$qa/rec.err"
    xcrun simctl io "$se" recordVideo --codec h264 --force "$qa/open-$mode.mp4" 2> "$qa/rec.err" & rec=$!
    for _ in $(seq 1 300); do grep -q "Recording started" "$qa/rec.err" && break; sleep 0.05; done
    sleep 1
    xcrun simctl launch "$se" "$bundle" > /dev/null; sleep 30
    kill -INT $rec; wait $rec 2>/dev/null
    "$qa/venv/bin/python" "$root/tools/LookQA/opening.py" "$qa/open-$mode.mp4" "$qa/shots/open-$mode.jpg"
  done
  xcrun simctl spawn "$se" defaults write com.apple.Accessibility ReduceMotionEnabled -int 0
  # The same clock for one of Apple's own apps, to tell a slow Mac from a slow app.
  rm -f "$qa/rec.err"
  xcrun simctl io "$se" recordVideo --codec h264 --force "$qa/open-apple.mp4" 2> "$qa/rec.err" & rec=$!
  for _ in $(seq 1 300); do grep -q "Recording started" "$qa/rec.err" && break; sleep 0.05; done
  sleep 1
  xcrun simctl launch "$se" com.apple.Preferences > /dev/null; sleep 20
  kill -INT $rec; wait $rec 2>/dev/null
  "$qa/venv/bin/python" "$root/tools/LookQA/opening.py" "$qa/open-apple.mp4" "$qa/shots/open-apple.jpg"
  xcrun simctl terminate "$se" com.apple.Preferences
  send "$qa"/shots/open-*.jpg
}
[ -n "${LOOK_SKIP_OPENING:-}" ] || opening

look() {  # <udid> <prefix> <look> <text size> <tests>
  local u=$1 name=$2 t
  xcrun simctl ui "$u" appearance "$3"; xcrun simctl ui "$u" content_size "$4"
  for t in $5; do
    if [ $t = testSetup ]; then seed "$u" "$3" new; else seed "$u" "$3" "" "$t"; fi
    # LOOK_FILM: film the whole test; every movement comes out as a strip of frames.
    if [ -n "${LOOK_FILM:-}" ]; then
      rm -f "$qa/film-$u.err"
      xcrun simctl io "$u" recordVideo --codec h264 --force "$qa/film-$u.mp4" 2> "$qa/film-$u.err" & film=$!
    fi
    # A slow Mac sometimes gives up before the first line of a test: once more then, and say so.
    for try in 1 2 3; do
    TEST_RUNNER_LOOK_SHORT="${LOOK_SHORT:-}" TEST_RUNNER_LOOK_PREFIX="$name-${t#test}" TEST_RUNNER_LOOK_SHOTS="$qa/shots" \
    xcodebuild -xctestrun "$tests" -destination "platform=iOS Simulator,id=$u" \
      -derivedDataPath "$qa/dd-$u" -parallel-testing-enabled NO test-without-building \
      -only-testing:"LaunchTour/LookQA/$t" > "$qa/$name-$t.log" 2>&1
    grep -q "Test Case .* started" "$qa/$name-$t.log" && break
    echo "QA NO TEST RAN $name $t, try $try"; tail -n 30 "$qa/$name-$t.log" | cut -c1-300
    done
    echo "QA == $name $t $(date +%T)"
    grep -E "QA |error:|crashed|Executed" "$qa/$name-$t.log" | cut -c1-260 | sort -u | head -n 60
    if [ -n "${LOOK_FILM:-}" ]; then
      kill -INT $film; wait $film 2>/dev/null
      strips="${LOOK_STRIPS:-tools/LookQA/strips.py}"; [ $t = testFlight10 ] && strips=tools/LookQA/round10-strips.py
      "$qa/venv/bin/python" "$root/$strips" "$qa/film-$u.mp4" "$qa/shots/film-$name-${t#test}"
      [ $t != testRound9 ] || "$qa/venv/bin/python" "$root/tools/LookQA/round9-bar.py" "$qa/film-$u.mp4" "$qa/shots/film-$name-${t#test}-bar"
      send "$qa"/shots/film-"$name-${t#test}"*.jpg
    fi
    send "$qa"/shots/"$name-${t#test}"-*.png
  done
}
small() {
  look "$se" se-light light large "testPages testWorkout testSetup"
  look "$se" se-ax3 dark accessibility-extra-large "testPages testWorkout testSetup"
}
large() {
  look "$max" max-light light large "testPages testWorkout"
  look "$max" max-ax5 light accessibility-extra-extra-extra-large "testPages testWorkout"
  look "$max" max-xxxl dark extra-extra-extra-large "testPages testWorkout"
}
# Says what the app's main thread is doing whenever it is busy or stuck, six times a minute: a frozen app only shows as a
# test that times out. An idle main thread waits in __CFRunLoopServiceMachPort.
watch_hangs() {  # <udid> <name>
  local pid file="$qa/sample-$2.txt" shown=0 stuck=0 idle=0
  while [ $shown -lt 8 ]; do
    sleep "${LOOK_SAMPLE:-10}"
    pid=$(pgrep -f "$1.*Dossier.app/Dossier" | head -1); [ -n "$pid" ] || continue
    sample "$pid" 1 -mayDie -file "$file" > /dev/null 2>&1 || continue
    awk '/Thread_.*(main-thread|com.apple.main-thread)/ {on=1} on && /Thread_/ && !/main-thread/ {exit} on' "$file" > "$file.main"
    if [ ! -s "$file.main" ] || grep -q "__CFRunLoopServiceMachPort" "$file.main"; then
      # Waiting for two minutes on end: said once, so a standstill that is not the app's own work shows too.
      stuck=0; idle=$((idle + 1)); [ $idle = 12 ] && echo "QA IDLE $2 $(date +%T): the main thread only waits"; continue
    fi
    idle=0
    stuck=$((stuck + 1)); [ $stuck -ge 2 ] || continue
    shown=$((shown + 1))
    echo "QA HANG $2 $(date +%T) cpu $(ps -o %cpu= -p "$pid")"
    cut -c1-220 "$file.main" | grep -vE "^ *$" | head -n 160
  done
}
if [ -n "${LOOK_RUNS:-}" ]; then
  # e.g. LOOK_RUNS="se:se-light:light:large:testPages max:max-light:light:large:testWorkout". A last field holds
  # any of short (one Settings page only), long (long names) and film.
  watchers=
  for d in se max; do
    [[ "$LOOK_RUNS" == *$d:* ]] || continue
    watch_hangs "$([ $d = se ] && echo "$se" || echo "$max")" $d > "$qa/hang-$d.out" 2>&1 & watchers="$watchers $!"
  done
  tours=
  for d in se max; do ( for r in $LOOK_RUNS; do
    [ "${r%%:*}" = $d ] || continue
    IFS=: read -r dev name lk size which how <<< "$r"
    LOOK_SHORT=; LOOK_LONG=; LOOK_FILM=
    case "$how" in *short*) LOOK_SHORT=1 ;; esac
    case "$how" in *long*) LOOK_LONG=1 ;; esac
    case "$how" in *film*) LOOK_FILM=1 ;; esac
    LOOK_ROWS=; case "$how" in *rows*) LOOK_ROWS=1 ;; esac
    LOOK_ADV=; case "$how" in *adv*) LOOK_ADV=1 ;; esac
    look "$([ "$dev" = se ] && echo "$se" || echo "$max")" "$name" "$lk" "$size" "${which//,/ }"
  done ) > "$qa/$d.out" 2>&1 & tours="$tours $!"; done; wait $tours; kill $watchers 2>/dev/null
  cat "$qa"/hang-*.out "$qa/se.out" "$qa/max.out"
elif [ "$(sysctl -n hw.ncpu)" -ge 6 ]; then
  small & large & wait
else
  small; large
fi
! grep -hq "QA NO TEST RAN .* try 3" "$qa"/*.out
