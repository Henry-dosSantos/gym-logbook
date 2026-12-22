# Agent notes

Working on iPhone Duo support? Start with "iPhone Duo: start here" at the top of `CODEX_HANDOFF.md`.

Dossier is an iPhone app (SwiftUI, iOS 26). The web app was retired; it is in git history before this note.

- `ios/DossierCore`: the pure logic (parse, history, suggestions, effort/tags, goals, export, import, set edits and renames, the exercise catalog). Foundation only, no UIKit or SwiftUI. Tested on Linux: `cd ios/DossierCore && swift test` (or the `swift:6.1-noble` Docker image).
- `ios/DossierTap`: the app. Generate the project on a Mac with `cd ios/DossierTap && xcodegen generate`.
- `ios/Dossier`: the earlier text-editor app, kept for reference.
- `tests/fixtures/gym-2026.txt` is private and gitignored. Never commit or modify it. Fixture tests skip without it.
- Use LF line endings.
- Run tests and checks once per batch of changes, not after every edit.

Design rules for `ios/DossierTap` (see its README):
- Black and white, Dark Mode; `Theme.reward` green only for rewards.
- No faint text: every text is full colour or not there.
- Sets read "290 lb for 4 reps" via `Format.set(_:units:)`, never "290×4".
- One primary action per screen, at the bottom; Liquid Glass only on controls.
