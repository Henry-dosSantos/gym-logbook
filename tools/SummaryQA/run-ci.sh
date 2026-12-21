#!/bin/bash
# Simulator screenshots of the finish summary (PR for "screenshot-ready summary"), was run from a temporary CI workflow for PR 72.
# Writes a made-up log for today into a fresh simulator, launches with -qaSummary (DEBUG only) and prints each
# screenshot as base64 JPEG between markers, so it can be read back from the job log.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root/ios/DossierTap"
cp -R "$root/tools/SummaryQA" ./SummaryQA
python3 - <<'PY'
s = open("project.yml").read()
s = s.replace("\nschemes:\n", "\n  SummaryQA:\n    type: bundle.ui-testing\n    platform: iOS\n    sources: [SummaryQA/SummaryQA.swift]\n    dependencies:\n      - target: DossierTap\n    settings:\n      GENERATE_INFOPLIST_FILE: YES\nschemes:\n", 1)
if "      targets: [LaunchTour]\n" in s:
    s = s.replace("      targets: [LaunchTour]\n", "      targets: [LaunchTour, SummaryQA]\n", 1)
else:
    s = s.replace("        DossierTap: all\n", "        DossierTap: all\n    test:\n      targets: [SummaryQA]\n", 1)
open("project.yml", "w").write(s)
PY
xcodegen generate
bundle=com.henrydossantos.dossier.tap
runtime=$(xcrun simctl list runtimes | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*' | tail -1)
today=$(date +%-m/%-d/%y)
last=$(date -v-7d +%-m/%-d/%y)

medium="$last
Push
Bench-215-5/215-5/205-6/
Incline DB-75s-8/75s-8/
Overhead Press-125-6/125-6/

$today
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
dev() { # device-type-name -> booted udid
  local udid
  udid=$(xcrun simctl create "qa" "$1" "$runtime")
  xcrun simctl boot "$udid"
  xcrun simctl bootstatus "$udid" -b >/dev/null 2>&1 || true
  xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$udid" -derivedDataPath dd build-for-testing > build.log 2>&1 || { grep -E "error:" build.log | sort -u | head -50; tail -40 build.log; exit 1; }
  app=$(find dd/Build/Products -maxdepth 2 -name "Dossier.app" -path "*iphonesimulator*" | head -1)
  xcrun simctl install "$udid" "$app"
  xcrun simctl status_bar "$udid" override --time 9:41 || true
  echo "$udid"
}
shoot() { # udid label log-text appearance
  local udid=$1
  xcrun simctl terminate "$udid" "$bundle" 2>/dev/null || true
  xcrun simctl ui "$udid" appearance "$4" || true
  data=$(xcrun simctl get_app_container "$udid" "$bundle" data)
  mkdir -p "$data/Documents" "$data/Library/Application Support/Dossier"
  rm -f "$data/Library/Application Support/Dossier/order.json"
  printf '%s' "$3" > "$data/Documents/Dossier log.txt"
  echo '{"onboarded":true,"setupDone":true,"tutorialSeen":true,"beginnerTipsSeen":true}' > "$data/Library/Application Support/Dossier/prefs.json"
  TEST_RUNNER_QA_ARGS="${5:--qaSummary}" TEST_RUNNER_QA_NAME="$2" xcodebuild -scheme DossierTap \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath dd test-without-building \
    -only-testing:SummaryQA/SummaryQA/testShot 2>&1 | grep -E "QA |error|passed|failed" | head -20 | cut -c1-3000000 || true
  f="/tmp/summaryqa-$2.png"
  [ -f "$f" ] || { echo "QA no screenshot for $2"; return 0; }
  sips -s format jpeg -s formatOptions 55 -Z 1100 "$f" --out "shot-$2.jpg" >/dev/null
  echo "=====BEGIN $2====="; base64 -i "shot-$2.jpg" | tr -d '\n'; echo; echo "=====END====="
}
xcrun simctl list devicetypes | grep iPhone
big=$(xcrun simctl list devicetypes | grep -E '^iPhone 1[0-9] Pro \(' | sort -V | tail -1 | sed -E 's/.*\((com[^)]*)\).*/\1/')
small=$(xcrun simctl list devicetypes | grep -E '^iPhone (13 mini|SE \(3rd generation\)|1[0-9]e) \(' | sort -V | tail -1 | sed -E 's/.*\((com[^)]*)\)$/\1/')
echo "big $big small $small"
u=$(dev "$big" | tail -1)
if [ -z "${SMALL_ONLY:-}" ]; then
  shoot "$u" big-medium-dark "$medium" dark
  shoot "$u" big-medium-light "$medium" light
  shoot "$u" big-long-dark "$long" dark
  shoot "$u" big-long-light "$long" light
fi
xcrun simctl shutdown "$u" || true
if [ -n "$small" ] && [ -z "${BIG_ONLY:-}" ]; then
  u=$(dev "$small" | tail -1)
  shoot "$u" small-long-dark "$long" dark
  [ -n "${SMALL_ONLY:-}" ] || shoot "$u" small-medium-dark "$medium" dark
fi
