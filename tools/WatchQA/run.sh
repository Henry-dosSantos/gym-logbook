#!/bin/bash
# Apple Watch screenshots on a Mac: every logging screen on every watch size, with made-up states (no phone, no
# pairing). The Debug watch app draws the state named in WATCH_QA (Watch/App/PhoneLink.swift).
#
#   bash tools/WatchQA/run.sh            builds the watch app, then shoots every state on every size
#   SIZES="46mm" bash tools/WatchQA/run.sh
#
# Pictures go to $QA_DIR/shots (default /tmp/watchqa) as <size>-<state>.png. Not run by CI.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
qa="${QA_DIR:-/tmp/watchqa}"
bundle=com.henrydossantos.dossier.tap.watchkitapp
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/Developer/tools/xcodegen/bin:$HOME/bin/xcodegen-dist/bin:$PATH"
mkdir -p "$qa/shots"
cd "$root/ios/DossierTap"

xcodegen generate > /dev/null || exit 1
xcodebuild -project DossierTap.xcodeproj -target DossierWatch -configuration Debug -sdk watchsimulator \
  CODE_SIGNING_ALLOWED=NO SYMROOT="$qa/build" build > "$qa/build.log" 2>&1 || {
    grep -E "error:|error :" "$qa/build.log" | sort -u | head -n 60; tail -n 30 "$qa/build.log"; exit 1; }
app=$(find "$qa/build" -maxdepth 2 -name "Dossier.app" -path "*watchsimulator*" | head -1)
[ -n "$app" ] || { echo "QA no watch app in $qa/build"; exit 1; }
echo "QA built $app"

runtime=$(xcrun simctl list runtimes available | grep -oE 'com.apple.CoreSimulator.SimRuntime.watchOS-[0-9]+(-[0-9]+)*' | tail -1)
[ -n "$runtime" ] || { echo "QA no watchOS simulator runtime installed"; exit 1; }
echo "QA runtime $runtime"
states="${STATES:-one,waiting one,long,waiting both,waiting rest,waiting held,waiting idle,waiting one one,long one,noweight one,failure one,nophone both both,long both,max rest rest,long rest,max rest,warmup rest,next rest,held rest,nophone idle idle,nophone cardio push push,long push,nophone push,starting off off,long done done,long activity}"
# One device type per case size, smallest to largest, newest model of each size.
for size in ${SIZES:-40mm 41mm 42mm 44mm 45mm 46mm 49mm}; do
  # The newest watch of that size the runtime supports (listed newest first; older models do not install).
  type=$(xcrun simctl list runtimes available -j | python3 -c "import json,sys
rt,size=sys.argv[1],sys.argv[2]
r=[r for r in json.load(sys.stdin)['runtimes'] if r['identifier']==rt][0]
ok=[d['name'] for d in r.get('supportedDeviceTypes',[]) if 'Watch' in d['name'] and size in d['name']]
print(ok[0] if ok else '')" "$runtime" "$size")
  [ -n "$type" ] || { echo "QA no $size watch type"; continue; }
  u=$(xcrun simctl create "watchqa-$size" "$type" "$runtime" 2>/dev/null) || { echo "QA cannot create $type on $runtime"; continue; }
  xcrun simctl boot "$u"; xcrun simctl bootstatus "$u" -b > /dev/null 2>&1
  xcrun simctl install "$u" "$app"
  for state in $states; do
    xcrun simctl terminate "$u" "$bundle" > /dev/null 2>&1
    SIMCTL_CHILD_WATCH_QA="$state" xcrun simctl launch "$u" "$bundle" > /dev/null || { echo "QA launch failed $size $state"; continue; }
    sleep 4
    xcrun simctl io "$u" screenshot --mask=black "$qa/shots/$size-$(echo "$state" | tr ',' '-').png" > /dev/null 2>&1
  done
  # MOVES=1: Start, the workout coming up, the day changing under it, and the phone going out of reach, as films.
  for state in ${MOVES:+push,start push,off push,away}; do
    xcrun simctl terminate "$u" "$bundle" > /dev/null 2>&1; rm -f "$qa/rec.err"
    xcrun simctl io "$u" recordVideo --codec h264 --force "$qa/shots/$size-$(echo "$state" | tr ',' '-').mp4" 2> "$qa/rec.err" & rec=$!
    for _ in $(seq 1 100); do grep -q "Recording started" "$qa/rec.err" && break; sleep 0.1; done
    SIMCTL_CHILD_WATCH_QA="$state,moves" xcrun simctl launch "$u" "$bundle" > /dev/null
    sleep 11; kill -INT $rec; wait $rec 2>/dev/null
  done
  echo "QA shot $type"
  xcrun simctl shutdown "$u"; xcrun simctl delete "$u"
done
ls "$qa/shots" | sed 's/^/QA file /'
