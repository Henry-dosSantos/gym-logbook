# Dossier Tap (native iOS, button-first)

The App Store version of Dossier, rebuilt around buttons instead of typing. `ios/Dossier` (the text editor) is the
untouched original it was copied from.

> The DossierTap scheme builds the iPhone app and embedded widget. Run the package tests in
> `ios/DossierCore` and check touch tracking and haptics separately on a physical iPhone.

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

**Structure.** On iPhone, a native UITabBarController hosts Today, History, Progress and Settings, plus a
Workout tab after Today while a session is underway (it appears on Start and goes on Finish). `AppRoute.tab` is the
one source of navigation truth. A horizontal pan drives an interactive UIKit transition; controls that own a
sideways drag reserve only their visible area, decided at touch-down. The tab bar stays visible while logging and
hides only for the keyboard. iPad and the Duo's inner screen use the same tabs and paging (no sidebar, no
device checks), so folding the phone or resizing a window never moves where Workout lives.

**Home.** Top to bottom: the weekday as a large title; a row of day capsules (the predicted day first and selected,
the other days, then "+" for a new day; selecting only selects); the plan card (the selected day, how many exercises,
and the weight each starts at, as the app predicts it with the chosen effort and place, no reps ("185 lb", "35 lb each", "Max", nothing for bodyweight); a Gym / Apartment capsule on the
card switches place and the plan re-flows); a Full / Maintain / Light segmented picker (with the reason when the
app chose for you); and, pinned at the bottom, the one big Start button. After Finish the same screen shows a summary
card and a glass "Keep going".

**Workout.** One exercise at a time, the next set already filled in:

| What                  | Where it comes from                                                              |
| --------------------- | -------------------------------------------------------------------------------- |
| Which exercise        | The rest of your last session of this day, in order; then what you usually do    |
| Set 1 weight          | Last session's set 1, raised by the progression rule (Settings)                  |
| Later sets            | The set you just did, moved like last time (straight sets stay straight, pyramids keep their shape) |
| Reps                  | Last session's reps for that set                                                 |
| + / − step            | Always 5 lb (2.5 kg). Odd jumps such as a 7.5 cable stack are typed in            |
| How many sets         | As many as last time; then **Log set** turns into **Next: exercise**, after the last one into **Finish workout** |

- Hold + or − to repeat, faster the longer you hold. Hold a number still for a moment, then drag up or down to
  change it (any number with + and −). A quick drag still scrolls or changes tabs. After a typed weight they snap to the step: 122 goes up to 125 or down to 120. Bodyweight
  is offered only for exercises that can be done without weight (`bodyweightPossible`); for a lift with no weight
  yet, Log set opens the keypad.
- The Today tab leaves the workout without finishing it; Today then says
  "In progress" with Back to workout.
  After Finish its title reads "Completed".
- Suggested names read in title case (`properName`, "DB Row", "Bench Press"); the key is unchanged.
- **History** tab (`HistoryScreen.swift`): a month calendar from the first logged month to two years ahead (chevrons,
  a sideways swipe, Today in the toolbar). A dot marks a workout. Planned days have a dotted ring. Suggestions appear in the details.
  Every day can be tapped. A workout shows every exercise and set (tap a set to fix it, `editSet(entry:)`) and, on a
  past day, Add exercise. A past day with nothing reads "Nothing logged." with Add workout, to fill in a missed day
  (`insertWorkout` writes it where it belongs by date, with its year). Today with nothing reads "Nothing yet today.";
  a coming day reads "Nothing planned." with Plan workout.
- **Plans** (`DayEditor.swift`, `PlanStore.swift`, `plans.json`): a day type, exercises in order (hold and drag, or use accessible move actions), and sets. Tap the unit header to switch an exercise between lb and kg. Save commits that choice. An added exercise starts with the sets the
  workout screen would offer; picking a usual day type on an empty plan fills that day's whole workout. Plans live
  apart from the log, so a plan never counts as a workout; past plans drop off on launch. Today's plan steers Home
  (its day first, its exercises on the plan card) and the workout (planned order, sets and set count).
- **Suggestions** (`trainingPattern`, `suggestedDays`, `suggestedWorkout` in `Plans.swift`): once the last eight
  weeks show a rhythm (4+ workouts over 3+ weeks; a weekday trained in at least half the weeks), coming training
  days get a suggested workout. Plan it saves it as is, Edit changes it first. Each training
  weekday keeps its own day type when it has one (Push on Mondays); otherwise day types rotate from the last
  workout, in the Split setting's order or the log's own.
- Tap the weight or the reps to type them on the app's own number pad (0 is bodyweight), part of the card with Done
  under the thumb (`NumberPad.swift`).
