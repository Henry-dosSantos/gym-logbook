#!/bin/bash
# The App Store pictures, and a once-over of the app where the launch tour does not go. On a Mac with Xcode:
#
#   bash tools/StoreShots/run.sh phone     iPhone pictures at both sizes App Store Connect asks for
#   bash tools/StoreShots/run.sh watch     Apple Watch pictures, with a paired iPhone simulator
#   bash tools/StoreShots/run.sh duo closed|open   iPhone Duo pictures. The simulator has to be in that pose already (only
#                                          Device Hub can open it). DUO_UDID=<udid> picks it; SKIP_BUILD=1 keeps the
#                                          app the other pose built; earlier pictures stay
#   bash tools/StoreShots/run.sh compat    a new phone that says no to everything, on iOS 26 and on an iPad
#
# Made-up log only (make-log.py). Pictures go to $QA_DIR/shots (default /tmp/storeshots). With PRINT=1 they are also
# printed as base64 between QA IMG lines, for a cloud session that can only read the job log.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
qa="${QA_DIR:-/tmp/storeshots}"
zone=""
bundle=com.henrydossantos.dossier.tap
here="$root/tools/StoreShots"
[ "${1:-}" = duo ] || rm -rf "$qa/shots"; mkdir -p "$qa/shots"
cd "$root/ios/DossierTap"
export TEST_RUNNER_STORE_SHOTS="$qa/shots"

