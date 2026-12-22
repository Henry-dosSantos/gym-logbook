# Dossier Tap handoff

## iPhone Duo: start here (2026-12-21, after build 25)

Build 25 (PRs 85-96), the iPhone Duo and Apple Watch work (PR 97), the Excel import cap (PR 32) and Codex's Duo
redesign. The sections below this one are older history; where they differ, this one is right.

Build with Xcode 27.1 or later (the Duo simulator and the hinge API need the iOS 27.1 SDK):
`cd ios/DossierTap && xcodegen generate`, then open `DossierTap.xcodeproj`. Never commit the generated project.

### Rules from the owner

- 1.0 is iPhone only, Duo included. iPad ships later.
- On the Duo, tabs stand on the right where the system puts them there, and at the bottom when it is upright. A regular
  iPhone keeps them at the bottom, and stays in portrait.
- Feel native to the Duo and use its space, with no large empty areas. Keep the regular iPhone's features, order,
  look and animations.
- Log set sits right under the weight and reps controls. On Today, Start and the other buttons are at the bottom, in
  reach of the thumb, with the week just above them.
- Today has no "This week", "Last week", "Streak" or "This month" boxes, no "Last Push" card and no month. No total
  weight lifted anywhere.
- No text cut with "...". Nothing moves after a page or card has landed.
- Never commit a real workout log. The repository is public; the test log is made up (`tools/LaunchTour/make-log.py`).

### Measured on the Duo simulator (Xcode 27.3, iOS 27.2), in points

| Pose | Window | Size class (width) | Notes |
|---|---|---|---|
| Closed | 466 x 678 | compact | Safe area right 84 (clock strip), bottom 34; usable 382 wide. Keypad top at y 410 |
| Open, landscape | 951 x 669 | regular | Safe area right 84 (tabs and clock); about 867 x 635 to use |
| Open, upright | 669 x 951 | regular | Tabs at the bottom. Today and logging are one column |
| Book (half folded) | 951 x 669 | regular | Crease at about x 475: the gap between the two halves sits on it |
| Tabletop (half folded) | 669 x 951 | regular | Crease at about y 475: numbers and lists above it, buttons below |

### Where it lives (`ios/DossierTap/Sources`)

- `Layout.swift`: `ScreenSize.pairs(in:)` says when a page is two halves. `PairedPanes` lays them out, with
  the split on the crease when half folded (the system's `ArrangementView` left the workout page empty after closing and
  opening the phone). `softEdges` dissolves a list at an edge it runs past.
- `Fold.swift`: the hinge (`Fold.of(geo)`, active only when half folded). `Landscape.swift`: which screens may turn.
- `DossierApp.swift`: `PhoneTabs.updateTabTraits()` reads as compact width so UIKit chooses the phone's tab bar, and
  gives each page its real width class back. `PageController.holdSides()` keeps a page's side margins steady while it slides.
- `HomeView.swift`: `widePage`. `WorkoutView.swift`: `twoColumns`, `loggingPane`, `sessionPane`. `HistoryScreen.swift`:
  calendar beside the day. `ProgressScreen.swift`: list beside the chart. `CardCover.swift`: where cards sit.
- Beside the chart the system greys out shapes filled with `Color.primary` (`Theme.text`) in the list's column. Fill them
  with `Theme.ink`; text, symbols and outlines are fine as they are.

### Checking it

- `tools/DuoQA/run.sh` (its header lists the tests) runs the app with the made-up log in whatever pose the simulator is
  in and saves pictures. The inner screen is display 3 and its pictures come out rotated.
- `testFoldLive` and `testFoldTabs` need someone to change the pose: they wait for a file after each change. With the phone
  open flat, `XCUIApplication.frame` is on its side; compare with the window's frame.
- CI runs the core tests, the app build, and a tour of every screen on the smallest iPhone, which also fails on
  motion after landing. CI has no Duo tour. Keep all three green.
- Nothing here has run on a real Duo.

## Earlier history (builds 11-16)

This lets another model resume without the original conversation.
`DEVELOPMENT_HANDOFF.md` (build 10) is the previous handoff and still holds the build and swipe-QA commands.

## Project overview

Dossier Tap is an iPhone workout log (SwiftUI, iOS 26, Liquid Glass) in `ios/DossierTap`. Pure logic lives in
`ios/DossierCore` (Foundation only, tested on Linux). The log is plain text. Design rules: `AGENTS.md` and
`ios/DossierTap/README.md` (black and white, no faint text, native controls, generous touch targets).
Bundle id `com.henrydossantos.dossier.tap`, app group `group.com.henrydossantos.dossier.tap`. Last device install:
1.0.0 build 10. Nothing in this branch changes identity, storage, signing or the log format.