- Barbell lifts: tap the bar on the Weight card and the pad shows plates. A tap puts one on each side, a tap on one on
  the bar takes it off, and the weight adds up.
- Tap the `LB` label to switch to a dumbbell pair (`LB × 2`, written `60s`). Bodyweight is `BW` (written reps only).
- Undo takes back the last set and puts it back in the boxes to fix. Tap any logged set to fix its weight or reps in
  place, or delete it (`editSet`); the sets after it stay as they are.
- Tap the exercise name (or **Add exercise** at the end of the screen) for the exercise screen, a full-screen view of
  its own. Adding is the main action: a "New exercise" field at the top, focused on open, with Add beside it, and
  "Did you mean ..." under it when a new name is close to an existing one (`closeMatch`; never
  blocks your own spelling). Below, the same text filters Yours (Up next, then everything) or the Catalog
  (`catalogGroups`, folded by body part; a search looks through all of it). Names are matched by key (case and spacing aside), so a catalog pick that is already
  yours logs under yours. Rename the exercise on screen from its card, or any of yours with a long press
  (`renameExercise` rewrites the log; its settings, goal and apartment flag follow; renaming onto another exercise
  joins the two).
- **Moving on.** Swipe the exercise name or choose a row. Hold and drag the row to reorder it.
  Order exercises by completion is on by default. Each exercise moves once when its working target is reached.
  You can change this in Settings. The plan stays intact.
- **Delete an exercise.** The trash circle beside the exercise name, or Delete on a Today row, or (after Finish) hold a
  row on the Completed card for its trash button. It removes every set and note of it from today.
- **Asking or Undo.** What Undo brings back whole is done at once, with an Undo bar for 10 seconds (`UndoBar`,
  `AppModel.deletionForUndo`): sets, warm-ups, exercises, cardio, goals, muscle groups. The app asks first only where
  there is no Undo, or more happens than was tapped: restoring, merging two exercises, replacing a plan made by hand,
  discarding edits, a place's spot, a swipe on the Completed card. Deleting a whole workout takes a second tap and has Undo.
- **Max.** The weight keypad and the set editor have a Max button: the whole stack, for a machine you have maxed
  out. Logged as `max-8`, shown as "Max".
- **Bands.** An exercise with "band" in its name is logged with a band in place of a weight: a color, a thickness or
  both. Logged as `red thick band-12`, shown as "Red thick". Minus and plus change the thickness. "Use weight" on the
  Band card goes back to pounds, and "Use band" on the Weight card the other way. Sets already logged stay as they are.
- **Notes.** A note on the exercise (the pencil in the Sets card, or Note on a Today row) and on any set (tap the
  set; the note field is under the numbers). They are kept in brackets on the exercise's line, which the parser
  already ignores: `Bench (felt heavy)-290-3 (paused)/270-5/` (`lineNotes`, `setExerciseNote`, `setSetNote`).
  Brackets and slashes typed in a note become `[ ]` and spaces so the line still reads the same.
- **Variants.** Up next never offers a variant of something already done today: plurals and equipment or position
  words are set aside, so after Calf raises it will not suggest Calf raise machine or Seated calf raises (`related`).
- Tap the title (the day) for effort, Apartment, or to rename the day. The rest timer capsule sits at the top left
  while it runs.
- After the working target, Log set changes to Next when there is another exercise.
  One more set remains available ("One more"). With nothing left to log it changes to Finish workout, also on Today.
