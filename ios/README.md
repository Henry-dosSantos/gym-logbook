# Dossier for iOS (native, SwiftUI)

The native App Store version of Dossier. The web app in `src/` stays the live version until this ships.

> **Status: feature-complete in the simulator, not yet run on a device.** Built with Xcode 27.2 on an M1 Mac
> (iOS 27.2 simulator, iPhone 17). `swift test` in `ios/DossierCore` passes (the fixture tests skip without
> `tests/fixtures/gym-2026.txt`). The editor with inline suggestions, the bar, Lint, Dashboard and Settings all
> work in the simulator. Still to do before the App Store: a device run, signing, and the checklist at the end.

### Running the core tests on Windows

Swift for Windows is installed (`winget install Swift.Toolchain`, with Visual Studio 2022 Build Tools: C++ x64
tools and the Windows 11 SDK). Swift needs the MSVC environment, so run it from an "x64 Native Tools Command
Prompt for VS 2022", or load `vcvars64.bat` first:

```
cmd /c "\"C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Auxiliary\Build\vcvars64.bat\" && cd ios\DossierCore && swift test"
```

The first run may warn that it cannot create the `.build\debug` symlink (Windows needs Developer Mode for
symlinks); the build and tests are unaffected.

## What is here

```
ios/
  DossierCore/                Swift package, no UIKit
    Package.swift
    Sources/DossierCore/      the port of src/core
    Sources/DossierStore/     saving the log as a file, byte for byte
    Tests/DossierCoreTests/   the port of tests/unit
    Tests/DossierStoreTests/  the storage round trip
  Dossier/                    the SwiftUI app
    project.yml               XcodeGen spec (generates Dossier.xcodeproj, which is not committed)
    Sources/                  app entry, editor screen, model, intro, theme
    Resources/                AppIcon (1024 px), PrivacyInfo.xcprivacy
  scripts/make_icon.py        renders the 1024 px icon from design/dossier-mark
```

### DossierCore: the port of `src/core`

Same behaviour as the TypeScript, function for function, so the two apps suggest and flag the same things.

| TypeScript              | Swift                                        |
| ----------------------- | -------------------------------------------- |
| `types.ts`              | `Types.swift`                                |
| `parse.ts`              | `Parse.swift`                                |
| `history.ts`            | `History.swift`                              |
| `suggest.ts`            | `Suggest.swift`                              |
| `fix.ts`                | `Fix.swift`                                  |
| `settings.ts`           | `SettingsRules.swift` (`DEFAULT_SETTINGS` is `defaultSettings`) |
| `stats.ts`              | `Stats.swift`                                |
| `onerm.ts`              | `OneRM.swift` (Wathan formula)               |
| `chart.ts`              | `Chart.swift`                                |
| `dossier-mark.ts`       | `DossierMark.swift` (intro numbers unchanged) |
| (none)                  | `JS.swift`: JavaScript string and regex semantics |

How it keeps the TypeScript's behaviour:

- **Offsets are UTF-16 code units**, as in JavaScript. `Line.from`/`to` and the cursor passed to `suggest` are
  UTF-16 offsets, which is also what `UITextView.selectedRange` gives, so the cursor goes straight in.
- **`Line` and `Entry` are classes**, because the parser shares them by reference (an entry's `dayLine` is the
  same object as the line in `doc.lines`; `suggest` compares lines by identity).
- **Regular expressions** use `NSRegularExpression` through a small `Re` wrapper with "\n" as the only line
  separator, so `$` means the end of the line as in JavaScript. Patterns spell digits `[0-9]`, since ICU's `\d`
  also matches non-ASCII digits.
- **Maps keep insertion order** where the TypeScript relied on it (`spellingIndex`'s `latest` becomes `latest`
  plus `order`), and sorts are stable like `Array.prototype.sort`.
- **Settings** encode to the same JSON as the web app's, so an export from one reads in the other.
- **Dates**: `suggest` and `todayText` take a `Calendar` (local time by default) where the TypeScript read local
  time off a `Date`.

Known differences, all at the edges: ICU's `\s` lacks `\v` and U+FEFF (JavaScript's has them); `\b` uses Unicode
word characters; Swift's `==` on strings treats canonically equivalent Unicode as equal; exercise names with equal
session counts sort with `compare(locale: en)` instead of `localeCompare`.

### Tests

