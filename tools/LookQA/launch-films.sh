#!/bin/bash
# The opening filmed at real speed, a cold launch each, on the smallest and largest iPhone and a closed iPhone Duo:
#
#   bash tools/LookQA/launch-films.sh            FILMS="se:dark max:light" picks which
#
# dark, light and reduced (Reduce Motion) open on Today with a workout to start; finished on Today with one done today;
# class on Today with a class to log; running inside a workout; setup on an app that was never opened.
#
# For each: open-<name>.mp4 (60 frames a second, cut to the opening) and open-<name>.jpg (its frames side by side) in
# $QA_DIR/shots, and both in base64 in the output.
# SLOW=10 plays the opening ten times slower and speeds the film up again: every frame of it even on a Mac too slow to
# draw them in time. That shows how it looks, never whether it keeps up.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
qa="${QA_DIR:-/tmp/lookqa}"
bundle=com.henrydossantos.dossier.tap
films="${FILMS:-max:dark max:light se:dark se:light se:reduced duo:dark}"
mkdir -p "$qa/shots"
cd "$root/ios/DossierTap"
slow="${SLOW:-1}"
if [ "$slow" != 1 ]; then  # only in this checkout
  grep -q "linear(duration: OpeningMoment.end)" Sources/IntroView.swift || { echo "QA cannot slow the opening down"; exit 1; }
  sed -i '' "s/linear(duration: OpeningMoment.end)/linear(duration: OpeningMoment.end * $slow)/" Sources/IntroView.swift
fi
echo "QA cores $(sysctl -n hw.ncpu) $(xcodebuild -version | tr '\n' ' ')"
xcodegen generate > /dev/null || exit 1
xcodebuild -scheme DossierTap -configuration Release -destination "generic/platform=iOS Simulator" \
  -derivedDataPath "$qa/dd" CODE_SIGNING_ALLOWED=NO build > "$qa/build.log" 2>&1 || {
    grep -E "error:|error :" "$qa/build.log" | sort -u | head -n 60; tail -n 30 "$qa/build.log"; exit 1; }
grep -E "warning:" "$qa/build.log" | grep IntroView | sort -u
app=$(find "$qa/dd/Build/Products" -maxdepth 2 -name Dossier.app -path "*Release-iphonesimulator*" | head -1)
echo "QA built $app $(date +%T)"
python3 -m venv "$qa/venv" > /dev/null && "$qa/venv/bin/pip" install -q numpy av pillow > /dev/null || exit 1

make_sim() {
  local want type runtime udid
  case $1 in se) want="iPhone SE (3rd generation)|iPhone 17e";; max) want="iPhone 18 Pro Max|iPhone 17 Pro Max";; duo) want="iPhone Duo";; esac
  IFS='|' read -ra want <<< "$want"
  for type in "${want[@]}"; do
    # The Duo has a runtime of its own, which refuses every other iPhone. simctl says so on its normal output.
    for runtime in $(xcrun simctl list runtimes available | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[^ ]+' | sort -rV); do
      udid=$(xcrun simctl create "film-$1" "$type" "$runtime" 2> /dev/null | grep -xE '[0-9A-F-]{36}' | tail -1)
      [ -n "$udid" ] && { echo "QA $1: $type $runtime $udid" >&2; echo "$udid"; return 0; }
    done
  done
  return 1
}

last=
for film in $films; do
  dev=${film%%:*}; mode=${film#*:}; look=dark; [ "$mode" = light ] && look=light
  if [ "$dev" != "$last" ]; then
    [ -n "$last" ] && [ -n "$u" ] && xcrun simctl shutdown "$u"
    last=$dev
    u=$(make_sim "$dev") || { echo "QA no simulator for $dev"; u=; continue; }
    xcrun simctl boot "$u"; xcrun simctl bootstatus "$u" -b > /dev/null 2>&1
    xcrun simctl status_bar "$u" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4
    sleep 60  # a fresh simulator is busy with its own first run
  fi
  [ -n "$u" ] || continue
  xcrun simctl ui "$u" appearance $look
  xcrun simctl spawn "$u" defaults write com.apple.Accessibility ReduceMotionEnabled -int $([ "$mode" = reduced ] && echo 1 || echo 0)
  xcrun simctl uninstall "$u" "$bundle" 2> /dev/null; xcrun simctl install "$u" "$app"
  data=$(xcrun simctl get_app_container "$u" "$bundle" data)
  [ -d "$data" ] || { echo "QA $film: the app is not on the simulator"; exit 1; }
  mkdir -p "$data/Documents" "$data/Library/Application Support/Dossier"
  prefs="$data/Library/Application Support/Dossier/prefs.json"
  if [ "$mode" != setup ]; then
    python3 "$root/tools/LaunchTour/make-log.py" "$data/Documents/Dossier log.txt"
    echo "{\"onboarded\":true,\"setupDone\":true,\"tutorialSeen\":true,\"beginnerTipsSeen\":true,\"appearance\":\"$look\"}" > "$prefs"
  fi
  case $mode in running|finished) printf '%s\nPush\nBench-225-5/225-5/\nIncline DB-80s-8/\n\n' "$(date +%-m/%-d/%y)" >> "$data/Documents/Dossier log.txt";; esac
  [ "$mode" = class ] && sed -i '' 's|^{|{"schedule":{"mode":"weekly","weekly":["Solid Core","Solid Core","Solid Core","Solid Core","Solid Core","Solid Core","Solid Core"]},|' "$prefs"
  [ "$mode" = finished ] && sed -i '' "s|^{|{\"finished\":\"$(date +%-m/%-d)\",|" "$prefs"
  # Twice to fill the caches a first install fills, then the one that counts.
  for _ in $([ "$slow" = 1 ] && echo 1 2 || echo 1); do xcrun simctl launch "$u" "$bundle" > /dev/null; sleep 12; xcrun simctl terminate "$u" "$bundle"; sleep 3; done
  mp4="$qa/raw-$dev-$mode.mp4"; rm -f "$mp4" "$qa/rec.err"
  xcrun simctl io "$u" recordVideo $([ "$dev" = duo ] && echo --display=1) --codec h264 --force "$mp4" 2> "$qa/rec.err" & rec=$!
  for _ in $(seq 1 300); do grep -q "Recording started" "$qa/rec.err" && break; sleep 0.05; done
  sleep 1
  # Three launches in one film: the smoothest is kept, as a shared Mac stalls now and then.
  for _ in $([ "$slow" = 1 ] && echo 1 2 3 || echo 1); do xcrun simctl launch "$u" "$bundle" > /dev/null; sleep $((6 + 2 * slow)); xcrun simctl terminate "$u" "$bundle"; sleep 2; done
  kill -INT $rec; wait $rec 2> /dev/null
  "$qa/venv/bin/python" "$root/tools/LookQA/launch-films.py" "$mp4" "$qa/shots/open-$dev-$mode" "$slow"
  for f in "$qa/shots/open-$dev-$mode".{jpg,mp4}; do
    [ -f "$f" ] && { echo "QA IMG $(basename "$f") BEGIN"; base64 -i "$f" | tr -d '\n'; echo; echo "QA IMG $(basename "$f") END"; }
  done
done
echo "QA done $(date +%T)"
