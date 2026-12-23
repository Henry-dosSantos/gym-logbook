#!/bin/bash
# What the iPhone does with sets from the watch (tools/WatchQA/WatchChecks.swift), inside the app on an iPhone simulator.
#
#   bash tools/WatchQA/checks.sh
#
# Builds a copy of ios/ in $QA_DIR (default /tmp/watchchecks), so the checkout is never changed.
set -uo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
qa="${QA_DIR:-/tmp/watchchecks}"
bundle=com.henrydossantos.dossier.tap
mkdir -p "$qa/src"
rsync -a --delete --exclude .build --exclude '*.xcodeproj' "$root/ios/" "$qa/src/"
cd "$qa/src/DossierTap"
cp "$root/tools/WatchQA/WatchChecks.swift" Sources/
sed -i '' 's/        WatchLink.shared.attach(AppModel.shared)/        WatchChecks.run()/' Sources/AppRoute.swift
grep -q "WatchChecks.run()" Sources/AppRoute.swift || { echo "QA FAIL checks: no place to start them"; exit 1; }
xcodegen generate > /dev/null || exit 1
xcrun simctl shutdown watchchecks 2>/dev/null; xcrun simctl delete watchchecks 2>/dev/null
read -r type rt <<< "$(xcrun simctl list runtimes available -j | python3 -c "import json,re,sys
for r in reversed([r for r in json.load(sys.stdin)['runtimes'] if r.get('platform')=='iOS']):
    for d in r.get('supportedDeviceTypes',[]):
        if re.search(r'^iPhone 1[78] Pro$',d['name']): print(d['identifier'],r['identifier']); sys.exit()")"
sim=$(xcrun simctl create watchchecks "$type" "$rt") || exit 1
xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=$sim" -derivedDataPath "$qa/dd" build \
  > "$qa/build.log" 2>&1 || { grep -E "error:|error :" "$qa/build.log" | sort -u | head -60; tail -20 "$qa/build.log"; exit 1; }
xcrun simctl boot "$sim"; xcrun simctl bootstatus "$sim" -b > /dev/null 2>&1
xcrun simctl install "$sim" "$(find "$qa/dd/Build/Products" -maxdepth 2 -name Dossier.app -path "*iphonesimulator*" | head -1)"
xcrun simctl launch "$sim" "$bundle" > /dev/null
out="$(xcrun simctl get_app_container "$sim" "$bundle" data)/Documents/watch-checks.txt"
for _ in $(seq 60); do [ -f "$out" ] && break; sleep 2; done
if [ -f "$out" ]; then cat "$out"; else echo "QA FAIL checks: the app never finished them"; fi
echo
xcrun simctl shutdown "$sim"; xcrun simctl delete "$sim"
grep -q "QA checks done" "$out" && ! grep -q "QA FAIL" "$out"
