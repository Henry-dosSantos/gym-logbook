# Release checklist

First App Store release of Dossier, paid, **$2.99** in the United States. The binary is the native app in `ios/Dossier`. The Vite site is a different install (Safari → Add to Home Screen) and is not what you upload.

Do the account and banking steps first. Apple's identity check and the bank deposit check are the long parts. The archive is not.

## Already done in the repo

- Bundle id `com.henrydossantos.dossier`, display name Dossier, iPhone only, portrait only, category Health & Fitness.
- Version **1.0.0**, build **1**.
- App icon: one 1024×1024 PNG, RGB, no transparency. Xcode builds the smaller sizes from it. See the audit notes at the bottom.
- Launch screen: generated `UILaunchScreen` (no separate storyboard). The app is locked to dark mode.
- Encryption flag: `ITSAppUsesNonExemptEncryption = NO`.
- Privacy manifest: no tracking, no collected data, no required-reason APIs. Matches the code.
- No permission usage strings, because the app asks for no camera, photos, location, contacts, microphone, Health, or tracking.
- No debug or development server URL in the iOS target.
- Privacy policy and support page sources: `public/privacy.html`, `public/support.html`.
- Listing copy, age-rating answers, nutrition label, and the screenshot procedure: this folder.

## Only you can do these

Enrollment, the paid-apps contract, tax, banking, the Team ID, certificates, the app record, choosing the final name if "Dossier" is taken, uploading the build from your Mac, TestFlight on your iPhone, screenshots of the finished UI, and clicking Submit. No one else can sign the binary or accept Apple's agreements.

---

## 1. Join the Apple Developer Program

1. Use the Apple ID that should own the app for as long as it is sold. Turn on two-factor authentication for that Apple ID. The Account Holder is painful to change later.
2. Open https://developer.apple.com/programs/enroll/ and enroll as an **individual**. Choose Organization only if you already have a legal entity and a D-U-N-S number. An individual matches a personal $99 fee.
3. Pay the **$99** annual fee. This is not the same thing as the free Personal Team already in Xcode. The Personal Team can install on your phone. It cannot upload to App Store Connect.
4. Wait until Apple says the membership is active. That is often a day or two. If they ask for a photo ID, the wait is longer. Registering the bundle id, creating the app, and uploading all wait on this.

## 2. Paid Apps agreement, tax, and banking

A new membership can distribute free apps. Selling requires a second contract. Until its status is **Active**, Connect will not let you put a price on the app or submit it.

