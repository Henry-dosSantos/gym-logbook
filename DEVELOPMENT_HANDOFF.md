# Dossier Tap build 10

The owner reports build 10 installed on iPhone. This preserves current sources including the build 10 swipe follow-up. XcodeGen defaults to 1. Pass the build number explicitly. No device binary comparison was performed.

## Implementation and architecture

Under ios/DossierTap/Sources, DossierApp.swift hosts SwiftUI tabs in UITabBarController on iPhone. PageDrag drives interactive UIKit transitions, respects nested gestures and prepares offscreen pages. AppRoute.swift handles selection and links. AppModel.swift coordinates the text log, preferences, exercise units, session order and rest. WorkoutView.swift contains the warm-up sheet with independent rest duration. SettingsScreen.swift exposes powerlifter mode and overrides. HomeView.swift and DayEditor.swift handle plans and ordering. ProgressScreen.swift uses full exercise history. Live/ and LiveWidget/ share widget and activity state.

ios/DossierCore contains Foundation logic including WorkoutOrder.swift, WeightScale.swift, Goals.swift and Workout.swift. DossierStore handles files and backups. Keep the earlier ios/Dossier separate.

## Build and tests from repository root

Use macOS, Xcode 26+, XcodeGen and iOS 26+. The spec generates the project, plists and entitlements.

    (cd ios/DossierTap && xcodegen generate && xcodebuild -scheme DossierTap -destination 'generic/platform=iOS Simulator' CURRENT_PROJECT_VERSION=10 CODE_SIGNING_ALLOWED=NO build)
    (cd ios/DossierCore && swift test)
    (cd ios/DossierCore && swift test -c release --filter PerformanceTests)

Private fixture tests skip without the fixture. SessionChangesTests covers ordering, units, timers and 180 generated sessions plus a warm-up-only entry.

## Synthetic swipe tests

Set UDID to a fresh disposable iPhone 17 simulator identifier. Instrument only a temporary copy. The script generates 180 sessions.

    root="$PWD"
    tmp=$(mktemp -d)
    git archive HEAD ios/DossierCore ios/DossierTap | tar -x -C "$tmp"
    (
      set -e
      cd "$tmp/ios/DossierTap"
      cp -R "$root/tools/SwipeQA/QA" .
      patch -p0 < "$root/tools/SwipeQA/qa.patch"
      python3 "$root/tools/SwipeQA/trace.py"
      xcodegen generate
      xcodebuild -scheme DossierTap -destination "platform=iOS Simulator,id=${UDID:?}" -parallel-testing-enabled NO -only-testing:SwipeQA/Swipe/testSwipe test
      mkdir swipe12
      data=$(xcrun simctl get_app_container "$UDID" com.henrydossantos.dossier.tap data)
      cp "$data"/Documents/*.trace swipe12/
      python3 "$root/tools/SwipeQA/swipe_metrics.py"
    )

Historical simulator measurements in ms before and after the build 10 swipe follow-up.

| Route | Median movement | Tracking p95 | Release p95 |
|---|---|---|---|
| Ordinary | 189 → 132 | 29 → 18 | 33 → 22 |
| Training | 196 → 148 | 34 → 18 | 29 → 20 |
| Progress detail | 199 → 131 | 32 → 17 | 19 → 23 |

Training first-swipe maximum gap dropped from 1083 to 34 ms. Eight-tap p95 dropped from 135 to 33 ms. Progress detail retained a cold hitch (164 to 182 ms). Movement includes a 40 ms XCTest hold. Host load differed. These simulator measurements cannot establish device latency.

## Next session

Start from codex/dossier-tap-build-10-checkpoint and read AGENTS.md and ios/DossierTap/README.md. Run checks before edits. Verify the Progress cold hitch, nested gestures, haptics and timers on hardware when authorized. Preserve log compatibility and manual order. Keep QA isolated and use synthetic data only.
