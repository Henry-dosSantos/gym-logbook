#!/bin/bash
# TEMPORARY: edge cases in the running app, after "run-ci.sh build".
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"; qa=/tmp/launchtour; bundle=com.henrydossantos.dossier.tap
udid=$(cat "$qa/udid"); app=$(cat "$qa/app"); status=0
cd "$root/ios/DossierTap"
xcrun simctl boot "$udid" 2>/dev/null; xcrun simctl bootstatus "$udid" -b > /dev/null 2>&1
date +%s > "$qa/start"; rm -rf "$qa/shots"; mkdir -p "$qa/shots"
run() { # name, test
  echo "QA RUN $1"
  xcodebuild -scheme DossierTap -configuration Release -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$qa/dd" \
    test-without-building "-only-testing:LaunchTour/LaunchTour/$2" > "$qa/$1.log" 2>&1 || { status=1; echo "QA FAILED $1"; }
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
stop() { xcrun simctl terminate "$udid" "$bundle" 2>/dev/null; sleep 2; }

fresh; run setup testEdgeSetup; stop
echo "QA LOG after setup:"; cat "$data/Documents/Dossier log.txt"
python3 - "$sup/prefs.json" <<'P'
import json,sys; p=json.load(open(sys.argv[1])); print("QA PREFS units", p.get("units"), "base", p.get("baseUnits"), "setupDone", p.get("setupDone"))
P

seed; run names testEdgeNames; stop
echo "QA LOG tail after names:"; tail -n 8 "$data/Documents/Dossier log.txt"

# The settings files can't be opened when the app starts, then can.
seed
echo '{"onboarded":true,"setupDone":true,"tutorialSeen":true,"beginnerTipsSeen":true,"units":"kg","baseUnits":"kg","restSeconds":77}' > "$sup/prefs.json"
echo '{"goals":{},"celebrated":{"made-up":true}}' > "$sup/goals.json"
chmod 000 "$sup/prefs.json" "$sup/goals.json"
xcrun simctl launch "$udid" "$bundle" > /dev/null; sleep 45
xcrun simctl io "$udid" screenshot "$qa/shots/locked-open.png" > /dev/null 2>&1
ls -l "$sup" | sed 's/^/QA LOCKED /'
chmod 600 "$sup/prefs.json" "$sup/goals.json"
xcrun simctl launch "$udid" com.apple.Preferences > /dev/null; sleep 6
xcrun simctl launch "$udid" "$bundle" > /dev/null; sleep 12
xcrun simctl io "$udid" screenshot "$qa/shots/locked-back.png" > /dev/null 2>&1
stop
python3 - "$sup/prefs.json" "$sup/goals.json" <<'P'
import json,sys
p=json.load(open(sys.argv[1])); g=json.load(open(sys.argv[2]))
ok=p.get("units")=="kg" and p.get("restSeconds")==77 and g.get("celebrated",{}).get("made-up") is True
print("QA LOCKED FILES", "kept" if ok else "LOST", p.get("units"), p.get("restSeconds"), g)
sys.exit(0 if ok else 1)
P
[ $? = 0 ] || status=1

# A phone set to the Buddhist calendar.
seed; cp "$data/Documents/Dossier log.txt" "$qa/before.txt"
xcrun simctl spawn "$udid" defaults write -g AppleLocale "en_US@calendar=buddhist"
run buddhist testEdgeLook; stop
xcrun simctl spawn "$udid" defaults delete -g AppleLocale
cmp "$qa/before.txt" "$data/Documents/Dossier log.txt" && echo "QA BUDDHIST log unchanged"

find "$qa/shots" -name '*.png' | sort | while read -r f; do
  j="${f%.png}.jpg"; sips -Z 1000 -s format jpeg -s formatOptions 45 "$f" --out "$j" > /dev/null 2>&1 || continue
  n=$(echo "${j#$qa/shots/}" | tr / _); echo "QA IMG $n BEGIN"; base64 -i "$j" | tr -d '\n'; echo; echo "QA IMG $n END"
done
for f in $(find "$HOME/Library/Logs/DiagnosticReports" -name "Dossier*" -newer "$qa/start" 2>/dev/null); do
  status=1; echo "QA CRASH REPORT $f"; head -c 5000 "$f"
done
exit $status