pick() {  # platform, device pattern, [major version]: "<type> <runtime>" of the newest runtime with such a device
  xcrun simctl list runtimes available -j | python3 -c "import json,re,sys
p,n,major=(sys.argv[1:]+[''])[:3]
for r in reversed([r for r in json.load(sys.stdin)['runtimes'] if r.get('platform')==p and r['version'].startswith(major)]):
    for d in reversed(r.get('supportedDeviceTypes',[])):
        if re.search(n,d['name']): print(d['identifier'],r['identifier']); sys.exit()" "$@"
}
sim() {  # name, type, runtime
  xcrun simctl shutdown "$1" 2>/dev/null; xcrun simctl delete "$1" 2>/dev/null
  local u; u=$(xcrun simctl create "$1" "$2" "$3") || return 1
  echo "QA $1: $2 on $3" >&2; echo "$u"
}
boot() {
  xcrun simctl boot "$1" 2>/dev/null; xcrun simctl bootstatus "$1" -b > /dev/null 2>&1
  xcrun simctl ui "$1" appearance dark 2>/dev/null
  local z; z=$(date +%z)   # a full date, or the Lock Screen says January 1
  xcrun simctl status_bar "$1" override --time "$(date +%Y-%m-%d)T09:41:00.000${z:0:3}:${z:3}" --batteryState discharging --batteryLevel 100 --cellularBars 4 \
    --wifiBars 3 --dataNetwork wifi --cellularMode active --operatorName "" 2>/dev/null
}
build() {  # scheme, destination, derived data
  xcodebuild -scheme "$1" -destination "$2" -derivedDataPath "$3" $4 build-for-testing > "$qa/build.log" 2>&1 || {
    grep -E "error:|error :" "$qa/build.log" | sort -u | head -60; tail -20 "$qa/build.log"; exit 1; }
}
seed() {  # udid, app, [--mid|--done|none]
  xcrun simctl terminate "$1" "$bundle" 2>/dev/null; xcrun simctl uninstall "$1" "$bundle" 2>/dev/null
  xcrun simctl install "$1" "$2" || exit 1
  [ "${3:-}" = none ] && return
  ${zone:+env TZ="$zone"} python3 "$here/make-log.py" "$(xcrun simctl get_app_container "$1" "$bundle" data)" ${3:-}
}
run() {  # udid, prefix, test
  echo "QA == $2 $3"
  TEST_RUNNER_STORE_PREFIX="$2" xcodebuild test-without-building -xctestrun "$tests" \
    -destination "platform=iOS Simulator,id=$1" -only-testing:"LaunchTour/StoreShots/$3" > "$qa/$2-$3.log" 2>&1
  grep -E "QA |error:|Executed" "$qa/$2-$3.log" | cut -c1-900 | head -60
  grep -q "QA " "$qa/$2-$3.log" || tail -30 "$qa/$2-$3.log"
}
phone_build() {  # udid
  cp "$here/StoreShots.swift" UITests/
  xcodegen generate > /dev/null || exit 1
  build DossierTap "platform=iOS Simulator,id=$1" "$qa/dd" "-configuration Release"
  app=$(find "$qa/dd/Build/Products" -maxdepth 2 -name Dossier.app -path "*Release-iphonesimulator*" | head -1)
  tests=$(find "$qa/dd/Build/Products" -maxdepth 1 -name '*.xctestrun' | head -1)
}
crashes() {
  find "$HOME/Library/Logs/DiagnosticReports" -name "Dossier*" 2>/dev/null | sed 's/^/QA CRASH REPORT /'
}
print() {  # longest side, or "full"
  [ "${PRINT:-}" = 1 ] || return 0
  local f o
  for f in "$qa"/shots/*.png; do
    [ -f "$f" ] || continue
    o="$f"
    [ "$1" = full ] || { o="${f%.png}.jpg"; sips -Z "$1" -s format jpeg -s formatOptions 60 "$f" --out "$o" > /dev/null 2>&1 || continue; }
    echo "QA IMG $(basename "$o") BEGIN"; base64 -i "$o" | tr -d '\n' | fold -w 8000; echo; echo "QA IMG $(basename "$o") END"
  done
}

phone() {
  local large medium
  large=$(sim store-large $(pick iOS '^iPhone 1[678] Pro Max$')) || exit 1    # 1320 x 2868
  medium=$(sim store-medium $(pick iOS '^iPhone 1[678] Pro$')) || exit 1      # 1206 x 2622
  phone_build "$large"
  for pair in "large $large" "medium $medium"; do
    set -- $pair
    boot "$2"
    seed "$2" "$app"; run "$2" "$1" testStore
    seed "$2" "$app" --done; run "$2" "$1" testDone
    xcrun simctl shutdown "$2"
  done
  crashes; print full
}

duo() {  # closed | open
  local u=${DUO_UDID:-} n
  [ "$1" = closed ] || [ "$1" = open ] || { echo "usage: run.sh duo closed|open"; exit 2; }
  [ -n "$u" ] || u=$(xcrun simctl list devices available | sed -n 's/^ *store-duo (\([0-9A-F-]*\)).*/\1/p' | head -1)
  [ -n "$u" ] || u=$(sim store-duo $(pick iOS 'Duo')) || exit 1
  if [ -n "${SKIP_BUILD:-}" ]; then
    app=$(find "$qa/dd/Build/Products" -maxdepth 2 -name Dossier.app -path "*Release-iphonesimulator*" | head -1)
    tests=$(find "$qa/dd/Build/Products" -maxdepth 1 -name '*.xctestrun' | head -1)
  else
    phone_build "$u"
  fi
  # 9 AM something in the app, whatever the time is on this Mac.
  n=$(( 10#$(date -u +%H) - 9 )); [ $n -le 12 ] || n=$(( n - 24 ))
  [ $n -ge 0 ] && zone="Etc/GMT+$n" || zone="Etc/GMT$n"
  export TEST_RUNNER_STORE_TZ="$zone"
  [ "$1" = closed ] || export TEST_RUNNER_STORE_SCREEN=largest
  boot "$u"
  seed "$u" "$app"; run "$u" "duo-$1" testDuo
  seed "$u" "$app" --done; run "$u" "duo-$1" testDone
  sips -g pixelWidth -g pixelHeight "$qa/shots/duo-$1-"*.png | sed 's/^/QA /'
  crashes
}

compat() {
  local old ipad
  if [ -z "$(pick iOS '^iPhone 1[67]$' 26)" ]; then
    echo "QA no iOS 26 simulator here, downloading it"
    xcodebuild -downloadPlatform iOS -buildVersion 26.4 2>&1 | tail -2
    [ -n "$(pick iOS '^iPhone 1[67]$' 26)" ] || xcodebuild -downloadPlatform iOS -buildVersion 26.0 2>&1 | tail -2
  fi
  xcrun simctl list runtimes | sed 's/^/QA   /'
  ipad=$(sim compat-ipad $(pick iOS '^iPad Air 11|^iPad Pro 11')) || exit 1
  phone_build "$ipad"
  boot "$ipad"
  seed "$ipad" "$app" none; run "$ipad" ipad testFresh
  seed "$ipad" "$app"; run "$ipad" ipad testStore
  xcrun simctl shutdown "$ipad"
  set -- $(pick iOS '^iPhone 1[67]$' 26)
  if [ $# = 2 ] && old=$(sim compat-ios26 "$1" "$2"); then
    boot "$old"
    seed "$old" "$app" none; run "$old" ios26 testFresh
    seed "$old" "$app"; run "$old" ios26 testStore
    seed "$old" "$app" --done; run "$old" ios26 testDone
  else
    echo "QA FAIL ios26: no iOS 26 simulator could be made"
  fi
  crashes; print 900
}

watch() {
  local phone watch
  mkdir -p WatchShots; cp "$here/WatchShots.swift" WatchShots/
  # The watch test target goes into a copy of the spec, so project.yml itself is never changed.
  python3 - <<'PY'
s = open("project.yml").read()
s = s.replace("\nschemes:\n", """
  WatchShots:
    type: bundle.ui-testing
    platform: watchOS
    sources: [WatchShots]
    dependencies:
      - target: DossierWatch
    settings:
      base:
        GENERATE_INFOPLIST_FILE: YES
        PRODUCT_BUNDLE_IDENTIFIER: com.henrydossantos.dossier.tap.watchshots
        TARGETED_DEVICE_FAMILY: "4"
schemes:
  WatchShots:
    build:
      targets:
        DossierWatch: all
    test:
      targets: [WatchShots]
""", 1)
open("project-storeshots.yml", "w").write(s)
PY
  xcodegen generate --spec project-storeshots.yml > /dev/null || exit 1
  [ -n "$(pick watchOS '46mm')" ] || xcodebuild -downloadPlatform watchOS 2>&1 | tail -2
  phone=$(sim store-phone $(pick iOS '^iPhone 1[78] Pro$')) || exit 1
  watch=$(sim store-watch $(pick watchOS 'Series 1[012].*46mm')) || exit 1   # 416 x 496
  xcrun simctl pair "$watch" "$phone"
  boot "$phone"; boot "$watch"
  build DossierTap "platform=iOS Simulator,id=$phone" "$qa/dd" ""
  app=$(find "$qa/dd/Build/Products" -maxdepth 2 -name Dossier.app -path "*iphonesimulator*" | head -1)
  build WatchShots "platform=watchOS Simulator,id=$watch" "$qa/ddw" ""
  seed "$phone" "$app" --mid
  xcrun simctl install "$watch" "$app/Watch/Dossier.app"
  xcrun simctl launch "$phone" "$bundle"; sleep 45
  xcrun simctl io "$phone" screenshot "$qa/shots/watch-the-phone.png" > /dev/null 2>&1
  xcodebuild -scheme WatchShots -destination "platform=watchOS Simulator,id=$watch" -derivedDataPath "$qa/ddw" \
    test-without-building > "$qa/watch.log" 2>&1
  grep -E "QA |error:|Executed" "$qa/watch.log" | cut -c1-600 | head -40
  grep -q "QA " "$qa/watch.log" || tail -30 "$qa/watch.log"
  uptime | sed 's/^/QA load /'
  tail -4 "$(xcrun simctl get_app_container "$phone" "$bundle" data)/Documents/Dossier log.txt" | sed 's/^/QA log| /'
  crashes; print full
}

case "${1:-}" in
  phone|watch|compat) "$1" ;;
  duo) duo "${2:-}" ;;
  *) echo "usage: run.sh phone|watch|duo closed|duo open|compat"; exit 2 ;;
esac