## Current phase

All phases of the "Remaining Implementation Phases 2-5" prompt that can be done without a Mac are done:
Phases 2, 3 and 4 in source, and Phase 5's review, test tooling, build 11 and `LOCAL_DEPLOYMENT.md`.
**Still needed on a Mac:** compile, simulator UI tests, performance traces and the device install. Nothing in
this branch has been compiled; the cloud has no Xcode.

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

## Phase 3 status

| Item | Status |
|---|---|
| 3.1 Tap a planned exercise to edit it | Done in source; needs device check |
| 3.2 Edit a completed warm-up | Done in source; core logic tested |
| 3.3 Swipe left to delete a warm-up, Undo | Done in source; core logic tested |
| 3.4 Warm-up gesture arbitration | Done in source; needs device check |
| 3.5 Existing warm-up sheet kept | Same sheet, same look; edit mode only changes title/button and hides the timer |
| 3.6 Regression tests | Core tests pass; `tools/SwipeQA/QA/Phase3.swift` written, not run |

### 3.1 Direct plan editing

- `PlanTarget.focus` / `DayEditorTarget.focus`: an exercise name. `DayEditor` expands the row whose key matches
  (case/spacing-insensitive) and its existing `onChange(of: expanded)` scrolls it into view. No new editor.
- Today: plan card rows and heading are buttons (`HomeView.planCard`, `editPlan(_:focus:)`). The "Train today"
  sheet's copy of the card is not tappable (`editable: false`), since a full-screen cover can't open from a sheet.
- History: planned/suggested day rows open the editor on that exercise; the day title opens the whole plan.
  The Plan day / Edit plan buttons stay. Logged workouts are untouched (they still expand to edit sets).
- Save/Cancel/discard, drafts, units and rep ranges are the editor's existing behaviour.

### 3.2-3.4 Warm-ups

- Core (`Workout.swift`): `editWarmup(text, entry:, name, index, set, settings)` replaces one warm-up in place;
  `insertWarmup(..., at:)` puts one back (Undo), writing a new warm-up line if none is left. Identity is the
  warm-up's position among today's warm-ups of that exercise, so identical warm-ups are told apart.
