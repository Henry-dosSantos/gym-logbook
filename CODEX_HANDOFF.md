# Dossier Tap handoff

Read this first. It lets another model resume without the original conversation.
`DEVELOPMENT_HANDOFF.md` (build 10) is the previous handoff and still holds the build and swipe-QA commands.

## Project overview

Dossier Tap is an iPhone workout log (SwiftUI, iOS 26, Liquid Glass) in `ios/DossierTap`. Pure logic lives in
`ios/DossierCore` (Foundation only, tested on Linux). The log is plain text. Design rules: `AGENTS.md` and
`ios/DossierTap/README.md` (black and white, no faint text, native controls, generous touch targets).
Bundle id `com.henrydossantos.dossier.tap`, app group `group.com.henrydossantos.dossier.tap`. Last device install:
1.0.0 build 10. Nothing in this branch changes identity, storage, signing or the log format.

## Current phase

Phase 2 (navigation, scrolling, gesture conflicts) of the "Remaining Implementation Phases 2-5" prompt is done in
source. **Phases 3, 4 and 5 are not started on this branch** (the owner asked for Phase 2 only in this session).

Starting point: `codex/dossier-tap-build-10-checkpoint` (80f71d9), the newest branch on GitHub on 2026-12-18.
No `codex/dossier-tap-refinements` branch, no `CODEX_HANDOFF.md` and no Phase 1 report existed on GitHub. The
owner says a local ChatGPT/Codex session handled Phase 1; if it left unpushed commits on the Mac, merge them into
this branch before building and re-check `DossierApp.swift` (most likely conflict point).

## Phase 2 status

| Item | Status |
|---|---|
| 2.1 Contextual Workout tab | Done in source; needs Xcode build + device check |
| 2.2 Exercise-name swipe ownership | Done in source; needs device check |
| 2.3 Scroll on exercise cards | Done in source; needs device check |
| 2.4 Swipe performance | Settle curve changed; needs re-measure on simulator/device |
| 2.5 Regression tests | Core tests pass on Linux; UI tests written, not run (no Xcode here) |

### 2.1 Contextual Workout tab (iPhone)

- Tabs: Today | Workout | History | Progress | Settings. Workout exists only while `model.sessionActive`
  (`today.started && !workoutFinished`). iPad is unchanged (sidebar TabView; Today shows Home or the workout).
- Single source of truth: `AppRoute.tab` (new case `.workout`). On iPhone `AppModel.atHome` is computed from it
  (`tab != .workout`); on iPad it is the old stored flag (`padAtHome`). `AppRoute.usesWorkoutTab` switches.
  Existing call sites (`model.atHome = false` on Back to workout, row taps, `AppRoute.startWorkout`) navigate
  through the setter, so they did not change.
- `AppModel.inWorkout` = session active and the workout is showing. `sessionActive` = session underway anywhere.
- `PhoneTabs.setWorkout(_:)` inserts/removes one Workout hosting controller at index 1 with
  `setViewControllers(animated: false)` and reselects the previously selected controller by identity, so no page
  rebuilds and the selection never jumps. A change requested mid-swipe is deferred (`pendingWorkout`) until settle.
  One Workout host per session: built on start, released on finish, so no duplicate workout views.
- Start (`enter`) selects Workout. Finish selects Today (the summary cover shows over it). Relaunch mid-session
  opens Workout (as before). A session with nothing logged that is finished or expires overnight is discarded as
  before (`leaveWorkout`). Switching tabs never calls `leaveWorkout`, so a just-started empty session survives tab
  changes; Finish still discards it.
- The tab bar stays visible while logging; it hides only while the keyboard is up (existing `typing` rule).
  Hosting controllers get the bar in their bottom safe area, so the scroll content clears it.
- The Workout screen's "Home" toolbar button is iPad-only now; on iPhone the Today tab replaces it.
- Today tab icon is now `house`; Workout uses the lifting figure.
- Repeat-tapping Workout scrolls the workout to the top (`repeatTab`).
- `dossier://workout` opens the workout (starts the suggested day if nothing is running, like `start`).
- Settings' export preparation skips while a session is active (`sessionActive`, was `inWorkout`).

### 2.2 Exercise-name and workout-name swipes

- Ownership is decided once, at touch-down, in `PhoneTabs.gestureRecognizer(_:shouldReceive:)`: a touch inside a
  `DragRegion` (`.reservesHorizontalDrag()`) belongs to that control; anything else belongs to the tab pager.
- Root cause addressed: the exercise name reserved the full row width (`maxWidth: .infinity` + `contentShape`),
  and Today's workout-name menu did the same. Both now reserve only their visible text (exercise name min
  88 x 44 pt). Tap still opens the picker; the VoiceOver adjustable action still turns the page.
- `DragRegion.isHiddenOnScreen` ignores regions inside hidden or transparent ancestors (a name pushing out).
- `PageGesture` records when the pager owns a touch; name swipes are ignored while it does and for 0.35 s after,
  so a page moving under the finger can never hand the touch to a name.
- Vertical drags never switch exercises: `horizontalPage` needs |dx| > 48 and |dx| > 1.5|dy| (core tests).

### 2.3 Scrolling directly on exercise cards

- Root cause: each `WorkoutList` row had a SwiftUI `LongPressGesture.sequenced(before: DragGesture(minimumDistance: 0))`
  as a simultaneous gesture, which competes with the ScrollView pan on iOS 18+.
- Replaced with `HoldToDrag` (`Sources/HoldToDrag.swift`), a `UIGestureRecognizerRepresentable` long press
  (0.38 s, 9 pt tolerance) that recognizes alongside the scroll pan. Movement before the hold fails it, so the
  scroll wins immediately. Once held, only the enclosing scroll view is locked until release, and touches are
  cancelled for the row's button (no selection after a reorder; `consumedPress` kept as a second guard).
