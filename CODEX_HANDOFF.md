# Dossier Tap handoff

Read this first. It lets another model resume without the original conversation.
`DEVELOPMENT_HANDOFF.md` (build 10) is the previous handoff and still holds the build, test and swipe-QA commands.

## Project overview

Dossier Tap is an iPhone workout log (SwiftUI, iOS 26, Liquid Glass) in `ios/DossierTap`. Pure logic lives in
`ios/DossierCore` (Foundation only, tested on Linux). The log is plain text; see `AGENTS.md` and
`ios/DossierTap/README.md` for design rules (black and white, no faint text, native controls).

## Current phase

Phase 2 (navigation, scrolling, gesture conflicts) of the "Remaining Implementation Phases 2-5" prompt.
This branch does Phase 2 only. Phases 3, 4 and 5 are NOT started here.

Starting point: `codex/dossier-tap-build-10-checkpoint` (80f71d9), the newest branch on GitHub. No
`codex/dossier-tap-refinements` branch and no Phase 1 report existed on GitHub when this started. If a local
Phase 1 session produced commits that were never pushed, merge them into this branch on the Mac before building.

## Phase 2 status

| Item | Status |
|---|---|
| 2.1 Contextual Workout tab | Done in source, unverified in Xcode |
| 2.2 Exercise-name swipe ownership | Done in source, unverified in Xcode |
| 2.3 Scroll on exercise cards | Pending |
| 2.4 Swipe performance | Pending |
| 2.5 Regression tests | Pending |

### 2.1 Contextual Workout tab (iPhone)

- Tabs: Today | Workout | History | Progress | Settings. Workout exists only while `model.sessionActive`
  (`today.started && !workoutFinished`). iPad is unchanged (sidebar TabView; Today shows Home or the workout).
- Single source of truth: `AppRoute.tab` (new case `.workout`). On iPhone `AppModel.atHome` is computed from it
  (`tab != .workout`); on iPad it is the old stored flag (`padAtHome`). `AppRoute.usesWorkoutTab` switches.
- `AppModel.inWorkout` = session active and the workout is showing. `sessionActive` = session underway anywhere.
- `PhoneTabs.setWorkout(_:)` inserts/removes one Workout hosting controller at index 1 with
  `setViewControllers(animated: false)` and reselects the previously selected controller by identity, so no page
  rebuilds and the selection never jumps. Changes requested mid-swipe are deferred (`pendingWorkout`) until settle.
- Start (`enter`) sets the tab to Workout. Finish sets Today (summary cover shows over it). Relaunch mid-session
  opens Workout. A session with nothing logged that is finished/left is discarded as before (`leaveWorkout`).
- Tab bar stays visible while logging; it hides only while the keyboard is up (existing `typing` rule).
- The Workout screen's "Home" toolbar button is iPad-only now; on iPhone the Today tab replaces it.
- Repeat-tapping Workout scrolls the workout to the top (`repeatTab` notification).
- `dossier://workout` opens the workout (same as `start` when nothing is running).
- Today tab icon changed to `house` so Workout can use the lifting figure.

### 2.2 Exercise-name and workout-name swipes

- Ownership is decided once, at touch-down, in `PhoneTabs.gestureRecognizer(_:shouldReceive:)`: a touch inside a
  `DragRegion` (`.reservesHorizontalDrag()`) belongs to that control; anything else belongs to the tab pager.
- The workout's exercise name now reserves only its visible text (min 88 x 44 pt), not the full row width.
  A `Spacer` keeps the Progress and Delete buttons on the right. Tap still opens the picker; VoiceOver adjustable
  action still turns the page.
- Today's workout-name menu and "Rest day" title reserve only the name and chevron.
- `DragRegion.isHiddenOnScreen` ignores regions in hidden or transparent ancestors (e.g. a name pushing out).
- `PageGesture` records when the pager owns a touch; name swipes are ignored while it does and for 0.35 s after,
  so a page moving under the finger can never hand the touch to a name.
- Vertical drags never switch exercises: `horizontalPage` needs |dx| > 48 and |dx| > 1.5|dy| (core tests cover it).

## Relevant files

- `ios/DossierTap/Sources/DossierApp.swift`: RootView, `PhonePages`, `PhoneTabs`, `PageDrag`, `DragRegion`, `Slide`.
- `ios/DossierTap/Sources/AppRoute.swift`: `AppTab`, `AppRoute.usesWorkoutTab`.
- `ios/DossierTap/Sources/AppModel.swift`: `inWorkout`, `sessionActive`, `atHome`, `enter`, `leaveWorkout`, `finish`.
- `ios/DossierTap/Sources/WorkoutView.swift`, `HomeView.swift` (`WorkoutList`).

## Tests

- Linux: `docker run --rm -v $PWD/ios/DossierCore:/src -w /src swift:6.1-noble swift test`
  (if Docker Hub rate-limits: pull `mirror.gcr.io/library/swift:6.1-noble` and tag it `swift:6.1-noble`).
- SwiftUI sources cannot compile on Linux; only `swiftc -parse` was run on changed files.

## Remaining macOS / Xcode verification

Everything in the app target. See Phase 2 checklist below once written.

## Latest verified Git checkpoint

Branch `claude/project-thread-981afb`. See `git log -1` on the remote.

## Exact next task

Continue Phase 2 at the first "Pending" row above.
