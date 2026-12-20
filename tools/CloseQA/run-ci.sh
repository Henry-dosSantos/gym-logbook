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
xcrun simctl io "$udid" recordVideo --codec h264 --force close.mp4 &
rec=$!
sleep 2
xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$udid" test-without-building \
  -only-testing:CloseQA/CooldownQA/testCloseSlides 2>&1 | grep -E "QA |error|passed|failed|Executed" | head -40 || true
kill -INT $rec; wait $rec || true
command -v ffmpeg >/dev/null || brew install ffmpeg >/dev/null 2>&1
mkdir -p frames
ffmpeg -loglevel error -i close.mp4 -vf "fps=60,scale=120:-1,format=gray" frames/f%04d.pgm
python3 - <<'PY'
import glob
def load(p):
    d = open(p, 'rb').read()
    parts = d.split(b'\n', 3)
    return parts[3]
files = sorted(glob.glob('frames/*.pgm'))
prev = None
rows = []
for i, f in enumerate(files):
    px = load(f)
    if prev is not None and len(px) == len(prev):
        diff = sum(abs(a - b) for a, b in zip(px, prev)) / len(px)
        rows.append((i, diff))
    prev = px
moving = [(i, d) for i, d in rows if d > 0.4]
print("QA frames", len(files), "changed frames", len(moving))
for i, d in moving:
    print(f"QA frame {i} ({i/60:.3f}s) change {d:.2f}")
# The last burst of change is the close: start the sheet just before it.
start = 0
if moving:
    last = moving[-1][0]
    first = last
    for i, d in reversed(moving):
        if first - i > 20: break
        first = i
    start = max(0, first - 3) / 60
open('start.txt', 'w').write(f"{start:.3f}")
PY
# A contact sheet of the frames around the biggest changes, base64 in the log.
ffmpeg -loglevel error -ss "$(cat start.txt)" -i close.mp4 -vf "fps=60,scale=110:-1,tile=8x3" -frames:v 1 -q:v 6 sheet.jpg || true
echo "QA SHEET BEGIN"; base64 -i sheet.jpg | tr -d '\n'; echo; echo "QA SHEET END"
