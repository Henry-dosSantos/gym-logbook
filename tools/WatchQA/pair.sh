#!/bin/bash
# The Apple Watch app talking to the iPhone app, on a paired pair of simulators, with real taps; then what the iPhone
# app shows outside itself (tools/WatchQA/SystemQA.swift). On a Mac with Xcode and a watchOS simulator runtime:
#
#   bash tools/WatchQA/pair.sh
#
# Made-up log, 25 second rests. Prints QA PASS / QA FAIL lines; pictures go to $QA_DIR/shots (default /tmp/pairqa).
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
qa="${QA_DIR:-/tmp/pairqa}"
bundle=com.henrydossantos.dossier.tap
mkdir -p "$qa/shots"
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
results() { grep -E "QA |error:|Executed" "$1" | cut -c1-900 | head -n 150; }
export TEST_RUNNER_QA_SHOTS="$qa/shots"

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
  xcrun simctl launch "$phone" "$bundle"; sleep 30
  xcrun simctl io "$phone" screenshot "$qa/shots/pair-phone-started.png" > /dev/null 2>&1
  for t in testFlow testClosed; do
    if [ $t = testClosed ]; then sleep 2; xcrun simctl terminate "$phone" "$bundle"; sleep 2; fi
    echo "QA == $t"
    xcodebuild -scheme WatchTaps -destination "platform=watchOS Simulator,id=$watch" -derivedDataPath "$qa/ddw" \
      test-without-building -only-testing:"WatchTaps/WatchTaps/$t" > "$qa/$t.log" 2>&1
    results "$qa/$t.log"; grep -q "QA " "$qa/$t.log" || tail -30 "$qa/$t.log"
    xcrun simctl io "$phone" screenshot "$qa/shots/pair-phone-after-$t.png" > /dev/null 2>&1
    echo "QA the iPhone's log now ends:"; tail -12 "$data/Documents/Dossier log.txt" | sed 's/^/QA log| /'
  done
  xcrun simctl shutdown "$watch"
fi

echo "QA == iPhone"
seed
xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$phone" -parallel-testing-enabled NO -derivedDataPath "$qa/dd" \
  test-without-building ${QA_ONLY:--only-testing:SystemQA} > "$qa/system.log" 2>&1
results "$qa/system.log"; grep -q "QA " "$qa/system.log" || tail -30 "$qa/system.log"
find "$HOME/Library/Logs/DiagnosticReports" -name "Dossier*" -newer "$qa/build.log" 2>/dev/null | sed 's/^/QA CRASH REPORT /'
exit 0
