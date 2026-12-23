# Local deployment: Dossier Tap build 11 onto Henry's iPhone

For the next local session on Henry's Mac (Codex, Claude Code or a person). Read `CODEX_HANDOFF.md` first.

**Henry's real workout history is irreplaceable.** He logs every workout in this app. Every step below is
built around one rule: back up first, install over the top, never remove, reset or replace data.

## Never

- Uninstall, offload or "delete app" Dossier Tap, or erase its data. (`devicectl device uninstall` is forbidden.)
- Install while a workout is being logged (step 4 checks this).
- Copy any file *onto* the device's app container. Backups only ever go device -> Mac.
- Overwrite a newer workout log with an older backup, or replace the log with synthetic data.
- Use the real log for performance tests. QA uses `tools/SwipeQA/run.sh`, which generates synthetic data.
- Delete or overwrite earlier backups.
- Make a full iPhone backup (not needed), publish to TestFlight/App Store, or change bundle ids, app group,
  team or signing.

## Identity (must stay exactly this)

| Item | Value |
|---|---|
| App bundle id | `com.henrydossantos.dossier.tap` |
| Widget bundle id | `com.henrydossantos.dossier.tap.live` |
| App group | `group.com.henrydossantos.dossier.tap` |
| Team | `R723VG82L9` (paid since 2026-12-23) |
| Version / build on device now | 1.0.0 (10) |
| Version / build to install | 1.0.0 (11), from `ios/DossierTap/project.yml` |

## Where the app keeps its data (inside its sandbox)

| Data | Path in the app data container |
|---|---|
| Workout log (the important one) | `Documents/Dossier log.txt` |
| Automatic dated log copies | `Documents/Backups/*.txt` |
| Settings, prefs, plans, goals | `Library/Application Support/Dossier/{settings,prefs,plans,goals}.json` |
| UserDefaults (recap layout, cardio mode, etc.) | `Library/Preferences/com.henrydossantos.dossier.tap.plist` |
| Widget / Live Activity snapshot | app group container (`group.com.henrydossantos.dossier.tap`) |

Build 11 adds **no data migration**: no new files, no format change, no new preference keys. The log format is
unchanged; warm-up edits and deletes rewrite only "Name (warm-up)-..." lines.

## Steps

### 1. Get the verified branch, keep local work

```
cd ~/gym-logbook
git status                                  # anything uncommitted? commit it on its own branch first
git fetch origin
git checkout claude/project-thread-981afb
git pull --ff-only
git log --oneline -15
```

If a local Phase 1 session left unpushed commits on another branch, merge it in (`git merge <branch>`), resolve
conflicts (most likely in `ios/DossierTap/Sources/DossierApp.swift`), and commit. Never reset or discard.

Confirm the phases are present: `CODEX_HANDOFF.md` lists Phases 2-4 as done in source;
`ios/DossierTap/Sources/{HoldToDrag,HoldRepeat,DragAdjust,SwipeToDelete}.swift` exist.

### 2. Build and test (simulator only)

```
(cd ios/DossierCore && swift test)                     # expect 403 tests, 23 private-fixture skips, 0 failures
cd ios/DossierTap && xcodegen generate
xcodebuild -scheme DossierTap -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
cd ../..
xcrun simctl create qa-dossier "iPhone 17"             # prints a UDID; disposable
UDID=<that id> tools/SwipeQA/run.sh all                # synthetic 180-session data only
```

Fix compile errors first (see "Remaining macOS / Xcode verification" in `CODEX_HANDOFF.md`). Do not continue to
the device until the build is clean and the Phase 2-4 UI tests have been run and their failures understood.
Record the swipe metrics against the build 10 table.

### 3. Find the iPhone

```
xcrun devicectl list devices
xcrun devicectl device info apps --device <DEVICE_ID> | grep -i dossier    # expect 1.0.0 (10)
```

### 4. Make sure no workout is in progress

Ask Henry. Also check: copy the data out (step 5) and look at the end of `Documents/Dossier log.txt`. If the last
entry's date line is today **and** `Library/Application Support/Dossier/prefs.json` does not have
`"finished"` equal to that date, a workout is in progress: stop and wait until Henry taps Finish. Also check no
rest Live Activity is running on the Lock Screen. Then ask Henry to leave the app closed until step 9.

