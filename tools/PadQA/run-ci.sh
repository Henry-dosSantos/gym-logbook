#!/bin/bash
# Temporary (not for merging): iPad simulator screenshots of Today's layouts, printed to the job log as base64 JPEGs.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root/ios/DossierTap"
cp -R "$root/tools/PadQA" ./PadQA
python3 - <<'PY'
s = open("project.yml").read()
s = s.replace("\nschemes:\n", "\n  PadQA:\n    type: bundle.ui-testing\n    platform: iOS\n    sources: [PadQA/PadQA.swift]\n    dependencies:\n      - target: DossierTap\n    settings:\n      base:\n        GENERATE_INFOPLIST_FILE: YES\n        PRODUCT_BUNDLE_IDENTIFIER: com.henrydossantos.dossier.padqa\n        TARGETED_DEVICE_FAMILY: \"1,2\"\nschemes:\n", 1)
s = s.replace("        DossierTap: all\n", "        DossierTap: all\n    test:\n      targets: [PadQA]\n", 1)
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
            out.append(ex + "-" + "/".join(f"{w2}-{max(1, r - k + (week % 2))}" for k in range(sets)) + "/")
        out.append("")
    d += datetime.timedelta(days=1)
open("/tmp/seed-log.txt", "w").write("\n".join(out) + "\n")
PY
runtime=$(xcrun simctl list runtimes | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*' | tail -1)
pad=$(xcrun simctl list devicetypes | grep -o 'com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13[^)]*' | tail -1)
echo "QA devices: $pad / $runtime"
rm -rf /tmp/padshots; mkdir -p /tmp/padshots
i=$(xcrun simctl create padqa "$pad" "$runtime")
xcrun simctl boot "$i"
xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$i" -derivedDataPath dd build-for-testing > build.log 2>&1 || { grep -E "error:" build.log | sort -u | head -50; tail -40 build.log; exit 1; }
xcrun simctl install "$i" dd/Build/Products/Debug-iphonesimulator/Dossier.app
data=$(xcrun simctl get_app_container "$i" com.henrydossantos.dossier.tap data)
mkdir -p "$data/Documents"
cp /tmp/seed-log.txt "$data/Documents/Dossier log.txt"
xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$i" -derivedDataPath dd test-without-building \
  -only-testing:"PadQA/PadQA/testPad" 2>&1 | grep -E "QA |error:|passed|failed|Executed" | cut -c1-260 | head -400 || true
cd /tmp/padshots
ls
for f in *.png; do
  j="${f%.png}.jpg"
  sips -Z 1500 -s format jpeg -s formatOptions 60 "$f" --out "$j" >/dev/null 2>&1 || continue
  echo "QA IMG $j BEGIN"; base64 -i "$j" | tr -d '\n'; echo; echo "QA IMG $j END"
done
