#!/bin/bash
# Simulator screenshots of the finish summary (PR for "screenshot-ready summary"), run from a temporary CI workflow.
# Writes a made-up log for today into a fresh simulator, launches with -qaSummary (DEBUG only) and prints each
# screenshot as base64 JPEG between markers, so it can be read back from the job log.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root/ios/DossierTap"
xcodegen generate
bundle=com.henrydossantos.dossier.tap
xcodebuild -scheme DossierTap -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath dd CODE_SIGNING_ALLOWED=NO build > build.log 2>&1 || { grep -E "error:" build.log | sort -u | head -50; tail -40 build.log; exit 1; }
app=$(find dd/Build/Products -maxdepth 2 -name "*.app" -path "*iphonesimulator*" | head -1)
echo "app $app"
runtime=$(xcrun simctl list runtimes | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*' | tail -1)
today=$(date +%-m/%-d/%y)

medium="$today
Push
Bench (warm-up)-135-8/185-5/
Bench-225-5/225-5/215-6/205-8/
Incline DB-80s-8/80s-8/75s-9/
Overhead Press-135-6/135-5/125-7/
DB Lat Raises-30s-12/30s-11/25s-14/
Tricep Pushdowns-70-12/70-11/65-12/
"
long="$today
Full body
Squat (warm-up)-135-8/185-5/225-3/
Squat-275-5/275-5/275-4/255-6/
Bench-225-5/225-5/215-6/205-8/
Barbell Rows-185-8/185-8/185-7/
Overhead Press-135-6/135-5/125-7/
RDLs-225-8/225-8/225-8/
Lat Pulldown-160-10/160-9/150-10/
Incline DB-80s-8/80s-8/75s-9/
Leg Curls-110-12/110-11/100-12/
DB Lat Raises-30s-12/30s-11/25s-14/
Hammer Curls-40s-10/40s-9/35s-12/
Tricep Pushdowns-70-12/70-11/65-12/
Seated Calf Raises-180-12/180-12/180-10/
"
shoot() { # device-type log-name log-text
  local udid
  udid=$(xcrun simctl create "qa-$1-$2" "$1" "$runtime")
  xcrun simctl boot "$udid"
  xcrun simctl install "$udid" "$app"
  data=$(xcrun simctl get_app_container "$udid" "$bundle" data)
  mkdir -p "$data/Documents" "$data/Library/Application Support/Dossier"
  printf '%s' "$3" > "$data/Documents/Dossier log.txt"
  echo '{"onboarded":true,"setupDone":true,"tutorialSeen":true,"beginnerTipsSeen":true}' > "$data/Library/Application Support/Dossier/prefs.json"
  xcrun simctl status_bar "$udid" override --time 9:41 || true
  xcrun simctl launch "$udid" "$bundle" -qaSummary
  sleep 6
  xcrun simctl io "$udid" screenshot "shot-$2.png"
  sips -s format jpeg -s formatOptions 55 -Z 1100 "shot-$2.png" --out "shot-$2.jpg" >/dev/null
  echo "=====BEGIN $1 $2====="; base64 -i "shot-$2.jpg" | tr -d '\n'; echo; echo "=====END====="
  xcrun simctl shutdown "$udid" || true
}
types=$(xcrun simctl list devicetypes)
big=$(echo "$types" | grep -o 'com.apple.CoreSimulator.SimDeviceType.iPhone-1[0-9]-Pro)' | tr -d ')' | tail -1)
small=$(echo "$types" | grep -oE 'com.apple.CoreSimulator.SimDeviceType.iPhone-(SE-3rd-generation|1[0-9]e|13-mini)\)' | tr -d ')' | tail -1)
echo "big $big small $small"
shoot "$big" medium "$medium"
shoot "$big" long "$long"
[ -n "$small" ] && shoot "$small" long "$long" || true
