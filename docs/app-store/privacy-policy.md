# Privacy policy

The page Apple fetches is the HTML copy, not this file:

**https://henry-dossantos.github.io/gym-logbook/privacy.html**

Source: `public/privacy.html`. Keep the two copies in step. When the text changes, change the effective date on both.

Support page, same deploy: `public/support.html` → https://henry-dossantos.github.io/gym-logbook/support.html

## Policy text

Effective 15 December 2026. Applies to the Dossier app for iPhone and the Dossier web app.

Dossier does not collect, send, or share your data. Your workout log and your settings stay on your device. There is no account.

### What Dossier stores, and where

- **Your log.** The text you type.
- **Your settings.** Progression rules and merged exercise names.

On iPhone, both are files in the app's private storage (`text.txt` and `settings.json` in the app's Application Support folder). They are included in an iCloud or computer backup if device backup is on. Dossier does not read that backup and does not run its own iCloud sync. Deleting the app deletes the files.

On the web app, the same two values are stored in this browser, in IndexedDB (database `logbook`). They are not uploaded.

### Network

The iPhone app makes no network requests.

The web app is a set of files hosted on this site. The first visit downloads those files. A service worker may later request those same files again, from this site only, so the app can open offline. Those requests do not include your log or your settings.

### Clipboard

Copy day and Copy all write text you chose onto the clipboard. Paste reads the clipboard only when you tap Paste. On iPhone, iOS asks before the app can read text copied in another app. Clipboard contents are not sent anywhere.

### What Dossier does not do

- No account and no sign-in.
- No analytics, advertising, tracking, or crash reporting.
- No access to location, contacts, photos, camera, microphone, Health, or an advertising identifier.

### Children

Dossier collects no personal information from anyone, including children.

### Changes

If this policy changes, the new version will be posted on this page with a new effective date.

### Contact

Questions: open an issue at https://github.com/henry-dossantos/gym-logbook/issues. Do not paste a whole workout log. A few lines that show the problem are enough.

## How it gets published

GitHub Pages serves the built site. The workflow is `.github/workflows/deploy.yml`. It runs on every push to `main`, builds the Vite app, and deploys the `dist` folder. Vite copies `public/` into `dist/`, so `public/privacy.html` becomes `https://henry-dossantos.github.io/gym-logbook/privacy.html`. The site base path is `/gym-logbook/` (`vite.config.ts`).

One-time setup, if those URLs 404:

1. On GitHub, open the repository → Settings → Pages.
2. Under Build and deployment, set Source to **GitHub Actions**.
3. Merge this policy to `main` and wait until the Deploy workflow is green.
4. Open the privacy URL and the support URL on a phone, over cellular if you can, and confirm the policy text is the one above.
5. Settings → General → Features → Issues: turn Issues on, because the support page links there.

App Review opens the privacy URL. Submit only after it loads. A file that exists only in the repo is not enough.