- Model (`AppModel`): `editWarmup(_:of:to:)` (never touches rest, draft or current exercise),
  `deleteWarmup(_:of:)` (stops a rest only if it belongs to that warm-up, shifts a later warm-up's rest index),
  `restoreWarmup(_:of:at:)` (shifts the rest index back).
- UI (`WorkoutView`): `warmupSheet: WarmupEditor?` (`.new` / `.edit(name, index, set)`) drives the same
  `WarmupSheet`. Edit mode: "Edit warm-up", "Save changes", close = "Close without saving", the timer control is
  hidden so the timer setting can't change by opening a warm-up. The delete confirm card was removed in favour of
  swipe + Undo; a context menu offers Edit / Delete.
- `SwipeToDelete.swift`: `RowSwipePan` decides within 6 pt (sideways and leftward begins, anything else fails, so
  the scroll view keeps vertical drags); the row `.reservesHorizontalDrag()` so the tab pager never moves while
  revealing Delete. Reveal 88 pt; past 55% width or a fast flick deletes; swiping back or tapping closes; one row
  open at a time (`openWarmup`). A completed swipe cancels the row's tap, so the editor never opens after a swipe.
- Undo row ("Warm-up deleted · Undo") shows for 6 s under the warm-ups, also when the last one was deleted.
- Not done: a warm-up's own rest is not restarted on Undo (deliberate: Undo never starts a timer).

## Phase 4 status

| Item | Status |
|---|---|
| 4.1 Hold plus/minus to repeat | Done in source; timing tested in core |
| 4.2 Hold and drag numeric cards | Done in source; step/value math tested in core |
| 4.3 Gesture priority | Reviewed; see table below; needs device check |
| 4.4 Regression tests | Core tests pass; `tools/SwipeQA/QA/Phase4.swift` written, not run |

### 4.1 Hold-to-repeat (`HoldRepeat.swift`, `.holdToRepeat`)

- UIKit long press (`repeatHoldDelay` 0.4 s, 10 pt tolerance) beside the button's own tap. A tap = one step
  (the button's action). A hold fires one step at once, then `repeatInterval(step:)` (0.13 s easing to 0.04 s over
  20 repeats, about 2 s). The hold cancels the button's touch, so release never adds a step.
- Stops on release, cancel, view removal (coordinator deinit) and `willResignActive`. Timer only exists while held.
  Locks the scroll view and the tab pager while repeating.
- Bounds and increments stay in the existing actions (model `weightUp/Down`, `repsUp/Down`, clamps everywhere).
- Applied to: workout weight/reps +/- (replaced `.buttonRepeatBehavior(.enabled)`; no extra haptic, the draft
  already ticks), warm-up sheet weight/reps +/-, warm-up rest +/-15 (`WarmupDuration`), Settings `StepperRow`
  (rest between sets, progression reps/weight), goal sheet, cardio fields, running rest -15/+15.
- Not changed: native `Stepper`s (rep range sheet) already repeat with acceleration. Planned sets in `DayEditor`
  are typed fields, not steppers.
- Warm-up weight +/- now snaps an off-step typed weight to the grid (122 -> 125/120), like the workout buttons.

### 4.2 Hold and drag (`DragAdjust.swift`, `.dragAdjust`)

- Built on `HoldToDrag` (made generic over coordinate space). Still hold 0.38 s, then drag: up raises, down
  lowers. `dragStep` (core): 14 pt per step, 6 pt dead zone, 3 pt hysteresis. Values always from the start
  (`dragAdjustedValue`): reversing is exact, returning restores the start, no rounding drift, off-grid starts snap on
  the first step. A system cancel (call, backgrounding) restores the start value.
- Feedback: light impact on activation; selection ticks rate-limited to 20/s (off on the workout tiles, whose
  draft already ticks); a subtle highlight and 5% lift (no lift with Reduce Motion).
- Applied to: workout weight (`AppModel.dragWeightStart`/`dragWeight`, bodyweight at the bottom only where
  allowed, Max not draggable) and reps (`dragReps`, 1-100); warm-up sheet weight and reps (the field becomes
  tap-to-type + hold-to-drag until focused); Settings `StepperRow` (steps through its choices).
- Not applied: the warm-up rest field (`WarmupDuration`) keeps its long-press "Off" context menu; giving it a
  drag would make the two fight. Informational cards have no drag.
- Cardio scrubber moved from a SwiftUI long-press+drag onto `HoldToDrag` (0.22 s -> 0.38 s activation, same axis
  lock and 12 pt ticks), so it no longer blocks scrolling.

### 4.3 Gesture ownership (all decided at touch-down or by a still hold)

| Gesture | Owner |
|---|---|
| Tap number | its Button: keypad / wheel (holds cancel this tap) |
| Tap +/- | one step; hold = `HoldRepeat` |
| Move before 0.38-0.4 s, vertical | scroll view |
| Move before the hold, horizontal | tab pager (`PageDrag`), unless the touch began in a reserved region |
| Still hold + drag on a number | `DragAdjust`; scroll and pager locked until release |
| Still hold + drag on an exercise row | reorder (`WorkoutList`, `HoldToDrag`) |
| Tap warm-up / swipe left / full swipe | edit / reveal Delete / delete with Undo (`SwipeToDelete`, reserved region) |
| Sideways on the exercise name | switch exercise (reserved region = visible name only) |
| Tap planned exercise | plan editor on that exercise |

`PageGesture.holds` counts active holds (number drag, row reorder, repeating button); `PageDrag` never begins
while it is non-zero. VoiceOver keeps the adjustable actions on the tiles and the exercise name.

## Phase 5 status

| Item | Status |
|---|---|
| 5.1 Review of the whole diff | Done. Fixed: `leaveWorkout` jumped to Today when a removal happened from History. Coordinators made `@MainActor`, timers hop with `MainActor.assumeIsolated`; no production QA modes (`grep CommandLine Sources` is empty). |
| 5.2 Feature checklist | Source-level only, below. Device behaviour unverified. |
| 5.3 Performance | Not measured (no simulator). `tools/SwipeQA/run.sh swipe` produces the traces and `swipe_metrics.py` prints every requested metric; compare with build 10 below. |
| 5.4 Build and tests | Linux core/store: 403 tests, 380 pass, 23 private-fixture skips, 0 failures. App build, widget build, UI tests, Release config, warnings: not run. |
| 5.5 Build 11 | `CURRENT_PROJECT_VERSION: "11"` in `project.yml`. Bundle ids, app group, team, storage unchanged. Not deployed. |
| 5.6 `LOCAL_DEPLOYMENT.md` | Written: backup-first, install-over, compare, report. |

Build 10 numbers to beat: first workout swipe max gap 34 ms, median workout movement delay 148 ms, workout tracking
p95 18 ms, first Progress-to-Settings max gap 182 ms. No Phase 1 measurements were available.

### 5.2 checklist (source review; "device" = needs a device or simulator check)

- Performance: settle curve changed (device); no new first-visit work (source); Progress cold hitch untouched
  (device, open item from build 10).
- Navigation: Today/Workout tabs, native bar, swipe Today<->Workout, state kept across tabs, name gestures limited,
  keyboard hides the bar, repeat-tap scroll-to-top (Workout added), deep links (`workout` added), safe area via
  hosting controllers (all source; device for feel).
- Scrolling: exercise, numeric and warm-up cards scroll (UIKit holds and a 6 pt row swipe decision); reorder by
  still hold; no selection after reorder (source; device).
- Planning: tap a planned exercise opens and expands it; Save/Cancel unchanged; plans untouched otherwise.
- Warm-ups: sheet unchanged for new warm-ups; edit, swipe delete, full swipe, Undo, identical warm-ups, no timer
  restart on edit, persistence through the normal log save (core tests + source).
- Numbers: hold-to-repeat, hold-and-drag, cancellation, increments and units (core tests + source).
- Existing features: powerlifter mode, unit overrides, ordering, history, calendar, charts, Live Activities, rest
  notifications, preference decoding: not touched by this branch except `inWorkout` callers (reviewed).
  iPad: unchanged path (`AppRoute.usesWorkoutTab` false).

## Extra request: paste text to import (2026-12-18)

- `ImportFlow.swift`: new "Paste into a text box" step (`Stage.write`): a monospaced `TextEditor`, focused on
  open, with a full-colour format example when empty, Clear, and Review (same reader as files: Dossier log or
  Strong/Hevy CSV, via `normalizeImportedText` then `show`). Back from the preview returns to the text box with the
  text kept. The one-tap system Paste button stays.
- The system Paste button was tinted `.white`, so it was invisible in Light appearance; it now uses `Theme.text`.
- Needs a device check: PasteButton contrast in both appearances, keyboard not covering Review.

## Relevant files

- `ios/DossierTap/Sources/DossierApp.swift`: RootView, `PhonePages`, `PhoneTabs`, `PageDrag`, `PageGesture`,
  `DragRegion`, `Slide`.
- `ios/DossierTap/Sources/HoldToDrag.swift`: scroll-friendly hold-then-drag recognizer.
- `ios/DossierTap/Sources/AppRoute.swift`: `AppTab.workout`, `AppRoute.usesWorkoutTab`.
- `ios/DossierTap/Sources/AppModel.swift`: `inWorkout`, `sessionActive`, `atHome`, `enter`, `leaveWorkout`, `finish`.
- `ios/DossierTap/Sources/WorkoutView.swift` (name header, Home button), `HomeView.swift` (`WorkoutList`, names).
- `ios/DossierCore/Sources/DossierCore/Paging.swift` + `Tests/DossierCoreTests/PagingTests.swift`.
- `ios/DossierTap/Sources/SwipeToDelete.swift`, `DayEditor.swift`, `HistoryScreen.swift`.
- `ios/DossierTap/Sources/HoldRepeat.swift`, `DragAdjust.swift`, `Controls.swift` (`StepperRow`), `CardioLog.swift`.
- `ios/DossierCore/Sources/DossierCore/NumericAdjust.swift` + `Tests/DossierCoreTests/NumericAdjustTests.swift`.
- `tools/SwipeQA/QA/Phase2.swift`, `Phase3.swift`, `Phase4.swift`: UI regression tests (synthetic data only). `trace.py` now
  honours a `relaunch` launch argument that reads the saved (synthetic) log instead of regenerating it.

## Test results (Linux, Docker swift:6.1-noble, 2026-12-18)

- DossierCore + DossierStore after Phase 4: 403 tests, 380 passed, 23 skipped (private fixture absent),
  0 failures. Build 10 baseline was 370 (347 + 23); new: 15 `PagingTests`, 6 warm-up tests in `EditTests`,
  12 `NumericAdjustTests`.
- `swiftc -parse` passes on every changed app source, on `Phase2.swift`, and on `DossierApp.swift` after
  `trace.py` instrumentation. SwiftUI/UIKit cannot type-check on Linux: **the app has not been compiled.**

## Build instructions

    cd ios/DossierTap && xcodegen generate
    xcodebuild -scheme DossierTap -destination 'generic/platform=iOS Simulator' CURRENT_PROJECT_VERSION=10 CODE_SIGNING_ALLOWED=NO build
    (cd ios/DossierCore && swift test)

Linux: `docker run --rm -v $PWD/ios/DossierCore:/src -w /src swift:6.1-noble swift test`
(if Docker Hub rate-limits: pull `mirror.gcr.io/library/swift:6.1-noble` and tag it `swift:6.1-noble`).

## Remaining macOS / Xcode verification (none of this has run)

1. Build DossierTap and the widget; fix any type errors. Most likely spots: `UIGestureRecognizerRepresentable`
   signatures in `HoldToDrag`, `HoldRepeat`, `RowSwipe` (iOS 18 API: `makeCoordinator(converter:)`,
   `handleUIGestureRecognizerAction(_:context:)`, `context.converter.location(in:)`); main-actor statics on
   `PageGesture`; `let` inside the `WarmupSheet.tile` ViewBuilder; the `assert` in `PhoneTabs.setWorkout`.
2. Confirm on device that a SwiftUI `Button` still taps normally with a `.gesture(UIKit representable)` attached
   (holdToRepeat, dragAdjust) and that a completed hold cancels the tap (no keypad / no extra step).
3. Run Phase 2-4 UI tests on a disposable iPhone 17 simulator, in a temporary instrumented copy, with the same
   steps as the build 10 swipe tests in `DEVELOPMENT_HANDOFF.md` but `-only-testing:SwipeQA/Phase2`
   (180 synthetic sessions from `trace.py`, a workout running).
4. Re-run `-only-testing:SwipeQA/Swipe/testSwipe` and `swipe_metrics.py`; compare with the build 10 table.
   In "training" mode there are now 5 tabs, so the fixed tab-bar tap x-positions in `Test.swift` select
   different tabs than in build 10; the "taps" mode (no workout) is unchanged.
5. On device: scroll starting on weight/reps tiles, set rows, warm-up rows and exercise rows; long-press reorder
   still works and does not select; swipe beside vs. on the exercise name; the number pad hides the bar and
   restores it; rest countdown keeps running across tabs; Finish lands on Today with the summary; iPad layout
   unchanged; VoiceOver adjustable action on the exercise name.

## Latest verified Git checkpoint

Branch `claude/project-thread-981afb`, verified with `git ls-remote` after each push. See the PR for the head.

## Exact next task

1. On Henry's Mac, follow `LOCAL_DEPLOYMENT.md` steps 1-2: build, fix compile errors, run
   `tools/SwipeQA/run.sh all` on a disposable simulator, and record metrics against build 10.
2. Fix what the UI tests and a hands-on pass find. Tuning knobs: `repeatInterval`, `dragStep` (14 pt per step),
   the page settle clamp (0.2-0.42 s), `SwipeToDelete` thresholds (88 pt reveal, 55% delete).
3. Only then, with Henry present and his workout finished, steps 3-10 of `LOCAL_DEPLOYMENT.md`.

## Build 12 (combined)

Branch `claude/project-thread-981afb` now also contains PR 12 (Progress), PR 13 (swipes, logging, Settings) and PR 14 (History, Home, cardio). Build number 12. Merge notes: Prefs keeps `speedUnit` plus `pinnedKeys/lastActivity/activityDate`; Home's day tap uses PR 13's `Slide` for programmatic tab changes (PR 14's snapshot slide removed to avoid a double animation). Core tests: 408, 385 pass, 23 skipped, 0 failures (Linux).

## Build 13

Adds PR 15 (never save over a log that failed to load), PR 16 (Today plan reps layout, workout names in the week strip, optional week colors) and PR 17 (storage-failure banners, no background audio, iPhone portrait only, CI) on top of build 12. All merged cleanly. Core tests: 430, 407 pass, 23 skipped, 0 failures (Linux).

## Build 14

Adds PR 19 (Progress drag to pin, hold for Combine; History Today inside the calendar), PR 20 (Today pop-out icon controls, in-app workout list, smoother tab motion) and PR 21 (animated opaque cards, logging fixes) on top of build 13. One conflict: PR 20 removed the effort card cover, so PR 21's restyle of it was dropped. Core tests: 433, 410 pass, 23 skipped, 0 failures (Linux).

## Build 15

Adds PR 22 (History date jump, pinned graph point, quick tabs, logging-screen swipes), PR 23 (import: failure reps, review fix, Excel) and PR 24 (advanced lifter mode, Home place, rep ranges, name list actions) on top of build 14. Conflicts resolved in Workout.swift (place + failure-rep filter), HistoryScreen (PR 22's tap-to-edit rows), ProgressScreen (both). Core tests: 463, 440 pass, 23 skipped, 0 failures (Linux). Install with tools/install-build.sh on the Mac.

## Build 16

Adds PR 25 on top of build 15: post-workout Home fits on one screen (name, Completed card, week strip end above View summary; Continue / New workout / Log cardio below the fold), with Settings > Finished workout to pick "Sets in a line" (default) or "Set by set". Long recaps end in a "+N more" row. Install with tools/install-build.sh on the Mac.
