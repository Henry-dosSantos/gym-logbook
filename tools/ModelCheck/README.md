# ModelCheck

The app's model (`AppModel` and everything it saves and works out, no views) compiled on Linux, where the app itself can't
be. `prepare.py` copies the app's own source files in; `Combine`, `SwiftUI` and `Stand-ins.swift` stand in for the little
they use of iOS. Nothing here ships.

`./check.sh` uses the model the way a person would and fails when:

- **speed**: a tap on a log of 16 years takes much longer than on one of 2. Both are timed side by side, so a slow machine
  gives the same answer, and three times over with the quickest counting, so a busy moment does too. `GrowthTests` in
  DossierCore does the same for each answer on its own.
- **adding**: exercises added with nothing logged leave today's list, change places, or come back after Delete, Switch
  or Undo in another way than they should.
- **skipping**: an exercise logged after others were skipped doesn't move up after the last one done with its first set or
  warm-up, doesn't go back with Undo, or anything else moves.
- **enough**: calf raises done where the list has seated ones leave those on the list, or anything still suggests more for the
  calves, or Undo and adding by hand don't bring them back.
- **restDays**: Today shows a rest-day line outside an idle rest day, changes it mid-day, or repeats one before all 23 appear; or one of the
  six dogs and one cat comes back before all seven, or the same layout or way of lying twice in a row.
- **classes**: after setup's question about classes, Today opens on or offers something else than was picked.
- **colors**: someone on a palette that is gone doesn't get Classic, or a color from the wheel reaches another workout, or
  is lost by a rename, a restart or a backup.
- **tutorial**: a step of the tutorial doesn't find the sample as its words say, or Next doesn't do what it asks for.
- **drops**: a drop set changes the number of sets, the next set or the rest in another way than it should, from the
  button, Undo or the watch, in and out of a superset.
- **backAndForth**: Log set and Undo, a drop, warm-ups, two exercises, or a delete and its Undo, sixty times in turn with
  nothing between, don't show the same each time.
- **clearing**: Clear day leaves a workout of that day or touches another day's, a cleared coming day isn't Rest, or Undo
  doesn't put the log, the plans, the workout under way and its rest back.
- **removing**: a workout deleted from Today's name list stays on it or changes the log, or Undo doesn't put the list, the plans and
  Today back.
- **switching**: today's workout switched for another loses or changes anything logged, doesn't have the other one's
  exercises, or Undo doesn't put the log, the list, the plans and the rest back.
- **warmups**: warm-ups filled in with one tap don't go with Undo or "Delete all", take a typed one or a working set with
  them, or don't come back as they were.
- **supersets**: the rest after a round is not the longest among its exercises, or not the one the watch was told.
- **rpe**: the RPE a plan has for a set isn't offered for that set, gets logged by itself, or is lost when today's list is
  changed, another effort is picked, it is left for the next workout, or RPE is turned off.
- **coach**: workouts an AI made of a coach's program change what is logged or planned, leave their dates when days go by,
  aren't there with their sets, notes and RPE when the day comes, or come in twice.
- **planNotes**: a plan's note isn't there before the first set, isn't in the log after it, stays there once that set is undone,
  comes back after it was deleted, or is lost when today's list or the effort is changed.
- **efforts**: Light, Maintain or Normal picked on Today, or during the workout, leaves its sets and weights as they were (a
  long log, one workout, a preset never done, a saved plan), changes what was typed by hand, or Normal doesn't bring all back;
  one picked in Edit plan reaches another day, or doesn't stay with its workout; one changed on a past workout changes its
  sets, leaves what is suggested next as it was, or isn't undone by X.
- **unlogged**: weights, reps, RPE, a warm-up or a drop on the tiles and not logged aren't there again after iOS closed the
  app, turn up for another set, or got into the log.
- **rests**: a rest under way, one that ran out, or one set aside by a drop isn't there again to the second after iOS closed
  the app, or one that was skipped is; the Watch's Undo or Siri's doesn't take back the set logged last, or takes two.
- **sessions**: a workout shows through another of the same day, begins or ends by itself around midnight, 4 am or an import,
  a set from the Lock Screen goes with X in Edit workout, or a log typed in from the Files app is written over without a copy.
- **emptied**: the only workout, deleted, comes back from iCloud, or a new phone, or one whose log was lost, doesn't get it.
- **joined**: a new phone writes to iCloud before iCloud has said what it holds, or the old log and the workouts logged meanwhile aren't both there afterwards.
- **damaged**: a log nobody could have written stops the app: opened, shown, added to and taken in as an import.
- **killed**: the app is killed (`kill -9`) at any moment while logging, and the log is damaged, lacks a set older than a
  tenth of a second, or lacks one it said was saved.
- **random**: after any of a few hundred random actions a set is missing or logged twice, the log's file isn't what the app
  shows, or anything it shows differs from what a second process works out from the files alone. That is how something kept
  from before a change, and no longer true, is found. At the end the log's file can't be written for a moment, and iCloud's
  copy (a folder here, `Sources/Model/iCloud.swift`) has to be the newest.
  With `TRAVEL=1` hours and days go by between the actions and the iPhone moves to other time zones.

A failure names the seed and the last steps. `./check.sh 300 7` runs seed 7 for 300 steps. When a new thing is shown from the
log, add it to `answers` in `Sources/Check/Answers.swift`; a new way to change the log goes in `act` in `RandomUse.swift`.

`Bench` prints how long each part of a tap takes (release build: `./build.sh run -c release -Xswiftc -enable-testing Bench`,
with a log in `$CFFIXED_USER_HOME/Documents`). It checks nothing.
