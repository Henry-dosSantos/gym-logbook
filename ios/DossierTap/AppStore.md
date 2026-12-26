# Dossier Tap: App Store listing (draft)

A draft for App Store Connect, written for the tap-to-log app in this folder. `ios/AppStore.md` is the listing
for the earlier typed-text app and does not describe this one. Lengths are checked against Apple's limits.

Decided (Henry, 2026-12-18, updated 2026-12-21): 1.0 runs on iPhone only, iPhone Duo included, with landscape only on the Duo's open screen; iPad comes in a later version (Henry, 2026-12-21), iCloud sync is off (the iCloud
backup added 2026-12-20 only copies the log up; it never merges two phones), and the spoken rest cue
plays only while the app is open. Heart rate is left out of 1.0 (Henry, 2026-12-20). Store name "Dossier: Gym Log", Home
Screen name "Dossier", and 4.99 USD once with no subscription, not sold in the EU at first (Henry, 2026-12-22).

## App information

| Field | Value | Limit |
| --- | --- | --- |
| Name | Dossier: Gym Log (Henry, 2026-12-22). The Home Screen says Dossier. Apple accepts or refuses it when the record is created | 30 (16 used) |
| Subtitle | One tap per set, nothing extra (the name already says Gym Log) | 30 (30 used) |
| Bundle ID | `com.henrydossantos.dossier.tap` (the paid team kept the free team's ID, so updates install over the app). It cannot change after the first upload | |
| SKU | dossier-tap-1 | any, private |
| Primary category | Health & Fitness | |
| Content rights | Contains no third-party content | |
| Age rating | Expected 9+. "Health or Wellness Topics": Yes, because the app suggests exercises, weights and beginner tips (Apple's definition lists exercise recommendations, and puts the topic at 9+). "Medical or Treatment Information": None. Everything else: No or None | |
| Regulated medical device | No. Required of new Health & Fitness apps in the US, UK and EU since March 2026 (General > App Compliance) | |
| Price | 4.99 USD once, no in-app purchases (Henry, 2026-12-22) | |
| Countries | All except the 27 in the EU, where a trader's address, phone and email are shown publicly. Add them later with a P.O. box and a second phone number (Henry, 2026-12-22) | |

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

Location (Settings > Places > Switch by itself, 2026-12-26) does not change this answer either. Apple: "Data that is
processed only on device is not collected and does not need to be disclosed" (developer.apple.com/app-store/app-privacy-details,
read 2026-12-26). The app asks for the place once each time it opens, compares it on the phone, sends nothing, and keeps
only the saved spots, outside backups. If a spot or a location is ever sent or synced, the answer has to change.
Precise Location is asked for, When In Use only, with the text in `project.yml`.

A shared note (Share > Dossier, 2026-12-26) is read on the phone and added to the log there: also nothing collected.

Apple Health and iCloud backup (added 2026-12-20) do not change this answer: the app writes workouts to Health
on the device and copies the log, plans, goals and settings to the user's own iCloud Drive; nothing reaches the developer. Guideline 2.5.1:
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
it. Import a CSV or Excel export from another gym app. With iCloud Drive on, your log, plans, goals and settings are
also copied to your own iCloud Drive, with a copy for each of the last 60 days, and a new iPhone gets them back.

WORKS WITH APPLE HEALTH
Each workout you finish can be saved to the Health app, so it shows with the rest of your workouts. Off until
you turn it on.

AT THE GYM OR AT HOME
Save where you train once, and Dossier opens on the right place, with the weights you use there. Where you are never
leaves your iPhone.

BRING YOUR NOTES
Keep your workouts in Apple Notes? Share a note into Dossier and it reads the exercises, sets and reps.

PRIVATE BY DESIGN
No account. No analytics. Your log stays on your iPhone and in your own iCloud.

## Keywords (100)

workout,lifting,strength,weightlifting,training,tracker,sets,reps,1rm,progressive,overload,rest

(95 characters. "gym" and "log" are in the name, which Apple indexes separately.)

## What's New

First release.

## Screenshots

`tools/StoreShots/run.sh` takes them from a made-up log and `tools/StoreShots/frame.js` adds the headlines. Apple's
page (read 2026-12-22) asks for two iPhone sizes in different places: the required list names the medium Dynamic Island
display (1206 x 2622), while its size table asks for a large one (1320 x 2868). Upload both.

1. Workout: Log a set in one tap
2. Today: Today's workout, already planned
3. Lock Screen: Your rest, on the Lock Screen
4. Progress: See every lift go up
5. Summary: Finish, and see what you beat
6. History: Every workout, one tap away
7. Plates: Know which plates to load

Apple Watch: required because the build includes a Watch app. One size for all, 416 x 496 (Series 10 to 12).

No iPad set: 1.0 is iPhone only. iPhone Duo pictures (1398 x 2034 outer, 2007 x 2853 inner) are optional until April
2027.

## Notes for the reviewer

Dossier needs no account. On first launch, tap Continue through the short setup (the suggested choice is
already picked on each page), then the Start button on Today. Pick an exercise, tap Log set, and the rest timer
starts. History and Progress fill in as sets are logged.

Apple Health is optional and off by default: Settings > Apple Health > Save workouts to Health writes each
finished workout. The app reads nothing from Health.

The Apple Watch app needs the iPhone app nearby; it shows the rest timer and logs the next set.

Shake to report (Settings > Feedback, on by default): shaking the phone opens a report sheet with a picture of the
current screen. Nothing is sent unless the user taps Submit and then sends the email.

Where a law requires it, the app asks for the Declared Age Range at launch. The app is the same at every age, so the
answer changes nothing and is not kept.

Location is optional and off by default: Settings > Places > Switch by itself. The app then compares where the phone is
with the places the user saved, on the phone only, to pick Gym or Home when it opens.

Share a note into the app: in Notes, share a note such as "Push, Bench 185x5, 185x4" and pick Dossier. Its card shows the
workout it read; the app adds it the next time it opens.

The app makes no network requests of its own. The Import screen offers a prompt the user can copy into any
chatbot; the app does not send anything to one.

## Before submitting

- [ ] `bash tools/release.sh R723VG82L9 --upload` checks the build and sends it.
      The bundle id cannot change after the first upload. Test one iCloud restore in TestFlight. If iCloud is left out of 1.0, take the iCloud lines out of the description and `privacy.html`.
- [ ] Both URLs above open and show the current pages.
- [ ] The new Location and Sharing sections of `privacy.html` are live (they go out when `public/` reaches `main`).
- [ ] App Privacy: "Data Not Collected". Age rating and regulated medical device answered as in the table above.
- [ ] Screenshots: both iPhone sizes and the Apple Watch set, as above. Made-up log only.
- [ ] Store name "Dossier: Gym Log" accepted when the record is created; the Home Screen stays "Dossier".
- [ ] Release build tested on a real iPhone: fresh install, Health denied, notifications denied, airplane mode, no watch.
- [ ] Age check (`AgeCheck.swift`) tried with a sandbox age range on a real iPhone, once the paid team is set: the app
      opens as usual for an adult and for someone under 13. Required in Texas now and in California from 2027-01-01.
- [ ] Opened once on an iPad: iPhone-only apps still run there, and App Review may use one.
