# Dossier Tap: App Store listing (draft)

A draft for App Store Connect, written for the tap-to-log app in this folder. `ios/AppStore.md` is the listing
for the earlier typed-text app and does not describe this one. Lengths are checked against Apple's limits.

Decided (Henry, 2026-12-18, updated 2026-12-21): 1.0 runs on iPhone only, iPhone Duo included, with landscape only on the Duo's open screen; iPad comes in a later version (Henry, 2026-12-21), iCloud sync is off (the iCloud
backup added 2026-12-20 only copies the log up; it never merges two phones), and the spoken rest cue
plays only while the app is open. Heart rate in classes is in since build 43 (Henry, 2026-12-28). Store name "Dossier: Gym Log", Home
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
| Privacy policy | https://dossiergymlog.tcjrj6jkj2.workers.dev/privacy |
| Support | https://dossiergymlog.tcjrj6jkj2.workers.dev/support |
| Marketing (optional) | https://dossiergymlog.tcjrj6jkj2.workers.dev/ |

The pages live in `site/` and are uploaded by hand, so a merge does not change them: see `site/README.md`. The old
github.io addresses only forward to these (`public/`), for build 41 and older. Copyright: `2026 Dossier`.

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
on the device, reads cardio and the heart rate during classes there, and copies the log without them, plans, goals and settings to the user's own iCloud Drive; nothing reaches the developer. Guideline 2.5.1:
the description must say the app works with Apple Health (see the line in the description below), and
`privacy.html` has Health and iCloud sections.

## Promotional text (170)

Tired of bloated gym apps with microtransactions? Log a set in one tap. Dossier fills in your next weight and reps,
times your rest, and keeps your log in a file you own.

(170 characters.)

## Description (4000)

Plain sentences, no all-caps headings and no slogans. The opening paragraph, about who makes the app and why, is kept
only in App Store Connect. Switching places by itself and sharing from Notes are left out until tried on a real iPhone.

Dossier has no account, no ads and no subscription. You buy it once and log your workouts.

I also want to hear what you think of it. If something is broken, looks bad or is missing, shake your phone on that screen. Dossier takes a picture of it, you write what's wrong, and it goes to me by email. There's no support team in between. I read the reports myself and use them to decide what to work on next.

When you start a workout, your exercises are already there in the order you usually do them, with the weight and reps filled in from last time. If that's what you lifted, tap Log set. If it isn't, change the number first. Once you've hit your reps, Dossier suggests more weight for the next session. You decide how many reps that takes and how much gets added.

Your rest timer starts when you log a set. It shows on the Lock Screen and in the Dynamic Island, so you can put your phone away between sets. If you wear an Apple Watch, you can log the next set from your wrist.

Every exercise has a chart, so you can see whether your bench is actually going up. You can also set a goal for a lift. The calendar keeps every workout you've done, and you can go back to fix a set or add a workout you forgot to log.

A few other things it does:

- Warm-up sets are kept separate, so they don't mess with your numbers
- Supersets, cardio, Pilates and core classes
- A plate calculator that shows what to load on the bar
- Pounds or kilograms
- Different weights for the gym and for home
- Imports your history from a CSV or Excel file
- Saves finished workouts to Apple Health, if you turn that on
- Shows your heart rate and time in each zone after a class, from your Apple Watch, if you turn that on

Your log is a normal text file. You can open it in the Files app, copy it or take it somewhere else whenever you want. If you use iCloud Drive, a backup goes there too, so you can get everything back on a new iPhone. There are no analytics, and I never see your workouts unless you send me a report with one in the picture.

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

Dossier needs no account. On first launch, tap Continue through the short setup (you can keep the suggested
choices). The tutorial can be skipped at any time. Then tap Start on Today, pick an exercise and tap Log set.
The rest timer starts. History and Progress fill in as sets are logged.

Apple Health is optional and off by default. Settings > Apple Health > Save workouts to Health writes each finished
workout. Cardio from Apple Watch reads walks, runs and other cardio recorded by the Watch in the last week and
offers them on the Cardio card. Nothing is logged until the user taps Add, and cardio added this way is left out of
the iCloud backup. Heart rate in classes reads the heart rate and heart rate zones of a workout recorded by the Watch
during a logged Pilates or core class (tap Start on a day named Pilates), and shows them with that class. They are kept
on the iPhone and left out of the iCloud backup. They are shown for information only, with no health advice.

The Apple Watch app needs the iPhone app nearby. It shows the rest timer and logs the next set.

Location is optional and off by default: Settings > Places > Switch by itself. The app compares where the phone is
with the places the user saved, on the phone only, to pick Gym or Home when it opens.

Sharing a note: in Notes, share a note such as "Push, Bench 185x5, 185x4" and pick Dossier. The card shows the
workout it read, and the app adds it the next time it opens.

Shake to report (Settings > Feedback, on by default): shaking the phone opens a report with a picture of the
current screen. Nothing is sent unless the user taps Submit and then sends the email.

Where a law requires it, the app asks for the Declared Age Range at launch. The app works the same at every age and
does not keep the answer.

The app makes no network requests of its own. Import offers a prompt the user can copy into a chatbot. The app
sends nothing to one.

## Before submitting

- [ ] `bash tools/release.sh R723VG82L9 --upload` checks the build and sends it.
      The bundle id cannot change after the first upload. Test one iCloud restore in TestFlight. If iCloud is left out of 1.0, take the iCloud lines out of the description and `privacy.html`.
- [ ] The URLs above open and show the current pages.
- [ ] The build is newer than 41: 41 still opens the old github.io addresses from Settings > Feedback.
- [ ] The live privacy page matches `site/privacy.html`.
- [ ] App Privacy: "Data Not Collected". Age rating and regulated medical device answered as in the table above.
- [ ] Screenshots: both iPhone sizes and the Apple Watch set, as above. Made-up log only.
- [ ] Store name "Dossier: Gym Log" accepted when the record is created; the Home Screen stays "Dossier".
- [ ] Release build tested on a real iPhone: fresh install, Health denied, notifications denied, airplane mode, no watch.
- [ ] Age check (`AgeCheck.swift`) tried with a sandbox age range on a real iPhone, once the paid team is set: the app
      opens as usual for an adult and for someone under 13. Required in Texas now and in California from 2027-01-01.
- [ ] Opened once on an iPad: iPhone-only apps still run there, and App Review may use one.
