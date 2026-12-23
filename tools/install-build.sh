#!/bin/bash
# Build Dossier Tap from this checkout and install it over the app on Henry's iPhone, backup first.
#
#   cd ~/Developer/gym-logbook && git pull --ff-only && bash tools/install-build.sh
#
# Order: check the checkout is current -> check the phone -> back up the app's data -> build fresh ->
# check the built app is this build -> install over the app (never uninstall) -> read the data back -> compare.
# Any failure stops the script before the next step; nothing touches the phone until the backup has passed.
# Run it with `bash`, not pasted into the prompt, so a failure ends this script and not your Terminal window.

set -euo pipefail

DEVICE="${DOSSIER_DEVICE:-00008140-00145DE12E10801C}"   # Henry's iPhone (devicectl also lists simulators)
BUNDLE=com.henrydossantos.dossier.tap
BRANCH="${DOSSIER_BRANCH:-claude/project-thread-981afb}"   # DOSSIER_BRANCH: a build before it is merged
REPO="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$REPO/ios/DossierTap"
PRODUCTS="$APP_DIR/build/dd/Build/Products/Release-iphoneos"
APP="$PRODUCTS/Dossier.app"                                # PRODUCT_NAME is Dossier, not DossierTap
LOG_REL="Documents/Dossier log.txt"
export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.mint/bin:$HOME/.local/bin:$HOME/bin:$PATH"

step() { printf '\n==> %s\n' "$*"; }
fail() { printf '\nSTOPPED: %s\nNothing after this step ran.\n' "$*" >&2; exit 1; }
trap 'fail "a command failed on line $LINENO (see the output above)"' ERR

# 1. The checkout must be exactly the pushed branch, so the build is the one that was tested.
step "Checking the code"
cd "$REPO"
[ "$(git rev-parse --abbrev-ref HEAD)" = "$BRANCH" ] || fail "this checkout is not on $BRANCH (run: git checkout $BRANCH)"
git fetch -q origin "$BRANCH"
[ "$(git rev-parse HEAD)" = "$(git rev-parse FETCH_HEAD)" ] || fail "this checkout is not the latest $BRANCH (run: git pull --ff-only)"
if [ -n "$(git status --porcelain --untracked-files=no -- ios)" ]; then fail "ios/ has uncommitted changes; not building over them"; fi
WANT_BUILD="$(sed -n 's/^ *CURRENT_PROJECT_VERSION: *"\([0-9]*\)".*/\1/p' "$APP_DIR/project.yml" | head -1)"
[ -n "$WANT_BUILD" ] || fail "could not read the build number from project.yml"
echo "Commit $(git rev-parse --short HEAD), build $WANT_BUILD"

# 2. XcodeGen: needed whenever files were added. Look for an existing copy before giving up.
step "Finding XcodeGen"
if ! command -v xcodegen >/dev/null; then
  found="$(mdfind 'kMDItemFSName == "xcodegen"' 2>/dev/null | while read -r f; do [ -f "$f" ] && [ -x "$f" ] && echo "$f"; done | head -1 || true)"
  [ -n "$found" ] && export PATH="$(dirname "$found"):$PATH"
fi
command -v xcodegen >/dev/null || fail "xcodegen is not installed. Run: brew install xcodegen   (then run this script again)"
echo "$(command -v xcodegen)"

# 2b. Build 19 embeds an Apple Watch app, so Xcode needs the watchOS platform too (it is a separate download).
step "Checking Xcode has the watchOS platform"
xcodebuild -showsdks 2>/dev/null | grep -q -- '-sdk watchos' \
  || fail "Xcode is missing the watchOS platform the watch app needs. Run: xcodebuild -downloadPlatform watchOS   (then run this script again)"
echo "watchOS SDK found"

# 3. The phone must be the physical iPhone, connected and unlocked.
step "Checking the iPhone"
xcrun devicectl device info details --device "$DEVICE" >/dev/null 2>&1 \
  || fail "the iPhone ($DEVICE) is not reachable. Plug it in, unlock it, tap Trust if asked, and run again"

# 4. Back up the app's data into a new folder, then check the copy.
STAMP="$(date +%Y%m%d-%H%M%S)"
DEST="$HOME/DossierBackups/$STAMP"
[ -e "$DEST" ] && DEST="$DEST-$$"   # never reuse a backup folder
step "Backing up the app's data to $DEST"
PREV_LOG="$(ls -d "$HOME"/DossierBackups/*/app 2>/dev/null | grep -v -e '-after' -e '-opened' | sort | tail -1 || true)"
# Copy the parts that hold your data (log, settings, plans) one folder at a time. The whole container also holds
# iOS screenshot caches (Library/SplashBoard) that devicectl sometimes can't read, which stopped the backup.
mkdir -p "$DEST/app/Documents" "$DEST/app/Library/Preferences" "$DEST/app/Library/Application Support"
xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer \
  --domain-identifier "$BUNDLE" --source Documents --destination "$DEST/app/Documents"
xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer \
  --domain-identifier "$BUNDLE" --source Library/Preferences --destination "$DEST/app/Library/Preferences"
xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer \
  --domain-identifier "$BUNDLE" --source "Library/Application Support" --destination "$DEST/app/Library/Application Support" \
  || echo "Note: no Library/Application Support folder to copy (fine on a fresh install)"
