#!/bin/bash
# Films every number box being typed in (UITests/FinalReview.swift, finalDigits): iPhone SE before and after the fix,
# then iPhone 17 Pro Max after it. One command, on a Mac with Xcode and XcodeGen:
#
#   bash tools/DigitQA/run-mac.sh [OUT]      results in OUT (default ~/digit-films): summary.txt and one sheet per key
#
# Works in its own copy of this commit and with its own simulators, one at a time, and removes both at the end.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="${1:-$HOME/digit-films}"
rm -rf "$out/sheets"; mkdir -p "$out/sheets"
out="$(cd "$out" && pwd)"
: > "$out/summary.txt"
work="$(mktemp -d)"; tree="$work/tree"
git -C "$root" worktree add -q --detach "$tree" HEAD || exit 1
drop_sim() {
  [ -f "$QA_DIR/udid" ] || return 0
  xcrun simctl shutdown "$(cat "$QA_DIR/udid")" 2>/dev/null
  xcrun simctl delete "$(cat "$QA_DIR/udid")" 2>/dev/null
  rm -f "$QA_DIR/udid"
}
export QA_DIR="$work/none"
trap 'drop_sim; git -C "$root" worktree remove --force "$tree"; rm -rf "$work"' EXIT
trap 'exit 130' INT TERM
python3 -m venv "$work/venv" && "$work/venv/bin/pip" install -q numpy av pillow || { echo "no numpy, av or pillow"; exit 1; }
export TOUR_ONLY=final TOUR_PART=digits TOUR_LONG=yes
controls=ios/DossierTap/Sources/Controls.swift
cd "$tree"

film() { # label, look, device
  export QA_DIR="$work/$1" TOUR_LOOK=$2 TOUR_DEVICE="$3"
  echo "$(date +%H:%M) $1: building for $3"
  if ! bash tools/LaunchTour/run-ci.sh build > "$out/$1-build.log" 2>&1; then
    echo "QA $1: BUILD FAILED, see $1-build.log" | tee -a "$out/summary.txt"; drop_sim; return 1
  fi
  echo "$(date +%H:%M) $1: filming"
  rm -rf /tmp/launchtour/shots
  bash tools/LaunchTour/run-ci.sh tour > "$out/$1-tour.log" 2>&1
  { echo "QA $1: $(cat "$QA_DIR/device"), $2"
    grep -hE "QA (BOX|NOT FOUND|CRASH|skipped)|: error:|Executed" "$QA_DIR/test.log" | sort -u
    "$work/venv/bin/python" tools/DigitQA/film.py "$QA_DIR/tour.mp4" "$QA_DIR/rec-start" "$QA_DIR/test.log" \
      "$out/sheets" "$1" 2>&1; } | tee -a "$out/summary.txt"
  for f in /tmp/launchtour/shots/*typed.png; do
    [ -f "$f" ] && sips -Z 1000 -s format jpeg -s formatOptions 45 "$f" --out "$out/sheets/$1-shot-$(basename "$f" .png).jpg" > /dev/null
  done
  drop_sim
}

# The number box before the fix (a84b97e is the file's only change since).
cp "$controls" "$work/after.swift"
git show a84b97e~1:"$controls" > "$controls" || exit 1
film se-before dark "iPhone SE (3rd generation)"
cp "$work/after.swift" "$controls"
film se-after dark "iPhone SE (3rd generation)"
film max-after light "iPhone 17 Pro Max"
echo "Done: $out/summary.txt and $(ls "$out/sheets" | wc -l | tr -d ' ') sheets in $out/sheets"
