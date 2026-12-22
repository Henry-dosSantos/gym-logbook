#!/bin/bash
# Simulator screenshots of the icon-only plan button on an upcoming History day, one per place and symbol.
# Run from a temporary CI workflow; each screenshot prints as base64 JPEG between markers in the job log.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root/ios/DossierTap"
cp -R "$root/tools/PlanIconQA" ./PlanIconQA
python3 - <<'PY'
s = open("project.yml").read()
s = s.replace("\nschemes:\n", "\n  PlanIconQA:\n    type: bundle.ui-testing\n    platform: iOS\n    sources: [PlanIconQA/PlanIconQA.swift]\n    dependencies:\n      - target: DossierTap\n    settings:\n      GENERATE_INFOPLIST_FILE: YES\nschemes:\n", 1)
if "      targets: [LaunchTour]\n" in s:
    s = s.replace("      targets: [LaunchTour]\n", "      targets: [LaunchTour, PlanIconQA]\n", 1)
else:
    s = s.replace("        DossierTap: all\n", "        DossierTap: all\n    test:\n      targets: [PlanIconQA]\n", 1)
open("project.yml", "w").write(s)
PY
xcodegen generate
bundle=com.henrydossantos.dossier.tap
runtime=$(xcrun simctl list runtimes | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*' | tail -1)
d() { date -v-"$1"d +%-m/%-d/%y; }
log="$(d 6)
Push
Bench-225-5/225-5/215-6/
Incline DB-80s-8/80s-8/75s-9/
Overhead Press-135-6/135-5/
Tricep Pushdowns-70-12/70-11/

$(d 5)
Pull
Barbell Rows-185-8/185-8/185-7/
Lat Pulldown-160-10/160-9/
Hammer Curls-40s-10/40s-9/

$(d 4)
Legs
Squat-275-5/275-5/275-4/
RDLs-225-8/225-8/
Leg Curls-110-12/110-11/

$(d 2)
Push
Bench-225-6/225-5/215-6/
Incline DB-80s-9/80s-8/75s-9/
Overhead Press-135-6/135-6/
DB Lat Raises-30s-12/30s-11/
Tricep Pushdowns-70-12/70-12/

$(d 1)
Pull
Barbell Rows-185-8/185-8/185-8/
Lat Pulldown-160-10/160-10/
Seated Cable Rows-150-10/150-10/
Hammer Curls-40s-10/40s-10/
"
big=$(xcrun simctl list devicetypes | grep -E '^iPhone 1[0-9] Pro \(' | sort -V | tail -1 | sed -E 's/.*\((com[^)]*)\).*/\1/')
udid=$(xcrun simctl create "qa" "$big" "$runtime")
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b >/dev/null 2>&1 || true
xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$udid" -derivedDataPath dd build-for-testing > build.log 2>&1 || { grep -E "error:" build.log | sort -u | head -50; tail -40 build.log; exit 1; }
app=$(find dd/Build/Products -maxdepth 2 -name "Dossier.app" -path "*iphonesimulator*" | head -1)
xcrun simctl install "$udid" "$app"
xcrun simctl status_bar "$udid" override --time 9:41 || true
xcrun simctl ui "$udid" appearance "${APPEARANCE:-dark}" || true
shoot() { # label args tap
  xcrun simctl terminate "$udid" "$bundle" 2>/dev/null || true
  data=$(xcrun simctl get_app_container "$udid" "$bundle" data)
  mkdir -p "$data/Documents" "$data/Library/Application Support/Dossier"
  rm -f "$data/Library/Application Support/Dossier/order.json" "$data/Library/Application Support/Dossier/plans.json"
  printf '%s' "$log" > "$data/Documents/Dossier log.txt"
  echo '{"onboarded":true,"setupDone":true,"tutorialSeen":true,"beginnerTipsSeen":true}' > "$data/Library/Application Support/Dossier/prefs.json"
  TEST_RUNNER_QA_ARGS="$2" TEST_RUNNER_QA_NAME="$1" TEST_RUNNER_QA_TAP="${3:-}" xcodebuild -scheme DossierTap \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath dd test-without-building \
    -only-testing:PlanIconQA/PlanIconQA/testShot 2>&1 | grep -E "QA |error|passed|failed" | head -20 || true
  for f in /tmp/planiconqa-$1*.png; do
    [ -f "$f" ] || { echo "QA no screenshot for $1"; continue; }
    n=$(basename "$f" .png); n=${n#planiconqa-}
    sips -s format jpeg -s formatOptions 60 -Z 1100 "$f" --out "shot-$n.jpg" >/dev/null
    echo "=====BEGIN $n====="; base64 -i "shot-$n.jpg" | tr -d '\n'; echo; echo "=====END====="
  done
}
shoot "history" "-qaPlanIcon" "Plan day"
