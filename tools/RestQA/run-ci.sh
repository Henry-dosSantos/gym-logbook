#!/bin/bash
# Rest notifications (RestQA.swift), then cold launches with sets logged today, the first right after the simulator
# has started: how long the screen stays black, and what the app's main thread waits for. On a Mac with Xcode:
#
#   bash tools/RestQA/run-ci.sh
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
qa="${QA_DIR:-/tmp/restqa}"
bundle=com.henrydossantos.dossier.tap
mkdir -p "$qa/shots"
cd "$root/ios/DossierTap"
runtime=$(xcrun simctl list runtimes available | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*' | tail -1)
for device in "iPhone 17 Pro" "iPhone 18 Pro" "iPhone 17"; do
  udid=$(xcrun simctl create restqa "$device" "$runtime" 2>/dev/null) && break
done
[ -n "${udid:-}" ] || { echo "QA no simulator"; exit 1; }
echo "QA $device on $runtime"
cp "$root/tools/RestQA/RestQA.swift" UITests/
xcodegen generate > /dev/null || exit 1
xcodebuild -scheme DossierTap -configuration Release -destination "platform=iOS Simulator,id=$udid" \
  -derivedDataPath "$qa/dd" build-for-testing > "$qa/build.log" 2>&1 || {
    grep -E "error:|error :" "$qa/build.log" | sort -u | head -n 60; tail -n 30 "$qa/build.log"; exit 1; }
echo "QA built"
app=$(find "$qa/dd/Build/Products" -maxdepth 2 -name Dossier.app -path "*Release-iphonesimulator*" | head -1)
xcrun simctl boot "$udid"; xcrun simctl bootstatus "$udid" -b > /dev/null 2>&1
xcrun simctl install "$udid" "$app"
data=$(xcrun simctl get_app_container "$udid" "$bundle" data)
mkdir -p "$data/Documents" "$data/Library/Application Support/Dossier"
python3 "$root/tools/LaunchTour/make-log.py" "$data/Documents/Dossier log.txt"
echo '{"onboarded":true,"setupDone":true,"tutorialSeen":true,"beginnerTipsSeen":true,"restSeconds":45}' \
  > "$data/Library/Application Support/Dossier/prefs.json"
sleep 60  # the simulator's own services start after it says it has booted
status=0
xcodebuild -scheme DossierTap -configuration Release -destination "platform=iOS Simulator,id=$udid" \
  -derivedDataPath "$qa/dd" test-without-building -only-testing:LaunchTour/RestQA/testRest > "$qa/test.log" 2>&1 || status=1
grep -E "^QA |error:|Test Case|Executed" "$qa/test.log" | cut -c1-260

python3 -m venv "$qa/venv" > /dev/null && "$qa/venv/bin/pip" install -q pillow > /dev/null
now() { python3 -c 'import time; print(f"{time.time():.2f}")'; }
cold() {  # <name>
  local began pid i
  rm -f "$qa"/cold-*.png "$qa"/cold.txt
  began=$(now)
  pid=$(xcrun simctl launch --terminate-running-process "$udid" "$bundle" | awk '{print $NF}')
  echo "QA cold $1: pid $pid, load $(sysctl -n vm.loadavg)"
  sample "$pid" 6 -mayDie -file "$qa/sample-$1.txt" > /dev/null 2>&1 &
  for i in $(seq 1 40); do
    xcrun simctl io "$udid" screenshot "$qa/cold-$i.png" > /dev/null 2>&1; echo "$i $(now)" >> "$qa/cold.txt"
    [ "$(python3 -c "print(int($(now) - $began > 60))")" = 1 ] && break
  done
  wait %% 2>/dev/null
  "$qa/venv/bin/python" - "$qa" "$began" "$1" <<'PY'
import sys
from PIL import Image
qa, began, name = sys.argv[1], float(sys.argv[2]), sys.argv[3]
out = []
for line in open(f"{qa}/cold.txt"):
    i, t = line.split()
    try: im = Image.open(f"{qa}/cold-{i}.png").convert("L")
    except Exception: continue
    # The tab bar and cards: how much of the screen under the status bar is not black.
    im = im.crop((0, im.height // 12, im.width, im.height)).resize((60, 120))
    lit = sum(1 for v in im.getdata() if v > 24) / 7200
    out.append((round(float(t) - began, 1), round(lit, 2)))
print(f"QA cold {name}: seconds after launch, share of the screen lit:", out)
PY
  # The main thread's calls: anything of the notification service there would be the old wait.
  awk '/^Call graph:/{on=1} on && /Thread_[0-9]+/{m = ($0 ~ /main-thread|DispatchQueue_1:/)} on && m{print}' "$qa/sample-$1.txt" > "$qa/main-$1.txt"
  echo "QA cold $1: main thread lines $(wc -l < "$qa/main-$1.txt"), of them in the notification service: $(grep -cE 'RestNotifications|UNUserNotificationCenter|UNNotification' "$qa/main-$1.txt")"
  grep -E 'RestNotifications|UNUserNotificationCenter' "$qa/main-$1.txt" | head -5 | cut -c1-200 | sed 's/^/QA   /'
}
xcrun simctl shutdown "$udid"; xcrun simctl boot "$udid"; xcrun simctl bootstatus "$udid" -b > /dev/null 2>&1
cold just-booted
sleep 20; cold second
sleep 5; cold third
for f in "$qa"/shots/*.png "$qa"/cold-40.png; do
  [ -f "$f" ] || continue
  j="${f%.png}.jpg"; sips -Z 800 -s format jpeg -s formatOptions 45 "$f" --out "$j" > /dev/null 2>&1 || continue
  echo "QA IMG $(basename "$j") BEGIN"; base64 -i "$j" | tr -d '\n'; echo; echo "QA IMG $(basename "$j") END"
done
exit $status
