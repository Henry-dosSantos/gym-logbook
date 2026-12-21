#!/bin/bash
# Landscape and iPhone Duo screenshots, printed into the job log as base64 JPEGs ("QA IMG <name> BEGIN/END").
# Run by the temporary workflow .github/workflows/landqa.yml: REVS="<rev> ..." bash tools/LandQA/run-ci.sh
# The same UI test (tools/LandQA/LandQA.swift) runs on an iPhone 17 Pro and on an iPhone Duo; on the Duo the script
# also takes simctl screenshots of every tab (dossier:// links), which capture the inner screen.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
bundle=com.henrydossantos.dossier.tap
runtime=$(xcrun simctl list runtimes available | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*' | tail -1)
echo "QA runtime $runtime"
xcrun simctl list devicetypes | grep -i -E "duo|iPhone 17" | sed 's/^/QA type /'

emit() {
  for f in "$1"/*.png; do
    [ -f "$f" ] || continue
    j="${f%.png}.jpg"
    sips -Z 1100 -s format jpeg -s formatOptions 55 "$f" --out "$j" > /dev/null 2>&1 || continue
    echo "QA IMG $2-$(basename "$j") BEGIN"; base64 -i "$j" | tr -d '\n'; echo; echo "QA IMG $2-$(basename "$j") END"
  done
}

seed() {
  local udid=$1 data
  data=$(xcrun simctl get_app_container "$udid" "$bundle" data)
  mkdir -p "$data/Documents" "$data/Library/Application Support/Dossier"
  python3 "$root/tools/LaunchTour/make-log.py" "$data/Documents/Dossier log.txt"
  echo '{"onboarded":true,"setupDone":true,"tutorialSeen":true,"beginnerTipsSeen":true}' \
    > "$data/Library/Application Support/Dossier/prefs.json"
}

sim() {  # name type
  local u
  u=$(xcrun simctl create "$1" "$2" "$runtime" 2>/tmp/landqa-create.err) || {
    echo "QA could not create $2 on $runtime: $(cat /tmp/landqa-create.err)" >&2
    for r in $(xcrun simctl list runtimes available | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*'); do
      u=$(xcrun simctl create "$1" "$2" "$r" 2>/dev/null) && { echo "QA made $2 on $r" >&2; break; }
    done
    [ -n "${u:-}" ] || { xcrun simctl list runtimes >&2; return 1; }
  }
  xcrun simctl boot "$u"; xcrun simctl bootstatus "$u" -b > /dev/null 2>&1
  xcrun simctl ui "$u" appearance dark
  xcrun simctl status_bar "$u" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 > /dev/null 2>&1 || true
  echo "$u"
}

for rev in ${REVS:-HEAD}; do
  tag=$(git -C "$root" rev-parse --short "$rev")
  echo "QA ######## sources at $tag"
  tmp="$(mktemp -d)"
  git -C "$root" archive "$rev" ios/DossierCore ios/DossierTap | tar -x -C "$tmp"
  cd "$tmp/ios/DossierTap"
  mkdir -p LandQA && cp "$root/tools/LandQA/LandQA.swift" LandQA/
  python3 - <<'PY'
s = open("project.yml").read()
s = s.replace("\nschemes:\n", "\n  LandQA:\n    type: bundle.ui-testing\n    platform: iOS\n    sources: [LandQA]\n    dependencies:\n      - target: DossierTap\n    settings:\n      base:\n        GENERATE_INFOPLIST_FILE: YES\n        TARGETED_DEVICE_FAMILY: \"1,2\"\nschemes:\n", 1)
s = s.replace("      targets: [LaunchTour]", "      targets: [LaunchTour, LandQA]", 1)
open("project.yml", "w").write(s)
PY
  xcodegen generate > /dev/null || exit 1
  phone=$(sim "landqa-$tag" "iPhone 17 Pro")
  xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$phone" -derivedDataPath "$tmp/dd" \
    build-for-testing > build.log 2>&1 || { grep -E "error:" build.log | sort -u | head -60; tail -40 build.log; exit 1; }
  app=$(find "$tmp/dd/Build/Products" -maxdepth 2 -name Dossier.app -path "*iphonesimulator*" | head -1)
  rm -rf /tmp/landqa/shots; mkdir -p /tmp/landqa/shots
  run_test() {  # udid prefix
    xcrun simctl install "$1" "$app"; seed "$1"
    TEST_RUNNER_QA_PREFIX=$2 xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$1" \
      -derivedDataPath "$tmp/dd" test-without-building -only-testing:LandQA/LandQA/testLandscape 2>&1 \
      | grep -E "QA |error|passed|failed|Executed" | head -60
  }
  run_test "$phone" phone
  xcrun simctl shutdown "$phone" || true

  duo_type=$(xcrun simctl list devicetypes | grep -i "duo" | head -1 | sed -E 's/ \(com\.apple.*//')
  echo "QA duo type '$duo_type'"
  if [ -n "$duo_type" ] && duo=$(sim "landqa-duo-$tag" "$duo_type"); then
    echo "QA duo type $duo_type"
    xcrun simctl help 2>&1 | grep -i -E "fold|hinge|posture" | sed 's/^/QA simctl /'
    run_test "$duo" duo
    # Every tab by link, captured with simctl (the inner screen).
    xcrun simctl terminate "$duo" "$bundle" 2>/dev/null; seed "$duo"
    xcrun simctl launch "$duo" "$bundle" > /dev/null; sleep 15
    i=0
    for t in today history progress settings workout; do
      xcrun simctl openurl "$duo" "dossier://$t"; sleep 3
      xcrun simctl io "$duo" screenshot "/tmp/landqa/shots/duo-io-$i-$t.png" > /dev/null 2>&1; i=$((i+1))
    done
    xcrun simctl shutdown "$duo" || true
  else
    echo "QA no iPhone Duo simulator"
  fi
  emit /tmp/landqa/shots "$tag"
done
