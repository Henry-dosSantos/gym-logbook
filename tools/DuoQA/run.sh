#!/bin/bash
# iPhone Duo screenshots on a Mac with Xcode 27.1 or later (the Duo simulator):
#
#   bash tools/DuoQA/run.sh build            builds this checkout for the Duo simulator (adds the DuoQA UI test)
#   bash tools/DuoQA/run.sh shots <prefix>   seeds the made-up log, runs the UI test, saves <prefix>-NN-name.png
#   bash tools/DuoQA/run.sh links <prefix>   every tab by dossier:// link, captured with simctl (each display)
#
# The pose (closed, open, turned) is whatever the simulator is in: set it in Device Hub first. Work files go to
# $QA_DIR (default /tmp/duoqa), pictures to $QA_DIR/shots. Not run by CI.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
qa="${QA_DIR:-/tmp/duoqa}"
bundle=com.henrydossantos.dossier.tap
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
mkdir -p "$qa/shots"

duo() {
  if [ -s "$qa/udid" ] && xcrun simctl list devices | grep -q "$(cat "$qa/udid")"; then cat "$qa/udid"; return 0; fi
  local runtime type u
  runtime=$(xcrun simctl list runtimes available | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*' | tail -1)
  type=$(xcrun simctl list devicetypes | grep -i "duo" | head -1 | sed -E 's/ \(com\.apple.*//')
  [ -n "$type" ] || { echo "QA no iPhone Duo device type in this Xcode" >&2; return 1; }
  u=$(xcrun simctl create "duoqa" "$type" "$runtime") || return 1
  echo "$u" > "$qa/udid"; echo "$u"
}

boot() {
  local u=$1
  xcrun simctl boot "$u" 2>/dev/null || true
  xcrun simctl bootstatus "$u" -b > /dev/null 2>&1 || true
  xcrun simctl ui "$u" appearance "${QA_LOOK:-dark}" || true
  xcrun simctl status_bar "$u" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 > /dev/null 2>&1 || true
}

seed() {
  local u=$1 data
  xcrun simctl terminate "$u" "$bundle" 2>/dev/null || true
  data=$(xcrun simctl get_app_container "$u" "$bundle" data)
  mkdir -p "$data/Documents" "$data/Library/Application Support/Dossier"
  rm -f "$data/Library/Application Support/Dossier/"*.json
  python3 "$root/tools/LaunchTour/make-log.py" "$data/Documents/Dossier log.txt"
  echo '{"onboarded":true,"setupDone":true,"tutorialSeen":true,"beginnerTipsSeen":true}' \
    > "$data/Library/Application Support/Dossier/prefs.json"
}

build() {
  local u; u=$(duo) || return 1
  cd "$root/ios/DossierTap"
  mkdir -p DuoQA && cp "$root/tools/DuoQA/DuoQA.swift" DuoQA/
  # The UI test target goes into a copy of the spec, so project.yml itself is never changed.
  python3 - <<'PY'
s = open("project.yml").read()
s = s.replace("\nschemes:\n", "\n  DuoQA:\n    type: bundle.ui-testing\n    platform: iOS\n    sources: [DuoQA]\n    dependencies:\n      - target: DossierTap\n    settings:\n      base:\n        GENERATE_INFOPLIST_FILE: YES\n        PRODUCT_BUNDLE_IDENTIFIER: com.henrydossantos.dossier.tap.duoqa\n        TARGETED_DEVICE_FAMILY: \"1,2\"\nschemes:\n", 1)
s = s.replace("      targets: [LaunchTour]", "      targets: [LaunchTour, DuoQA]", 1)
open("project-duoqa.yml", "w").write(s)
PY
  xcodegen generate --spec project-duoqa.yml > /dev/null || return 1
  xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$u" -derivedDataPath "$qa/dd" \
    build-for-testing > "$qa/build.log" 2>&1 || {
      grep -E "error:|error :" "$qa/build.log" | sort -u | head -n 60; tail -n 30 "$qa/build.log"; return 1; }
  tail -n 2 "$qa/build.log"
  find "$qa/dd/Build/Products" -maxdepth 2 -name Dossier.app -path "*iphonesimulator*" | head -1 > "$qa/app"
  boot "$u"
  xcrun simctl install "$u" "$(cat "$qa/app")"
}

shots() {
  local u; u=$(duo) || return 1
  boot "$u"; seed "$u"
  cd "$root/ios/DossierTap"
  TEST_RUNNER_QA_PREFIX="${1:-duo}" TEST_RUNNER_QA_SHOTS="$qa/shots" \
  xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$u" -derivedDataPath "$qa/dd" \
    test-without-building -only-testing:DuoQA/DuoQA/testShots > "$qa/test.log" 2>&1
  grep -E "QA |error:|passed|failed|Executed" "$qa/test.log" | cut -c1-260 | head -n 120
}

links() {
  local u i=0; u=$(duo) || return 1
  boot "$u"; seed "$u"
  xcrun simctl launch "$u" "$bundle" > /dev/null; sleep 12
  xcrun simctl io "$u" enumerate 2>/dev/null | grep -i -E "display|screen|class|size|power" | sed 's/^/QA io /' | head -n 60
  for t in today history progress settings start; do
    xcrun simctl openurl "$u" "dossier://$t"; sleep 3
    for d in $(xcrun simctl io "$u" enumerate 2>/dev/null | grep -oE 'Display class: *[0-9]+|display=[0-9a-z-]+' | grep -oE '[0-9a-z-]+$' | sort -u); do
      xcrun simctl io "$u" screenshot --display="$d" "$qa/shots/${1:-duo}-link-$i-$t-display$d.png" > /dev/null 2>&1
    done
    xcrun simctl io "$u" screenshot "$qa/shots/${1:-duo}-link-$i-$t.png" > /dev/null 2>&1
    i=$((i+1))
  done
  ls "$qa/shots" | sed 's/^/QA file /'
}

case "${1:-}" in
  build) build ;;
  shots) shots "${2:-duo}" ;;
  links) links "${2:-duo}" ;;
  *) echo "usage: run.sh build | shots <prefix> | links <prefix>"; exit 2 ;;
esac
