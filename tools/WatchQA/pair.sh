#!/bin/bash
# The Apple Watch app talking to the iPhone app, on a paired pair of simulators, with real taps; then what the iPhone
# app shows outside itself (tools/WatchQA/SystemQA.swift). On a Mac with Xcode and a watchOS simulator runtime:
#
#   bash tools/WatchQA/pair.sh
#
# Made-up log, short rests. Prints QA PASS / QA FAIL lines; pictures go to $QA_DIR/shots (default /tmp/pairqa).
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
qa="${QA_DIR:-/tmp/pairqa}"
bundle=com.henrydossantos.dossier.tap
mkdir -p "$qa/shots"; touch "$qa/since"
cd "$root/ios/DossierTap"
mkdir -p WatchTaps SystemQA
cp "$root/tools/WatchQA/WatchTaps.swift" WatchTaps/; cp "$root/tools/WatchQA/SystemQA.swift" SystemQA/
# The UI test targets go into a copy of the spec, so project.yml itself is never changed.
python3 - <<'PY'
s = open("project.yml").read()
def target(name, platform, app, family):
    return f"""
  {name}:
    type: bundle.ui-testing
    platform: {platform}
    sources: [{name}]
    dependencies:
      - target: {app}
    settings:
      base:
        GENERATE_INFOPLIST_FILE: YES
        PRODUCT_BUNDLE_IDENTIFIER: com.henrydossantos.dossier.tap.{name.lower()}
        TARGETED_DEVICE_FAMILY: "{family}"
"""
s = s.replace("\nschemes:\n", target("WatchTaps", "watchOS", "DossierWatch", 4) + target("SystemQA", "iOS", "DossierTap", 1) + """schemes:
  WatchTaps:
    build:
      targets:
        DossierWatch: all
    test:
      targets: [WatchTaps]
""", 1)
s = s.replace("      targets: [LaunchTour]", "      targets: [LaunchTour, SystemQA]", 1)
open("project-pairqa.yml", "w").write(s)
PY
xcodegen generate --spec project-pairqa.yml > /dev/null || exit 1

pick() {  # platform, name pattern: "<type> <runtime>" of the newest runtime and the first device it supports
  xcrun simctl list runtimes available -j | python3 -c "import json,re,sys
p,n=sys.argv[1:]
for r in reversed([r for r in json.load(sys.stdin)['runtimes'] if r.get('platform')==p]):
    for d in r.get('supportedDeviceTypes',[]):
        if re.search(n,d['name']): print(d['identifier'],r['identifier']); sys.exit()" "$1" "$2"
}
read -r ptype prt <<< "$(pick iOS '^iPhone 1[78] Pro$')"
read -r wtype wrt <<< "$(pick watchOS '46mm')"
if [ -z "${wrt:-}" ]; then
  echo "QA no watchOS simulator here, downloading it"; xcodebuild -downloadPlatform watchOS 2>&1 | tail -2
  read -r wtype wrt <<< "$(pick watchOS '46mm')"
fi
echo "QA phone $ptype on $prt, watch ${wtype:-none} on ${wrt:-none}"
for name in pairqa-phone pairqa-watch; do xcrun simctl shutdown $name; xcrun simctl delete $name; done 2>/dev/null
phone=$(xcrun simctl create pairqa-phone "$ptype" "$prt") || exit 1
xcrun simctl boot "$phone"; xcrun simctl bootstatus "$phone" -b > /dev/null 2>&1

xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$phone" -derivedDataPath "$qa/dd" build-for-testing \
  > "$qa/build.log" 2>&1 || { grep -E "error:|error :" "$qa/build.log" | sort -u | head -60; tail -20 "$qa/build.log"; exit 1; }
grep -E "warning:" "$qa/build.log" | grep -E "Watch|Live|Widget|RestNotif|AppRoute" | sort -u | head -30
app=$(find "$qa/dd/Build/Products" -maxdepth 2 -name Dossier.app -path "*iphonesimulator*" | head -1)
echo "QA built $app"; ls "$app/Watch" "$app/PlugIns" | sed 's/^/QA   /'
xcrun simctl install "$phone" "$app"

