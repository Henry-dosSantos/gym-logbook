# Dossier Tap: App Store listing (draft)

A draft for App Store Connect, written for the tap-to-log app in this folder. `ios/AppStore.md` is the listing
for the earlier typed-text app and does not describe this one. Lengths are checked against Apple's limits.

Decided (Henry, 2026-12-18, updated 2026-12-20): 1.0 runs on iPhone and iPad, with landscape on iPad and the iPhone Duo's open screen (a regular iPhone is portrait only, Henry 2026-12-21), iCloud sync is off (the iCloud
backup added 2026-12-20 only copies the log up; it never merges two phones), and the spoken rest cue
plays only while the app is open. Name: Dossier, and heart rate is left out of 1.0 (Henry, 2026-12-20). **Not decided yet:** the price. The screenshots below have
not been taken.

## App information

| Field | Value | Limit |
| --- | --- | --- |
| Name | Dossier (Henry, 2026-12-20; also the Home Screen name). Check it is free when creating the record | 30 |
| Subtitle | Gym log, nothing extra | 30 (22 used) |
| Bundle ID | `com.henrydossantos.dossier.tap` (confirm before the first upload; it cannot change after) | |
| SKU | dossier-tap-1 | any, private |
| Primary category | Health & Fitness | |
| Content rights | Contains no third-party content | |
| Age rating | Lowest tier: no web access, no shared user content, no health or medical advice | |
| Price | TBD | |

## URLs

| Field | URL |
| --- | --- |
| Privacy policy | https://henry-dossantos.github.io/gym-logbook/privacy.html |
| Support | https://henry-dossantos.github.io/gym-logbook/support.html |

Both pages live in `public/` and deploy from `main`. They were updated for this app on this branch, so the
changes are not live until they reach `main`. Open both links before submitting.

## App Privacy

Answer **"No, we do not collect data from this app."** The app has no accounts, analytics, ads or network
requests. A problem report is an email the user chooses to send from their own mail account.
`Resources/PrivacyInfo.xcprivacy` declares no tracking, no collected data, and two required-reason APIs
(UserDefaults CA92.1, file timestamps C617.1).

Apple Health and iCloud backup (added 2026-12-20) do not change this answer: the app writes workouts to Health
on the device and copies the log to the user's own iCloud Drive; nothing reaches the developer. Guideline 2.5.1:
the description must say the app works with Apple Health (see the line in the description below), and
`privacy.html` has Health and iCloud sections.

## Promotional text (170)

Log a set in one tap. Dossier fills in your next weight and reps from your own history, times your rest, and
keeps your whole log as a plain text file you own.

(160 characters.)

## Description (4000)

Dossier is a gym log with nothing extra. No feed, no coaching upsell, no account. Open it, tap Start workout,
and log.

ONE TAP PER SET
Your next set is already filled in from what you did last time. Tap Log set, or change the weight and reps
first: tap to type, hold plus or minus to run, or hold a number and drag.

IT KNOWS WHAT IS NEXT
Dossier works out today's workout from your own pattern, lines up the exercises in the order you do them, and
raises the weight when your reps have earned it. Plan a day ahead on the calendar if you want to.

REST TIMER THAT STAYS OUT OF THE WAY
The rest starts when you log a set. See it on the Lock Screen and in the Dynamic Island, add 30 seconds from
there, and get a buzz when it ends.

WARM-UPS AND CARDIO
Log warm-up sets apart from working sets so they never bend your numbers. Log runs, rides and rows with time,
distance and pace, and Pilates or Solid Core classes.

APPLE WATCH
Your rest timer on your wrist, then log the set with big plus and minus buttons for weight and reps. Your
iPhone keeps the log.

PROGRESS YOU CAN READ
A chart for every exercise, by weight, reps or estimated one-rep max. Set a goal for a lift and watch the line
reach it. Personal records are marked as you set them.

HISTORY
A calendar of every workout. Open a day to see it, fix a set, or log one you missed.

YOUR LOG IS A TEXT FILE
Everything you log is one plain text file in the Files app, with dated backup copies. Export it, read it, keep
it. Import a CSV or spreadsheet export from another gym app. Turn on iCloud and it is backed up to your iCloud
Drive every day.

WORKS WITH APPLE HEALTH
Each workout you finish can be saved to the Health app, so it shows with the rest of your workouts. Off until
you turn it on.

PRIVATE BY DESIGN
No account. No analytics. Your log stays on your iPhone and in your own iCloud.

## Keywords (100)

workout,lifting,strength,weightlifting,training,tracker,sets,reps,1rm,progressive,overload,rest

(95 characters. "gym" and "log" are in the subtitle, which Apple indexes separately.)

## What's New

First release.

## Screenshots to take

iPhone large display, 1320 x 2868, from the simulator with a made-up log. One set is required, up to 10.

1. Workout: weight and reps tiles with Log set
2. Today: the plan for the day and Start workout
3. Rest timer on the Lock Screen (Live Activity)
4. Progress: one exercise's chart with a goal
5. History: the calendar with a day open
6. Settings: the log in Files, export and import

Apple Watch: a set of watch screenshots is also required, because the build includes a watch app.

The app runs on iPad, so App Store Connect also needs an iPad set: 13-inch iPad, 2064 x 2752 (or 2048 x 2732),
from the iPad Pro 13-inch simulator, same six screens. Take them in landscape too if the two-column layouts look better
there. iPhone Duo uses the iPhone set; if App Store Connect offers a Duo slot, add the open (inner screen) Workout and
History.

## Notes for the reviewer

Dossier needs no account. On first launch, tap Continue through the short setup (the suggested choice is
already picked on each page), then Start workout on Home. Pick an exercise, tap Log set, and the rest timer
starts. History and Progress fill in as sets are logged.

Apple Health is optional and off by default: Settings > Apple Health > Save workouts to Health writes each
finished workout. The app reads nothing from Health.

The Apple Watch app needs the iPhone app nearby; it shows the rest timer and logs the next set.

The app makes no network requests of its own. The Import screen offers a prompt the user can copy into any
chatbot; the app does not send anything to one.

## Review checklist (from the 2026-12-20 guideline audit)

- [ ] Paid team set, bundle id final (cannot change after the first upload), iCloud entitlement lines uncomment.
- [ ] `public/` merged to `main` and both URLs open (privacy policy updated 2026-12-20 for heart rate, Watch,
      chatbot import). The same links are in Settings > Feedback.
- [ ] Support page has a way to reach a person without a GitHub account (an email address).
- [ ] App Privacy answers: "Data Not Collected" still holds.
- [ ] Age rating: answer the new (2026) questionnaire; nothing in the app raises it.
- [ ] Screenshots: iPhone 6.9" set; Apple Watch set (required because the build includes a watch app); a 13"
      iPad set only if TARGETED_DEVICE_FAMILY includes iPad.
- [ ] Store name "Dossier" is free in App Store Connect (the Home Screen name is already "Dossier"). If it is
      taken, the store name needs a suffix such as "Dossier: Gym Log"; the Home Screen can stay "Dossier".
- [ ] Test on a real device with Health denied, with no watch, in airplane mode, and on a fresh install.
- [ ] Turn Shake to report off by default or keep it; either is allowed, but the mail has no recipient set
      (ReportConfig.recipient is empty), so the user has to type one. Set it or drop the send step.