- **Drop sets.** Right after a set, "Drop set" beside Undo stops the rest and puts about 20% less on the
  tiles (last time's drop at the same weight, when there was one). "Log drop" adds it to that set, and the rest starts.
  It stays one set for every count, target, record and chart. In the log it is in the set's brackets, which the parser
  ignores: `Leg extensions-230-9 (@8; drop 185-7, 145-6)/` (`DropSet.swift`). Undo takes back a drop before its set.
  A bodyweight set drops reps, a timed one time. On the Watch, Drop stands beside Undo during the rest and in the list of
  today's exercises. In Edit workout, a set's card has "Add a drop set"; tap the drop to change it.
- Note and Finish sit apart at the top right; Finish is the solid white one. The note button writes one note for the workout, kept in the log as a `Note: ...` line. It shows on
  the workout, the summary and the finished card.
- Sets read as words everywhere: "290 lb for 4 reps", "60 lb each for 10 reps", "Max for 6 reps" (`Format.set`).
- Finish shows the summary and any new best (estimated 1RM above every earlier session).

**Effort.** Home has two icon-only controls at the top right, place (Gym / Apartment) and effort (Normal / Steady /
Light). A tap pops the choices out of the icon as mini buttons; there is no menu or sheet. The workout name drops the
app's own list of workouts. Effort is remembered for next time:

| Mode     | What changes                                                                                      |
| -------- | ------------------------------------------------------------------------------------------------- |
| Full     | Everything above, including progression                                                          |
| Maintain | Set 1 repeats the reference weight (no progression); one fewer set                                |
| Light    | Every set at about 85% of the reference, rounded to the step (never below one step); one fewer set |

- It is written in the log as a note on the day line, `Push (light)` or `Push (maintain)`, which the parser already
  ignores, so the day type and the push/pull/legs rotation are unchanged and the text still works in the web app.
  Tap the day name in a workout to switch mode or rename the day.
- **Reference session.** Predictions (weights, reps, set count, "Last ...") come from the last Full session of an
  exercise, so a bad day never drags the next one down. Progression only sees Full sessions. With no Full session
  yet, all sessions are used.
- **Break rule.** After 14 or more days since the last entry the picker starts on Light, with "N days off. Easing
  back in." under it.
- **Missed reps** (any mode). If the set before fell 2 or more reps short of the reference's same set, the next
  prefilled weight drops one step.

**Other sport.** Settings > Other training: type your sport (any word; nothing says BJJ unless you typed it), pick the
weekdays you train it and whether those days start on Maintain or Light (never heavier than what you last chose).
Home then shows why ("Soccer today. Keeping it light."; "Training today..." with no name). Older files with
`bjjDays` / `bjjEffort` still load.

**What a workout lists.** What the day usually holds at that place, learned from the log (`routine`, core Routine.swift),
with no exercise or split built in. Two in a row change it: skipped once stays, skipped twice leaves; done once is
offered under the list, done twice joins it. Someone who alternates versions of a day gets the one whose turn it is.

**Apartment.** A day starts at the place of the last workout; picked on Today for one day, or tagged on the day line as
`(apartment)`. Suggestions, "Last time" and set counts then come from your apartment sessions first. In the exercise picker: Up next, At the
apartment, All exercises; long-press a row for "Not available here" to hide equipment the apartment lacks from Up next.

**Places.** Settings > Places adds the user's own places beside Gym, Apartment and Home (`PlaceList`, core Places.swift).
One is written on the day line by name after a mark, `(light, place: Iron Temple)`, so the log reads the same whatever
Settings lists. Each place has one row: "I'm here now" on it, the rest in the menu that holding or tapping it opens.
Removing one takes it off the lists and forgets its spot; renaming one rewrites that tag and nothing else. All but the
gym follow the same rules as the apartment.

**Splits.** Settings > Split: learn from the log (default), Push / Pull / Legs, Upper / Lower (A/B), Full body, or
your own ordered list. The day after the one you did most recently comes first.

**Rest timer** (off by default, Settings > Rest timer). Logging a set starts it; a capsule with a ring and
the seconds appears at the top left, tap it for the big timer (a 240 pt ring, the next set, and three small glass
capsules: -15 / Skip / +15). Ticks at 3, 2, 1 and a success
haptic at zero, and a local notification so it buzzes with the screen off (permission asked when you turn it on).
Each exercise can have its own rest: hold its card in the workout, Settings > Rest timer > Rest for each exercise, or Keep on
the rest card. Without one it gets the rest in Settings, 30 seconds more for a main lift (`isMainLift`, by its name).

**Export for AI** (Settings > Your log): a Markdown file (`Dossier log.md`) via the share sheet (which has Copy).

**No faint text.** Every piece of text is either there for a reason at full `Theme.text` colour, or it is deleted:
no `.secondary`, no dimmed labels, no captions or Form footers. The only message under the effort picker is the
reason the app chose a mode for you.

**Finish.** Two green half circles close around a checkmark as the workout name and totals appear.
The animation settles in under a second. Reduce Motion and reopening a summary show the finished state.
The totals count exercises and working sets, plus cardio time where applicable. Each lift has aligned set
columns with its own weight units and reps. Extra sets and accessibility sizes use full set descriptions.

**Progress** (its own tab): every exercise with a trend line; tap for a chart, the goal card (the only way to set
or edit a goal) and every session as a lazy list of set tables, newest first.
Hold an exercise and drag it: up to pin it, onto a muscle group or the tray at the bottom to move it there, or onto New
group to make one (`ProgressDrag.swift`). A group you made can be renamed or deleted by holding its header, and goes with
its last exercise. Groups live in the settings (`ProgressOrganization`) and never change the log.

**Sets.** `SetTable.swift`: `SessionPills` is one workout under an exercise's chart (date left, day, tags and unit
right, then the sets as pills, a personal best in orange, which a line above the cards explains); `SetRows` is the workout's sets so far, a row per set.

