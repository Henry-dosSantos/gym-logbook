# Design principles

How Dossier should look and behave. Written before the Lock Screen, tutorial, and cleanup work, and the check those changes are built against.

Sources: Apple’s Human Interface Guidelines (Live Activities, updated October 2026; Accessibility; layout, typography, SF Symbols, motion, haptics), the ActivityKit and WidgetKit docs (including Liquid Glass and `activityBackgroundTint`), WWDC26 “Live Activities essentials”, and the glance patterns in Fitness, Clock, and Weather. Strong and Hevy put the same three facts on a lock screen: the exercise, the load, and the rest. Dossier Tap’s tutorial (on the button-first branches) supplied the shape of the walkthrough: short data-driven pages, Skip on every page, Reduce Motion, replay from Settings. This app is still the plain-text log, so the pages teach typing, not buttons.

## 1. The log stays a document

The product is one text file you type. Suggestions are ghosts, never rewrites. Sheets, the bar, and the tutorial sit on top of that document. They do not become a form, a set list, or a new navigation model.

The editor stays IBM Plex Mono at 17 pt, the size of the text itself. Chrome around it can use the system font. The Lock Screen is a system surface, so it uses San Francisco, rounded figures, and SF Symbols. The log mock inside the tutorial uses Plex, so it still looks like the document.

## 2. A glance is one idea

Mid-set, between looking at the phone, a lifter needs three things and nothing else: which exercise, what to load next, and how long is left in the rest. Fitness, Clock, and Weather all work this way. One hero, one or two supporters, no sentence.

The hero on the Lock Screen and in the Dynamic Island is the rest countdown. The exercise name and the next set (`225 × 5`) sit under it. There is no day type, no last-session essay, and no button on the activity. Tapping it opens the log.

## 3. The rest ends, so it counts down

A count-up has no end, so the phone never tells you to lift. The countdown is `Text(timerInterval:countsDown:)` and the minimal Island is `ProgressView(timerInterval:)`. Both tick after the app is suspended. No push, no per-second update.

Rest starts when a set is complete (it has reps), not while the next weight is still being typed. The default is 1:30, changed under Settings, and the end time is stored on the activity so a relaunch does not restart it.

When the interval reaches zero the ring is full and the timer reads 0:00 even if the app is gone. If the app can still run, it applies a local `Activity.update` with an `AlertConfiguration`. On iPhone that opens the expanded Island and plays the system sound and haptic. There is no push. iOS does not promise to keep the process awake for the whole rest, so the countdown and the full ring are the signal that always arrives. A late alert (more than about 20 seconds after zero) is not fired. That would buzz someone who had already started the next set.

## 4. System materials, not painted glass

Liquid Glass and the older Live Activity material belong to the system.

- Lock Screen, iOS 26 and later: `activityBackgroundTint(.clear)` while `showsWidgetContainerBackground` is true, so the system glass shows the wallpaper. Do not draw a blur, a fill, or a gradient behind it.
- iOS 17 through 25, and StandBy: pass `nil`. That is the system material. StandBy should blend into the bezel, which a custom tint fights.
- The Dynamic Island background is opaque black and cannot be replaced. Do not put a material on it. Content there is white. The keyline is a faint white so the island matches the monochrome app.

`glassEffect` is for in-app controls on iOS 26, not for a Live Activity. The deployment target is iOS 17, so in-app frost stays `ultraThinMaterial`, the same idea as the web `glass` class.

## 5. Type, symbols, and 14 pt

Live Activity text is medium weight or heavier. The countdown is the largest figure, rounded, with monospaced digits so it does not jitter. The exercise is a headline. The next set is secondary. One caption word is already too many when the number is unambiguous. `225 × 5` does not need the label “weight”.

SF Symbols: `timer` while resting, `dumbbell.fill` before the first set, `bell.fill` when the rest is over. The minimal presentation is a  progress ring that fills toward the end, because a tiny clock face does not fit the detached Island. In a width-limited Island (iOS 27 landscape) the compact trailing side is that ring instead of the digits.

The Lock Screen margin is 14 pt. Content stays inside it. Corners are the system’s. Semantic `.primary` and `.secondary` on the Lock Screen, so light, dark, and the dimmed Always-On display stay legible. No 30 % white for anything a glance depends on. That opacity is only for ghost text in the document.

## 6. Motion and haptics confirm

Motion says that something changed. Page changes in the tutorial use the app’s curve, `cubic-bezier(0.32, 0.72, 0, 1)`, under 0.4 s. The suggestion fades in once. The bar highlight moves. Reduce Motion shows the end state and skips the travel. Live Activity timers are system-drawn. Symbol changes when rest ends use the system’s content transition, which is disabled on Always-On.

Haptics are sparse. A light tap confirms an accepted ghost, a copy, or a step. A warning tap confirms a copy or paste that had nothing to do. Rest ending uses the Live Activity alert’s sound and haptic, not a second buzz from the app. Sliding along the bar ticks once per icon, as it already does.

## 7. It has to work large, dim, and read aloud

Dynamic Type scales the iOS chrome and the editor from the existing sizes. At the default size nothing moves. The bar grows with the caption style instead of clipping. The web keeps the token sizes (10 / 13 / 15 / 17 / 34). Ghost text stays faint on purpose. It is not the only way to read a suggestion: VoiceOver gets an Accept button above the keyboard.

Tap targets stay at least 44 pt. The tutorial’s Skip is a 44 pt capsule on every page, including the last, in white on the bar material. Not a gray text link.

Empty states say what happens next. “An exercise appears after two sessions.” “Nothing to fix.” “Nothing to copy.” Color is never the only signal. The monochrome palette stays. Contrast of `#8A8A8A` on black is the secondary text. Primary text is `#F2F2F2` or white.

## 8. Start and end without a decision

The activity starts when today’s entry (or yesterday’s, before 4 am, the same window as suggestions) gains a completed set. Opening the app to read history does not start one. It ends when that entry is gone, or when Lock Screen is turned off in Settings. Ending keeps it on the Lock Screen for 15 minutes, then the system removes it. Turning the setting off removes it immediately. One activity, not one per exercise.

People who already have the app see the tutorial once, because the seen flag starts unset. Skip and the last button both set the flag. Settings → How Dossier works plays it again. The pages are a list of title, sentence, and scene. Changing a sentence does not mean redrawing a screenshot.

## Applying this

| Surface | What a glance or a first minute gets |
| --- | --- |
| Lock Screen | Exercise, next set, countdown. System glass. 14 pt margin. |
| Island, compact | Timer symbol and a live countdown. |
| Island, minimal | A ring that fills as the rest elapses. |
| Island, expanded | Countdown large, exercise and next set underneath. |
| Rest over | Bell, next set, Island alert and haptic when a local update can be delivered. |
| Tutorial | Three pages: type a line, Return accepts the ghost, what the bar is for. |
| Editor | Unchanged document. Larger type when the system asks. Clearer empty and failed actions. |

## Not doing

- A light appearance for the editor. The document is black on purpose. The Lock Screen still follows the system, because wallpapers are not black.
- A home-screen widget, or a custom watch or CarPlay layout. Those contexts use the compact leading and trailing views.
- A second rest timer inside the log. The Island is the timer.
- A push server. The countdown does not need one, and the app does not talk to the network.
- Painting `ultraThinMaterial` or a gradient onto the Live Activity. That fights the system glass and goes opaque.
