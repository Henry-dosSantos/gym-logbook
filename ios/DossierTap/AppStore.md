# Dossier Tap: App Store listing (draft)

A draft for App Store Connect, written for the tap-to-log app in this folder. `ios/AppStore.md` is the listing
for the earlier typed-text app and does not describe this one. Lengths are checked against Apple's limits.

Decided (Henry, 2026-12-18): 1.0 is iPhone-only and portrait-only, iCloud sync is off, and the spoken rest cue
plays only while the app is open. **Not decided yet:** the price. The name is proposed, not confirmed. The screenshots below have
not been taken.

## App information

| Field | Value | Limit |
| --- | --- | --- |
| Name | **Dossier: Gym Log** (proposed 2026-12-19; 16 used). Henry saw no listing with this name, but App Store Connect confirms it only when the app record is created. Fallbacks: "Dossier Gym Log", "Dossier: Lift Log", "Dossier Tap" | 30 |
| Subtitle | Fast lifting tracker | 30 (20 used; "gym" and "log" are already in the name) |
| Bundle ID | `com.henrydossantos.dossier.tap` (confirm before the first upload; it cannot change after) | |
| SKU | dossier-tap-1 | any, private |
| Primary category | Health & Fitness | |
| Content rights | Contains no third-party content | |
| Age rating | Lowest tier: no web access, no shared user content, no health or medical advice | |
| Price | TBD: 2.99 or 4.99 USD one-time, no subscription, no ads. Needs the Paid Apps Agreement | |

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
distance and pace.

PROGRESS YOU CAN READ
A chart for every exercise, by weight, reps or estimated one-rep max. Set a goal for a lift and watch the line
reach it. Personal records are marked as you set them.

HISTORY
A calendar of every workout. Open a day to see it, fix a set, or log one you missed.

YOUR LOG IS A TEXT FILE
Everything you log is one plain text file in the Files app, with dated backup copies. Export it, read it, keep
it. Import from Strong or Hevy.

PRIVATE BY DESIGN
No account. No analytics. No network. Your log stays on your iPhone.

## Keywords (100)

workout,strength,weightlifting,training,sets,reps,1rm,progressive,overload,rest,timer,barbell,pr

(97 characters. "gym", "log", "lifting" and "tracker" are in the name and subtitle, which Apple indexes separately.)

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

1.0 is iPhone-only, so no iPad set is needed.

## Notes for the reviewer

Dossier needs no account and no setup. Tap Start fresh on the welcome screen, then Start workout on Today.
Pick an exercise, tap Log set, and the rest timer starts. History and Progress fill in as sets are logged.
The app makes no network requests.
