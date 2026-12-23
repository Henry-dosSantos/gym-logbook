#!/bin/bash
# Films the whole final tour (UITests/FinalReview.swift) for the moves that replaced the fades, on three phones, one
# build and one simulator at a time. One command, on a Mac with Xcode and XcodeGen:
#
#   bash tools/MovesQA/run-mac.sh [OUT]      results in OUT (default ~/moves-films): summary.txt and one log per part
#
# The film strips are inside the logs. Works in its own copy of this commit and removes it and its simulators at the end.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="${1:-$HOME/moves-films}"
mkdir -p "$out"; out="$(cd "$out" && pwd)"; rm -f "$out"/*.log.gz "$out"/build.log "$out"/summary.txt
work="$(mktemp -d)"; tree="$work/tree"
git -C "$root" worktree add -q --detach "$tree" HEAD || exit 1
export QA_DIR="$work/qa"; mkdir -p "$QA_DIR"
drop_sim() {
  [ -f "$QA_DIR/udid" ] || return 0
  xcrun simctl shutdown "$(cat "$QA_DIR/udid")" 2>/dev/null
  xcrun simctl delete "$(cat "$QA_DIR/udid")" 2>/dev/null
  rm -f "$QA_DIR/udid"
}
trap 'drop_sim; git -C "$root" worktree remove --force "$tree"; rm -rf "$work"' EXIT
trap 'exit 130' INT TERM
export TOUR_LONG=yes TOUR_ONLY=final TOUR_FILM=.
cd "$tree"
# Xcode 26 does not know a few iOS 27 lines (Duo crease, a widget size): taken out of this copy.
[[ "$(xcodebuild -version)" == "Xcode 26"* ]] && { python3 tools/MovesQA/sdk26.py || exit 1; }
say() { echo "$(date +%H:%M) $*" | tee -a "$out/summary.txt"; }

say "building $(git rev-parse --short HEAD)"
bash tools/LaunchTour/run-ci.sh build > "$out/build.log" 2>&1 || {
  say "BUILD FAILED"; grep "error:" "$out/build.log" | sort -u | tee -a "$out/summary.txt"; exit 1; }

films() { # label, look, device, parts
  local label=$1 device=$3 runtime; export TOUR_LOOK=$2; shift 3
  # MOVES_ONLY="se-dark": one of the phones only.
  [ -z "${MOVES_ONLY:-}" ] || [[ " $MOVES_ONLY " == *" $label "* ]] || return 0
  drop_sim
  runtime=$(xcrun simctl list runtimes available | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*' | tail -1)
  xcrun simctl create moves "$device" "$runtime" > "$QA_DIR/udid" 2>/dev/null ||
    xcrun simctl create moves "${device/18/17}" "$runtime" > "$QA_DIR/udid" || { say "$label: no simulator for $device"; rm -f "$QA_DIR/udid"; return 1; }
  echo "$device" > "$QA_DIR/device"
  for part in "$@"; do
    say "$label $part: filming"
    { echo "QA PART $part"
      if [ "$part" = walk ]; then bash tools/LaunchTour/run-ci.sh walk
      else TOUR_PART=$part bash tools/LaunchTour/run-ci.sh tour; TOUR_PART=$part bash tools/LaunchTour/run-ci.sh motion; fi
    } > "$out/$label-$part.log" 2>&1
    grep -E "NOT FOUND|QA CRASH|FAIL|Executed|: error:" "$out/$label-$part.log" | cut -c1-200 | sort -u | head -40 | tee -a "$out/summary.txt"
    gzip -f "$out/$label-$part.log"
  done
}

films se-dark dark "iPhone SE (3rd generation)" workout settings
films max-light light "iPhone 18 Pro Max" rows extras history
films se-light light "iPhone SE (3rd generation)" progress turns walk
say "done"
