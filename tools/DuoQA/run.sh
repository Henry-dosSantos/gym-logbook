#!/bin/bash
# iPhone Duo screenshots on a Mac with Xcode 27.1 or later (the Duo simulator):
#
#   bash tools/DuoQA/run.sh build            builds this checkout for the Duo simulator (adds the DuoQA UI test)
#   bash tools/DuoQA/run.sh shots <prefix>   seeds the made-up log, runs the UI test, saves <prefix>-NN-name.png
#   bash tools/DuoQA/run.sh links <prefix>   every tab by dossier:// link, captured with simctl (each display)
#   bash tools/DuoQA/run.sh swipe <prefix>   a slow Today-to-History drag, shot by simctl while it moves
#                                            (QA_TEST=testSwipeBack: History to Today; testTabTaps: tab bar taps)
#   QA_TEST=testFinish bash tools/DuoQA/run.sh shots <prefix>   only the Plates card, finishing, summary, Today after
#   QA_TEST=testLoggingLayout ... shots <prefix>   passes or fails: Log set under the steppers and on screen
#   QA_TEST=testFullWorkout ... shots <prefix>     every set of the day, the picker, Finish, summary, Today, History
#   QA_TEST=testTabSwipes ... shots <prefix>       swipes through every tab and back
#   QA_TEST=testProgressList ... shots <prefix>    the exercise list beside its chart, down to its end
#   QA_TEST=testFoldLive QA_FOLDS=5 ... shots <prefix>   opening and folding mid-workout: the test writes ready-N in
#                                            the pictures folder, set the next pose, then create go-N there
#   QA_TEST=testFoldTabs ... shots <prefix>        the same with each tab showing in turn, ten changes
#   bash tools/DuoQA/run.sh pose             sets QA_HINGE (degrees) / QA_ORIENT through XCUIDevice, nothing else
#
# The pose (closed, open, turned) is whatever the simulator is in: set it first (Device Hub, or an iOS Simulator tool). Work files go to
# $QA_DIR (default /tmp/duoqa), pictures to $QA_DIR/shots. QA_UDID=<udid> picks another simulator (e.g. a second
# Duo left closed). Not run by CI.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
qa="${QA_DIR:-/tmp/duoqa}"
bundle=com.henrydossantos.dossier.tap
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/Developer/tools/xcodegen/bin:$HOME/bin/xcodegen-dist/bin:$PATH"
mkdir -p "$qa/shots"

