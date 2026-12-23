#!/bin/bash
# The iCloud backup from one iPhone to the next, in a simulator, with a plain folder standing in for iCloud (a simulator
# has no iCloud, and the free signing team has none either): back up, set up a new iPhone from it, an older backup
# with only the log, plans that arrive late, putting a day's copy back, and undoing that. Run by hand on a Mac:
#
#   bash tools/BackupQA/run-ci.sh
#
# What it can't show: iCloud itself (uploading, downloading, two phones at once). Pictures and films go to
# $QA_DIR/shots (default /tmp/backupqa) and, as small JPEGs in base64, to the output.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
qa="${QA_DIR:-/tmp/backupqa}"
bundle=com.henrydossantos.dossier.tap
cloud="$qa/cloud"
status=0
rm -rf "$qa"; mkdir -p "$qa/shots" "$cloud"
check() { python3 "$root/tools/BackupQA/check.py" "$@" || status=1; }

make_sim() {  # <name to give it> <device>...
  local runtime name="$1" udid; shift
  runtime=$(xcrun simctl list runtimes available | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9]+(-[0-9]+)*' | tail -1)
  for device in "$@"; do
    udid=$(xcrun simctl create "$name" "$device" "$runtime" 2>/dev/null) && {
      echo "QA $name: $device on $runtime" >&2; echo "$udid"; return 0; }
  done
  return 1
}
se=$(make_sim backup-small "iPhone SE (3rd generation)" "iPhone 16e" "iPhone 17e") || exit 1
max=$(make_sim backup-large "iPhone 18 Pro Max" "iPhone 17 Pro Max" "iPhone 16 Pro Max") || exit 1

build() {  # <folder with the app> <derived data>: Debug, where -qaCloud works
  cp "$root/tools/BackupQA/BackupQA.swift" "$1/ios/DossierTap/UITests/"
  (cd "$1/ios/DossierTap" && xcodegen generate > /dev/null && \
    xcodebuild -scheme DossierTap -configuration Debug -destination "platform=iOS Simulator,id=$max" \
      -derivedDataPath "$2" build-for-testing > "$2.log" 2>&1) || {
    grep -E "error:|error :" "$2.log" | sort -u | head -n 80; tail -n 30 "$2.log"; return 1; }
}
use() {  # <derived data>
  app=$(find "$1/Build/Products" -maxdepth 2 -name Dossier.app -path "*Debug-iphonesimulator*" | head -1)
  tests=$(find "$1/Build/Products" -maxdepth 1 -name '*.xctestrun' | head -1)
}
build "$root" "$qa/dd" || exit 1
use "$qa/dd"
python3 -m venv "$qa/venv" > /dev/null && "$qa/venv/bin/pip" install -q numpy av pillow > /dev/null

for u in $se $max; do
  xcrun simctl boot "$u"; xcrun simctl bootstatus "$u" -b > /dev/null 2>&1
  xcrun simctl status_bar "$u" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 || true
done

fresh() {  # <udid>: the app as just downloaded; prints its folder
  xcrun simctl terminate "$1" "$bundle" 2>/dev/null
  xcrun simctl uninstall "$1" "$bundle" 2>/dev/null
  xcrun simctl install "$1" "$app"
  xcrun simctl get_app_container "$1" "$bundle" data
}
send() {
  local f j
  for f in "$@"; do
    j="${f%.*}.jpg"
    [ "$f" = "$j" ] || sips -Z 1000 -s format jpeg -s formatOptions 45 "$f" --out "$j" > /dev/null 2>&1 || continue
    [ -f "$j" ] || continue
    echo "QA IMG $(basename "$j") BEGIN"; base64 -i "$j" | tr -d '\n'; echo; echo "QA IMG $(basename "$j") END"
  done
}
drive() {  # <udid> <test> <picture prefix>: one test, filmed
  local film
  echo "QA == $3 $2 $(date +%T)"
  rm -f "$qa/film.err"
  xcrun simctl io "$1" recordVideo --codec h264 --force "$qa/film.mp4" 2> "$qa/film.err" & film=$!
  TEST_RUNNER_BACKUP_CLOUD="$cloud" TEST_RUNNER_BACKUP_SHOTS="$qa/shots" TEST_RUNNER_BACKUP_PREFIX="$3" \
  TEST_RUNNER_BACKUP_TOUR="${TOUR:-}" \
  xcodebuild -xctestrun "$tests" -destination "platform=iOS Simulator,id=$1" -derivedDataPath "$qa/dd-run" \
    -parallel-testing-enabled NO test-without-building -only-testing:"LaunchTour/BackupQA/$2" > "$qa/$3-$2.log" 2>&1 || {
      [ -n "${MAY_FAIL:-}" ] || status=1; grep -E "error:|crashed" "$qa/$3-$2.log" | sort -u | head -20; }
  kill -INT $film; wait $film 2>/dev/null
  "$qa/venv/bin/python" "$root/tools/LookQA/strips.py" "$qa/film.mp4" "$qa/shots/$3-film"
  send "$qa/shots/$3"-*.png "$qa/shots/$3"-film*.jpg
  xcrun simctl terminate "$1" "$bundle" 2>/dev/null
  # Testing installs the app again over itself, which moves its folder.
  data=$(xcrun simctl get_app_container "$1" "$bundle" data)
}
keep() { rm -rf "$2"; mkdir -p "$2/Documents" "$2/Library/Application Support"; cp "$1/Documents/Dossier log.txt" "$2/Documents/"
         cp -R "$1/Library/Application Support/Dossier" "$2/Library/Application Support/"; }

