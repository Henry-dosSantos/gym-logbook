# Dossier: App Store listing (draft)

The paid-release packet is [`docs/app-store/`](../docs/app-store/README.md). Use that folder for the $2.99 submission, the privacy answers, and the screenshot procedure. This file is an earlier draft. Where the two disagree, follow `docs/app-store/`.

Everything App Store Connect asks for when creating the app and its first version, ready to paste. Lengths are
checked against Apple's limits. Edit freely: this is a starting point, not final copy.

## App information

| Field | Value | Limit |
| --- | --- | --- |
| Name | Dossier | 30 (fallback if taken: **Dossier: Gym Log**) |
| Subtitle | Workout log you type | 30 (20 used) |
| Bundle ID | `com.henrydossantos.dossier` | |
| SKU | dossier-ios-1 | any, private |
| Primary category | Health & Fitness | |
| Secondary category | Productivity (optional) | |
| Content rights | Contains no third-party content | |
| Age rating | 4+. Full answers, including the capability checkboxes, are in `docs/app-store/metadata.md`. | |
| Price | $2.99 (USD base price). Steps are in `docs/app-store/RELEASE_CHECKLIST.md`. | |

## URLs

| Field | URL |
| --- | --- |
| Privacy policy | https://henry-dossantos.github.io/gym-logbook/privacy.html |
| Support | https://henry-dossantos.github.io/gym-logbook/support.html |
| Marketing (optional) | https://henry-dossantos.github.io/gym-logbook/ |

Both pages are `public/privacy.html` and `public/support.html` in this repo. They go live when the branch is merged
to `main` and the Pages deploy runs. Check both links open before submitting. The support page sends people to
GitHub issues, so make sure Issues are turned on for the repository.

## App Privacy ("nutrition label")

Answer **"No, we do not collect data from this app."** Nothing leaves the device: no accounts, analytics, ads,
crash reporting SDKs or network requests. This matches `ios/Dossier/Resources/PrivacyInfo.xcprivacy`.

## Promotional text (170)

Log a workout by typing it. Dossier suggests today's date, your next exercise and the weight to lift from your own
history, and never rewrites a word you wrote.

## Description (4000)

Dossier is a workout log that is just text. You type your sessions the way you would in a notes app, and Dossier
reads them as you go.

TYPE, DON'T TAP
A date starts an entry, the next line is the day, then one exercise per line:

Bench-225-5/205-8/
Incline db-70s-8/

No forms, no pickers, no set-by-set buttons. Your log stays a plain document you can read, copy and keep.

SUGGESTIONS FROM YOUR OWN HISTORY
As you type, Dossier shows the next thing faintly after your line. Press Return to take it, or keep typing:
• Today's date for a new entry
• The day you did longest ago (Push, Pull or Legs)
• Your next exercise from the last session of that day
• Last session's weights, with set 1 going up when you have earned it
The last two sessions of the exercise you are on sit above the keyboard.

YOUR RULES FOR PROGRESSION
Choose how many reps earn an increase and how much to add, for everything or for one exercise at a time. Merge
spellings like "Bench" and "Flat bench" so they share one history.

DASHBOARD
Every exercise with a trend line and your latest top set. Open one for weight and reps charts per session, your
best, and your recent sessions. Switch to an estimated one-rep max (Wathan formula) for every exercise at once.

LINT
Dossier spots slips in your log, like dates out of order, a missing dash or "185lb" where a number should be,
and offers a fix. Nothing changes unless you tap Fix, and Undo brings the old line back.

PRIVATE BY DESIGN
No account. No analytics. No network. Your log lives on your iPhone. Copy it out any time.

## Keywords (100)

workout,gym,lifting,strength,weightlifting,training,journal,notes,progressive,overload,1rm,sets,reps

(100 characters exactly; "log" is dropped because it is already in the subtitle. Do not repeat words already in the name or subtitle; Apple indexes those separately.)

## What's New (first version)

First release.

## Screenshots

Do not upload the files below for the first release. The UI is still changing, and these PNGs have an alpha channel, which App Store Connect rejects. Sizes and the capture steps are in `docs/app-store/screenshots.md`. The required slot is the Dynamic Island medium display (1179×2556 or 1206×2622), not only the 6.9-inch set.

Earlier 6.9-inch draft (1320 x 2868), from the iPhone 18 Pro Max simulator, in `ios/AppStore/images/`:

1. `1-editor.png`: the log, with a suggestion after the cursor and the last sessions above the keyboard
2. `2-dashboard.png`: every exercise with its trend
3. `3-exercise.png`: Bench, weight and reps per session
4. `4-lint.png`: a flagged line and its fix
5. `5-settings.png`: progression rules

They use a made-up log, not a real one. App Store Connect scales the 6.9-inch set down for smaller iPhones.

## Notes for the reviewer

Dossier needs no account and no setup. To see it working, type this into the empty log, pressing Return at the
end of each line:

```
11/24
Push
Bench-225-5/205-8/
```

Then start a new line: Dossier suggests the date. Press Return to accept suggestions as they appear. The bar at
the bottom (visible when the keyboard is down) opens Dashboard, Lint and Settings.
