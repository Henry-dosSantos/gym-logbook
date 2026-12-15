# App Privacy nutrition label

In App Store Connect → App Privacy, answer:

**No, we do not collect data from this app.**

Apple's definition of "collect" is data sent off the device that you or a third party can read. Storage that stays on the phone, including a copy inside the person's own iCloud or computer backup, is not collection. You cannot read that backup.

Do not declare Health, Fitness, User Content, Identifiers, Usage Data, or Diagnostics. Declaring them would mean the app transmits them. It does not.

Tracking: **No.** There is no advertising identifier and no tracking domain.

## What the code actually does

Checked against the iPhone target and the web app on 15 December 2026.

| Behavior | Where | Leaves the device? |
| --- | --- | --- |
| Log text, UTF-8 | `TextStore` writes `text.txt` under Application Support. Web: IndexedDB database `logbook`, key `text` (`src/platform/web.ts`). | No |
| Settings JSON (reps, increment, merged names) | `settings.json` beside the log. Web: IndexedDB key `settings`. | No |
| Clipboard | `UIPasteboard` in `EditorScreen.swift`, only from Copy day, Copy all, and Paste. Web: Clipboard API on those same actions. | No. iOS shows its own paste prompt. |
| Haptics | `UIImpactFeedbackGenerator` in `TabBar.swift`. Web: `navigator.vibrate` when the browser allows it. | No |
| Web app files | Service worker in `vite.config.ts` fetches this site's own files. | The request is the app's HTML, JS, and icons. The log is not in it. |
| iPhone network | No `URLSession`, no `WKWebView`, no analytics SDK. | The iPhone app does not open connections. |

Also absent from the app target: accounts, HealthKit, contacts, photos, camera, microphone, location, push notifications, IDFA / App Tracking Transparency, third-party crash SDKs, and `UserDefaults`.

`PrivacyInfo.xcprivacy` matches this: tracking off, collected-data types empty, required-reason API types empty. Detail is in that file and in [export-compliance.md](export-compliance.md).

## If Connect asks the follow-ups

| Prompt | Answer |
| --- | --- |
| Do you or your third-party partners collect data from this app? | No |
| Do you use data for tracking? | No |
| Purposes (analytics, advertising, product personalization, and the rest) | Not shown once you answer No. Do not add a purpose. |

Data types a reviewer might expect, and why they stay off the label:

| Type someone might guess | Why it is not collected |
| --- | --- |
| Health & Fitness | The log describes workouts. It is never transmitted. |
| User Content / Other User Content | The log is text on the device. |
| Product Interaction | No analytics. |
| Device ID / User ID | The app does not read `identifierForVendor` or an advertising id, and there is no account. |
| Crash Data / Performance Data | No crash SDK. Apple's own App Store crash reports, if the person has those enabled, are Apple's, not a declaration you add for an SDK. |
| Payment Info | The purchase is Apple's. The app never sees the card or the receipt. |
| Precise or Coarse Location | No location API. |

## When this answer becomes wrong

Update this file, `PrivacyInfo.xcprivacy`, the privacy policy, and the Connect form **before** shipping a build that does any of these:

- Adds analytics, a crash SDK, or a remote account
- Loads the log or settings with `URLSession` or a web view
- Calls `UserDefaults`, file-timestamp APIs, disk-space APIs, system boot time, or active-keyboard APIs (those need a required-reason entry)
- Reads Health, photos, contacts, camera, microphone, or location (those also need a usage-description string)

An empty nutrition label on a build that transmits data is a Guideline 5.1.1 rejection.
