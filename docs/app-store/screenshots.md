# Screenshots

Do not upload a screenshot set with this release packet. The screens are still changing. Capture them after the UI you intend to ship is frozen, from the native app, with a made-up log.

The PNGs already in `ios/AppStore/images/` are an earlier draft. They are 1320×2868 and they have an alpha channel (PNG color type 6). App Store Connect rejects images with transparency. Leave those files out of the submission.

## What Connect requires

iPhone only. `TARGETED_DEVICE_FAMILY` is iPhone, so there is no iPad slot.

Apple's screenshot spec (checked against the App Store Connect screenshot specifications, December 2026):

| Slot | Portrait sizes | Required? |
| --- | --- | --- |
| iPhone with Dynamic Island (medium display). iPhone 18 Pro, 17 Pro, 17, 16 Pro, 16, 15 Pro, 15, 14 Pro. | **1179 × 2556** or **1206 × 2622** | **Yes. At least one image. This is the set that blocks submission.** |
| iPhone with Dynamic Island (large display). iPhone Air, 18 Pro Max, 17 Pro Max, 16 Pro Max, 16 Plus, 15 Pro Max, 15 Plus, 14 Pro Max. | 1260 × 2736, 1290 × 2796, or **1320 × 2868** | No. Upload it anyway so the Pro Max page is sharp. 1320 × 2868 matches the earlier drafts' canvas. |
| iPad 13-inch | 2064 × 2752 or 2048 × 2732 | No. The app is not an iPad app. |
| iPhone Duo, outer / inner | 1398 × 2034 and 2007 × 2853 | Not until April 2027, and then only if the build uses the iOS 27.1 SDK or later. Check Connect again if you archive after that date. |

Rules for every file:

- Portrait. The app allows portrait only. Do not upload landscape.
- 1 to 10 images per slot. Five is enough.
- JPEG or PNG. **No alpha channel.**
- The status bar should be clean: full battery, full signal, 9:41, no personal notifications.
- The picture must be the real app. Do not stretch one size into another. If the pixel size is wrong, switch simulators and shoot again.

Connect scales a provided size **down** to smaller phones. The medium Dynamic Island set is the one you cannot skip. Providing only the large set does not fill the required medium slot.

## What to show

Use a fictional log. Never use `tests/fixtures/gym-2026.txt`.

```
11/24
Push
Bench-225-5/205-8/
Incline db-70s-8/
```

Five shots, in this order. The first one is the product page's lead image.

1. The log, with a suggestion after the cursor and the last sessions above the keyboard.
2. Dashboard, with more than one exercise so the list is obviously a list.
3. One exercise, weight and reps charts.
4. Lint, with a flagged line and the proposed fix. Nothing applied yet.
5. Settings, progression rule visible.

That is enough for a reviewer and a buyer to see it is an editor with history, charts, and a checker, not a single page.

## Capture

On the Mac, after the UI is frozen:

```
cd ios/Dossier
xcodegen generate
open Dossier.xcodeproj
```

1. Run the Dossier scheme on a simulator whose native screenshot is an accepted size. iPhone 16 Pro is 1206 × 2622. iPhone 14 Pro and 15 Pro are 1179 × 2556. iPhone 16 Pro Max is 1320 × 2868. Newer Pro and Pro Max simulators follow the same two slots. Read the size back from the file rather than trusting the device name.
2. Put the fictional log in by typing or by Paste. Accept one suggestion so shot 1 shows the ghost or the just-accepted line.
3. Set a clean status bar:

```
xcrun simctl status_bar booted override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularMode active --cellularBars 4
```

4. Save a shot. Simulator → File → Save Screen, or:

```
xcrun simctl io booted screenshot ~/Desktop/dossier-1-editor.png
```

5. Check size and alpha before you upload:

```
sips -g pixelWidth -g pixelHeight -g hasAlpha ~/Desktop/dossier-1-editor.png
```

`hasAlpha` must be `no`. Width and height must match a row in the table exactly.

If `hasAlpha` is `yes`, make a JPEG of the same pixels. Do not resize.

```
sips -s format jpeg ~/Desktop/dossier-1-editor.png --out ~/Desktop/dossier-1-editor.jpg
```

6. Repeat on a Pro Max simulator for the 1320 × 2868 set. Same five scenes, same fictional log.

7. Clear the status-bar override when you are done: `xcrun simctl status_bar booted clear`.

Upload under the version page, for the English (U.S.) localization. App previews (video) are optional. Skip them for the first version.