1. Sign in at https://appstoreconnect.apple.com.
2. Open **Business** in the top bar. If that word is not there, open **Agreements, Tax, and Banking**.
3. On Agreements, find **Paid Apps**. Click **View and Agree to Terms**. Read it and agree. The Account Holder has to do this. Agreeing cannot be undone.
4. Complete **Tax**. Connect picks the form. A US person fills out a W-9. Anyone else usually fills out a W-8BEN. Have your legal name and taxpayer identification number ready. Use the same name as the developer account.
5. Complete **Banking**. Add an account that can receive the payment method Apple offers for your country. Apple may send a small deposit to confirm the account. That can take a few business days.
6. Stay on this page until Paid Apps shows **Active**. The membership agreement that covers free apps is already part of enrollment.
7. Enroll in the [App Store Small Business Program](https://developer.apple.com/app-store/small-business-program/). It cuts Apple's commission from 30% to 15% when your proceeds for the year are under $1 million. A brand-new account qualifies. Read the page on the day you enroll for when the 15% rate actually starts. Do not assume the first sale is already at 15%.

What $2.99 means for the $99 fee, as orientation rather than a quote:

| Commission | Rough proceeds on a $2.99 US sale | US sales to cover $99 |
| --- | --- | --- |
| 30% (default) | about $2.09 | about 48 |
| 15% (Small Business Program) | about $2.54 | about 39 |

Other countries are priced from the US price and include local tax, so the proceeds per sale differ. Payments and Financial Reports shows the real number after the first sale. Apple also holds the balance until it reaches the minimum payout for your bank country, then pays on a monthly cycle. Covering the fee is about proceeds, not cash on the morning of sale number 39.

## 3. Bundle id and signing

The id is already `com.henrydossantos.dossier`. Register that exact string. Do not invent a new one. After the first upload, the id is permanent.

1. https://developer.apple.com/account → Certificates, Identifiers & Profiles → Identifiers → **+** → App IDs → App.
2. Description: `Dossier`. Bundle ID: **Explicit**, `com.henrydossantos.dossier`.
3. Leave every capability off. The app does not use push, iCloud, HealthKit, associated domains, Sign in with Apple, or App Groups.
4. Membership details shows a 10-character **Team ID**. Copy it.
5. In `ios/Dossier/project.yml`, replace `DEVELOPMENT_TEAM` with that Team ID. It is currently `R723VG82L9`, the free Personal Team, which is correct for installing on your phone before the paid membership exists and wrong for an App Store archive.
6. Signing style is already Automatic. Leave it. Xcode will create the Apple Distribution certificate and the App Store provisioning profile when you archive. You do not create those by hand.

```
cd ios/Dossier
xcodegen generate
open Dossier.xcodeproj
```

In Xcode: Settings → Accounts → sign in with the enrolled Apple ID → the paid team should appear, separate from Personal Team. Target Dossier → Signing & Capabilities → Team = the paid team, Automatically manage signing = on. The bundle id field should read `com.henrydossantos.dossier`.

If a Live Activity or widget target is added before you archive, register nothing new unless that target has its own bundle id (it would be a suffix of `com.henrydossantos.dossier`). Re-read its entitlements and, if it stores data with `UserDefaults` or an App Group, update `PrivacyInfo.xcprivacy` using [app-privacy.md](app-privacy.md). This audit did not include a widget target. There isn't one in the project.

## 4. Create the app record

1. App Store Connect → Apps → **+** → New App.
2. Platforms: **iOS**. Name: **Dossier**. If that name is taken, use the next line in [metadata.md](metadata.md). The name under the icon on the phone stays Dossier either way.
3. Primary language: **English (U.S.)**.
4. Bundle ID: **com.henrydossantos.dossier** (it shows up only after step 3).
5. SKU: `dossier-ios-1`. This is private and cannot be changed. It is not the bundle id.
6. User Access: Full Access.

You can create the record before the Paid Apps agreement is active. You cannot submit the paid app until it is active.

## 5. Set the price

Older tutorials call $2.99 "tier 3". Connect no longer uses tier numbers. You pick a price point.

1. The app → **Pricing and Availability** (under Monetization) → **Add Pricing**.
2. Base country: **United States**. Apple will not change the US price when exchange rates move. It will propose prices everywhere else.
3. Choose **$2.99**. If you do not see it, scroll the menu and open additional prices.
4. On the next screen, leave the other storefronts on Apple's generated prices. Click through and confirm.
5. Availability: leave the app available in every country unless you have a reason to exclude one.
6. Do not add an in-app purchase. The download price is the whole product.

The price must be saved before you submit for review.

## 6. Fill in the listing

From [metadata.md](metadata.md), on the iOS version page and on App Information:

- Subtitle, promotional text, description, keywords, What's New (`First release.`)
- Category: primary **Health & Fitness**, secondary **Productivity**
- Copyright: the year and your legal name
- Content Rights: does not contain third-party content
- Privacy Policy URL: `https://henry-dossantos.github.io/gym-logbook/privacy.html`
- Support URL: `https://henry-dossantos.github.io/gym-logbook/support.html`
- Marketing URL (optional): `https://henry-dossantos.github.io/gym-logbook/`

Open the privacy URL and the support URL first. A 404 is a rejection. Publishing steps are in [privacy-policy.md](privacy-policy.md). The pages go live from `main` via GitHub Pages, so this branch's copies are not on the site until they are merged.

Then:

- Age rating: the answers in [metadata.md](metadata.md). Expect **4+**. Do not raise it by hand.
- App Privacy: **Data Not Collected**, as in [app-privacy.md](app-privacy.md).
- Screenshots: skip until the UI is frozen, then follow [screenshots.md](screenshots.md). You can upload a build before the screenshots exist. You cannot submit for review without the required set.
- App Review Information: Sign-in required = No. Paste the reviewer notes from metadata.md. Put a phone number and email you will answer.

## 7. Archive and upload

On the Mac, with Xcode installed from the Mac App Store (this project was built with Xcode 27.2; use the current Xcode when you archive). Command-line tools alone cannot upload.

1. `project.yml` has the paid Team ID, and you have run `xcodegen generate`.
2. Open the project. Scheme **Dossier**. Destination **Any iOS Device (arm64)**, not a simulator.
3. Product → Scheme → Edit Scheme → Archive → Build Configuration = **Release**. That is the default. Leave it. Release contains no dev-server URL; there isn't one in the target.
4. Confirm the version in the target is **1.0.0** and the build is **1** (General tab, or `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in `project.yml`). Every later upload needs a higher build number, even if you keep version 1.0.0. TestFlight uploads count.
5. Product → **Archive**. Fix signing if Xcode asks: paid team, automatic.
6. In the Organizer: **Distribute App** → **App Store Connect** → **Upload**.
7. Leave "upload your app's symbols" on. Those symbols are for you to read crashes. They are not a third-party crash SDK and they do not change the nutrition label.
8. If a sheet asks whether the app uses encryption, answer **No**. The plist key should have answered it already. Detail: [export-compliance.md](export-compliance.md).
9. Wait. In Connect → TestFlight the build moves from Processing to Ready to Test. That is often 10–30 minutes and sometimes a few hours.
10. If the build sits on **Missing Compliance**, open it, answer that you do not use non-exempt encryption, and save. Then check the uploaded Info.plist actually contains `ITSAppUsesNonExemptEncryption` = false before the next archive.

Do not distribute as Ad Hoc, Development, or Enterprise. Those will not appear as an App Store build.

## 8. TestFlight

Test the native build. The copy you already run from the Home Screen is the website. It will not catch a signing, storage, or layout bug in this binary.

1. TestFlight → Internal Testing. As Account Holder you are an internal tester. You do not need Beta App Review for internal testing.
2. Install Apple's TestFlight app on the iPhone, accept the build, install Dossier.
3. On the phone, with the keyboard and with it dismissed:
   - Type a date, a day, and one exercise. Accept a suggestion with Return.
   - Open Dashboard, open one exercise, drag across the chart.
   - Open Lint. If you have a flag, tap Fix, then Undo.
   - Change the progression rule. Force-quit. Open the app. The log and the rule should still be there.
   - Copy all, then Paste into Notes (or the other way) to confirm the clipboard prompts.
   - Turn on Airplane Mode and open the app again. It should be fully usable.
4. Internal testing is enough for a solo first release. External testers require a short Beta App Review and an email list. Skip that unless you want other people on the build.

## 9. Submit for review

1. App Store tab → the 1.0 version → select the TestFlight build you just installed.
2. Confirm screenshots, description, keywords, URLs, price, age rating, and App Privacy are all filled. Connect shows a list of what is still missing. Clear that list.
3. Version release: **Manually release this version**. After approval you get a button. Use it when you have looked at the product page. Automatic release is fine later; for the first paid version, look first.
4. **Add for Review**, then **Submit to App Review**.

Review is often a day or two. A first app is sometimes longer. The status in Connect is the one that matters.

If they reject the binary, they send a message in Resolution Center. Reply there. Do not upload a new build unless the message asks for a code change. A metadata rejection (name, screenshots, privacy URL) is fixed in the page, then resubmitted.

## 10. Rejections, especially Guideline 4.2

### 4.2 Minimum functionality, and 4.2.2 web wrappers

Reviewers use 4.2 and 4.2.2 on apps that are a website inside a web view: a thin shell around a page the reviewer could have bookmarked, with little that is specific to the device.

That is not this binary.

- There is no `WKWebView` and no code that loads `henry-dossantos.github.io` or any other URL. The Vite app is not inside the upload.
- The editor is a native text view. Suggestions, lint, charts, and settings run in the app from `DossierCore`, on the phone, with no server.
- The log is a file in Application Support. Dashboard, per-exercise charts, one-rep-max, lint-and-fix, and progression rules are all in the binary.
- It works with no network. That is the opposite of a page that has to load.

If a reviewer still cites 4.2, reply in Resolution Center with those four points and the reviewer notes (type the sample log, accept a suggestion, open Dashboard and Lint). Do not "fix" it by embedding the website. A web view of the GitHub Pages site is the change that would make 4.2 apply.

What would also fail a minimum-functionality look, so avoid it in the build you upload:

- Placeholder buttons, "coming soon", or a build that opens and does nothing until an account exists
- A crash on launch
- Screenshots of a different app than the binary

### Other reasons that hit first releases

| Guideline | What they saw | What to do |
| --- | --- | --- |
| 2.1 App completeness | Crash, broken button, empty stub | The TestFlight pass in step 8, on a real phone |
| 2.3.3 Accurate metadata | Screenshots that don't match the app, or a description of features you don't have | Shoot the frozen UI. [screenshots.md](screenshots.md). No alpha channel. |
| 3.1.1 Payments | A link or a sentence that sends people to pay elsewhere, or to a free copy to avoid buying | Price is the download price. No payment link in the app (there isn't one). Keep the "use the website instead" sentence out of the description. The free site may keep existing. |
| 5.1.1 Privacy | Privacy URL does not load, or the nutrition label disagrees with the app | Pages deploy is green, then submit. Label stays "data not collected" for as long as that is true. |
| 5.1.1(ii) Purpose strings | A usage description for a permission the app doesn't use, or a missing one for a permission it does | Do not add camera, photo, location, or tracking strings. The app does not call those APIs. Paste uses the system prompt and has no plist string. |
| 2.1 / export | Build stuck, or rejected, on encryption | [export-compliance.md](export-compliance.md). Answer No. |
| 4.1 / name | "Dossier" is too close to another app's name | Switch to "Dossier: Gym Log" or the next name in metadata.md and resubmit. The home-screen name can stay Dossier. |

## 11. After approval

1. Open the product page in Connect and read the name, price, and screenshots once more.
2. Release the version.
3. In Payments and Financial Reports, confirm the bank and the Small Business rate.
4. The next upload, even a one-line fix, needs a new build number in `CURRENT_PROJECT_VERSION`. The version (`1.0.0`) only has to change when you want the store to show a new version.

---

## Audit notes (15 December 2026)

These were checked. Nothing below was left broken on purpose.

| Item | Result |
| --- | --- |
| Bundle id | `com.henrydossantos.dossier`. Already the settled id. Not a placeholder. You still have to register it in the portal. |
| Display name | `Dossier`, via `INFOPLIST_KEY_CFBundleDisplayName`. Fits under the icon. |
| Version / build | Was `0.1.0` (1). Now `1.0.0` (1) for the first store version. |
| Icon | `AppIcon-1024.png` is 1024×1024, 8-bit RGB, no alpha, black field with a white mark. For this project's deployment target, that single universal iOS icon is the complete set. Xcode generates the smaller images at build time. The catalog does not also contain the old per-size slots, and it does not contain optional iOS 18 dark and tinted variants. Those variants are optional. No art was added. |
| Launch screen | `INFOPLIST_KEY_UILaunchScreen_Generation = YES`, and the interface style is Dark. There is no LaunchScreen storyboard. That meets the launch-screen requirement. |
| Usage descriptions | None in the generated Info.plist. The only sensitive call is `UIPasteboard` on an explicit Paste, which uses the system paste prompt and has no plist key. Adding unused purpose strings is its own rejection. |
| Privacy manifest | `ios/Dossier/Resources/PrivacyInfo.xcprivacy`. Tracking false, collected types empty, accessed API types empty. The app target does not call `UserDefaults`, file timestamps, disk-space APIs, boot-time APIs, or active keyboards. `FileManager` here only creates a folder and reads and writes file bytes. |
| Deployment target | iOS 17.0. A low minimum is allowed. Archive with the current Xcode so the SDK is current. Left at 17.0 so older phones you already support stay supported. |
| Debug URLs | None in the iOS target. The web app is not part of the binary. |
| Signing team | Left as the Personal Team id so the phone install you have now keeps working. Replace it before the archive. |
