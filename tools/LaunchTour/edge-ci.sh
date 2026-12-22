#!/bin/bash
# TEMPORARY: edge cases in the running app, after "run-ci.sh build".
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"; qa=/tmp/launchtour; bundle=com.henrydossantos.dossier.tap
udid=$(cat "$qa/udid"); app=$(cat "$qa/app"); status=0
cd "$root/ios/DossierTap"
xcrun simctl boot "$udid" 2>/dev/null; xcrun simctl bootstatus "$udid" -b > /dev/null 2>&1
date +%s > "$qa/start"; rm -rf "$qa/shots"; mkdir -p "$qa/shots"
run() { # name, test
  again=; echo "QA RUN $1"
  xcodebuild -scheme DossierTap -configuration Release -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$qa/dd" \
    test-without-building "-only-testing:LaunchTour/LaunchTour/$2" > "$qa/$1.log" 2>&1 || { status=1; echo "QA FAILED $1"; tail -n 25 "$qa/$1.log" | cut -c1-220; grep -q "Test Case" "$qa/$1.log" || again=yes; }
  grep -E "QA |error:|failed|CRASH|MISSING" "$qa/$1.log" | cut -c1-220 | head -n 120
  mkdir -p "$qa/shots/$1"; mv "$qa/shots/"*.png "$qa/shots/$1/" 2>/dev/null
}
fresh() { # a clean install; prints nothing
  xcrun simctl terminate "$udid" "$bundle" 2>/dev/null; xcrun simctl uninstall "$udid" "$bundle" 2>/dev/null
  xcrun simctl install "$udid" "$app"
  data=$(xcrun simctl get_app_container "$udid" "$bundle" data)
  sup="$data/Library/Application Support/Dossier"; mkdir -p "$data/Documents" "$sup"
}
seed() {
  fresh
  python3 "$root/tools/LaunchTour/make-log.py" "$data/Documents/Dossier log.txt"
  echo '{"onboarded":true,"setupDone":true,"tutorialSeen":true,"beginnerTipsSeen":true}' > "$sup/prefs.json"
}
stop() { # the test run moves the app's folder
  sleep 3; xcrun simctl terminate "$udid" "$bundle" 2>/dev/null; sleep 2
  data=$(xcrun simctl get_app_container "$udid" "$bundle" data); sup="$data/Library/Application Support/Dossier"; }

fresh; run setup testEdgeSetup; [ -z "$again" ] || { fresh; run setup testEdgeSetup; }; stop
echo "QA LOG after setup:"; cat "$data/Documents/Dossier log.txt"
python3 - "$sup/prefs.json" <<'P'
import json,sys; p=json.load(open(sys.argv[1])); print("QA PREFS units", p.get("units"), "base", p.get("baseUnits"), "setupDone", p.get("setupDone"))
P

seed; run names testEdgeNames; stop
echo "QA LOG tail after names:"; tail -n 8 "$data/Documents/Dossier log.txt"

# Random actions on the app itself, on screen and then behind another app; then a rest longer than background time.
crashes() { find "$HOME/Library/Logs/DiagnosticReports" -name "Dossier*" -newer "$qa/start" 2>/dev/null | wc -l; }
for seed in 1 2 3 4; do
  seed; f="$data/Documents/monkey.txt"
  xcrun simctl launch "$udid" "$bundle" -qaMonkey 2500 $seed > /dev/null
  [ $seed = 4 ] && { sleep 12; xcrun simctl launch "$udid" com.apple.Preferences > /dev/null; }
  for _ in $(seq 1 24); do sleep 5; grep -q "MONKEY done" "$f" 2>/dev/null && break; done
  [ $seed = 4 ] && { xcrun simctl launch "$udid" "$bundle" > /dev/null; sleep 40; }
  echo "QA MONKEY seed $seed crashes $(crashes)"; grep PROBLEM "$f" | head; tail -n 2 "$f"; stop
done
seed; f="$data/Documents/monkey.txt"
xcrun simctl launch "$udid" "$bundle" -qaMonkey rest 1 > /dev/null; sleep 9
xcrun simctl launch "$udid" com.apple.Preferences > /dev/null; sleep 130
echo "QA REST crashes $(crashes), app running: $(xcrun simctl spawn "$udid" launchctl list | grep -c "$bundle")"; awk 'NR%8==1' "$f" | head -30; tail -n 2 "$f"; stop

find "$qa/shots" -name '*.png' | sort | while read -r f; do
  j="${f%.png}.jpg"; sips -Z 1000 -s format jpeg -s formatOptions 45 "$f" --out "$j" > /dev/null 2>&1 || continue
  n=$(echo "${j#$qa/shots/}" | tr / _); echo "QA IMG $n BEGIN"; base64 -i "$j" | tr -d '\n'; echo; echo "QA IMG $n END"
done
for f in $(find "$HOME/Library/Logs/DiagnosticReports" -name "Dossier*" -newer "$qa/start" 2>/dev/null); do
  status=1; echo "QA CRASH REPORT $f"; head -c 5000 "$f"
done
exit $status