[ -s "$DEST/app/$LOG_REL" ] || fail "the backup has no workout log (or it is empty). Not installing"
(cd "$DEST" && find app -type f -print0 | sort -z | xargs -0 shasum -a 256 > SHA256SUMS && shasum -a 256 -c -q SHA256SUMS)
LINES="$(wc -l < "$DEST/app/$LOG_REL" | tr -d ' ')"
echo "Log: $LINES lines. Last lines:"; tail -3 "$DEST/app/$LOG_REL"
if [ -n "$PREV_LOG" ] && [ -s "$PREV_LOG/$LOG_REL" ]; then
  PREV_LINES="$(wc -l < "$PREV_LOG/$LOG_REL" | tr -d ' ')"
  if [ "$LINES" -lt "$PREV_LINES" ]; then
    echo "The phone's log ($LINES lines) is shorter than the last backup ($PREV_LINES lines, $PREV_LOG)."
    echo "That is only fine if you deleted workouts since then."
    answer=""; read -r -p "Type yes to continue anyway: " answer || true
    [ "$answer" = "yes" ] || fail "stopped because the log got shorter"
  fi
fi

# 5. Build from scratch, so an old Dossier.app can never be installed by mistake.
step "Building build $WANT_BUILD (a few minutes)"
cd "$APP_DIR"
xcodegen generate --quiet
rm -rf "$APP"
xcodebuild -scheme DossierTap -configuration Release -destination 'generic/platform=iOS' \
  -allowProvisioningUpdates -derivedDataPath build/dd build > "$DEST/xcodebuild.log" 2>&1 \
  || { tail -30 "$DEST/xcodebuild.log"; fail "the build failed (full output: $DEST/xcodebuild.log)"; }
tail -2 "$DEST/xcodebuild.log"
[ -d "$APP" ] || fail "the build finished but $APP is missing"

# 6. The app about to be installed must be this build, with the same identity as the installed app.
GOT_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")"
GOT_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Info.plist")"
[ "$GOT_ID" = "$BUNDLE" ] || fail "built app id is $GOT_ID, expected $BUNDLE (a different id would install a second, empty app)"
[ "$GOT_BUILD" = "$WANT_BUILD" ] || fail "built app is build $GOT_BUILD, expected $WANT_BUILD"
[ "$APP/Info.plist" -nt "$DEST/SHA256SUMS" ] || fail "the built app is older than this run's backup (stale build)"
codesign -d --entitlements - --xml "$APP" 2>/dev/null | plutil -convert xml1 -o - - | grep -q "iCloud.$BUNDLE" \
  || fail "the built app is signed without iCloud"
echo "Built $GOT_ID build $GOT_BUILD, iCloud signed in"
WATCH_APP="$APP/Watch/Dossier.app"
if [ -d "$WATCH_APP" ]; then
  W_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$WATCH_APP/Info.plist")"
  W_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$WATCH_APP/Info.plist")"
  [ "$W_ID" = "$BUNDLE.watchkitapp" ] || fail "embedded watch app id is $W_ID, expected $BUNDLE.watchkitapp"
  [ "$W_BUILD" = "$WANT_BUILD" ] || fail "embedded watch app is build $W_BUILD, expected $WANT_BUILD"
  echo "Watch app embedded: $W_ID build $W_BUILD"
else
  echo "Note: no watch app inside the build ($WATCH_APP). The iPhone app still installs; the watch app will not."
fi

# 7. Install over the existing app. This keeps the data; never uninstall first.
step "Installing over the app"
xcrun devicectl device install app --device "$DEVICE" "$APP" \
  || fail "the install failed. Do NOT delete the app; your data is in $DEST"

# 8. Read the data back and compare.
step "Checking the data after the install"
# Copy back only Documents (the log) and Library/Preferences (settings). The whole container also holds
# iOS screenshot caches that devicectl can't read, which made this step fail after a good install (build 20).
mkdir -p "$DEST-after/app/Documents" "$DEST-after/app/Library/Preferences"
xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer \
  --domain-identifier "$BUNDLE" --source Documents --destination "$DEST-after/app/Documents" \
  || fail "could not read the log back after the install. Don't log anything; the copy from before is in $DEST"
cmp -s "$DEST/app/$LOG_REL" "$DEST-after/app/$LOG_REL" \
  || fail "the log changed during the install. Don't log anything; the copy from before is in $DEST"
SETTINGS="settings not checked (could not read them back; the copy from before is in $DEST)"
if xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer \
  --domain-identifier "$BUNDLE" --source Library/Preferences --destination "$DEST-after/app/Library/Preferences"; then
  if diff -rq "$DEST/app/Library/Preferences" "$DEST-after/app/Library/Preferences" >/dev/null 2>&1; then
    SETTINGS="settings identical"
  else
    SETTINGS="settings file differs (normal if the new build added a setting); the copy from before is in $DEST"
  fi
fi

trap - ERR
printf '\nDONE: build %s installed, workout log identical (%s lines), %s.\nBackup: %s\n' "$GOT_BUILD" "$LINES" "$SETTINGS" "$DEST"
if [ -d "${WATCH_APP:-}" ]; then
  echo "Apple Watch: the watch app installs from the phone. If it doesn't appear, open the Watch app on the iPhone > Dossier > Install."
fi
