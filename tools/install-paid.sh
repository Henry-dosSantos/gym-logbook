#!/bin/bash
# Put the paid team's app beside the free one on the iPhone and copy the data over. The old app is only read: it is
# never written to, closed for good or deleted here.
#
#   python3 tools/paid-identity.py TEAMID      (once, on the final build; see there)
#   bash tools/install-paid.sh TEAMID --build  build and sign only: no iPhone needed
#   bash tools/install-paid.sh TEAMID          build, back up the old app, install the new one, copy, compare
#
# Any failure stops the script. A second run refuses to copy over a new app that has a log already.
set -euo pipefail

DEVICE="${DOSSIER_DEVICE:-00008140-00145DE12E10801C}"
OLD="com.henrydossantos.dossier"".tap"   # in two parts, so paid-identity.py leaves it alone
NEW=com.henrydossantos.dossiergymlog
LOG="Dossier log.txt"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
step() { printf '\n==> %s\n' "$*"; }
fail() { trap - ERR; printf '\nSTOPPED: %s\nThe old app and its log were not changed.\n' "$*" >&2; exit 1; }
trap 'fail "a command failed on line $LINENO (see the output above)"' ERR

team="${1:-}"
[[ "$team" =~ ^[A-Z0-9]{10}$ ]] || fail "give the paid team's 10-character Team ID"
[ "$team" != R723VG82L9 ] || fail "R723VG82L9 is the free team"
cd "$ROOT/ios/DossierTap"
grep -q "DEVELOPMENT_TEAM: $team" project.yml || fail "run python3 tools/paid-identity.py $team first"
grep -q "PRODUCT_BUNDLE_IDENTIFIER: $NEW " project.yml || fail "project.yml does not have the new app id"

step "Building with the paid team, iCloud on"
python3 - <<'PY' || fail "project.yml no longer has the lines this script changes"
import re, sys
s = open("project.yml").read()
s, paid = re.subn(r"(?m)^(\s*)# (com\.apple\.developer\.(?:icloud-|ubiquity-|declared-age-).*)$", r"\1\2", s)
# Two apps called Dossier stand on the Home Screen for a while.
s, name = re.subn(r"INFOPLIST_KEY_CFBundleDisplayName: Dossier\b", "INFOPLIST_KEY_CFBundleDisplayName: Dossier New", s)
if paid != 4 or name != 1: sys.exit(1)
open("project-paid.yml", "w").write(s)
PY
trap 'rm -f "$ROOT/ios/DossierTap/project-paid.yml"' EXIT
xcodegen generate --quiet --spec project-paid.yml
APP="$PWD/build/paid/Build/Products/Release-iphoneos/Dossier.app"
rm -rf "$APP"; mkdir -p build/paid
xcodebuild -scheme DossierTap -configuration Release -destination 'generic/platform=iOS' \
  -allowProvisioningUpdates -derivedDataPath build/paid build > build/paid/build.log 2>&1 \
  || { grep -E "error:" build/paid/build.log | sort -u | head -20; tail -5 build/paid/build.log; fail "the build failed (log: $PWD/build/paid/build.log)"; }
id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"
[ "$id" = "$NEW" ] || fail "the built app is $id, expected $NEW"
codesign --verify --deep --strict "$APP"
signed="$(codesign -d --entitlements - --xml "$APP" 2>/dev/null | plutil -convert xml1 -o - -)"
grep -q "iCloud.$NEW" <<< "$signed" || fail "iCloud is not signed into this build"
grep -q "group.$NEW" <<< "$signed" || fail "the widgets' app group is not signed into this build"
echo "Signed: $id build $(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Info.plist"), iCloud on"
[ "${2:-}" != --build ] || { printf '\nDONE: built and signed. Nothing was installed.\n'; exit 0; }

pull() { # app id, folder in the app, where to
  mkdir -p "$3"
  xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer --domain-identifier "$1" \
    --source "$2" --destination "$3"
}
push() { # file or folder on the Mac, path in the new app
  xcrun devicectl device copy to --device "$DEVICE" --domain-type appDataContainer --domain-identifier "$NEW" \
    --source "$1" --destination "$2"
}

step "Checking the iPhone"
xcrun devicectl device info details --device "$DEVICE" > /dev/null 2>&1 || fail "the iPhone is not reachable. Plug it in and unlock it"

DEST="$HOME/DossierBackups/$(date +%Y%m%d-%H%M%S)-before-paid"
step "Backing up the old app to $DEST"
pull "$OLD" Documents "$DEST/app/Documents"
pull "$OLD" "Library/Application Support" "$DEST/app/Library/Application Support"
pull "$OLD" Library/Preferences "$DEST/app/Library/Preferences"
[ -s "$DEST/app/Documents/$LOG" ] || fail "the backup has no workout log"
[ -s "$DEST/app/Library/Preferences/$OLD.plist" ] || fail "the backup has no settings"
(cd "$DEST" && find app -type f -print0 | sort -z | xargs -0 shasum -a 256 > SHA256SUMS && shasum -a 256 -c -q SHA256SUMS)
LINES="$(wc -l < "$DEST/app/Documents/$LOG" | tr -d ' ')"
echo "Log: $LINES lines"

step "Installing the new app beside the old one"
apps="$(xcrun devicectl device info apps --device "$DEVICE")"
if grep -q "$NEW" <<< "$apps"; then
  pull "$NEW" Documents "$DEST/new-before" || true
  [ ! -s "$DEST/new-before/$LOG" ] || fail "the new app has a log already; nothing is copied over it"
fi
xcrun devicectl device install app --device "$DEVICE" "$APP"

# Before its first start, so it never opens as an empty app.
step "Copying the data into the new app"
push "$DEST/app/Documents" Documents
push "$DEST/app/Library/Application Support" "Library/Application Support"
push "$DEST/app/Library/Preferences/$OLD.plist" "Library/Preferences/$NEW.plist"

step "Comparing"
pull "$NEW" Documents "$DEST/new/Documents"
pull "$NEW" "Library/Application Support" "$DEST/new/Library/Application Support"
pull "$NEW" Library/Preferences "$DEST/new/Library/Preferences"
diff -r "$DEST/app/Documents" "$DEST/new/Documents" || fail "Documents differ. Do not open the new app"
diff -r "$DEST/app/Library/Application Support" "$DEST/new/Library/Application Support" || fail "Application Support differs. Do not open the new app"
cmp "$DEST/app/Library/Preferences/$OLD.plist" "$DEST/new/Library/Preferences/$NEW.plist" || fail "the settings differ. Do not open the new app"

printf '\nDONE: the new app has the same log (%s lines), plans and settings. The old app is unchanged.\nBackup: %s\n' "$LINES" "$DEST"
