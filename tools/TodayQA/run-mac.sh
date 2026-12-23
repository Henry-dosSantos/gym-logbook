#!/bin/bash
# Pictures and one film of Today in both layouts, before and after a workout:
#   bash tools/TodayQA/run-mac.sh ~/today-films
# Works in a temporary copy of this commit, one simulator at a time, and deletes only the simulators it made.
# Starts nothing new after 40 minutes; what it has by then is in OUT, with OUT/summary.txt.
set -uo pipefail
out="${1:?give an output folder}"; mkdir -p "$out" /tmp/todayqa/shots; out="$(cd "$out" && pwd)"; rm -f /tmp/todayqa/shots/*
root="$(cd "$(dirname "$0")/../.." && pwd)"; bundle=com.henrydossantos.dossier.tap
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/Developer/tools/xcodegen/bin:$HOME/bin/xcodegen-dist/bin:$PATH"
qa=$(mktemp -d /tmp/todayqa-work.XXXXXX); sims=(); film=
cleanup() { [ -z "$film" ] || kill -INT "$film" 2>/dev/null; for s in ${sims[@]+"${sims[@]}"}; do xcrun simctl shutdown "$s" 2>/dev/null; xcrun simctl delete "$s" 2>/dev/null; done; rm -rf "$qa"; }
trap cleanup EXIT; trap 'exit 1' INT TERM
say() { echo "QA $*" | tee -a "$out/summary.txt"; }
: > "$out/summary.txt"; say "commit $(git -C "$root" rev-parse --short HEAD) $(date)"
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
mkdir "$qa/src"; git -C "$root" archive HEAD | tar -x -C "$qa/src"; cd "$qa/src/ios/DossierTap"
cp "$qa/src/tools/TodayQA/TodayQA.swift" UITests/
sed -i '' 's/TARGETED_DEVICE_FAMILY: "1"/TARGETED_DEVICE_FAMILY: "1,2"/' project.yml  # an iPad draws the wide page the open Duo uses
xcodegen generate > /dev/null || { say "xcodegen failed"; exit 1; }
python3 -m venv "$qa/venv" && "$qa/venv/bin/pip" install -q numpy av pillow > /dev/null || say "no film strips: pip failed"
use() {  # <device>...: makes and boots the next simulator in $u, putting the last one away
  [ -z "${u:-}" ] || xcrun simctl shutdown "$u" 2>/dev/null
  local d r; r=$(xcrun simctl list runtimes available | grep -v 'iPhone[0-9]' | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*' | tail -1); u=
  for d in "$@"; do u=$(xcrun simctl create "todayqa" "$d" "$r" 2>/dev/null) && break; u=; done
  [ -n "$u" ] || { say "no simulator for $*"; return 1; }
  sims+=("$u"); say "$d on $r"; xcrun simctl boot "$u"; limit 300 xcrun simctl bootstatus "$u" -b > /dev/null 2>&1
  xcrun simctl status_bar "$u" override --time 9:41 2>/dev/null; return 0
}
use "iPhone SE (3rd generation)" "iPhone 16e" "iPhone 17e" || exit 1
xcodebuild -scheme DossierTap -configuration Release -destination "platform=iOS Simulator,id=$u" -derivedDataPath "$qa/dd" \
  build-for-testing > "$out/build.log" 2>&1 || { grep -E "error:" "$out/build.log" | sort -u | head -40 | tee -a "$out/summary.txt"; say "build failed"; exit 1; }
say "built after ${SECONDS}s"
app=$(find "$qa/dd/Build/Products" -maxdepth 2 -name Dossier.app -path "*iphonesimulator*" | head -1)
tests=$(find "$qa/dd/Build/Products" -maxdepth 1 -name '*.xctestrun' | head -1)
run() {  # name look size layout state test [landscape]
  local n=$1 data f began=$SECONDS
  [ $SECONDS -lt 2400 ] || { say "$n skipped: out of time"; return; }
  xcrun simctl ui "$u" appearance "$2"; xcrun simctl ui "$u" content_size "$3"
  xcrun simctl uninstall "$u" $bundle 2>/dev/null; xcrun simctl install "$u" "$app"
  data=$(xcrun simctl get_app_container "$u" $bundle data); mkdir -p "$data/Documents" "$data/Library/Application Support/Dossier"
  python3 "$qa/src/tools/LaunchTour/make-log.py" "$data/Documents/Dossier log.txt" > /dev/null
  python3 - "$data" "$2" "$4" "$5" <<'PY'
import sys,re,json,datetime
data,look,layout,state=sys.argv[1:]
p=data+"/Documents/Dossier log.txt"; s=open(p,encoding="utf-8").read()
long={"Weighted Chin Ups":"Single Arm Incline Dumbbell Rear Delt Rows","Incline DB":"Chest Supported Incline Dumbbell Press With Pause","RDLs":"Romanian Deadlifts With Slow Lowering And Pause"}
for a,b in long.items(): s=re.sub("(?m)^"+a,b,s)
prefs={"onboarded":True,"setupDone":True,"tutorialSeen":True,"beginnerTipsSeen":True,"appearance":look,"finishedLayout":layout}
if state=="post":
    lifts=[b for b in s.strip().split("\n\n") if re.search(r"\n(Push|Pull|Legs)",b)]
    t=datetime.date.today(); b=lifts[-3].split("\n"); b[0]=f"{t.month}/{t.day}/{t.year%100}"
    s=s.rstrip("\n")+"\n\n"+"\n".join(b)+"\n"; prefs["finished"]=f"{t.month}/{t.day}"
open(p,"w",encoding="utf-8").write(s); json.dump(prefs,open(data+"/Library/Application Support/Dossier/prefs.json","w"))
PY
  if [ "$6" = testEditor ]; then xcrun simctl io "$u" recordVideo --codec h264 --force "$qa/film.mp4" 2>/dev/null & film=$!; sleep 2; fi
  TEST_RUNNER_QA_NAME=$n TEST_RUNNER_QA_LAND=${7:-0} limit 420 xcodebuild -xctestrun "$tests" -destination "platform=iOS Simulator,id=$u" \
    -derivedDataPath "$qa/run" -parallel-testing-enabled NO test-without-building -only-testing:"LaunchTour/TodayQA/$6" > "$out/$n.log" 2>&1
  if [ -n "$film" ]; then kill -INT "$film"; wait "$film" 2>/dev/null; film=
    "$qa/venv/bin/python" "$qa/src/tools/LookQA/strips.py" "$qa/film.mp4" "$out/$n-film" | tee -a "$out/summary.txt"; fi
  for f in /tmp/todayqa/shots/"$n"-*.png; do [ -f "$f" ] && sips -Z 1000 -s format jpeg -s formatOptions 55 "$f" --out "$out/$(basename "${f%.png}").jpg" > /dev/null; done
  say "== $n $((SECONDS - began))s"; grep -E "^QA |error:|crashed" "$out/$n.log" | cut -c1-280 | head -40 >> "$out/summary.txt"
}
run se-editor dark large line pre testEditor
run se-light-line-post light large line post testToday
run se-ax-rows-pre dark accessibility-extra-extra-extra-large rows pre testToday
run se-ax-rows-post light accessibility-extra-extra-extra-large rows post testToday
run se-settings light large line pre testSettings
use "iPhone 18 Pro Max" "iPhone 17 Pro Max" && {
run max-light-rows-post light large rows post testToday
run max-dark-line-post dark large line post testToday; }
say "finished after ${SECONDS}s"
