# Design principles

How Dossier Tap should look and behave. This is the button app: Home, Log set, Finish. The plain-text editor is the older app and is not what these rules are for.

Sources: Apple’s Human Interface Guidelines (Live Activities, updated October 2026; Accessibility; materials, typography, SF Symbols, motion, haptics), ActivityKit (`activityBackgroundTint`, `Text(timerInterval:)`, `ProgressView(timerInterval:)`), and the glance pattern in Fitness, Clock, and Weather. The existing tutorial and the in-app rest ring were the starting point.

## 1. A set is one tap

The workout screen already has the weight and the reps filled in. Log set is the action. Finish is always there. Swipe the exercise name to move through today's workout. The order stays fixed, so swiping back returns to the same exercise. The weight, the reps and Log set sit in the middle of the screen. The sets already logged sit under them. A warm-up is a secondary Warm-up control. It is marked with a W, left out of the counts, and it does not start the rest. By default it leaves the screen once it is logged. Settings can keep it visible.

Today's other exercises are one line ("5 exercises · 2 done") until they are opened. The exercise on screen is already the header, so the list does not repeat it as another tile. Opened rows are a single line each, at least 44 pt, and they grow with Dynamic Type.

## 2. A glance is the rest

Between sets the phone is in a pocket or in another app. The Live Activity shows three things: which exercise, what to load next, and how long is left. The countdown is the hero. The exercise and the load sit under it. There are no buttons on the activity. Logging the next set happens in the app, on Log set.

## 3. The rest ends, so it counts down

The default is 1:30. Settings can change it or turn it off. It starts when Log set writes a set, and only when the rest timer is on. When it hits zero, Dossier speaks a short phrase on the current audio output. The buzz stays if the phrase cannot play.

`Text(timerInterval:countsDown:)` and `ProgressView(timerInterval:)` tick after the app is suspended. `staleDate` is the end of the rest, so the bell can replace the countdown even if the process is asleep. If the process is still awake, a local `Activity.update` with an `AlertConfiguration` opens the Island and plays the system sound and haptic. The pending notification is cancelled at that moment so the phone does not buzz twice. A buzz more than about 20 seconds late is not sent.

The in-app ring stays the Clock orange. The Lock Screen uses system primary and secondary, because a wallpaper and the dimmed Always-On display will not all sit under orange.

## 4. System materials

On the Lock Screen the background tint is clear, so iOS 26 Liquid Glass shows the wallpaper. StandBy leaves the tint unset. The Dynamic Island background belongs to the system and stays black. Content there is white. The keyline is a faint white.

In the app, frost is `glassEffect` inside a `GlassEffectContainer`, after layout, with `.interactive()` only on controls that can be tapped. No painted blur behind the Live Activity.

## 5. Type, symbols, motion, haptics

Live Activity text is semibold or heavier. The countdown is rounded, with monospaced digits. Symbols: `timer` while resting, `dumbbell.fill` before a rest, `bell.fill` when it is time to lift.

Page changes in the tutorial use the app’s spring, and Reduce Motion shows the end state. The tap ring on a tutorial control pulses only when Reduce Motion is off. The logging page draws a rising line; Reduce Motion shows it finished. Skip is a glass capsule on every page, including the last.

Haptics confirm: a selection tick when a page changes, the success tick when a rest ends in the app, the finish reward. They do not decorate scrolling.

## 6. Empty states say what happens next

“No sets yet.” “Nothing logged yet.” “Nothing logged.” on a past day, with Add workout. “No exercises yet. Type a name above and tap Add.” A blank log offers Get started, Import my history, and Bring a log with AI. A blank “Empty” or “No data” does not say what to do.

## Not doing

- Rebuilding the workout screen. Log set, the tiles, and Finish stay.
- Putting buttons back on the Live Activity.
- A push server. The countdown and the existing local notification cover the rest.
- Changing a rest length someone has already saved. Only a new install starts at 1:30.
