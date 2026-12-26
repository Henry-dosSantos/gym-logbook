# Website

The support, privacy and start pages, live at https://dossiergymlog.tcjrj6jkj2.workers.dev (Cloudflare, static files only).
App Store Connect and Settings > Feedback link to them, so they have to stay up and match the app.

Nothing publishes this folder by itself. To update the site, zip the pages and upload the zip as a new deployment of
`dossiergymlog` in the Cloudflare dashboard:

    cd site && zip -X ../dossier-site.zip index.html support.html privacy.html

- Do not rename the project or the account's workers.dev name: both are part of the address inside the app.
- `public/` holds only the pages that forward from the old addresses. Keep it while a build that links there is in use.
- Keep personal names out of these pages.
