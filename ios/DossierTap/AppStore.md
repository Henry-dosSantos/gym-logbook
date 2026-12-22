# Dossier Tap: App Store listing (draft)

A draft for App Store Connect, written for the tap-to-log app in this folder. `ios/AppStore.md` is the listing
for the earlier typed-text app and does not describe this one. Lengths are checked against Apple's limits.

Decided (Henry, 2026-12-18, updated 2026-12-21): 1.0 runs on iPhone only, iPhone Duo included, with landscape only on the Duo's open screen; iPad comes in a later version (Henry, 2026-12-21), iCloud sync is off (the iCloud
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
| Age rating | Expected 9+. "Health or Wellness Topics": Yes, because the app suggests exercises, weights and beginner tips (Apple's definition lists exercise recommendations, and puts the topic at 9+). "Medical or Treatment Information": None. Everything else: No or None | |
| Regulated medical device | No. Required of new Health & Fitness apps in the US, UK and EU since March 2026 (General > App Compliance) | |
| Price | TBD | |

## URLs

| Field | URL |
| --- | --- |
| Privacy policy | https://henry-dossantos.github.io/gym-logbook/privacy.html |
| Support | https://henry-dossantos.github.io/gym-logbook/support.html |

Both pages live in `public/`. `.github/workflows/pages.yml` publishes that folder when it changes on `main`, so
edits are not live until they reach `main`. Open both links before submitting: until the first run, the site still
shows the 28 November pages about the typed-text app.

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

Dossier is a gym log with nothing extra. No feed, no coaching upsell, no account. Open it, tap Start, and log.

ONE TAP PER SET
Your next set is already filled in from what you did last time. Tap Log set, or change the weight and reps
first: tap to type, hold plus or minus to run, or hold a number and drag.

IT KNOWS WHAT IS NEXT
Dossier works out today's workout from your own pattern, lines up the exercises in the order you do them, and
raises the weight when your reps have earned it. Plan a day ahead on the calendar if you want to.

REST TIMER THAT STAYS OUT OF THE WAY
The rest starts when you log a set. See it count down on the Lock Screen and in the Dynamic Island, and get a
notification when it ends. Add time or skip it in the app or on your Apple Watch.

WARM-UPS AND CARDIO
Log warm-up sets apart from working sets so they never bend your numbers. Log runs, rides and rows with time,
distance and pace, and Pilates and core classes.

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
it. Import a CSV or Excel export from another gym app. With iCloud Drive on, your log is also copied to your own
iCloud Drive, with a copy for each of the last 60 days.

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

No iPad set: 1.0 is iPhone only. (Apple still lets iPad owners run an iPhone app in a phone-sized window, and may
review it that way.) iPhone Duo uses the iPhone set; if App Store Connect offers a Duo slot, add the open (inner screen) Workout and
History.

## Notes for the reviewer

Dossier needs no account. On first launch, tap Continue through the short setup (the suggested choice is
already picked on each page), then the Start button on Today. Pick an exercise, tap Log set, and the rest timer
starts. History and Progress fill in as sets are logged.

Apple Health is optional and off by default: Settings > Apple Health > Save workouts to Health writes each
finished workout. The app reads nothing from Health.

The Apple Watch app needs the iPhone app nearby; it shows the rest timer and logs the next set.

Shake to report (Settings > Feedback, on by default): shaking the phone opens a report sheet with a picture of the
current screen. Nothing is sent unless the user taps Submit and then sends the email.

The app makes no network requests of its own. The Import screen offers a prompt the user can copy into any
chatbot; the app does not send anything to one.

## Before submitting

- [ ] Paid team set, bundle id final (cannot change after the first upload), iCloud entitlement lines uncommented and
      a restore tested. If iCloud is left out of 1.0, take the iCloud lines out of the description and `privacy.html`.
- [ ] Both URLs above open and show the current pages.
- [ ] App Privacy: "Data Not Collected". Age rating and regulated medical device answered as in the table above.
- [ ] Screenshots: iPhone 6.9" set; Apple Watch set if the build includes the watch app. Made-up log only.
- [ ] Store name free in App Store Connect. If plain "Dossier" is refused, use "Dossier: Gym Log" (16 characters); the
      Home Screen stays "Dossier".
- [ ] Release build tested on a real iPhone: fresh install, Health denied, notifications denied, airplane mode, no watch.
- [ ] Opened once on an iPad: iPhone-only apps still run there, and App Review may use one.
- [ ] If the upload is refused for a missing `NSHealthShareUsageDescription` (ITMS-90683), add the string; the app
      still reads nothing from Health.