**Settings**: the app's own cards (`SettingsCard`, `Controls.swift`), not a stock `Form`. Every card has a
plain-words line under it saying what it does. "Tutorial" replays the walkthrough; then progression (reps to
move up, weight to add), lb/kg, Other training, Split, Rest timer (including "Speak when rest ends" and the phrase), Warm-ups, Feedback (Shake to report, and Feedback reports), Your log (Import, Export, Export for AI, View log;
Copy log and Copy for AI were dropped because the share sheet already has Copy) and Backups (Earlier versions, which
are the snapshots; "Show in Files" was dropped since the folder already shows in the Files app).

**Walkthrough.** The real app on a made-up history, one highlighted control at a time (`Walkthrough.swift` runs it, `WalkthroughSteps.swift` holds the steps and their words, `WalkthroughOverlay.swift` draws it). In the app it is called the tutorial. Offered on setup's last page ("Start the tutorial", suggested), once for people who set up before it existed (`Prefs.tutorialSeen` is missing in their file), and in Settings > Help and tips.
Someone new does one practice workout, about a minute, and nothing in it is only to be read: Start, Log set, swipe to the next exercise, Finish, the summary. From setup it starts right there; people who set up before see a first card, which also asks about classes. After it comes a list of topics to pick from, or leave with "I'm ready to train": More in a workout (Fill ramp, typing a number and plates, places, rest, drop sets, holding an exercise), Look back and plan ahead (a day in History, fixing or moving a workout, a coming day), Charts and goals (a lift, sliding on its chart, the strip and zooming, goals), Your classes (only for those who take them), and Watch, widgets and Siri (one card). Someone new also gets Dark, Light or Auto under that list. "I need your feedback" (`FeedbackCard`: shake the phone on any screen) comes once, after their first own workout and its summary (`Prefs.feedbackDue`, set at the end of a first setup). A shake on that card closes it and opens the report. From Settings the list comes first, with the practice workout on it.
Skip in someone new's practice workout ends the tutorial; in a topic it goes back to the list. Where there is something to do, Next appears after 8 seconds, or at once with VoiceOver, and does it for the user. Where there is only something to look at, a tap anywhere goes on.
The history is `SampleLog` (DossierCore) in a second `AppModel` with its own route, plans and goals (`AppModel.isSample`). It lives in memory only: no file, backup, iCloud, Health, Watch, widget, Live Activity or notification. Every topic starts on a fresh one, so none depends on another. `AppRoot` swaps the whole app over to it and back, so the user's own log is never open to a tap in the walkthrough, and closing the app partway leaves nothing behind. Anything new that saves or publishes from `AppModel` must check `isSample`. A screen's control becomes a step by tagging it with `.coachMark`. `UITests/WalkthroughTour.swift` does every topic, closes the app partway and compares every file; `tools/ModelCheck` does every step on the model alone, on Linux.

**First launch.** With an empty log, `SetupFlow` comes before Home, in three pages: Welcome with the way in (Import with AI, Import a file, or Start fresh, suggested), How do you train (classes and split), and You're set (the unit, suggested by region, and the tutorial to start or skip). Only what the app can't guess is asked, as Apple's Onboarding page says. An import that names no unit is asked about on the last page. The look (dark), rest (1:30), RPE and 1RM (off) and Home's week colors (on) are not asked about; they are in Settings. Every page has the suggested choice picked (orange edge and a Suggested tag, `SetupChoices`) and the main button in the same place, so tapping Continue walks straight through. Setup has its own flag (`Prefs.setupDone`, defaulting to `onboarded` for older files) because an import during setup marks the log onboarded. Settings > Set up again replays it, starting each page on what is set now. Settings > Your log > Import opens `ImportFlow` on the same two choices: Import with AI (suggested) and Import a file (CSV, Excel, or a Dossier backup). There is no paste-a-log box. Import with AI copies `aiImportPrompt` (the schema, rules that keep remarks out of names, a before/after example that tests parse). The chatbot answers twice: first a numbered list of every change to the person's information (merged spellings, doubtful years, likely typos, unreadable lines), ending with "Reply "Approve all" ..."; after the reply, the log only, changing only what was approved. The app's Paste button takes that log; Review shows sessions, exercises, working sets, new sessions and any lines the parser flagged. Import adds only sessions whose date is not already in the log (`mergeLogs`). A file replaces the log, asking first ("Replace your log?") when it already has workouts. The text is decoded (UTF-8, then
UTF-16, then Latin 1), a BOM is dropped and line endings become `\n` (`cleanImportedText`, `normalizeImportedText`),
then a preview card shows the workout count, date range, exercise count and the three most-done exercises
(`summarize`). A log that
already has workouts counts as onboarded, so existing users never see the welcome (`Prefs.onboarded`). The welcome
says what the import is for (Dossier learns the split, exercises and weights and fills every workout in), and the
import screen promises to keep everything it can read and say what it could not: the preview lists every line the
parser flagged (`importIssues`), which is still imported as written, and CSV rows left out for an unreadable date. The app never sends the log to a model.

