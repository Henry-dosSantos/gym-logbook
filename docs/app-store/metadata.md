# App Store metadata (draft)

Paste these into the iOS app version and the App Information page in App Store Connect. Lengths are characters, counted against Apple's limits. The home-screen name stays **Dossier** (`CFBundleDisplayName` in `ios/Dossier/project.yml`). The store name can differ.

## Name (30)

Use the first name Connect accepts.

| Choice | Name | Characters |
| --- | --- | --- |
| 1, try first | Dossier | 7 |
| 2, if "Dossier" is taken | Dossier: Gym Log | 16 |
| 3 | Dossier Workout Log | 19 |
| 4 | Dossier Lifting Log | 19 |

The name can be changed later. The bundle id cannot. See the checklist.

## Subtitle (30)

Recommended, 20 characters:

```
Workout log you type
```

Other options, if you change the subtitle. Keywords below assume the recommended subtitle. If you pick a different one, delete any keyword that already appears in the name or subtitle and refill the line up to 100 characters.

| Subtitle | Characters |
| --- | --- |
| Workout log you type | 20 |
| Plain-text lifting log | 22 |
| Type your sets and reps | 23 |
| A gym log, typed | 16 |

## Promotional text (170)

160 characters. This can be edited later without a new review.

```
Log a workout by typing it. Dossier suggests today's date, your next exercise and the weight to lift from your own history, and never rewrites a word you wrote.
```

## Description (4000)

1553 characters.

```
Dossier is a workout log that is just text. You type your sessions the way you would in a notes app, and Dossier reads them as you go.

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
Choose how many reps earn an increase and how much to add, for everything or for one exercise at a time. Merge spellings like "Bench" and "Flat bench" so they share one history.

DASHBOARD
Every exercise with a trend line and your latest top set. Open one for weight and reps charts per session, your best, and your recent sessions. Switch to an estimated one-rep max (Wathan formula) for every exercise at once.

LINT
Dossier spots slips in your log, like dates out of order, a missing dash or "185lb" where a number should be, and offers a fix. Nothing changes unless you tap Fix, and Undo brings the old line back.

PRIVATE BY DESIGN
No account. No analytics. No network. Your log lives on your iPhone. Copy it out any time.
```

Do not add a line telling people to use the free website instead of buying the app. A free website can exist. The store listing should not point around the purchase.

## Keywords (100)

100 characters, including commas. No spaces. Apple also indexes the name and subtitle, so this line leaves out "dossier", "workout", "log", and "type".

```
gym,lifting,strength,weightlifting,training,journal,notes,progressive,overload,1rm,sets,reps,routine
```

Do not add "free", other apps' names, or a person's name.

## Category, price, rights

| Field | Value |
| --- | --- |
| Primary category | Health & Fitness |
| Secondary category | Productivity (optional) |
| Content rights | Does not contain third-party content |
| Price | $2.99 USD as the base price. See the checklist. There are no in-app purchases. |
| SKU (private, never shown) | `dossier-ios-1` |
| Primary language | English (U.S.) |
| Copyright | The year and your legal name, for example `2026 Jane Q. Public`. Use the person on the Apple Developer account. |
| What's New | `First release.` |

IBM Plex Mono is bundled under the SIL Open Font License (`ios/Dossier/Resources/IBMPlexMono-LICENSE.txt`). That is a font license, not "third-party content" in the Content Rights question.

The system category on the binary is already `public.app-category.healthcare-fitness`, which matches Health & Fitness.

## URLs

These are the GitHub Pages addresses this repo already deploys. They are not sample domains. Confirm each one opens before you submit. How the pages go live is in [privacy-policy.md](privacy-policy.md).

| Field | URL | Required |
| --- | --- | --- |
| Privacy Policy | https://henry-dossantos.github.io/gym-logbook/privacy.html | Yes |
| Support | https://henry-dossantos.github.io/gym-logbook/support.html | Yes |
| Marketing | https://henry-dossantos.github.io/gym-logbook/ | Optional |

If you move the site, change all three, and change the contact link in `public/privacy.html` and `public/support.html`.

Turn on GitHub Issues for `henry-dossantos/gym-logbook`. The support page sends people there.

## Age rating

Answer in App Store Connect → App Information → Age Ratings. Calculated result should be **4+** (and the lowest band in each region). Do not set a higher override.

Capabilities and in-app controls are checkboxes. Leave them all off.

| Question | Answer | Why |
| --- | --- | --- |
| Parental Controls | Off | No parent-facing controls |
| Age Assurance | Off | No age check |
| Unrestricted Web Access | Off | No web view and no browser. The binary does not load pages. |
| User-Generated Content | Off | The person types a private log. The app does not distribute that text to anyone else. |
| Social Media | Off | No feed, likes, or sharing to other people |
| Social Media Disabled for Users Under 13 | Leave unset | Only applies if Social Media is on |
| Messaging and Chat | Off | No messages between people |
| Shared Location | Off | No location |
| Advertising | Off | No ads |

Content frequency: choose **None** for every row.

| Descriptor | Answer |
| --- | --- |
| Profanity or Crude Humor | None |
| Horror/Fear Themes | None |
| Alcohol, Tobacco, or Drug Use or References | None |
| Dating and Relationships | None |
| Medical or Treatment Information | None. No diagnosis, medication, or treatment guidance. The one-rep-max figure is an estimate from the weight and reps the person already logged (Wathan formula). |
| Health or Wellness Topics | None. The app does not publish exercise plans, diet advice, or calorie targets. Suggestions repeat the person's own previous lines, using the progression rule they set. |
| Mature or Suggestive Themes | None |
| Sexual Content or Nudity | None |
| Graphic Sexual Content and Nudity | None |
| Cartoon or Fantasy Violence | None |
| Realistic Violence | None |
| Prolonged Graphic or Sadistic Realistic Violence | None |
| Guns or Other Weapons | None |
| Gambling | None |
| Simulated Gambling | None |
| Contests | None. No leaderboard and no competition between people. |
| Loot Boxes | None |

## Reviewer notes

Sign-in required: **No**.

Contact information: your name, phone, and email.

Notes:

```
Dossier needs no account and no setup. It is a native app and does not load a website. The log stays on the device.

To see it working, type this into the empty log, pressing Return at the end of each line:

11/24
Push
Bench-225-5/205-8/

Then start a new line. Dossier suggests the date. Press Return to accept each suggestion. The bar at the bottom (visible when the keyboard is down) opens Dashboard, Lint, and Settings. Settings opens immediately. Dashboard lists an exercise after it has been logged twice. Lint lists a line only when one is flagged. Airplane mode still works.
```
