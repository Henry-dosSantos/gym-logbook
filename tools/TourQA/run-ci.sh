#!/bin/bash
# Temporary audit tour (not for merging): builds the app for the simulator, seeds a made-up log, walks the screens
# and prints small JPEGs of each screenshot to the job log as base64.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root/ios/DossierTap"
cp -R "$root/tools/TourQA" ./TourQA
python3 - <<'PY'
s = open("project.yml").read()
s = s.replace("\nschemes:\n", "\n  TourQA:\n    type: bundle.ui-testing\n    platform: iOS\n    sources: [TourQA/TourQA.swift]\n    dependencies:\n      - target: DossierTap\n    settings:\n      base:\n        GENERATE_INFOPLIST_FILE: YES\n        PRODUCT_BUNDLE_IDENTIFIER: com.henrydossantos.dossier.tourqa\n        TARGETED_DEVICE_FAMILY: \"1,2\"\nschemes:\n", 1)
s = s.replace("        DossierTap: all\n", "        DossierTap: all\n    test:\n      targets: [TourQA]\n", 1)
open("project.yml", "w").write(s)
PY
xcodegen generate
python3 - <<'PY'
import datetime
end = datetime.date.today() - datetime.timedelta(days=1)
start = end - datetime.timedelta(days=77)
days = {
 "Push": [("Bench Press", 185, 5, 3), ("Overhead Press", 105, 6, 3), ("Incline Dumbbell Press", 60, 8, 3), ("Single Arm Dumbbell Overhead Tricep Extension", 35, 12, 2), ("Lateral Raise", 20, 14, 3)],
 "Pull": [("Deadlift", 275, 4, 2), ("Barbell Row", 155, 8, 3), ("Lat Pulldown", 140, 10, 3), ("Face Pull", 50, 15, 2), ("Bicep Curl", 30, 11, 3)],
 "Legs": [("Squat", 225, 5, 3), ("Romanian Deadlift", 185, 8, 3), ("Leg Press", 360, 10, 3), ("Leg Curl", 90, 12, 2), ("Calf Raise", 135, 15, 3)],
}
order = ["Push", "Pull", "Legs"]
out, d, i, week = ["Gym 2026"], start, 0, 0
while d <= end:
    if d.weekday() in (0, 1, 3, 4, 5):
        name = order[i % 3]; i += 1; week = i // 5
        out.append(f"{d.month}/{d.day}"); out.append(name)
        for ex, w, r, sets in days[name]:
            w2 = w + 5 * (week // 2)
            line = ex + "-" + "/".join(f"{w2}-{max(1, r - k + (week % 2))}" for k in range(sets)) + "/"
            out.append(line)
        out.append("")
    d += datetime.timedelta(days=1)
open("/tmp/seed-log.txt", "w").write("\n".join(out) + "\n")
print("seed lines", len(out))
PY
runtime=$(xcrun simctl list runtimes | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*' | tail -1)
xcrun simctl list devicetypes | grep -i "iphone" | tail -12
phone=""
for n in "iPhone-17-Pro" "iPhone-18-Pro" "iPhone-16-Pro" "iPhone-17"; do
  if xcrun simctl list devicetypes | grep -q "SimDeviceType.$n)"; then phone="com.apple.CoreSimulator.SimDeviceType.$n"; break; fi
done
[ -n "$phone" ] || phone=$(xcrun simctl list devicetypes | grep -o 'com.apple.CoreSimulator.SimDeviceType.iPhone-1[0-9][^)]*' | tail -1)
pad=$(xcrun simctl list devicetypes | grep -o 'com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13[^)]*' | tail -1)
echo "QA devices: $phone / $pad / $runtime"
rm -rf /tmp/tourshots; mkdir -p /tmp/tourshots
build() {
  xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$1" -derivedDataPath dd build-for-testing > build.log 2>&1 || { grep -E "error:" build.log | sort -u | head -50; tail -40 build.log; exit 1; }
}
seed() {
  xcrun simctl install "$1" dd/Build/Products/Debug-iphonesimulator/Dossier.app
  data=$(xcrun simctl get_app_container "$1" com.henrydossantos.dossier.tap data)
  mkdir -p "$data/Documents"
  cp /tmp/seed-log.txt "$data/Documents/Dossier log.txt"
  echo "QA seeded $data"
}
run() { # udid prefix test
  PREFIX_VAL="$2"
  TEST_RUNNER_PREFIX="$2" xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$1" -derivedDataPath dd test-without-building \
    -only-testing:"TourQA/TourQA/$3" 2>&1 | grep -E "^QA |QA |error:|passed|failed|Executed" | cut -c1-260 | head -1500 || true
}
p=$(xcrun simctl create tourphone "$phone" "$runtime")
xcrun simctl boot "$p"
build "$p"
xcrun simctl install "$p" dd/Build/Products/Debug-iphonesimulator/Dossier.app
run "$p" phone testFresh
xcrun simctl terminate "$p" com.henrydossantos.dossier.tap || true
seed "$p"
run "$p" seeded testSeeded
run "$p" light testLight
xcrun simctl ui "$p" content_size accessibility-large || true
run "$p" big testBig
xcrun simctl shutdown "$p" || true
if [ -n "$pad" ]; then
  i=$(xcrun simctl create tourpad "$pad" "$runtime")
  xcrun simctl boot "$i"
  seed "$i"
  run "$i" pad testSeeded
  xcrun simctl shutdown "$i" || true
fi
cd /tmp/tourshots
ls | head -200
for f in *.png; do
  j="${f%.png}.jpg"
  sips -Z 880 -s format jpeg -s formatOptions 40 "$f" --out "$j" >/dev/null 2>&1 || continue
  echo "QA IMG $j BEGIN"; base64 -i "$j" | tr -d '\n'; echo; echo "QA IMG $j END"
done
