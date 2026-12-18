#!/bin/bash
# Synthetic QA on a disposable simulator. Never touches a real device or real workout data:
# trace.py replaces the log with 180 generated sessions inside a temporary copy of the sources.
#
#   UDID=<fresh iPhone 17 simulator id> tools/SwipeQA/run.sh swipe     # swipe performance traces + metrics
#   UDID=<...> tools/SwipeQA/run.sh phases                              # Phase 2-4 UI regression tests
#   UDID=<...> tools/SwipeQA/run.sh all
#
# Output: tools/SwipeQA/results/<timestamp>/ (xcresult bundles, .trace files, metrics.txt). Not committed.
set -euo pipefail
mode="${1:-all}"
: "${UDID:?set UDID to a disposable simulator id (xcrun simctl create qa 'iPhone 17')}"
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="$root/tools/SwipeQA/results/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
git -C "$root" archive HEAD ios/DossierCore ios/DossierTap | tar -x -C "$tmp"
cd "$tmp/ios/DossierTap"
cp -R "$root/tools/SwipeQA/QA" .
patch -p0 < "$root/tools/SwipeQA/qa.patch"
python3 "$root/tools/SwipeQA/trace.py"
xcodegen generate
run() {
  xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$UDID" -parallel-testing-enabled NO \
    -resultBundlePath "$out/$1.xcresult" "${@:2}" test | tee "$out/$1.log" | tail -n 30
}
if [[ "$mode" == swipe || "$mode" == all ]]; then
  run swipe -only-testing:SwipeQA/Swipe/testSwipe
  data=$(xcrun simctl get_app_container "$UDID" com.henrydossantos.dossier.tap data)
  mkdir -p "$tmp/swipe12"
  cp "$data"/Documents/*.trace "$tmp/swipe12/"
  cp "$data"/Documents/*.trace "$out/"
  (cd "$tmp" && python3 "$root/tools/SwipeQA/swipe_metrics.py") | tee "$out/metrics.txt"
fi
if [[ "$mode" == phases || "$mode" == all ]]; then
  run phases -only-testing:SwipeQA/Phase2 -only-testing:SwipeQA/Phase3 -only-testing:SwipeQA/Phase4 \
    -only-testing:SwipeQA/Missing -only-testing:SwipeQA/Order
fi
echo "Results in $out"