Every case in `tests/unit` that tests `src/core` is ported with the same expectations:
`parse`, `suggest`, `fix`, `related`, `checkpoint3` (`todayText`, `exerciseList`), `fixture`, `settings`, `stats`,
`chart`, `dossier-mark`. Not ported: `effectiveTopInset` (tests the web's `src/viewport.ts`),
`platform-boundary` (a web lint rule), and the CodeMirror half of `roundtrip` (the storage half is
`DossierStoreTests`).

The fixture tests read `tests/fixtures/gym-2026.txt` from the repo (Henry's private log, gitignored) and **skip when
it is absent**. Set `DOSSIER_FIXTURE=/path/to/file` to read it from elsewhere. Never copy it into `ios/`.

### The app skeleton (`ios/Dossier`)

Small on purpose. What it does:

- **Editor**: the whole log in a `UITextView`, IBM Plex Mono 17 pt with 1.5 line height, white on black. Autocorrect,
  smart quotes, smart dashes, spell check and inline prediction are all off, so iOS never changes what is typed.
- **Suggestions**: on every edit and cursor move it parses the text and calls `suggest`. The ghost is drawn faintly
  after the end of the cursor's line, as on the web: a label laid over the text view, never in the text (a widget in
  the text broke long-press Paste on the web). Enter accepts it (else breaks the line), Space accepts ghosts marked
  `space`, Backspace on an empty line hides it: the same keys as the web editor. Accepting inserts the text as if
  typed, so Undo removes it, with a light haptic and the web's brief fade-in on the accepted text. The strip of the
  last two sessions rides above the keyboard; with VoiceOver on, the suggestion is there too as a button.
- **Storage**: `Application Support/Dossier/text.txt` (UTF-8, atomic writes), saved 0.4 s after the last edit and
  whenever the app leaves the foreground. Settings come from `settings.json` beside it, else the defaults.
- **Lock Screen** (`LiveActivity/`, `WorkoutSession.swift`): while a set is being logged, a Live Activity
  counts the rest down on the Lock Screen and in the Dynamic Island. The timer is `Text(timerInterval:)` and the
  minimal Island is a `ProgressView` timer, so both keep ticking if the app is suspended. At zero, if the app can
  still run, a local update (no push) opens the Island and plays the system sound and haptic. The Lock Screen uses
  the system material: clear tint on iOS 26 so Liquid Glass shows the wallpaper, and the system default before that.
  Settings has the switch and the rest length (1:30 unless changed). `NSSupportsLiveActivities` is set in
  `project.yml`. The widget extension is `DossierActivity`; `xcodegen generate` builds it with the app.
- **Tutorial** (`TutorialView.swift`): three pages the first time the app opens (type a line, Return accepts the
  ghost, what the bar is for). Skip is on every page. Settings → How Dossier works plays it again.
- **Bar** (`TabBar.swift`): the frosted bar at the bottom with Dashboard, Copy day, Copy all, Paste, Lint (with
  the flag count) and Settings, and the same slide-to-pick as the web. It hides while the log has the keyboard
  (the suggestion bar shows then) and comes back when it goes. Copy and Paste show a check mark and a light
  haptic. Paste inserts at the cursor so Undo removes it; before the log has been tapped it adds to the end on
  a new line. iOS asks before Dossier reads text copied in another app (the simulator refuses that prompt, so
  test Paste there with text copied inside Dossier).
- **Settings** (`SettingsView.swift`): Progression (reps to hit, how much to add), Custom rules per exercise
  (with Reset to default and Reset all, behind a confirm), and Merged names (new group, add a name from the log,
  remove one; a group is saved once it has two names and removed when it drops below two). Changes save at once
  to `settings.json` in the web app's format and refresh the suggestion at the cursor.
- **Dashboard** (`DashboardView.swift`, `ChartViews.swift`): every exercise logged at least twice, with a
  sparkline and its latest set 1. Tapping one pushes its page: a big readout, Weight and Reps charts (or one 1RM
  chart), Best / Latest / Sessions and the last eight sessions. Drag sideways across the charts, or hold a
  finger on them, to read any session, with a haptic per session; an up-or-down drag scrolls the page instead
  (a UIKit pan that only begins sideways, since a SwiftUI drag there blocked scrolling). The Weight × reps / 1RM
  toggle applies to the list and every page, with the Wathan formula shown in 1RM mode. Points come from
  DossierCore's `chartGeometry`, so they sit where the web puts them.
- **Lint** (`LintPanel.swift`): a half-height sheet that leaves the log visible and usable above it. It shows one
  flag at a time (line, message, the line now, the suggested change), highlights that line in the log and
  scrolls it into view. Fix replaces the line as one edit (one Undo brings it back) and moves to the next flag;
  the arrows step through the flags; Edit closes the panel with the cursor at the end of the line. All flags are
  listed below. Tapping the log closes the panel. Not yet ported: the inline "→ fix" after the highlighted line,
  and Enter / arrow keys on a hardware keyboard.
- **Intro**: the D's halves glide in and lock, driven by `introAt`, then fade over 0.24 s with
  `cubic-bezier(0.32, 0.72, 0, 1)`. Under Reduce Motion the finished mark shows for 0.4 s. It never blocks taps.

What is still missing:

- No keyboard accessory bar (`inputAccessoryView`); the strip sits above the keyboard as a SwiftUI inset instead.
- IBM Plex Mono 2.5.0 is bundled (`Resources/IBMPlexMono-Regular.ttf`, `IBMPlexMono-SemiBold.ttf`, from
  github.com/IBM/plex, SIL Open Font License; the licence ships in the app as `IBMPlexMono-LICENSE.txt`). Its
  faces are named `IBMPlexMono` and `IBMPlexMono-SmBld`; `Theme.mono` also accepts the 1.x names.
- First launch starts with an empty log. To move the log over, copy it from the web app and paste it in.

## On the Mac

1. Install Xcode (from the App Store) and XcodeGen: `brew install xcodegen`, or download a release of
   github.com/yonaskolb/XcodeGen and run its `bin/xcodegen` (Henry's Mac keeps it in `~/Developer/tools`).
2. Build and test the core first:
   ```
   cd ios/DossierCore
   swift test
   ```
   Or open `ios/DossierCore/Package.swift` in Xcode and press Cmd-U. These pass on Windows; on the Mac they
   confirm Apple's Foundation behaves the same (the fixture tests too, with `tests/fixtures/gym-2026.txt` in place).
3. Generate and open the app project:
   ```
   cd ios/Dossier
   xcodegen generate
   open Dossier.xcodeproj
   ```
   Run it on an iPhone 15/16 simulator, then on Henry's iPhone (needs signing, below).

### Still needs a device

- **A device run.** Everything above has run in the simulator only.
- **Signing**: set `DEVELOPMENT_TEAM` in `project.yml` (the bundle id is `com.henrydossantos.dossier`).
- **Long-press Paste** with the inline ghost showing, and Paste from another app (iOS asks permission; the
  simulator refuses to show that prompt).
- **Haptics**: the simulator has none, so check the light taps on accept, the bar and chart scrubbing.
- **Speed**: parsing runs on every keystroke on the main thread. On a synthetic two-year log (330 sessions,
  2,600 lines) one keystroke took 53 ms on an M1 Mac; it now takes about 5 ms (trims that skip copying when there
  is nothing to trim, and per-line results cached by line text). Check it with the real log on the phone.
- **Real iOS behaviour** that the simulator does not prove: keyboard Enter, long-press Paste, safe areas and the
  Dynamic Island, Home Screen launch, offline use.

## App Store checklist

Listing text, URLs, privacy answers, reviewer notes and screenshots are drafted in [`AppStore.md`](AppStore.md).

Done:

- [x] **Icon**: `Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png`, rendered from
      `design/dossier-mark` (white D on black, opaque). Rerun `python ios/scripts/make_icon.py` if the mark
      changes. Xcode makes the smaller sizes; the Release build includes them.
- [x] **Privacy manifest**: `Resources/PrivacyInfo.xcprivacy` declares no tracking, no collected data and no
      required-reason APIs (none are used). If code later uses `UserDefaults`, file timestamps or similar, add
      the required-reason entry.
- [x] **Export compliance**: `ITSAppUsesNonExemptEncryption = NO` is set.
- [x] **Minimum functionality** (guideline 4.2): the lint panel, dashboard and settings are ported.
- [x] **Privacy policy and support pages**: `public/privacy.html` and `public/support.html`, published by the
      Pages deploy once merged to `main`.
- [x] **Screenshots**: five 6.9-inch shots (1320 x 2868) in `AppStore/images/`, from a made-up log.
- [x] **Release build**: builds for devices with no warnings (unsigned until signing is set up).

Needs Henry:

- [ ] Join the **Apple Developer Program** (USD 99 a year, as an individual). Enrolment can take a day or two.
- [ ] Register the App ID **`com.henrydossantos.dossier`** in the developer portal (Certificates, IDs &
      Profiles > Identifiers). It is already set in `project.yml`; bundle ids only need to be unique.
- [ ] Set `DEVELOPMENT_TEAM` in `project.yml`; use automatic signing.
- [ ] **Run it on your iPhone** (Xcode, Run with the phone plugged in) and check the items under "Still needs a
      device" above.
- [ ] Merge to `main` so the privacy and support pages go live; check both URLs open. Turn on GitHub Issues if
      they are off, since the support page points there.
- [ ] In App Store Connect, create the app with the name **"Dossier"** (fallback **"Dossier: Gym Log"**; the
      home-screen name stays "Dossier"). Paste in the listing from `AppStore.md` and answer App Privacy as
      "Data Not Collected".
- [ ] Archive and upload a build (Xcode, Product > Archive > Distribute App), test it through **TestFlight**,
      then submit for review.