seed() {
  xcrun simctl terminate "$phone" "$bundle" 2>/dev/null || true
  data=$(xcrun simctl get_app_container "$phone" "$bundle" data)
  mkdir -p "$data/Documents" "$data/Library/Application Support/Dossier"
  rm -f "$data/Library/Application Support/Dossier/"*.json
  python3 "$root/tools/LaunchTour/make-log.py" "$data/Documents/Dossier log.txt"
  echo '{"onboarded":true,"setupDone":true,"tutorialSeen":true,"beginnerTipsSeen":true,"restSeconds":25}' \
    > "$data/Library/Application Support/Dossier/prefs.json"
}
# Opens the app with simctl and waits until something other than black is on screen; if it stays black, prints what the
# main thread is doing. $1: label.
cold() {
  local began=$SECONDS pid light at next=30
  xcrun simctl terminate "$phone" "$bundle" 2>/dev/null; sleep 2
  xcrun simctl launch "$phone" "$bundle" > /dev/null
  while :; do
    sleep 3
    xcrun simctl io "$phone" screenshot "$qa/shots/$1.png" > /dev/null 2>&1
    # The brightest pixel below the status bar of a tiny copy.
    sips -z 40 20 -s format bmp "$qa/shots/$1.png" --out "$qa/tiny.bmp" > /dev/null 2>&1
    light=$(python3 - "$qa/tiny.bmp" <<'PY'
import struct, sys
b = open(sys.argv[1], "rb").read()
at = struct.unpack("<I", b[10:14])[0]
w, h = struct.unpack("<ii", b[18:26])
n = struct.unpack("<H", b[28:30])[0] // 8
row, up, h = (w * n + 3) // 4 * 4, h > 0, abs(h)
print(max(max(b[at + y * row + x * n:at + y * row + x * n + 3]) for y in range(h) for x in range(w)
          if 4 <= (h - 1 - y if up else y) <= h - 3))
PY
)
    at=$((SECONDS - began))
    if [ "${light:-0}" -gt 110 ]; then echo "QA PASS phone: $1 drawn after $at s"; return; fi
    if [ $at -ge $next ]; then
      next=$((next + 40)); pid=$(pgrep -f "iphonesimulator.*Dossier.app/Dossier|Bundle/Application/.*/Dossier.app/Dossier" | head -1)
      echo "QA $1: black after $at s, pid ${pid:-none}, light ${light:-?}"
      uptime | sed 's/^/QA   /'
      if [ -n "$pid" ]; then
        sample "$pid" 1 -mayDie -file "$qa/sample.txt" 2>&1 | tail -2 | sed 's/^/QA   sample: /'
        grep -n -m1 -A90 "main-thread" "$qa/sample.txt" | cut -c1-200 | sed 's/^/QA   /'
      fi
    fi
    if [ $at -gt 160 ]; then echo "QA FAIL phone: $1 still black after $at s"; return; fi
  done
}

# Crash reports since the last call, with the crashed thread.
crashes() {
  find "$HOME/Library/Logs/DiagnosticReports" -name "Dossier*" -newer "$qa/since" 2>/dev/null | while read -r f; do
    echo "QA CRASH REPORT $f"
    python3 - "$f" <<'PY' || head -c 6000 "$f"
import json, sys
r = json.loads(open(sys.argv[1]).read().partition("\n")[2])
print("QA  ", *(r.get(k) for k in ("procPath", "procLaunch", "captureTime", "exception", "termination", "asi")))
images = r.get("usedImages", [])
def show(frames):
    for f in frames[:45]:
        img = images[f.get("imageIndex", 0)].get("name", "?") if images else "?"
        print("QA    ", img, f.get("symbol", hex(f.get("imageOffset", 0))), f.get("sourceFile", ""), f.get("sourceLine", ""))
if r.get("lastExceptionBacktrace"):
    print("QA   exception thrown at")
    show(r["lastExceptionBacktrace"])
for t in r.get("threads", []):
    if t.get("triggered"):
        print("QA   crashed thread", t.get("queue"), t.get("name"))
        show(t.get("frames", []))
PY
  done
  touch "$qa/since"
}
# A simulator that has just started keeps the Mac busy for minutes; taps and launches then take longer than any wait.
settle() {
  local n
  for n in $(seq 1 30); do
    [ "$(sysctl -n vm.loadavg | awk '{print int($2)}')" -lt "${QA_LOAD:-20}" ] && break
    sleep 15
  done
  echo "QA settled after $((n * 15 - 15)) s, load $(sysctl -n vm.loadavg)"
}
results() { grep -E "QA |error:|Executed" "$1" | cut -c1-900 | head -n 150; }
export TEST_RUNNER_QA_SHOTS="$qa/shots"

