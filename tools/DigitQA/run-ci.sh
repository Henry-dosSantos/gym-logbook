#!/bin/bash
# Films every number box being typed in (UITests/FinalReview.swift, finalDigits) before and after the fix.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root"
controls=ios/DossierTap/Sources/Controls.swift
cp $controls /tmp/after.swift
python3 -m venv /tmp/venv && /tmp/venv/bin/pip install -q numpy av pillow
export TOUR_ONLY=final TOUR_PART=digits TOUR_LONG=yes
film() { # label look
  TOUR_LOOK=$2 bash tools/LaunchTour/run-ci.sh tour > "/tmp/$1.out" 2>&1
  grep -E "QA (BOX|NOT FOUND|DUMP|CRASH|skipped)|error:|Executed" "/tmp/$1.out" | head -60
  /tmp/venv/bin/python tools/DigitQA/film.py "$QA_DIR/tour.mp4" "$QA_DIR/rec-start" "$QA_DIR/test.log" "$QA_DIR/sheets" "$1"
  for f in $(ls "$QA_DIR"/sheets/$1-[a-z]*-[0-9][0-9]-*.jpg | grep -E "/$1-(weight|reps|set|rest|goal|plan)-"); do
    echo "QA IMG $(basename "$f") BEGIN"; base64 -i "$f" | tr -d '\n'; echo; echo "QA IMG $(basename "$f") END"
  done
  for f in /tmp/launchtour/shots/*typed.png; do
    [ -f "$f" ] || continue
    sips -Z 1000 -s format jpeg -s formatOptions 45 "$f" --out /tmp/s.jpg > /dev/null
    echo "QA IMG $1-$(basename "$f" .png).jpg BEGIN"; base64 -i /tmp/s.jpg | tr -d '\n'; echo; echo "QA IMG $1-$(basename "$f" .png).jpg END"
  done
}
git show 6b8dd84:$controls > $controls
export QA_DIR=/tmp/qa-before; bash tools/LaunchTour/run-ci.sh build && film before dark
xcrun simctl shutdown all
cp /tmp/after.swift $controls
export QA_DIR=/tmp/qa-after; bash tools/LaunchTour/run-ci.sh build && { film after dark; film after-light light; }
