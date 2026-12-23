#!/bin/bash
# Pictures of an import into an empty log and into one in use, before (QA_BASE) and after, on the smallest and largest iPhone.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"; here="$root/tools/ImportQA"; qa=/tmp/importqa
bundle=com.henrydossantos.dossier.tap
mkdir -p "$qa/shots"
git -C "$root" worktree add -q "$qa/before" "$QA_BASE" || exit 1
rt=$(xcrun simctl list runtimes available | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*' | tail -1)
make_sim() { local name=$1; shift; for d in "$@"; do xcrun simctl create "$name" "$d" "$rt" 2>/dev/null && return; done; return 1; }
se=$(make_sim q-se "iPhone SE (3rd generation)") || exit 1
max=$(make_sim q-max "iPhone 18 Pro Max" "iPhone 17 Pro Max") || exit 1
python3 -m venv "$qa/venv" && "$qa/venv/bin/pip" install -q numpy av pillow
day=$(python3 "$here/make-files.py" "$qa")
for v in after before; do
  src=$root; [ $v = before ] && src="$qa/before"
  cp "$here/ImportQA.swift" "$src/ios/DossierTap/UITests/"
  (cd "$src/ios/DossierTap" && xcodegen generate > /dev/null && xcodebuild -scheme DossierTap -configuration Release \
    -destination "platform=iOS Simulator,id=$max" -derivedDataPath "$qa/dd-$v" build-for-testing > "$qa/build-$v.log" 2>&1) || {
      echo "QA build $v failed"; grep -E "error:" "$qa/build-$v.log" | sort -u | head -60; exit 1; }
  echo "QA built $v $(date +%T)"
done
for u in $se $max; do xcrun simctl boot "$u"; xcrun simctl bootstatus "$u" -b > /dev/null 2>&1; done
run() {  # <udid> <version> <name> <look> <size> <empty|full|today> [film]
  local u=$1 v=$2 name="$2-$3-$6" app data film=
  app=$(find "$qa/dd-$v/Build/Products" -maxdepth 2 -name Dossier.app -path "*Release-iphonesimulator*" | head -1)
  xcrun simctl ui "$u" appearance "$4"; xcrun simctl ui "$u" content_size "$5"
  xcrun simctl uninstall "$u" "$bundle" 2>/dev/null; xcrun simctl install "$u" "$app"
  data=$(xcrun simctl get_app_container "$u" "$bundle" data)
  mkdir -p "$data/Documents" "$data/Library/Application Support/Dossier"
  [ "$6" = full ] && cp "$qa/log.txt" "$data/Documents/Dossier log.txt"
  [ "$6" = today ] && cp "$qa/today.txt" "$data/Documents/Dossier log.txt"
  echo "{\"onboarded\":true,\"setupDone\":true,\"tutorialSeen\":true,\"beginnerTipsSeen\":true,\"appearance\":\"$4\"}" \
    > "$data/Library/Application Support/Dossier/prefs.json"
  if [ -n "${7:-}" ]; then
    xcrun simctl io "$u" recordVideo --codec h264 --force "$qa/$name.mp4" 2> /dev/null & film=$!
  fi
  TEST_RUNNER_QA_PREFIX="$name" TEST_RUNNER_QA_SHOTS="$qa/shots" TEST_RUNNER_QA_CSV="$qa/import.csv" TEST_RUNNER_QA_DAY="$day" xcodebuild \
    -xctestrun "$(find "$qa/dd-$v/Build/Products" -maxdepth 1 -name '*.xctestrun' | head -1)" -destination "platform=iOS Simulator,id=$u" \
    -derivedDataPath "$qa/run-$u-$v" -parallel-testing-enabled NO test-without-building \
    -only-testing:LaunchTour/ImportQA/$([ "$6" = today ] && echo testToday || echo testImport) > "$qa/$name.log" 2>&1
  { echo "QA == $name $(date +%T)"; grep -E "^QA |error:|crashed|Executed" "$qa/$name.log" | cut -c1-600 | awk '!s[$0]++'; } > "$qa/$name.out"
  echo "log after:"  >> "$qa/$name.out"; tail -22 "$(xcrun simctl get_app_container "$u" "$bundle" data)/Documents/Dossier log.txt" >> "$qa/$name.out" 2>&1
  if [ -n "$film" ]; then
    kill -INT $film; wait $film 2>/dev/null
    sed 's/WIDTH, PER_ROW, ROWS = 116, 14, 10/WIDTH, PER_ROW, ROWS = 170, 12, 5/' "$root/tools/LookQA/strips.py" > "$qa/strips.py"
    "$qa/venv/bin/python" "$qa/strips.py" "$qa/$name.mp4" "$qa/shots/film-$name" >> "$qa/$name.out"
  fi
}
# One at a time: with both filmed at once GitHub's Mac froze for five minutes.
run $se after se-light-xxxl light extra-extra-extra-large full film
run $se after se-light light large today
run $max after max-dark dark large today
run $max before max-dark dark large today
ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -i dossier
for f in ~/Library/Logs/DiagnosticReports/Dossier*; do [ -f "$f" ] && head -c 4000 "$f"; done
cat "$qa"/*.out
for f in "$qa"/shots/*; do
  j="$f"; case "$f" in *.png) j="${f%.png}.jpg"; sips -Z 900 -s format jpeg -s formatOptions 45 "$f" --out "$j" > /dev/null 2>&1 || continue ;; esac
  echo "QA IMG $(basename "$j") BEGIN"; base64 -i "$j" | tr -d '\n'; echo; echo "QA IMG $(basename "$j") END"
done
