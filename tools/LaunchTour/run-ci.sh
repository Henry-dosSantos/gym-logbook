#!/bin/bash
# The launch tour, run by CI (.github/workflows/ci.yml, job "Launch tour") on a Mac with Xcode:
#
#   bash tools/LaunchTour/run-ci.sh build    Release build for the smallest iPhone simulator, 1 MB main-thread stack
#   bash tools/LaunchTour/run-ci.sh tour     seeds a large log, records the screen, runs ios/DossierTap/UITests
#   bash tools/LaunchTour/run-ci.sh motion   checks the recording for anything moving after an open has landed
#
# Each step fails on its own, so CI shows which one broke. Work files go to $QA_DIR (default /tmp/launchtour).
# Locally on a Mac the same three steps run in order with: bash tools/LaunchTour/run-ci.sh all
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
qa="${QA_DIR:-/tmp/launchtour}"
bundle=com.henrydossantos.dossier.tap
mkdir -p "$qa"
cd "$root/ios/DossierTap"

# The smallest iPhone the newest installed iOS runtime offers: the app supports iOS 26, so iPhone SE (3rd
# generation) first, then the smallest that still has a runtime.
make_sim() {
  local runtime udid
  runtime=$(xcrun simctl list runtimes available | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*' | tail -1)
  for name in "iPhone SE (3rd generation)" "iPhone 13 mini" "iPhone 16e" "iPhone 17e" "iPhone 16" "iPhone 17"; do
    udid=$(xcrun simctl create "launchtour" "$name" "$runtime" 2>/dev/null) && {
      echo "$udid" > "$qa/udid"; echo "$name on $runtime" > "$qa/device"
      echo "QA simulator: $name on $runtime ($udid)"; return 0; }
  done
  echo "QA no small iPhone simulator could be made on $runtime"; xcrun simctl list devicetypes | grep iPhone; return 1
}

build() {
  xcodegen generate || return 1
  make_sim || return 1
  local udid; udid=$(cat "$qa/udid")
  # Release, like the phone: optimized code and type metadata are what overflowed build 23's stack.
  xcodebuild -scheme DossierTap -configuration Release -destination "platform=iOS Simulator,id=$udid" \
    -derivedDataPath "$qa/dd" QA_STACK_FLAGS="-Wl,-stack_size,0x100000" build-for-testing > "$qa/build.log" 2>&1 || {
      grep -E "error:|error :" "$qa/build.log" | sort -u | head -n 100; tail -n 40 "$qa/build.log"; return 1; }
  tail -n 2 "$qa/build.log"
  local app; app=$(find "$qa/dd/Build/Products" -maxdepth 2 -name Dossier.app -path "*Release-iphonesimulator*" | head -1)
  [ -n "$app" ] || { echo "QA no Dossier.app in the build products"; return 1; }
  echo "$app" > "$qa/app"
  # Proof the stack is the phone's: LC_MAIN's stacksize should read 0x100000 (1 MB). 0 would mean the Mac's 8 MB.
  xcrun otool -l "$app/Dossier" | grep -A3 LC_MAIN | sed 's/^/QA /'
  xcrun otool -l "$app/Dossier" | grep -A3 LC_MAIN | grep -q "stacksize 1048576" || {
    echo "QA the app was not linked with a 1 MB stack"; return 1; }
}

tour() {
  local udid app data status=0
  udid=$(cat "$qa/udid"); app=$(cat "$qa/app")
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b > /dev/null 2>&1 || true
  xcrun simctl ui "$udid" appearance dark || true
  # A fixed clock: nothing in the status bar changes during the motion check.
  xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 || true
  xcrun simctl install "$udid" "$app"
  data=$(xcrun simctl get_app_container "$udid" "$bundle" data)
  mkdir -p "$data/Documents" "$data/Library/Application Support/Dossier"
  python3 "$root/tools/LaunchTour/make-log.py" "$data/Documents/Dossier log.txt"
  # A returning lifter: setup, tutorial and tips already seen.
  echo '{"onboarded":true,"setupDone":true,"tutorialSeen":true,"beginnerTipsSeen":true}' \
    > "$data/Library/Application Support/Dossier/prefs.json"
  date +%s > "$qa/tour-start"
  rm -f "$qa/tour.mp4" "$qa/rec.err"
  xcrun simctl io "$udid" recordVideo --codec h264 --force "$qa/tour.mp4" 2> "$qa/rec.err" &
  local rec=$!
  # The recording's first frame: when simctl says it has started.
  for _ in $(seq 1 500); do grep -q "Recording started" "$qa/rec.err" 2>/dev/null && break; sleep 0.02; done
  python3 -c 'import time; print(f"{time.time():.3f}")' > "$qa/rec-start"
  cat "$qa/rec.err" | sed 's/^/QA recorder: /' | head -5
  # Clock marks for the recording: the whole screen flips Light then back to Dark at known times, which motion.py
  # finds in the video to line its frames up with the tour's marks (the recorder's own start is not exact).
  rm -f "$qa/sync"
  for look in light dark; do
    sleep 2
    local before after
    before=$(python3 -c 'import time; print(time.time())')
    xcrun simctl ui "$udid" appearance $look
    after=$(python3 -c 'import time; print(time.time())')
    python3 -c "print(f'{($before + $after) / 2:.3f}')" >> "$qa/sync"
  done
  sleep 2
  rm -rf "$qa/shots" "$qa/samples"; mkdir -p "$qa/shots" "$qa/samples"
  # While the app starts: screenshots, and what its main thread is doing (a slow launch shows up as the stack it is
  # stuck in). The simulator's apps are ordinary Mac processes, so `sample` can read them.
  # A clock flip for every step the tour marks: the tour appends the step to marks.txt and waits for acks.txt to
  # catch up; the status bar time switches between 9:41 and 12:00, which motion.py finds in the recording to line
  # each step up with its frames (the recorder's own timing drifts by seconds on a busy CI Mac). The app never sees it.
  rm -f "$qa/marks.txt" "$qa/acks.txt"; : > "$qa/acks.txt"
  python3 - "$udid" "$qa" > "$qa/marker.log" 2>&1 <<'PY' &
import os, subprocess, sys, time
udid, qa = sys.argv[1], sys.argv[2]
done = 0
while True:
    try:
        with open(os.path.join(qa, "marks.txt")) as f:
            n = sum(1 for _ in f)
    except OSError:
        n = 0
    while done < n:
        done += 1
        b = time.time()
        r = subprocess.run(["xcrun", "simctl", "status_bar", udid, "override", "--time", "12:00" if done % 2 else "9:41"],
                           capture_output=True, text=True)
        if r.returncode:
            print(f"mark {done}: simctl {r.returncode} {r.stderr.strip()[:200]}", flush=True)
        a = time.time()
        with open(os.path.join(qa, "acks.txt"), "a") as f:
            f.write(f"{(a + b) / 2:.3f}\n")
    time.sleep(0.02)
PY
  local ticker=$!
  ( for s in 30 50 70 90 120 150 180 210 240 270 300 330; do
      sleep $(( s - ${last:-0} )); last=$s
      xcrun simctl io "$udid" screenshot "$qa/shots/00-launch-${s}s.png" > /dev/null 2>&1
      pid=$(pgrep -f "Dossier.app/Dossier" | head -1)
      echo "QA at ${s}s app pid: ${pid:-none}" >> "$qa/samples/pids.txt"
      [ -n "$pid" ] && sample "$pid" 2 -mayDie -file "$qa/samples/launch-${s}s.txt" > /dev/null 2>&1
    done ) &
  local watcher=$!
  # TOUR_ONLY=bounce runs just the top-bounce checks (a quick loop while fixing one); empty runs everything.
  TEST_RUNNER_TOUR_ONLY="${TOUR_ONLY:-}" \
  xcodebuild -scheme DossierTap -configuration Release -destination "platform=iOS Simulator,id=$udid" \
    -derivedDataPath "$qa/dd" test-without-building -only-testing:LaunchTour/LaunchTour/testTour \
    > "$qa/test.log" 2>&1 || status=1
  kill $watcher 2>/dev/null
  kill $ticker 2>/dev/null
  echo "QA marks $(wc -l < "$qa/marks.txt" 2>/dev/null || echo 0), clock flips $(wc -l < "$qa/acks.txt" 2>/dev/null || echo 0)"
  head -n 20 "$qa/marker.log" 2>/dev/null | sed 's/^/QA marker: /'
  kill -INT $rec 2>/dev/null; wait $rec 2>/dev/null || true
  # The tour's own lines (with what was on screen when a step failed), and XCTest's waits that took long: a
  # screen that never stops animating makes every step wait for an idle that never comes.
  grep -E "QA |error:|: error|Test Case|failed|passed|Executed|XCTAssert|CRASH|MISSING|animations|Timed out|to idle|Launch com|Terminate" \
    "$qa/test.log" | cut -c1-240 | head -n 1500
  # The main thread while launching: its heaviest frames.
  cat "$qa/samples/pids.txt" 2>/dev/null
  for f in "$qa"/samples/launch-*.txt; do
    [ -f "$f" ] || continue
    echo "QA SAMPLE $(basename "$f")"
    # The main thread's call tree, deepest heavy frames included; then the heaviest frames overall.
    awk '/^Call graph:/{on=1} on && /Thread_[0-9]+/{m = ($0 ~ /main-thread|com.apple.main-thread|DispatchQueue_1:/)} on && m{print; n++} n>160{exit}' "$f" \
      | cut -c1-220 | sed 's/^/QA   /'
    awk '/^Sort by top of stack/{on=1} on{print; n++} n>25{exit}' "$f" | cut -c1-200 | sed 's/^/QA   /'
  done
  # Screenshots, small, as base64 between markers (the job log is the only thing readable from outside).
  for f in "$qa"/shots/*.png; do
    [ -f "$f" ] || continue
    j="${f%.png}.jpg"
    sips -Z 640 -s format jpeg -s formatOptions 35 "$f" --out "$j" > /dev/null 2>&1 || continue
    echo "QA IMG $(basename "$j") BEGIN"; base64 -i "$j" | tr -d '\n'; echo; echo "QA IMG $(basename "$j") END"
  done
  # Crash reports from this run, with the crashed thread's top frames.
  local found=0
  for f in $(find "$HOME/Library/Logs/DiagnosticReports" -name "Dossier*" -newer "$qa/tour-start" 2>/dev/null); do
    found=1
    echo "QA CRASH REPORT $f"
    python3 - "$f" <<'PY' || head -c 6000 "$f"
import json, sys
text = open(sys.argv[1]).read()
head, _, body = text.partition("\n")
r = json.loads(body)
ex = r.get("exception", {})
print("QA  exception:", ex.get("type"), ex.get("signal"), ex.get("subtype", ""), "|", r.get("termination", {}).get("indicator", ""))
images = r.get("usedImages", [])
for t in r.get("threads", []):
    if t.get("triggered"):
        frames = t.get("frames", [])
        print(f"QA  crashed thread: {len(frames)} frames")
        for fr in frames[:30]:
            img = images[fr.get("imageIndex", 0)].get("name", "?") if images else "?"
            print("QA   ", img, fr.get("symbol", hex(fr.get("imageOffset", 0))))
PY
  done
  [ $found = 0 ] || status=1
  { echo "### Launch tour on $(cat "$qa/device"), Release, 1 MB stack"; echo
    grep -E "QA (CRASH|launched|opened)|MISSING|LAUNCH:|error:" "$qa/test.log" | grep -v "QA   " | sed 's/^/- /' | head -n 40
    [ $found = 0 ] || echo "- crash report(s) found, see the job log"
  } >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
  return $status
}

motion() {
  [ -s "$qa/tour.mp4" ] || { echo "QA no screen recording"; return 1; }
  python3 -m venv "$qa/venv" > /dev/null && "$qa/venv/bin/pip" install -q numpy av > /dev/null || {
    echo "QA could not install numpy and av"; return 1; }
  "$qa/venv/bin/python" "$root/tools/LaunchTour/motion.py" "$qa/tour.mp4" "$(cat "$qa/rec-start")" "$qa/test.log" \
    --strips "$qa/strips" --sync "$(paste -sd, "$qa/sync" 2>/dev/null)" --ticks "$qa/acks.txt"
}

case "${1:-all}" in
  build) build ;;
  tour) tour ;;
  motion) motion ;;
  all) build && { tour; t=$?; motion; m=$?; exit $(( t || m )); } ;;
  *) echo "usage: run-ci.sh build|tour|motion|all"; exit 2 ;;
esac