## Design

Black and white only, Dark Mode only (like Apple's Fitness app). SF Pro Rounded for numbers. Squircles everywhere
(`RoundedRectangle(style: .continuous)`).

- **One primary action per screen**, at the bottom in thumb reach (60 pt, radius 22): Start, Log set, Close.
  Everything else is visibly secondary: small glass capsules and circles.
- **Liquid Glass is the functional layer** (tab bar, toolbars, the bottom action area, steppers, day capsules).
  Content (plan card, options, set tables, list rows) is solid `Theme.tile` squircles. Rules (from the
  `swiftui-liquid-glass` skill in `.claude/skills`): every row of several glass controls sits in one
  `GlassEffectContainer` (day capsules, chart ranges, weekday toggles, steppers, rest buttons, the workout's bottom
  area, Welcome and Import buttons); `.glassEffect` comes last, after layout and appearance; `.interactive()` only on
  things you can tap (the save-error capsule is plain glass); buttons that replace each other share a
  `glassEffectID` so the glass morphs (Log set into Next, Choose a file into Import);
  a selected choice is `Glass.choice(selected:)`; every 60 pt action uses `Theme.actionHeight` and
  `Theme.radiusButton`. No `#available(iOS 26, *)` fallbacks: the deployment target is iOS 26.
- **The app's own controls over stock ones** where Apple's would look generic: `ChoiceBar` (glass capsules) for
  segmented choices, `DossierToggleStyle` (white track, black knob when on) for switches, `StepperRow` for steppers.
  System structure stays native: `TabView`, toolbar items, `toolbarTitleMenu`, sheets.
- **Dynamic Type**: text styles with `.fontDesign(.rounded)`; the only fixed sizes are the giant numbers (weight
  and reps, the timer, the 1RM readout), all `@ScaledMetric`.
- **Grid**: 20 pt margins (32 pt on regular width), 24 between sections, 12 within a group, 44 pt minimum tap targets.
- **Fluid buttons.** Every button should feel like liquid that follows the finger, stretches and bounces back, even
  on a tap. Glass controls get this from `.interactive()` glass; the primary button is interactive glass tinted solid
  with a black label. Tappable things that are not glass (number values, list rows, cards) use `.buttonStyle(.fluid)`
  from `Theme.swift`: they give under the finger and spring back past their size before settling (not with Reduce
  Motion). It is driven by the press state, not a drag gesture, because a drag gesture on a row inside a ScrollView
  steals the scroll.
- **1.0 ships on iPhone only, iPhone Duo included** (`project.yml`, `TARGETED_DEVICE_FAMILY` 1). iPad comes in a later
  version: its layouts stay in the code, because the Duo's open screen uses the same wide ones.
  Tall cards float centred with rounded corners when both size classes are regular (`CardStage.floats`). On a
  half-folded iPhone Duo, a floating form stays on one usable surface when there is room.
- **Adaptive layouts.** Use the size classes and actual available space. UIKit places the phone tabs beside
  the camera on the Duo outer display and in open landscape. The inner display in portrait uses bottom tabs.
  Keep the side insets steady while a tab slides into place. On iOS 27.1 and later, `PairedPanes` uses
  `ArrangementView` to follow an active fold. Earlier systems use proportional columns.
  - **Today** has the workout and its list on the left. On the right are the goal, the trend lines, the week and,
    at the bottom in reach, the buttons. In tabletop mode the lists stand on the upper half.
  - **Workout** puts weight, reps and Log set together, with the session list scrolling independently.
    In tabletop mode the controls move onto the lower surface. In a narrow window the screen uses the
    phone sequence.
  - **History** pairs the calendar with the selected day. **Progress** pairs the library with the chart
    when both fit and carries the selection into the single-column navigation stack.
  - **Settings** puts quick controls next to the searchable list on wide screens. The plan editor, rest
    timer and finish summary fit their contents side by side when the card has room.
- One spring for every change, numbers roll (`numericText`), haptics on every set, step and selection.

### Haptics

| Where                                              | Feel                                                     |
| -------------------------------------------------- | -------------------------------------------------------- |
| Primary buttons (Start, Log set, Close)              | Medium impact on touch-down                              |
| Glass buttons (Undo, day capsules, banner)       | Light impact on touch-down                               |
| + / − steppers                                     | None on press; one selection tick per value change       |
| Toolbar buttons, exercise name, number tile        | Light impact when the sheet opens                        |
| Effort picker, day capsules, exercise switch, draft changes | Selection tick                                  |
| A set logged                                       | Success, after the press impact                          |
| Finish reward                                      | Success when the checkmark lands (`Haptics.swift`) |

## Files

| File                    | What                                                                    |
| ----------------------- | ----------------------------------------------------------------------- |
| `AppModel.swift`        | The log text, everything derived from it, every action                  |
| `HomeView.swift`        | Day capsules, plan card, effort picker, finished card, `Format`         |
| `SetTable.swift`        | A workout's sets as pills, and the rows of the workout going on         |
| `Layout.swift`          | Size classes (`ScreenSize`), `fillingScroll`, `FillOrScroll`            |
| `NumberPad.swift`       | The number pad, its plates, and the number typed on it                  |
| `WorkoutView.swift`     | The workout screen, number tiles, weight keypad, reps wheel             |
| `ExercisePicker.swift`  | Choose or add an exercise                                               |
| `ProgressScreen.swift`  | Trends and per-exercise charts (Swift Charts)                           |
| `ProgressDrag.swift`    | Holding and dragging an exercise to a pin or a group, and Undo          |
| `SettingsScreen.swift`  | Settings and the log                                                    |
| `ImportFlow.swift`      | The AI / file / preview import flow                                      |
| `SetupFlow.swift`       | First-run setup pages and the suggested-choice rows                      |
| `SummarySheet.swift`    | After Finish                                                            |
| `Theme.swift`           | Colours (and the one green), radii, springs, button styles, `.fluid` press style, press haptics |
| `RestTimer.swift`       | Rest ring, big timer sheet, clock format                                |
| `RestLength.swift`      | One exercise's own rest: the card in the workout, the list in Settings  |
| `RestNotifications.swift` | The local notification for the end of a rest                          |
| `RestSpeech.swift`      | The spoken cue when a rest ends, and the silent hold that keeps it on time |
| `Haptics.swift`         | The finish reward's UIKit haptics                                       |
| `LaunchGate.swift`      | What waits until the app is on screen; it opens with no animation       |

The logic lives in `ios/DossierCore/Sources/DossierCore/Workout.swift` with tests in `WorkoutTests.swift`:
`todayState`, `dayChoices`, `upNext`, `prefill`, `targetSets`, `weightStep`, `newBests`, `effortOf`,
`daysOff`, `startingEffort`, and the edits `startDay`, `logSet`, `undoSet`, `setDay`, `setEffort`.

## Lightweight

No third-party dependencies, no network, no analytics; every asset is an SF Symbol or a system font. The log is two
small files. The spoken rest cue's switch and phrase are the only `UserDefaults` values.

One tap that changes the log re-parses the text once (`AppModel.apply`) and works out each derived value once
(`refreshAll`); taps that do not change the text (steppers, picking an exercise) do not parse. The core caches
per-`Doc` results (sessions per exercise, spellings), so a tap's questions share one pass over the log.
`PerformanceTests` times it on a synthetic 3-year log (624 workouts, 127 KB, 5100 lines); run
`swift test -c release --filter PerformanceTests`. Measured on a Linux x86 container (a phone differs):

| One tap (parse + everything)   | Before | After |
| ------------------------------ | ------ | ----- |
| Release                        | 205 ms | 39 ms (parse 33 ms) |
| Debug                          | 271 ms | 142 ms |
| Progress tab, `progressList`   | 54 ms  | 8 ms (release) |

The remaining cost is the parser; a log tap is about 2.5 frames, the rest of a tap is under 7 ms.

## Import, dates, units, accessibility

- **Import.** Setup's first page and Settings > Your log > Import offer Import with AI (suggested) and Import a file (a Dossier backup, a Strong / Hevy CSV, or Excel). An import adds to the log after a confirm; it never replaces it. Import with AI copies a prompt any chatbot can follow: it reviews the log first and lists every change it wants to make, waits for "Approve all", then answers with Dossier's format only: a date line (`11/21/26`), a day type, then `Name-weight-reps/weight-reps/`. Dumbbell pairs end in `s` (`60s`). Bodyweight omits the weight. The whole stack is `max`. A warm-up is its own line, `Name (warm-up)-95-5/135-3/`. The pasted answer is validated, previewed (workouts by month and year, exercises, new sessions, errors), and added unless that workout is already in the log. On a day already logged, one that looks like the same workout (its name, or at least half of its sets) stays out and any other becomes that day's next one, `11/21/26 #2`. A CSV row with a time or a distance in place of reps is a set that says so (`Plank-60s/`, `Farmers Walk-70-40m/`), or a cardio line for a run, a bike and the like. When a file names no unit the preview asks pounds or kilograms. CSV columns are found by header name; CSV warm-ups keep their warm-up tag; the preview says where it came from and how many rows were skipped, and the units preference follows the CSV. Equipment moves into the name ("Bench Press (Barbell)" becomes "Barbell Bench Press"), so barbell, dumbbell and machine variants stay separate exercises.
- **Warm-ups.** Before the first set the suggested ones stand under Log set as outlined pills: "Fill all 4" logs them, "Do my own" types them one at a time (with nothing to suggest, a plain Warm-up button).
  Type seconds or minutes and seconds, adjust by 15 seconds, or enter 0 for Off. The initial duration is 1:00.
  Saving remembers the duration in Settings. The master timer switch controls both kinds of rest.
  Logged ones are one row of filled pills: tap one to change or delete it, hold it for the menu, + adds another.
  They never count as working sets.
- **Dates.** New entries are written with the year (`12/2/26`). Older year-less entries still work: their year is inferred from the written years around them and from today. A second workout on the same date is a new entry whose date line ends in `#2` (`11/21/26 #2`), then `#3`. The first session that day has no suffix, so an old log is never rewritten. History lists each session. Streaks and the week dots count the day once. Import keeps a session when that date and session number are not already there.
- **Finish.** A personal best highlights the matching set. When there are no awards and space permits, the summary includes a workout insight.
- **Units.** Explicit exercise choices in Plan or logging take priority over the optional Powerlifter kg
  defaults for barbell compounds, then the general lb or kg setting. All conversions use the original log unit. With kg and no custom setting, the step and the progression increment are 2.5.
- **Accessibility.** Each set row reads as one sentence ("Set 1, 290 lb for 4 reps, best set"); the weight and reps tiles are adjustable (swipe up or down); the steppers say "Increase weight" and so on; the summary reads each lift with its warm-ups, working sets and personal best. The finished card and the goal card each read as one element.
- **Goals on the finish screen.** Goals are celebrated once. When a personal best matches a goal, both share one row.

## Backup

Three layers, so a log is never lost:

1. **Files.** The log is `Dossier log.txt` in the app's Documents folder, shown in the Files app under On My iPhone > Dossier (Settings > Backups explains where). Earlier builds kept it in Application Support; it is copied over once at launch, never overwriting.
2. **Snapshots** in Documents/Backups (`DossierStore/Backups.swift`, tested): the first change of each day saves the log as the day started (last 30 days kept), and an import, a restore or an iCloud copy always saves the current log first (last 10 kept). Settings > Backups > Earlier versions lists them, with how many workouts each holds and the last one, and puts one back. Both folders are in the device's normal iCloud backup.
   A log file that is there but fails to load (`DossierStore/LogFile.swift`, tested) is never treated as empty: the app shows `LogProblemView`, writes nothing to the log, and reads it again on every return to the app. The user can set the file aside; it is moved, untouched, to `Dossier log set aside <date>.txt` beside the log.
3. **iCloud Drive** (`CloudSync.swift`, decisions in `DossierStore/CloudBackup.swift`, tested): when the app has the iCloud capability, the log is copied to the app's iCloud container after every save, with one copy per day (60 kept). It is a backup, never a sync: a log with workouts in it is never replaced. A phone with an empty log (a new one with the same Apple Account) gets everything back from the welcome screen without doing anything; another phone's newer copy is kept in Earlier versions. Without the capability this stays off and layers 1 and 2 still work.

Beside each copy of the log, in both layers 2 and 3, is a "Dossier setup" file with everything else: plans, goals, exercise names and rules, units and the other settings (`DossierCore/SetupBackup.swift`, tested). Putting a copy back puts those back too. A copy from before they existed has the log alone, and leaves the phone's own as they are. What goes in is listed setting by setting (`Prefs.CodingKeys.isBackedUp`, `DeviceChoices`): a new setting does not compile until it is put on one side, and nothing read from Apple Health may be on the backed-up side (Guideline 5.1.3(ii)). `tools/BackupQA/run-ci.sh` runs all of it in a simulator with a plain folder standing in for iCloud. Real iCloud needs the paid team and two installs in TestFlight.

To turn on iCloud Drive (on the Mac, once): Xcode > DossierTap target > Signing & Capabilities > + Capability > iCloud > tick iCloud Documents > add a container (e.g. `iCloud.com.yourname.dossier`). Then add it to `project.yml` so `xcodegen generate` keeps it:

```yaml
    entitlements:
      path: Resources/DossierTap.entitlements
      properties:
        com.apple.developer.icloud-container-identifiers: [iCloud.com.yourname.dossier]
        com.apple.developer.icloud-services: [CloudDocuments]
        com.apple.developer.ubiquity-container-identifiers: [iCloud.com.yourname.dossier]
```

The developer team: an app shipped from a friend's team lists the friend (or their company) as the seller on the App Store. Fine for TestFlight; for a public release under your own name, use your own Apple Developer Program membership (apps can be transferred later, with some steps).

## Before the App Store

Same checklist as `ios/README.md` (developer account, bundle id, signing, privacy policy URL, screenshots,
TestFlight). The log and its settings live in files. The spoken rest cue (on or off, and the phrase) is the
one thing in `UserDefaults`, via `@AppStorage`. `PrivacyInfo.xcprivacy` declares that as `CA92.1` (app-only
preferences, not used for tracking).

## Lock screen

A Live Activity (`Sources/Live/`, `LiveWidget/`) is the rest between sets. It starts when a workout is in progress
and shows a countdown after Log set. It ends on Finish.

- Lock Screen: the exercise, the load for the next set, and a large countdown. The background tint is clear, so
  iOS 26 Liquid Glass shows the wallpaper. StandBy leaves the tint unset so the system background blends into the bezel.
- Dynamic Island, compact: a timer symbol and `Text(timerInterval:countsDown:)`, which keeps ticking if the app is
  suspended. On a width-limited Island the digits become the ring.
- Minimal: a `ProgressView(timerInterval:)` ring that fills as the rest elapses.
- Expanded: the countdown large, the exercise and the load underneath.
- At zero Dossier says "Time's up." (or the words from Settings), then the next set ("Bench. 275 for 5."), through whatever is
  playing audio now, AirPods included, but only while the app is open and on screen and the rest has just ended.
  The audio session is up only for the phrase (`notifyOthersOnDeactivation` afterwards) and music is ducked only
  while it plays. The app has no audio background mode and plays nothing to stay awake (App Review guideline
  2.5.4): with the phone locked, the notification and the Live Activity are the cue. Settings has
  "Speak when rest ends" (on by default), the phrase, and Test. An empty phrase is put back to the default.
- At zero the symbol is a bell. `staleDate` is the rest's end, so the bell can appear even if the app is asleep.
  If the process is still running, a local update (no push) opens the Island and plays the system sound and haptic,
  and the pending rest notification is cancelled so the phone does not buzz twice. A buzz more than 20 seconds late
  is not sent.
- The in-app rest ring stays the Clock orange. The Lock Screen uses system colours so it stays readable on a wallpaper.
- Rest is 1:30 unless Settings says otherwise. Settings > Rest timer turns the countdown off.
- `LiveWorkoutController` watches the model (`objectWillChange`, debounced 80 ms). The intent types in
  `WorkoutIntents.swift` remain for the extension build (`LIVE_EXTENSION` stubs); the activity itself has no buttons.

## Widgets and shortcuts

- **Workout** widget (small, medium, large, Lock Screen rectangular and inline): the next day and its plan with
  the set each starts with, or today's progress mid-workout, or an orange check; the week as numbered days, filled
  for a workout and outlined for a planned one. Tapping starts or resumes the workout.
- The app writes `WidgetSnapshot` (`Sources/Live/Shared/`) to the App Group `group.com.henrydossantos.dossier.tap`
  a second after changes (`WidgetPublisher`) and reloads the widgets. Both targets carry the App Group entitlement
  (project.yml). Without it the widgets say "Open Dossier once to fill this in."
- Home Screen quick actions (long press on the icon): Start workout, History, Progress (static items in Info.plist,
  handled by `AppRoute`). The same three are App Shortcuts in the Shortcuts app, from where each can be added to
  the Home Screen as its own icon. Links are `dossier://start|today|history|progress`.
- Two targets: `DossierTap` and the embedded `DossierTapLive` (widget extension). Set the signing team on both; the
  extension's bundle id must start with the app's.

## Share a note into Dossier

- `DossierShare` (folder `Share/`) is Dossier in the share sheet. It reads the shared text with `readNote`
  (DossierCore, `NoteReader.swift`), shows the workout, and on Done leaves the note in the App Group folder `shared-notes`.
  `NoteInbox` adds it to the log when the app comes to the front, never during a workout, and opens History on it.
- It is a target of its own with the id `com.henrydossantos.dossier.tap.share` and the App Group entitlement. Xcode makes its
  profile with automatic signing.
