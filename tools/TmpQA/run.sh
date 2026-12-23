#!/bin/bash
# run.sh rev "name|device|look" ... : one build, a film on each
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"; qa=/tmp/qa; bundle=com.henrydossantos.dossier.tap; cd "$root"
[ "$1" = HEAD ] || git checkout "$1" -- ios/DossierTap/Sources
shift; mkdir -p $qa/shots; cd ios/DossierTap
rt=$(xcrun simctl list runtimes available | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*' | tail -1)
cp "$root/tools/TmpQA/TmpQA.swift" UITests/; xcodegen generate >/dev/null || exit 1
xcodebuild -scheme DossierTap -configuration Release -destination "generic/platform=iOS Simulator" ARCHS=arm64 -derivedDataPath $qa/dd build-for-testing > $qa/build.log 2>&1 || {
  grep -E "error:" $qa/build.log | sort -u | head -60; tail -20 $qa/build.log; exit 1; }
grep "warning:" $qa/build.log | grep -E "PageBar|ProgressScreen|ExercisePicker|Advanced" | sort -u | head
app=$(find $qa/dd/Build/Products -maxdepth 2 -name Dossier.app | head -1); xt=$(find $qa/dd/Build/Products -maxdepth 1 -name '*.xctestrun' | head -1)
python3 -m venv $qa/venv >/dev/null; $qa/venv/bin/pip install -q numpy av pillow >/dev/null
one() {
name=$1 look=$3
for d in "$2" "iPhone 18 Pro Max" "iPhone 17 Pro Max"; do u=$(xcrun simctl create qa "$d" "$rt" 2>/dev/null) && { echo "QA $d"; break; }; done
xcrun simctl boot $u; rm -f $qa/shots/* $qa/f.mp4 $qa/rec.err
xcrun simctl bootstatus $u -b >/dev/null 2>&1
xcrun simctl status_bar $u override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4
xcrun simctl ui $u appearance $look; xcrun simctl ui $u content_size ${SIZE:-large}
xcrun simctl spawn $u defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
xcrun simctl install $u "$app"; data=$(xcrun simctl get_app_container $u $bundle data)
mkdir -p "$data/Documents" "$data/Library/Application Support/Dossier"
python3 "$root/tools/LaunchTour/make-log.py" "$data/Documents/Dossier log.txt"
sed -i '' -e 's/^Underhand Rows/Chest Supported Underhand Barbell Rows With Slow Lowering/' "$data/Documents/Dossier log.txt"
echo "{\"onboarded\":true,\"setupDone\":true,\"tutorialSeen\":true,\"beginnerTipsSeen\":true,\"appearance\":\"$look\"}" > "$data/Library/Application Support/Dossier/prefs.json"
xcrun simctl io $u recordVideo --codec h264 --force $qa/f.mp4 2>$qa/rec.err & film=$!
for _ in $(seq 1 500); do grep -q "Recording started" $qa/rec.err && break; sleep 0.02; done
start=$(python3 -c 'import time; print(time.time())')
TEST_RUNNER_QA_PREFIX="$name" TEST_RUNNER_QA_SHOTS=$qa/shots xcodebuild -xctestrun "$xt" -destination "platform=iOS Simulator,id=$u" \
  -parallel-testing-enabled NO test-without-building -only-testing:LaunchTour/TmpQA > $qa/t.log 2>&1; status=$?
kill -INT $film; wait $film 2>/dev/null
grep -E "QA |error:|Executed" $qa/t.log | cut -c1-300
$qa/venv/bin/python "$root/tools/TmpQA/sheets.py" $qa/f.mp4 $start $qa/t.log $qa/shots $name
for f in $qa/shots/*; do j="${f%.*}.jpg"; case "$f" in *.png) sips -Z 900 -s format jpeg -s formatOptions 50 "$f" --out "$j" >/dev/null 2>&1;; esac
  echo "QA IMG $(basename "$j") BEGIN"; base64 -i "$j" | tr -d '\n'; echo; echo "QA IMG $(basename "$j") END"; done
xcrun simctl shutdown $u; xcrun simctl delete $u
}
for a in "$@"; do IFS='|' read -r n d l <<< "$a"; one "$n" "$d" "$l"; done