- Reorder math moved to `DossierCore.reorderDestination` (same 6 pt / 12 pt hysteresis) with tests.
- Weight/reps tiles, set rows, warm-up rows and notes are plain Buttons / context menus with no drag gestures:
  they scroll normally. The only other hold-drag on the logging screen is the cardio scrubber in `CardioLog.swift`
  (SwiftUI long press + drag, with `.scrollDisabled(scrubbing)`); it is a numeric-adjust control and should move
  to `HoldToDrag` in Phase 4 (4.2/4.3).

### 2.4 Swipe performance

- Recognition unchanged: `PageDrag` decides at 4 pt with dx > 1.35 dy, no artificial delay; the page tracks the
  finger 1:1 through `UIPercentDrivenInteractiveTransition`.
- Release: was a linear finish at the remaining fraction of 0.28 s. Now `.easeOut` with
  `completionSpeed = pageSettleSpeed(...)`: about 1.6x the finger's own remaining time, clamped to 0.2-0.42 s
  (0.36 s with no speed). Commit rule unchanged (`pageCommits`: project 0.16 s ahead, commit past 24% width).
- No new first-visit work: the Workout host is created when a workout starts (the user is on Today then), and
  History/Progress are still pre-laid-out on launch and on workout start. Inserting the tab does not rebuild the
  other pages.
- Not re-measured (no simulator here). Build 10 baseline to compare: first workout swipe max gap 34 ms, median
  workout movement delay 148 ms, workout tracking p95 18 ms, first Progress-to-Settings max gap 182 ms.

## Relevant files

- `ios/DossierTap/Sources/DossierApp.swift`: RootView, `PhonePages`, `PhoneTabs`, `PageDrag`, `PageGesture`,
  `DragRegion`, `Slide`.
- `ios/DossierTap/Sources/HoldToDrag.swift`: scroll-friendly hold-then-drag recognizer.
- `ios/DossierTap/Sources/AppRoute.swift`: `AppTab.workout`, `AppRoute.usesWorkoutTab`.
- `ios/DossierTap/Sources/AppModel.swift`: `inWorkout`, `sessionActive`, `atHome`, `enter`, `leaveWorkout`, `finish`.
- `ios/DossierTap/Sources/WorkoutView.swift` (name header, Home button), `HomeView.swift` (`WorkoutList`, names).
- `ios/DossierCore/Sources/DossierCore/Paging.swift` + `Tests/DossierCoreTests/PagingTests.swift`.
- `tools/SwipeQA/QA/Phase2.swift`: Phase 2 UI regression tests (synthetic data only).

## Test results (Linux, Docker swift:6.1-noble, 2026-12-18)

- DossierCore + DossierStore: 385 tests, 362 passed, 23 skipped (private fixture absent), 0 failures.
  Build 10 baseline was 370 (347 + 23); the 15 new tests are `PagingTests`.
- `swiftc -parse` passes on every changed app source, on `Phase2.swift`, and on `DossierApp.swift` after
  `trace.py` instrumentation. SwiftUI/UIKit cannot type-check on Linux: **the app has not been compiled.**

## Build instructions

    cd ios/DossierTap && xcodegen generate
    xcodebuild -scheme DossierTap -destination 'generic/platform=iOS Simulator' CURRENT_PROJECT_VERSION=10 CODE_SIGNING_ALLOWED=NO build
    (cd ios/DossierCore && swift test)

Linux: `docker run --rm -v $PWD/ios/DossierCore:/src -w /src swift:6.1-noble swift test`
(if Docker Hub rate-limits: pull `mirror.gcr.io/library/swift:6.1-noble` and tag it `swift:6.1-noble`).

## Remaining macOS / Xcode verification (none of this has run)

1. Build DossierTap and the widget; fix any type errors (most likely spots: `HoldToDrag` API signatures,
   `PageGesture` main-actor statics, the `assert` in `PhoneTabs.setWorkout`).
2. Run Phase 2 UI tests on a disposable iPhone 17 simulator, in a temporary instrumented copy, with the same
   steps as the build 10 swipe tests in `DEVELOPMENT_HANDOFF.md` but `-only-testing:SwipeQA/Phase2`
   (180 synthetic sessions from `trace.py`, a workout running).
3. Re-run `-only-testing:SwipeQA/Swipe/testSwipe` and `swipe_metrics.py`; compare with the build 10 table.
   In "training" mode there are now 5 tabs, so the fixed tab-bar tap x-positions in `Test.swift` select
   different tabs than in build 10; the "taps" mode (no workout) is unchanged.
4. On device: scroll starting on weight/reps tiles, set rows, warm-up rows and exercise rows; long-press reorder
   still works and does not select; swipe beside vs. on the exercise name; the number pad hides the bar and
   restores it; rest countdown keeps running across tabs; Finish lands on Today with the summary; iPad layout
   unchanged; VoiceOver adjustable action on the exercise name.

## Latest verified Git checkpoint

Branch `claude/project-thread-981afb`, verified with `git ls-remote` after each push. See the PR for the head.

## Exact next task

1. On a Mac, build and run the verification list above; fix compile errors first.
2. Then start Phase 3 (direct plan editing, editable and swipe-to-delete warm-ups) from this branch.
   Notes from Phase 2: reuse `HoldToDrag` for numeric hold-and-drag (4.2) and move the cardio scrubber onto it;
   warm-up swipe-to-delete must reserve its row with `.reservesHorizontalDrag()` so the tab pager yields.