duo() {
  if [ -n "${QA_UDID:-}" ]; then echo "$QA_UDID"; return 0; fi
  if [ -s "$qa/udid" ] && xcrun simctl list devices | grep -q "$(cat "$qa/udid")"; then cat "$qa/udid"; return 0; fi
  local runtime type u
  type=$(xcrun simctl list devicetypes | grep -i "duo" | head -1 | grep -oE 'com\.apple\.CoreSimulator\.SimDeviceType\.[A-Za-z0-9.-]+')
  [ -n "$type" ] || { echo "QA no iPhone Duo device type in this Xcode" >&2; return 1; }
  # The Duo ships with its own runtime (iOS-27-2-iPhone19-4): take the last available iOS runtime that lists it.
  runtime=$(xcrun simctl list runtimes available -j | python3 -c "import json,sys
t=sys.argv[1]; ok=[r['identifier'] for r in json.load(sys.stdin)['runtimes'] if r.get('platform')=='iOS' and any(d.get('identifier')==t for d in r.get('supportedDeviceTypes',[]))]
print(ok[-1] if ok else '')" "$type")
  [ -n "$runtime" ] || { echo "QA no iOS runtime supports $type" >&2; return 1; }
  u=$(xcrun simctl create "duoqa" "$type" "$runtime") || return 1
  echo "$u" > "$qa/udid"; echo "$u"
}

boot() {
  local u=$1
  xcrun simctl boot "$u" 2>/dev/null || true
  xcrun simctl bootstatus "$u" -b > /dev/null 2>&1 || true
  xcrun simctl ui "$u" appearance "${QA_LOOK:-dark}" || true
  xcrun simctl status_bar "$u" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 > /dev/null 2>&1 || true
}

seed() {
  local u=$1 data
  xcrun simctl terminate "$u" "$bundle" 2>/dev/null || true
  data=$(xcrun simctl get_app_container "$u" "$bundle" data)
  mkdir -p "$data/Documents" "$data/Library/Application Support/Dossier"
  rm -f "$data/Library/Application Support/Dossier/"*.json
  python3 "$root/tools/LaunchTour/make-log.py" "$data/Documents/Dossier log.txt"
  echo '{"onboarded":true,"setupDone":true,"tutorialSeen":true,"beginnerTipsSeen":true}' \
    > "$data/Library/Application Support/Dossier/prefs.json"
}

build() {
  local u; u=$(duo) || return 1
  cd "$root/ios/DossierTap"
  mkdir -p DuoQA && cp "$root/tools/DuoQA/DuoQA.swift" DuoQA/
  # The UI test target goes into a copy of the spec, so project.yml itself is never changed.
  python3 - <<'PY'
s = open("project.yml").read()
s = s.replace("\nschemes:\n", "\n  DuoQA:\n    type: bundle.ui-testing\n    platform: iOS\n    sources: [DuoQA]\n    dependencies:\n      - target: DossierTap\n    settings:\n      base:\n        GENERATE_INFOPLIST_FILE: YES\n        PRODUCT_BUNDLE_IDENTIFIER: com.henrydossantos.dossier.tap.duoqa\n        TARGETED_DEVICE_FAMILY: \"1,2\"\nschemes:\n", 1)
s = s.replace("      targets: [LaunchTour]", "      targets: [LaunchTour, DuoQA]", 1)
open("project-duoqa.yml", "w").write(s)
PY
  xcodegen generate --spec project-duoqa.yml > /dev/null || return 1
  xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$u" -parallel-testing-enabled NO -derivedDataPath "$qa/dd" \
    build-for-testing > "$qa/build.log" 2>&1 || {
      grep -E "error:|error :" "$qa/build.log" | sort -u | head -n 60; tail -n 30 "$qa/build.log"; return 1; }
  tail -n 2 "$qa/build.log"
  find "$qa/dd/Build/Products" -maxdepth 2 -name Dossier.app -path "*iphonesimulator*" | head -1 > "$qa/app"
  boot "$u"
  xcrun simctl install "$u" "$(cat "$qa/app")"
}

shots() {
  local u; u=$(duo) || return 1
  boot "$u"; seed "$u"
  cd "$root/ios/DossierTap"
  TEST_RUNNER_QA_PREFIX="${1:-duo}" TEST_RUNNER_QA_SHOTS="$qa/shots" \
  TEST_RUNNER_QA_HINGE="${QA_HINGE:-}" TEST_RUNNER_QA_ORIENT="${QA_ORIENT:-}" TEST_RUNNER_QA_SCREEN="${QA_SCREEN:-}" \
  TEST_RUNNER_QA_FOLDS="${QA_FOLDS:-}" \
  xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$u" -parallel-testing-enabled NO -derivedDataPath "$qa/dd" \
    test-without-building -only-testing:"DuoQA/DuoQA/${QA_TEST:-testShots}" > "$qa/test.log" 2>&1
  grep -E "QA " "$qa/test.log" | cut -c1-260 | head -n 120
  grep -E "error:|passed|failed|Executed" "$qa/test.log" | cut -c1-400 | head -n 30
  # Every 60 s wait in which the app never came to rest ("animations complete" never arrived), with the step
  # that led to it.
  python3 - "$qa/test.log" <<'PY'
import re, sys
step, hits, steps, lead = "", [], [], []
for line in open(sys.argv[1], errors="replace"):
    m = re.match(r"\s+t =\s+([0-9.]+)s (\s*)(.*)", line)
    if not m: continue
    if "animations complete notification not received" in m.group(3):
        if not hits: lead = steps[-12:]
        hits.append((m.group(1), step))
    elif len(m.group(2)) == 0:
        step = "%ss %s" % (m.group(1), m.group(3).strip()[:120])
        steps.append(step)
print("QA idle: %d waits that never came to rest, %d steps" % (len(hits), len(steps)))
for before in lead: print("QA idle lead-up: %s" % before)
for at, before in hits[:25]: print("QA idle at %ss after: %s" % (at, before))
PY
}

