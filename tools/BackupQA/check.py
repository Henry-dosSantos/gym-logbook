#!/usr/bin/env python3
"""The files behind the backup check (run-ci.sh): makes a used iPhone's files, and compares what came back.

    check.py seed DATA LOOK             a used iPhone: log, plans, goals, exercise rules, settings
    check.py copies CLOUD               two earlier days in the stand-in iCloud: Dec 10 log only, Dec 12 complete
    check.py backup CLOUD DATA          everything reached the stand-in iCloud, and no heart rate did
    check.py same DATA SAVED [LOG]      the app's files hold what SAVED (a copy of them) holds
    check.py value DATA FILE KEY WANT   one value
"""
import datetime, json, re, subprocess, sys
from pathlib import Path

what, args = sys.argv[1], sys.argv[2:]
bad = []


def check(ok, name, detail=""):
    print(f"QA {'ok   ' if ok else 'WRONG'} {name} {detail if not ok else ''}"[:400])
    if not ok:
        bad.append(name)


def files(data):
    data = Path(data)
    return data / "Documents/Dossier log.txt", data / "Library/Application Support/Dossier"


def load(data, name):
    path = files(data)[1] / f"{name}.json"
    if not path.exists():
        sys.exit(f"QA WRONG no {name}.json in {data}")  # never "the same" because both are missing
    return json.loads(path.read_text())


def day(offset):
    d = datetime.date.today() + datetime.timedelta(days=offset)
    return {"year": d.year, "month": d.month, "day": d.day}


# What each phone keeps to itself, or works out again: not compared.
OWN = {"onboarded", "setupDone", "feedbackDue", "tutorialSeen", "seenDayHint", "beginnerTipsSeen", "workoutOrder", "workoutOrderDate",
       "completedKeys", "pinnedKeys", "supersets", "supersetDate", "removedKeys", "removedDate", "keptList",
       "keptSupersets", "keptDate", "lastActivity", "activityDate", "sessionStart", "sessionStartDate", "selectedLift",
       "lightPromptDismissed", "apartmentDate", "placeChoice"}

if what == "seed":
    log, store = files(args[0])
    store.mkdir(parents=True, exist_ok=True)
    log.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([sys.executable, str(Path(__file__).parents[1] / "LaunchTour/make-log.py"), str(log)], check=True)
    # A class with a heart rate, as a build that read Apple Health would have written it.
    text = log.read_text()
    first = re.search(r'\{cardio\}\{(.*)\}', text)
    text = text.replace(first.group(0), '{cardio}{"avgHeartRate":141,"maxHeartRate":176,"heartRateZones":[{"seconds":600},{"from":131,"seconds":900}],' + first.group(1) + "}", 1)
    log.write_text(text)
    goal = {"weight": 315, "reps": 1, "date": 830000000.5, "mode": "actual"}
    save = {
        "prefs": {"units": "kg", "baseUnits": "lb", "split": "upperLower", "restSeconds": 150, "weekColors": True,
                  "appearance": args[1], "onboarded": True, "setupDone": True, "tutorialSeen": True,
                  "beginnerTipsSeen": True, "showRPE": True, "hiddenExercises": ["leg curls"], "dayColors": {"push": 3},
                  "exerciseUnits": {"squats": "lb"}, "speedUnit": "mph"},
        "goals": {"goals": {"bench": goal}, "celebrated": {"bench": False}},
        "settings": {"aliases": [["underhand rows", "chest supported rows"]],
                     "exercises": {"squats": {"repLow": 3, "repHigh": 5}}},
        "plans": [{"date": day(2), "dayName": "Upper", "chosen": True,
                   "exercises": [{"name": "Bench", "sets": [{"weight": 262.5, "reps": 3}, {"weight": 262.5, "reps": 3}]}]},
                  {"date": day(3), "dayName": "Rest", "exercises": [], "chosen": True}],
    }
    for name, value in save.items():
        (store / f"{name}.json").write_text(json.dumps(value))

elif what == "copies":
    docs = Path(args[0]) / "Documents"
    backups = docs / "Backups"
    log = (docs / "Dossier log.txt").read_text()
    # Fewer workouts, so it shows that the log went back too.
    earlier = log[:log.rindex("\n\n", 0, len(log) - 400)] + "\n"
    (backups / "Dossier log 2026-12-10.txt").write_text(earlier)
    (backups / "Dossier log 2026-12-12.txt").write_text(earlier)
    setup = json.loads((docs / "Dossier setup.json").read_text())
    setup["goals"] = {"squats": {"weight": 405, "reps": 3, "date": 830000000.5, "mode": "estimated"}}
    setup["prefs"]["restSeconds"] = 75
    (backups / "Dossier setup 2026-12-12.json").write_text(json.dumps(setup))

elif what == "backup":
    docs = Path(args[0]) / "Documents"
    today = datetime.date.today().isoformat()
    for name in ["Dossier log.txt", "Dossier setup.json", f"Backups/Dossier log {today}.txt", f"Backups/Dossier setup {today}.json"]:
        check((docs / name).exists(), f"{name} was written")
    if not bad:
        everything = "".join(p.read_text() for p in docs.rglob("*") if p.is_file())
        check("eartRate" not in everything and "healthSync" not in everything, "nothing from Apple Health is in iCloud")
        log = files(args[1])[0].read_text()
        check("eartRate" in log, "the phone's own log still has its heart rate")
        cloud = (docs / "Dossier log.txt").read_text()
        check(len(cloud.splitlines()) == len(log.splitlines()), "the whole log is there")
        setup = json.loads((docs / "Dossier setup.json").read_text())
        prefs = load(args[1], "prefs")
        check(setup["prefs"]["units"] == prefs["units"], "units", (setup["prefs"]["units"], prefs["units"]))
        check(setup["goals"] == load(args[1], "goals")["goals"], "goals")
        check(setup["plans"] == load(args[1], "plans"), "plans")
        check(setup["settings"] == load(args[1], "settings"), "exercise names and rules")
        check(not set(setup["prefs"]) & (OWN - {"tutorialSeen", "seenDayHint", "beginnerTipsSeen"}), "no workout under way in it")

elif what == "same":
    now, then = args[0], args[1]
    for name in ["goals", "settings", "plans"]:
        a, b = load(now, name), load(then, name)
        check(a == b, name, f"{json.dumps(a)[:150]} / {json.dumps(b)[:150]}")
    a, b = ({k: v for k, v in load(d, "prefs").items() if k not in OWN} for d in (now, then))
    different = {k: (a.get(k), b.get(k)) for k in b if a.get(k) != b[k]}
    check(not different, "settings", different)
    if len(args) > 2:
        check(files(now)[0].read_text() == Path(args[2]).read_text(), "log")

elif what == "value":
    value = load(args[0], args[1])
    for part in args[2].split("."):
        value = value.get(part) if isinstance(value, dict) else None
    check(json.dumps(value) == args[3], f"{args[1]} {args[2]} is {args[3]}", json.dumps(value))

sys.exit(1 if bad else 0)
