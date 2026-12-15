# App Store release packet

Paste-ready material for shipping Dossier as a paid iPhone app at **$2.99**. The submission steps are in [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md).

| File | What it is |
| --- | --- |
| [metadata.md](metadata.md) | Name, subtitle, promotional text, description, keywords, category, age rating, URLs, reviewer notes |
| [privacy-policy.md](privacy-policy.md) | The policy, and how the public page is published |
| [app-privacy.md](app-privacy.md) | App Privacy nutrition-label answers, from the code |
| [export-compliance.md](export-compliance.md) | Encryption questionnaire answer |
| [screenshots.md](screenshots.md) | Required sizes and how to capture them after the UI settles |
| [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md) | First-time publisher steps, including Guideline 4.2 |

`ios/AppStore.md` is an earlier draft (it still says the app is free). Use this folder when they disagree.

The iPhone binary is the native SwiftUI app in `ios/Dossier`. It does not load the Vite site. The site at `https://henry-dossantos.github.io/gym-logbook/` is a separate install.