links() {
  local u i=0; u=$(duo) || return 1
  boot "$u"; seed "$u"
  xcrun simctl launch "$u" "$bundle" > /dev/null; sleep 12
  xcrun simctl io "$u" enumerate 2>/dev/null | grep -i -E "display|screen|class|size|power" | sed 's/^/QA io /' | head -n 60
  for t in today history progress settings start; do
    xcrun simctl openurl "$u" "dossier://$t"; sleep 3
    # A Duo has two displays (inner and outer); simctl names their ids when asked to choose between them.
    for d in $(xcrun simctl io "$u" screenshot "$qa/probe.png" 2>&1 | grep -oE -- '--display=[0-9]+' | cut -d= -f2); do
      xcrun simctl io "$u" screenshot --display="$d" "$qa/shots/${1:-duo}-link-$i-$t-display$d.png" > /dev/null 2>&1
    done
    xcrun simctl io "$u" screenshot "$qa/shots/${1:-duo}-link-$i-$t.png" > /dev/null 2>&1
    i=$((i+1))
  done
  ls "$qa/shots" | sed 's/^/QA file /'
}

swipe() {
  local u i=0; u=$(duo) || return 1
  boot "$u"; seed "$u"
  cd "$root/ios/DossierTap"
  TEST_RUNNER_QA_PREFIX="${1:-duo}" xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$u" \
    -parallel-testing-enabled NO -derivedDataPath "$qa/dd" test-without-building -only-testing:DuoQA/DuoQA/${QA_TEST:-testSwipe} > "$qa/swipe.log" 2>&1 &
  local job=$! d displays
  # A Duo has two displays and simctl will not choose: the lit one is given by QA_DISPLAY (1 is the outer screen,
  # the closed pose), else every display simctl names.
  displays=${QA_DISPLAY:-$(xcrun simctl io "$u" screenshot "$qa/probe.png" 2>&1 | grep -oE -- '--display=[0-9]+' | cut -d= -f2)}
  # simctl shoots while the test drags: one picture about every 0.7 s until the test ends.
  while kill -0 "$job" 2>/dev/null; do
    for d in ${displays:-1}; do
      xcrun simctl io "$u" screenshot --display="$d" "$qa/shots/${1:-duo}-swipe-$(printf %03d $i)-d$d.png" > /dev/null 2>&1
    done
    echo "QA frame $i $(python3 -c 'import time;print(time.time())')"; i=$((i+1)); sleep ${QA_GAP:-0.5}
  done
  grep -E "QA |error:|passed|failed" "$qa/swipe.log" | cut -c1-260
}

pose() {
  local u; u=$(duo) || return 1
  boot "$u"; cd "$root/ios/DossierTap"
  TEST_RUNNER_QA_HINGE="${QA_HINGE:-}" TEST_RUNNER_QA_ORIENT="${QA_ORIENT:-}" \
  xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$u" -parallel-testing-enabled NO -derivedDataPath "$qa/dd" \
    test-without-building -only-testing:DuoQA/DuoQA/testPose > "$qa/pose.log" 2>&1
  grep -E "QA |error:|passed|failed" "$qa/pose.log" | cut -c1-260
}

case "${1:-}" in
  build) build ;;
  shots) shots "${2:-duo}" ;;
  links) links "${2:-duo}" ;;
  swipe) swipe "${2:-duo}" ;;
  pose) pose ;;
  *) echo "usage: run.sh build | shots <prefix> | links <prefix> | swipe <prefix> | pose"; exit 2 ;;
esac