### 5. Back up the app's data (new folder every time)

`devicectl` flags change between Xcode versions: check `xcrun devicectl device copy from --help` first.

```
stamp=$(date +%Y%m%d-%H%M%S)
dest=~/DossierBackups/$stamp
mkdir -p "$dest/app" "$dest/group"
xcrun devicectl device copy from --device <DEVICE_ID> \
  --domain-type appDataContainer --domain-identifier com.henrydossantos.dossier.tap \
  --source / --destination "$dest/app"
xcrun devicectl device copy from --device <DEVICE_ID> \
  --domain-type appGroupDataContainer --domain-identifier group.com.henrydossantos.dossier.tap \
  --source / --destination "$dest/group"        # optional data; a failure here is not fatal
(cd "$dest" && find . -type f -print0 | sort -z | xargs -0 shasum -a 256 > SHA256SUMS)
```

`~/DossierBackups/` is outside the repo. Never commit it. Never delete older folders in it.

### 6. Check the backup

- `shasum -a 256 -c SHA256SUMS` passes inside `$dest`.
- `$dest/app/Documents/Dossier log.txt` exists, is not empty, and its last entries match Henry's most recent
  workouts (ask him what he last logged and when). `wc -l` it and note the count.
- If the log's newest entry is older than an earlier backup's, stop: something is wrong.

### 7. Build and sign for the device

```
cd ios/DossierTap && xcodegen generate
xcodebuild -scheme DossierTap -configuration Release -destination 'generic/platform=iOS' \
  -allowProvisioningUpdates -derivedDataPath build/dd build
app=build/dd/Build/Products/Release-iphoneos/DossierTap.app
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' -c 'Print :CFBundleVersion' -c 'Print :CFBundleShortVersionString' "$app/Info.plist"
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app"/PlugIns/*.appex/Info.plist
security cms -D -i "$app/embedded.mobileprovision" | plutil -extract ExpirationDate raw -o - -
security cms -D -i "$app/embedded.mobileprovision" | plutil -extract TeamIdentifier.0 raw -o - -
```

Expect `com.henrydossantos.dossier.tap`, `11`, `1.0.0`, the widget `com.henrydossantos.dossier.tap.live`, team
`R723VG82L9`. Any mismatch: stop. A different id would install a second, empty app instead of updating.

### 8. Install over the existing app

```
xcrun devicectl device install app --device <DEVICE_ID> "$app"
xcrun devicectl device info apps --device <DEVICE_ID> | grep -i dossier    # expect 1.0.0 (11)
```

`install app` replaces the binary and keeps the data container. Never uninstall first, even if install fails;
read the error instead (usually signing or a device that isn't unlocked/trusted).

### 9. Read the data back and compare

Ask Henry to open the app once (so it launches with the new build), then close it. Then:

```
after=~/DossierBackups/$stamp-after
mkdir -p "$after/app"
xcrun devicectl device copy from --device <DEVICE_ID> \
  --domain-type appDataContainer --domain-identifier com.henrydossantos.dossier.tap \
  --source / --destination "$after/app"
cmp "$dest/app/Documents/Dossier log.txt" "$after/app/Documents/Dossier log.txt" && echo "log identical"
diff -r "$dest/app/Library/Application Support/Dossier" "$after/app/Library/Application Support/Dossier"
```

Expected: the log is byte-identical (build 11 never rewrites the log on launch). `prefs.json` can differ in
order/date bookkeeping (the app re-saves prefs on launch) or settings Henry touched; settings values he did not
touch must be unchanged. A new file in `Documents/Backups/` is normal only if he changed the log. Anything else: stop,
keep both folders, and report; do not restore over the device unless Henry asks, and then only from the newest
backup.

### 10. Report

- Installed version/build (from step 8), provisioning expiry (step 7; Personal Team profiles last 7 days, so
  the app stops launching after that date until it is reinstalled from Xcode).
- Backup folder path and the SHA256SUMS result.
- Log line count before and after, and the `cmp` result.
- Any intentional migrations: none in build 11.
- Swipe metrics vs build 10 and the UI test results from step 2.
