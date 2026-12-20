#!/bin/bash
# CI only: adds a UI test target for CloseQA, runs it on a fresh simulator while recording the screen, and prints
# frame-by-frame change around the close so a missing slide shows up as a single jump.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root/ios/DossierTap"
cp -R "$root/tools/CloseQA" ./CloseQA
python3 - <<'PY'
s = open("project.yml").read()
s = s.replace("\nschemes:\n", "\n  CloseQA:\n    type: bundle.ui-testing\n    platform: iOS\n    sources: [CloseQA/CooldownQA.swift]\n    dependencies:\n      - target: DossierTap\n    settings:\n      GENERATE_INFOPLIST_FILE: YES\nschemes:\n", 1)
s = s.replace("        DossierTap: all\n", "        DossierTap: all\n    test:\n      targets: [CloseQA]\n", 1)
open("project.yml", "w").write(s)
PY
xcodegen generate
type=$(xcrun simctl list devicetypes | grep -o 'com.apple.CoreSimulator.SimDeviceType.iPhone-1[0-9][^)]*' | grep -v -i 'e$\|mini\|Air' | tail -1)
runtime=$(xcrun simctl list runtimes | grep -o 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9-]*' | tail -1)
echo "device $type runtime $runtime"
udid=$(xcrun simctl create closeqa "$type" "$runtime")
xcrun simctl boot "$udid"
xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$udid" build-for-testing > build.log 2>&1 || { grep -E "error:" build.log | sort -u | head -50; tail -40 build.log; exit 1; }
xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$udid" test-without-building \
  -only-testing:CloseQA/CooldownQA/testSkipAndBack 2>&1 | grep -E "QA |error|passed|failed|Executed" | head -40 || true
closecheck() {
  xcrun simctl io "$udid" recordVideo --codec h264 --force "$1.mp4" &
  rec=$!
  python3 -c 'import time; print(time.time())' > recstart.txt
  sleep 2
  xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$udid" test-without-building \
    -only-testing:CloseQA/CooldownQA/testCloseSlides 2>&1 | tee test-$1.log | grep -E "QA |error|passed|failed|Executed" | head -40 || true
  kill -INT $rec; wait $rec || true
  command -v ffmpeg >/dev/null || brew install ffmpeg >/dev/null 2>&1
  tap=$(grep -o "QA tapping Close at [0-9.]*" test-$1.log | awk '{print $5}')
  offset=$(python3 -c "print(max(0, $tap - $(cat recstart.txt) - 0.25))")
  echo "QA $1 tap offset $offset"
  rm -rf frames; mkdir -p frames
  ffmpeg -loglevel error -ss "$offset" -t 1.2 -i "$1.mp4" -vf "fps=60,scale=120:-1,format=gray" frames/f%04d.pgm
  LABEL="$1" python3 - <<'PY'
import glob, os
def load(p):
    return open(p, 'rb').read().split(b'\n', 3)[3]
files = sorted(glob.glob('frames/*.pgm'))
prev = None
print("QA", os.environ["LABEL"], "frames after tap:")
for i, f in enumerate(files):
    px = load(f)
    if prev is not None and len(px) == len(prev):
        d = sum(abs(a - b) for a, b in zip(px, prev)) / len(px)
        if d > 0.3:
            print(f"QA {os.environ['LABEL']} +{i/60:.3f}s change {d:.2f}")
    prev = px
PY
  ffmpeg -loglevel error -ss "$offset" -t 0.8 -i "$1.mp4" -vf "fps=30,scale=110:-1,tile=8x3" -frames:v 1 -q:v 6 "$1.jpg" || true
  echo "QA SHEET $1 BEGIN"; base64 -i "$1.jpg" | tr -d '\n'; echo; echo "QA SHEET $1 END"
}

echo "QA === after (this branch)"
closecheck after
# Before: the cooldown's Close goes back to the system dismiss, as it was.
sed -i '' 's/@CloseCard private var dismiss/@Environment(\\.dismiss) private var dismiss/' Sources/Cooldown.swift
grep -n "private var dismiss" Sources/Cooldown.swift
xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$udid" build-for-testing > build2.log 2>&1 || { grep -E "error:" build2.log | sort -u | head -50; exit 1; }
echo "QA === before (system dismiss)"
closecheck before
