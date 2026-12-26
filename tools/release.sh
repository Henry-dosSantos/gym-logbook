#!/bin/bash
# The App Store build:
#
#   bash tools/release.sh TEAMID            archive, check it, and leave an .ipa in build/release
#   bash tools/release.sh TEAMID --upload   the same, then send it to App Store Connect (TestFlight shows it in minutes)
#   bash tools/release.sh --check           no account needed: an unsigned archive and the same checks (CI, or a dry run)
#
# Before the first --upload: Xcode > Settings > Accounts is signed in to the paid account, and the app record exists in
# App Store Connect. Every upload needs a new CURRENT_PROJECT_VERSION.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
team="${1:-}"; upload="${2:-}"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
step() { printf '\n==> %s\n' "$*"; }
fail() { printf '\nSTOPPED: %s\n' "$*" >&2; exit 1; }
bad=0
ok() { if [ "$1" = "$2" ]; then echo "ok    $3: $1"; else echo "WRONG $3: \"$1\", expected \"$2\""; bad=1; fi; }

[ "$team" = --check ] || [[ "$team" =~ ^[A-Z0-9]{10}$ ]] || fail "give the 10-character Team ID (developer.apple.com > Membership details), or --check"
[ "$team" = --check ] || grep -q "DEVELOPMENT_TEAM: $team" "$root/ios/DossierTap/project.yml" || fail "project.yml is set to another team"
[ -z "$upload" ] || [ "$upload" = --upload ] || fail "unknown option $upload"
command -v xcodegen >/dev/null || fail "xcodegen is not installed. Run: brew install xcodegen"

cd "$root/ios/DossierTap"
out="$root/ios/DossierTap/build/release"; archive="$out/Dossier.xcarchive"
rm -rf "$out"; mkdir -p "$out"

xcodegen generate

step "Archiving (a few minutes)"
sign=(-allowProvisioningUpdates); [ "$team" != --check ] || sign=(CODE_SIGNING_ALLOWED=NO)
xcodebuild -scheme DossierTap -configuration Release -destination 'generic/platform=iOS' -archivePath "$archive" \
  "${sign[@]}" archive > "$out/archive.log" 2>&1 || {
    grep -E "error:|error :" "$out/archive.log" | sort -u | head -40; tail -15 "$out/archive.log"; fail "the archive failed (log: $out/archive.log)"; }

step "Checking the archive"
app="$archive/Products/Applications/Dossier.app"
[ -d "$app" ] || fail "no Dossier.app in the archive"
key() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Info.plist" 2>/dev/null || echo missing; }
id=com.henrydossantos.dossier.tap
want() { sed -n "s/^ *$1: *\"\([^\"]*\)\".*/\1/p" project.yml | head -1; }
version="$(want MARKETING_VERSION)"; number="$(want CURRENT_PROJECT_VERSION)"
watch="$app/Watch/Dossier.app"; widgets="$app/PlugIns/DossierTapLive.appex"; share="$app/PlugIns/DossierShare.appex"
[ -d "$watch" ] || { echo "WRONG no Watch app inside"; bad=1; }
face="$watch/PlugIns/DossierWatchFace.appex"
[ -d "$face" ] || { echo "WRONG no watch face widget inside"; bad=1; }
[ -d "$widgets" ] || { echo "WRONG no widgets inside"; bad=1; }
[ -d "$share" ] || { echo "WRONG no share card inside"; bad=1; }
ok "$(key "$app" CFBundleIdentifier)" "$id" "app id"
ok "$(key "$share" CFBundleIdentifier)" "$id.share" "share card id"
ok "$(key "$watch" CFBundleIdentifier)" "$id.watchkitapp" "Watch app id"
ok "$(key "$watch" WKCompanionAppBundleIdentifier)" "$id" "Watch app's iPhone app"
ok "$(key "$widgets" CFBundleIdentifier)" "$id.live" "widgets id"
ok "$(key "$face" CFBundleIdentifier)" "$id.watchkitapp.face" "watch face widget id"
for b in "$app" "$watch" "$widgets" "$share" "$face"; do
  # App Store Connect refuses an upload whose parts disagree on these two.
  ok "$(key "$b" CFBundleShortVersionString)" "$version" "$(basename "$b") version"
  ok "$(key "$b" CFBundleVersion)" "$number" "$(basename "$b") build"
done
ok "$(key "$app" ITSAppUsesNonExemptEncryption)" false "export compliance answer"
ok "$(key "$app" UIDeviceFamily | tr -dc 0-9)" 1 "iPhone only"
ok "$(key "$app" UIBackgroundModes)" missing "background modes"
[ "$(key "$app" CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconName)" = AppIcon ] && echo "ok    app icon" || { echo "WRONG no app icon"; bad=1; }
[ -f "$app/PrivacyInfo.xcprivacy" ] && echo "ok    privacy manifest" || { echo "WRONG no privacy manifest"; bad=1; }
for k in NSHealthUpdateUsageDescription NSHealthShareUsageDescription NSLocationWhenInUseUsageDescription; do
  [ "$(key "$app" $k)" != missing ] && echo "ok    $k" || { echo "WRONG no $k"; bad=1; }
done
echo "      built with $(key "$app" DTXcode) / $(key "$app" DTSDKName), needs iOS $(key "$app" MinimumOSVersion)"
if [ "$(strings "$app/Dossier" | grep -cE -- '^-qa(Summary|PlanIcon|Cooldown)$')" != 0 ]; then echo "WRONG test switches are in the release build"; bad=1; fi
if [ "$team" != --check ]; then
  signed="$(codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -convert xml1 -o - -)"
  grep -q iCloud."$id" <<< "$signed" \
    && echo "ok    iCloud backup is signed in" || { echo "WRONG the iCloud entitlement is missing"; bad=1; }
  grep -q com.apple.developer.declared-age-range <<< "$signed" \
    && echo "ok    age check is signed in" || { echo "WRONG the age range entitlement is missing"; bad=1; }
fi
[ $bad = 0 ] || fail "fix the WRONG lines above; nothing was uploaded"
if [ "$team" = --check ]; then printf '\nDONE: the archive is in order (version %s, build %s). Unsigned, for checking only.\n' "$version" "$number"; exit 0; fi

if [ "$upload" = --upload ]; then dest=upload; step "Uploading to App Store Connect"; else dest=export; step "Making the .ipa"; fi
cat > "$out/options.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$dest</string>
  <key>teamID</key><string>$team</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$out" -exportOptionsPlist "$out/options.plist" \
  -allowProvisioningUpdates > "$out/export.log" 2>&1 || { tail -30 "$out/export.log"; fail "the $dest failed (log: $out/export.log)"; }
if [ $dest = upload ]; then
  printf '\nDONE: version %s, build %s is uploaded. App Store Connect > TestFlight shows it after processing.\n' "$version" "$number"
else
  printf '\nDONE: %s (version %s, build %s). Nothing was uploaded; add --upload to send it.\n' "$(ls "$out"/*.ipa)" "$version" "$number"
fi
