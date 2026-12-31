#!/usr/bin/env python3
"""Puts the app's own model files, and the few declarations it uses from view files, where this package builds them."""
import pathlib, re, shutil

here = pathlib.Path(__file__).resolve().parent
app = here.parent.parent / "ios/DossierTap/Sources"
out = here / "Sources/Model/App"
shutil.rmtree(out, ignore_errors=True)
out.mkdir(parents=True)

for name in ["AppModel.swift", "AppModel+Plans.swift", "RestDayPhrases.swift", "RestDayRotation.swift", "RestScene.swift", "GoalStore.swift", "PlanStore.swift", "StorageProblem.swift",
             "DeviceChoices.swift", "CloudSync.swift", "Live/AppModel+Live.swift", "Live/Shared/WorkoutActivityAttributes.swift",
             "Live/Shared/WidgetSnapshot.swift", "WidgetPublisher+Snapshot.swift", "WalkthroughSteps.swift"]:
    # On a Mac Foundation brings Combine along.
    text = (app / name).read_text().replace("import Foundation\n", "import Combine\nimport Foundation\n", 1)
    if name == "CloudSync.swift":  # A property Foundation on Linux lacks: every file is on this machine.
        text = re.sub(r"        let status = try.*\n        return status != .notDownloaded\n", "        return true\n", text)
    # The time the check says it is, so it can go past midnight, 4 am and New Year.
    text = text.replace("Date()", "Clock.now")
    (out / name.split("/")[-1]).write_text(text)


def declaration(file, opening):
    text = (app / file).read_text()
    start = text.index("\n" + opening) + 1
    # Up to the closing brace in the first column.
    return text[start:text.index("\n}\n", start) + 3]


parts = [declaration(*p) for p in [
    ("HomeView.swift", "enum Format {"),
    ("WorkoutColors.swift", "struct DayPalette:"),
    ("WorkoutColors.swift", "struct DayColors:"),
    ("HealthSync.swift", "struct FinishedWorkout:"),
    ("CardioLog.swift", "struct ClassToLog:"),
    ("CardioLog.swift", "struct LastBout {"),
    ("ClassList.swift", "struct ClassGroup:"),
    ("ClassList.swift", "extension AppModel {"),
    ("BarLoader.swift", "func loadsPlates("),
    ("RestTimer.swift", "enum RestFormat {"),
    ("RestTimer.swift", "struct RestAlert:"),
    ("SiriIntents.swift", "extension AppModel {"),
    ("RestTimer.swift", "extension AppModel {"),
    ("Accessibility.swift", "extension AppModel {"),
    ("Live/WatchLink.swift", "private extension Optional where Wrapped == Weight {"),
    ("Live/WatchLink.swift", "extension AppModel {"),
]]
(out / "FromViews.swift").write_text("import DossierCore\nimport DossierLink\nimport Foundation\nimport SwiftUI\n\n" + "\n".join(parts))
