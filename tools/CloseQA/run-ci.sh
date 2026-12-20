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
[ -n "${SKIP_BUTTONS:-}" ] || xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$udid" test-without-building \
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
  rm -rf frames; mkdir -p frames
  ffmpeg -loglevel error -i "$1.mp4" -vf "fps=60,scale=120:-1,format=gray" frames/f%05d.pgm || true
  LABEL="$1" python3 - <<'PY' || true
import glob, os
label = os.environ["LABEL"]
def load(p):
    return open(p, 'rb').read().split(b'\n', 3)[3]
files = sorted(glob.glob('frames/*.pgm'))
prev, changes = None, []
for i, f in enumerate(files):
    px = load(f)
    if prev is not None and len(px) == len(prev):
        changes.append((i, sum(abs(a - b) for a, b in zip(px, prev)) / len(px)))
    prev = px
# Bursts of change: frames that move, joined across gaps under 6 frames.
bursts, cur = [], None
for i, d in changes:
    if d <= 0.3: continue
    if cur and i - cur[1] <= 6:
        cur[1] = i; cur[2].append(round(d, 1))
    else:
        cur = [i, i, [round(d, 1)]]; bursts.append(cur)
print(f"QA {label}: {len(files)} frames, {len(bursts)} bursts")
for a, b, ds in bursts:
    print(f"QA {label} burst at {a/60:.2f}s lasting {(b - a + 1)/60:.3f}s over {len(ds)} moving frames: {ds[:40]}")
# Second to last burst is the close (the last is the app quitting): sheet starts just before it.
pick = bursts[-2] if len(bursts) >= 2 else (bursts[-1] if bursts else [0, 0, []])
open('start.txt', 'w').write(f"{max(0, pick[0] - 4) / 60:.3f}")
PY
  ffmpeg -loglevel error -ss "$(cat start.txt)" -i "$1.mp4" -vf "fps=60,scale=110:-1,tile=8x3" -frames:v 1 -q:v 6 "$1.jpg" || true
  echo "QA SHEET $1 BEGIN"; base64 -i "$1.jpg" | tr -d '\n' || true; echo; echo "QA SHEET $1 END"
}

echo "QA === after (this branch)"
closecheck after
# Before: the cooldown's Close goes back to the system dismiss, as it was.
sed -i '' 's/@CloseCard private var dismiss/@Environment(\\.dismiss) private var dismiss/' Sources/Cooldown.swift
grep -n "private var dismiss" Sources/Cooldown.swift
xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$udid" build-for-testing > build2.log 2>&1 || { grep -E "error:" build2.log | sort -u | head -50; exit 1; }
echo "QA === before (system dismiss)"
closecheck before
