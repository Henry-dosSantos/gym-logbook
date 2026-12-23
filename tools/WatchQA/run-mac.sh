#!/bin/bash
# Sets logged on the Watch while the iPhone is off, on a paired pair of simulators, then pictures of the Watch screens
# on the smallest and largest Watch. One command, on a Mac with Xcode, XcodeGen and a watchOS simulator runtime:
#
#   bash tools/WatchQA/run-mac.sh [OUT]      results in OUT (default ~/watch-sets): summary.txt, logs.gz, shots/*.jpg
#
# Works in its own copy of this commit and removes it and its simulators at the end. Made-up log only. Never downloads
# a simulator runtime.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="${1:-$HOME/watch-sets}"
mkdir -p "$out/shots"; out="$(cd "$out" && pwd)"; rm -f "$out"/shots/*.jpg "$out"/summary.txt "$out"/*.log.gz
say() { echo "$(date +%H:%M) $*" | tee -a "$out/summary.txt"; }
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/Developer/tools/xcodegen/bin:$HOME/bin/xcodegen-dist/bin:$PATH"
command -v xcodegen > /dev/null || { say "STOPPED: no xcodegen here"; exit 1; }
xcrun simctl list runtimes available | grep -q watchOS || { say "STOPPED: no watchOS simulator runtime here"; exit 1; }

work="$(mktemp -d)"; tree="$work/tree"
git -C "$root" worktree add -q --detach "$tree" HEAD || exit 1
tidy() {
  xcrun simctl list devices | grep -E "^ +(pairqa-(phone|watch)|watchqa-(40|49)mm) \(" | grep -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}' \
    | while read -r u; do xcrun simctl shutdown "$u"; xcrun simctl delete "$u"; done 2> /dev/null
}
trap 'tidy; git -C "$root" worktree remove --force "$tree"; rm -rf "$work"' EXIT
trap 'exit 130' INT TERM
cd "$tree"

say "$(git rev-parse --short HEAD): real taps on a paired Watch and iPhone"
QA_DIR="$work/pair" QA_ONLY=none PAIR_TESTS="testFlow testAway testBack" bash tools/WatchQA/pair.sh > "$work/pair.log" 2>&1 \
  || say "BUILD FAILED"
grep -E "error:|QA (PASS|FAIL|CRASH|==|log\||sets in|the iPhone|settled|watch, just|watch: held|no )|Executed" "$work/pair.log" \
  | cut -c1-260 | tee -a "$out/summary.txt"
say "Watch pictures"
QA_DIR="$work/look" SIZES="40mm 49mm" bash tools/WatchQA/run.sh > "$work/look.log" 2>&1 || say "PICTURES FAILED"
grep -E "error:|QA (no|cannot|launch|shot)" "$work/look.log" | cut -c1-260 | tee -a "$out/summary.txt"
for f in "$work"/pair/shots/*.png "$work"/look/shots/*.png; do
  [ -f "$f" ] && sips -Z 500 -s format jpeg -s formatOptions 70 "$f" --out "$out/shots/$(basename "${f%.png}").jpg" > /dev/null 2>&1
done
for f in pair look; do gzip -c "$work/$f.log" > "$out/$f.log.gz"; done
say "done, $(ls "$out/shots" | wc -l | tr -d ' ') pictures"
