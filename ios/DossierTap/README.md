# Dossier Tap (native iOS, button-first)

The App Store version of Dossier, rebuilt around buttons instead of typing. `ios/Dossier` (the text editor) is the
untouched original it was copied from.

> **Status:** the logic in `ios/DossierCore` is compiled and tested (116 tests, Swift 6.1 on Linux). The SwiftUI
> app in `Sources/` is syntax-checked and its model type-checks against the core, but it has **never been built
> against the iOS SDK**: there was no Mac. Expect a short round of compile fixes in Xcode.

## Requirements

Xcode 26 and iOS 26 (Liquid Glass: `glassEffect`, `GlassEffectContainer`).

```
cd ios/DossierTap
xcodegen generate
open DossierTap.xcodeproj
```

## How it works

The log is still the same plain text as the web app (`11/21`, `Push`, `Bench-290-3/270-5/`). Every tap is one
edit to that text, so a log moves between the web app and this one by copy and paste, and nothing is lost.

**Home.** Today's date, and one big button: the day the app thinks you are doing (whichever of Push, Pull and Legs
you did longest ago, else what usually follows your last day). The other days sit under it, plus Other.

**Workout.** One exercise at a time, the next set already filled in:

| What                  | Where it comes from                                                              |
| --------------------- | -------------------------------------------------------------------------------- |
| Which exercise        | The rest of your last session of this day, in order; then what you usually do    |
| Set 1 weight          | Last session's set 1, raised by the progression rule (Settings)                  |
| Later sets            | The set you just did, moved like last time (straight sets stay straight, pyramids keep their shape) |
| Reps                  | Last session's reps for that set                                                 |
| + / − step            | The exercise's own increment, else the usual jump in its history (7.5 for a cable stack), else 5 |
| How many sets         | As many as last time; then **Log set** turns into **Next: exercise**             |

- Hold + or − to repeat. Tap a number for a wheel.
- Tap the `LB` label to switch to a dumbbell pair (`LB × 2`, written `60s`). Bodyweight is `BW` (written reps only).
- Undo takes back the last set and puts it back in the boxes to fix.
- Tap the exercise name to pick another (Up next, then everything; type only to add a new one).
- Tap the day name to rename the day. The timer next to it is rest since the last set.
- Finish shows the summary and any new best (estimated 1RM above every earlier session).

**Progress** (Home, chart button): every exercise with a trend line; tap for a chart of weight, reps or 1RM and
every session.

**Settings**: progression (reps to move up, weight to add), lb/kg label, export, copy, paste in a log, view the
raw log.

## Design

Black and white only, Dark Mode only (like Apple's Fitness app). SF Pro Rounded for numbers. Squircles everywhere
(`RoundedRectangle(style: .continuous)`). Liquid Glass on controls (steppers, secondary buttons, toolbar); the
main action is a solid white squircle. One spring for every change, numbers roll (`numericText`), haptics on
every set, step and selection.

## Files

| File                    | What                                                                    |
| ----------------------- | ----------------------------------------------------------------------- |
| `AppModel.swift`        | The log text, everything derived from it, every action                  |
| `HomeView.swift`        | Day picker, finished card, date header, formatting                      |
| `WorkoutView.swift`     | The workout screen, number tiles, wheel                                 |
| `ExercisePicker.swift`  | Choose or add an exercise                                               |
| `ProgressScreen.swift`  | Trends and per-exercise charts (Swift Charts)                           |
| `SettingsScreen.swift`  | Settings and the log                                                    |
| `SummarySheet.swift`    | After Finish                                                            |
| `Theme.swift`           | Colours, radii, springs, button styles                                  |
| `IntroView.swift`       | The D intro, unchanged                                                  |

The logic lives in `ios/DossierCore/Sources/DossierCore/Workout.swift` with tests in `WorkoutTests.swift`:
`todayState`, `dayChoices`, `upNext`, `prefill`, `weightStep`, `newBests`, and the edits `startDay`, `logSet`,
`undoSet`, `setDay`.

## Before the App Store

Same checklist as `ios/README.md` (developer account, bundle id, signing, privacy policy URL, screenshots,
TestFlight). Storage is files in Application Support, no `UserDefaults`, so `PrivacyInfo.xcprivacy` needs no
required-reason entries.