echo "QA STEP the old iPhone backs up"
xcrun simctl ui "$se" appearance dark
data=$(fresh "$se"); check seed "$data" light
xcrun simctl spawn "$se" defaults write "$bundle" restSpeechPhrase "Go again"
drive "$se" testOpen old
check backup "$cloud" "$data"
keep "$data" "$qa/old"

echo "QA STEP a changed setting is backed up without logging a set"
drive "$se" testChangeSetting change
grep -q '"units":"lb"' "$cloud/Documents/Dossier setup.json" && echo "QA ok    the new unit is in iCloud" || { echo "QA WRONG the new unit is not in iCloud"; status=1; }
cp "$qa/old/Library/Application Support/Dossier/prefs.json" "$data/Library/Application Support/Dossier/prefs.json"
drive "$se" testOpen back
check backup "$cloud" "$data"
rm -rf "$qa/cloud-full"; cp -R "$cloud" "$qa/cloud-full"

echo "QA STEP a new iPhone gets everything"
data=$(fresh "$se")
drive "$se" testNewPhone new
check same "$data" "$qa/old" "$cloud/Documents/Dossier log.txt"
said=$(xcrun simctl spawn "$se" defaults read "$bundle" restSpeechPhrase 2>/dev/null)
[ "$said" = "Go again" ] && echo "QA ok    spoken phrase" || { echo "QA WRONG spoken phrase: $said"; status=1; }

echo "QA STEP an older backup with only the log"
find "$cloud" -name "Dossier setup*" -delete
data=$(fresh "$se")
drive "$se" testNewPhone bare
cmp "$data/Documents/Dossier log.txt" "$cloud/Documents/Dossier log.txt" && echo "QA ok    the log came back" || { echo "QA WRONG log"; status=1; }
[ -e "$cloud/Documents/Dossier setup.json" ] && { echo "QA WRONG the new iPhone wrote its own settings over ones that may still arrive"; status=1; } || echo "QA ok    waits for the settings"

echo "QA STEP the settings arrive after the log"
cp "$qa/cloud-full/Documents/Dossier setup.json" "$cloud/Documents/"
drive "$se" testOpen late
check same "$data" "$qa/old" "$cloud/Documents/Dossier log.txt"
ls "$data/Documents/Backups" | grep -q "Dossier setup .* before icloud.json" && echo "QA ok    what it had is in Earlier versions" || { echo "QA WRONG no earlier version"; status=1; }

echo "QA STEP a day's copy put back, then undone"
check copies "$cloud"
keep "$data" "$qa/before"
drive "$se" testRestoreDailyCopy restore
check value "$data" goals goals.squats.weight 405
check value "$data" goals goals.bench null
check value "$data" prefs restSeconds 75
cmp "$data/Documents/Dossier log.txt" "$cloud/Documents/Backups/Dossier log 2026-12-12.txt" && echo "QA ok    the log went back" || { echo "QA WRONG log"; status=1; }
drive "$se" testUndoRestore undo
check same "$data" "$qa/before" "$qa/before/Documents/Dossier log.txt"

pictures() {  # <udid> <look> <prefix>
  xcrun simctl ui "$1" appearance "$2"
  data=$(fresh "$1"); check seed "$data" "$2"
  mkdir -p "$data/Documents/Backups"
  cp "$cloud/Documents/Backups/Dossier log 2026-12-12.txt" "$cloud/Documents/Backups/Dossier setup 2026-12-12.json" "$data/Documents/Backups/"
  drive "$1" testPictures "$3"
}
if [ -z "${BACKUP_NO_PICTURES:-}" ]; then
  pictures "$max" light max-light
  pictures "$max" dark max-dark
  pictures "$se" dark se-dark
fi

# The same cards before the change (BACKUP_BEFORE: a commit), with only the stand-in folder added to it.
if [ -n "${BACKUP_BEFORE:-}" ]; then
  git -C "$root" worktree add -f "$qa/before-src" "$BACKUP_BEFORE" > /dev/null 2>&1
  sed -i '' 's|FileManager.default.url(forUbiquityContainerIdentifier: nil)|Optional(URL(fileURLWithPath: "'"$cloud"'"))|' \
    "$qa/before-src/ios/DossierTap/Sources/CloudSync.swift"
  if build "$qa/before-src" "$qa/dd-before"; then
    use "$qa/dd-before"
    export MAY_FAIL=1
    pictures "$se" light was-se-light
    pictures "$max" dark was-max-dark
  fi
  git -C "$root" worktree remove --force "$qa/before-src"
fi
[ $status = 0 ] && echo "QA RESULT all checks passed" || echo "QA RESULT something is WRONG, see above"
exit $status
