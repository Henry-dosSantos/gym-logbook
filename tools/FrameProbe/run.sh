#!/bin/bash
# run.sh NAME ROOT: builds the app in ROOT for the Mac itself and runs the probe in it.
here="$(cd "$(dirname "$0")" && pwd)"; name=$1; root=$2
cp -R "$root" /tmp/src-$name; root=/tmp/src-$name
python3 "$here/cut.py" "$root"; cd "$root/ios/DossierTap" && xcodegen generate > /dev/null
xcodebuild -scheme DossierTap -configuration Release -destination 'generic/platform=macOS,variant=Mac Catalyst' -derivedDataPath /tmp/dd-$name ARCHS=arm64 CODE_SIGNING_ALLOWED=NO build > /tmp/b-$name.log 2>&1
grep -E "error:|BUILD" /tmp/b-$name.log | sort -u | cut -c1-300 | head -80; tail -5 /tmp/b-$name.log
grep -q "BUILD SUCCEEDED" /tmp/b-$name.log || exit 1
app=$(find /tmp/dd-$name/Build/Products -maxdepth 2 -name Dossier.app | head -1)
home=/tmp/home-$name; mkdir -p "$home/Documents" "$home/Library/Application Support/Dossier"
python3 "$here/../LaunchTour/make-log.py" "$home/Documents/Dossier log.txt"
echo '{"onboarded":true,"setupDone":true,"tutorialSeen":true,"beginnerTipsSeen":true,"weekColors":true,"finishedLayout":"line","appearance":"dark"}' > "$home/Library/Application Support/Dossier/prefs.json"
sw_vers; sysctl -n machdep.cpu.brand_string
codesign -s - --force --deep "$app"
HOME=$home CFFIXED_USER_HOME=$home PROBE=1 perl -e 'alarm 200; exec @ARGV' "$app/Contents/MacOS/Dossier" > /tmp/p-$name.log 2>/tmp/e-$name.log; echo "exit $?"
cat /tmp/p-$name.log; grep -v "^$" /tmp/e-$name.log | cut -c1-200 | head -30
ls -t ~/Library/Logs/DiagnosticReports/*.ips 2>/dev/null | head -1 | xargs -I{} head -c 6000 {}
