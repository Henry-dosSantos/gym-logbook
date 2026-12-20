#!/bin/bash
# Simulator check for page slides (fast flicks between tabs). Was run from a temporary CI workflow for the skipped-slide
# fix (xcode-27 runner): REVS="<rev> HEAD" TESTS="testFast testRest testWorkout" bash tools/PageQA/run-ci.sh. Works on a
# throwaway copy and prints the probe's per-slide lines (frames moved, largest single-frame step) to the log.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
for rev in ${REVS:-HEAD}; do
echo "QA ######## sources at $rev"
tmp="$(mktemp -d)"
git -C "$root" archive "$rev" ios/DossierCore ios/DossierTap | tar -x -C "$tmp"
cd "$tmp/ios/DossierTap"
mkdir -p PageQA && cp "$root/tools/PageQA/PageQA.swift" PageQA/
python3 "$root/tools/PageQA/inject.py"
python3 - <<'PY'
s = open("project.yml").read()
s = s.replace("\nschemes:\n", "\n  PageQA:\n    type: bundle.ui-testing\n    platform: iOS\n    sources: [PageQA]\n    dependencies:\n      - target: DossierTap\n    settings:\n      GENERATE_INFOPLIST_FILE: YES\nschemes:\n", 1)
s = s.replace("        DossierTap: all\n", "        DossierTap: all\n    test:\n      targets: [PageQA]\n", 1)
open("project.yml", "w").write(s)
PY
xcodegen generate
type=$(xcrun simctl list devicetypes | grep -o 'com.apple.CoreSimulator.SimDeviceType.iPhone-1[0-9][^)]*' | grep -v -i 'e$\|mini\|Air' | tail -1)
runtime=$(xcrun simctl list runtimes | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*' | tail -1)
echo "device $type runtime $runtime"
udid=$(xcrun simctl create "pageqa-$rev" "$type" "$runtime")
xcrun simctl boot "$udid"
xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$udid" build-for-testing > build.log 2>&1 || { grep -E "error:" build.log | sort -u | head -50; tail -40 build.log; exit 1; }
for t in ${TESTS:-testRest testWorkout}; do
  xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$udid" test-without-building \
    -only-testing:PageQA/PageQA/$t 2>&1 | grep -E "QA |error|passed|failed|Executed" | head -40 || true
  data=$(xcrun simctl get_app_container "$udid" com.henrydossantos.dossier.tap data)
  echo "QA ===== $t probe"
  cat "$data/Documents/pageqa.log" || echo "QA no probe log"
  rm -f "$data/Documents/pageqa.log"
done
xcrun simctl shutdown "$udid" || true
done