if [ "${QA_ONLY:-}" != none ]; then
  settle
  echo "QA == iPhone"
  seed
  xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$phone" -parallel-testing-enabled NO -derivedDataPath "$qa/dd" \
    test-without-building ${QA_ONLY:--only-testing:SystemQA} > "$qa/system.log" 2>&1
  results "$qa/system.log"; grep -q "QA " "$qa/system.log" || tail -30 "$qa/system.log"
  crashes
fi

if [ -n "${wrt:-}" ]; then
  watch=$(xcrun simctl create pairqa-watch "$wtype" "$wrt")
  xcrun simctl shutdown "$phone"
  xcrun simctl pair "$watch" "$phone"
  xcrun simctl boot "$phone"; xcrun simctl boot "$watch"
  xcrun simctl bootstatus "$phone" -b > /dev/null 2>&1; xcrun simctl bootstatus "$watch" -b > /dev/null 2>&1
  xcrun simctl list pairs | sed 's/^/QA /'
  xcodebuild -scheme WatchTaps -destination "platform=watchOS Simulator,id=$watch" -derivedDataPath "$qa/ddw" build-for-testing \
    > "$qa/buildw.log" 2>&1 || { grep -E "error:|error :" "$qa/buildw.log" | sort -u | head -40; tail -20 "$qa/buildw.log"; }
  xcrun simctl install "$watch" "$app/Watch/Dossier.app"
  seed
  # A workout under way: today's entry with its first set logged (a dossier:// link would stop at "Open in Dossier?").
  printf '%s\nPull\nWeighted Chin Ups-345-6/\n' "$(date +%-m/%-d/%y)" >> "$data/Documents/Dossier log.txt"
  # Rests longer than a slow simulator takes to answer a tap.
  sed -i '' 's/"restSeconds":25/"restSeconds":75/' "$data/Library/Application Support/Dossier/prefs.json"
  settle
  cold "cold-start-mid-workout"
  crashes
  # Sets logged today, warm-ups included.
  today_sets() { awk -v d="$(date +%-m/%-d/%y)" '$0==d{n=0;on=1;next} on{n+=gsub("/","")} END{print n+0}' "$data/Documents/Dossier log.txt"; }
  # testClosed many times: one early run left a crash report there, and another lost a tap. On a Mac this busy iOS can
  # stop the app 30 s into opening it in the background (0x8BADF00D, process-launch), still loading Apple's libraries.
  for t in ${PAIR_TESTS:-testFlow testClosed testClosed testClosed testClosed testClosed testClosed testAway testBack}; do
    if [ $t = testClosed ]; then sleep 2; xcrun simctl terminate "$phone" "$bundle"; sleep 2; fi
    if [ $t = testAway ]; then xcrun simctl shutdown "$phone"; fi
    if [ $t = testBack ]; then xcrun simctl boot "$phone"; xcrun simctl bootstatus "$phone" -b > /dev/null 2>&1; settle; fi
    before=$(today_sets)
    echo "QA == $t"
    xcodebuild -scheme WatchTaps -destination "platform=watchOS Simulator,id=$watch" -derivedDataPath "$qa/ddw" \
      test-without-building -only-testing:"WatchTaps/WatchTaps/$t" > "$qa/$t.log" 2>&1
    results "$qa/$t.log"; grep -q "QA " "$qa/$t.log" || tail -30 "$qa/$t.log"
    xcrun simctl io "$phone" screenshot "$qa/shots/pair-phone-after-$t.png" > /dev/null 2>&1
    echo "QA the iPhone's log now ends:"; tail -3 "$data/Documents/Dossier log.txt" | sed 's/^/QA log| /'
    after=$(today_sets); echo "QA sets in the iPhone's log: $before before, $after after"
    # The two sets logged with the iPhone off (testAway) are there once each, the set after them not made up.
    if [ $t = testBack ]; then
      [ "$after" = $((before + 2)) ] && echo "QA PASS phone: both kept sets are in the log, once" \
        || echo "QA FAIL phone: both kept sets are in the log, once"
    fi
    crashes
  done
  xcrun simctl shutdown "$watch"
fi

exit 0
