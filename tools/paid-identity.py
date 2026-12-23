#!/usr/bin/env python3
"""Move Dossier from the free Personal Team to the paid team. Run once, on the build that goes to the store:

    python3 tools/paid-identity.py TEAMID

The free team keeps com.henrydossantos.dossier.tap and its app group reserved, and iOS never installs an app signed by
another team over an existing one. So the store app gets its own id (Apple's advice for this case,
developer.apple.com/forums/thread/855896). It installs beside the old app, which keeps the log until it is copied over.
If the paid team turns out to have the old Team ID, nothing needs to change and this script says so.
"""
import pathlib, re, subprocess, sys

FREE_TEAM = "R723VG82L9"
OLD, NEW = "com.henrydossantos.dossier.tap", "com.henrydossantos.dossiergymlog"

if len(sys.argv) != 2 or not re.fullmatch(r"[A-Z0-9]{10}", sys.argv[1]):
    sys.exit("give the 10-character Team ID (developer.apple.com/account > Membership details)")
team = sys.argv[1]
if team == FREE_TEAM:
    sys.exit("The paid team has the same Team ID as before: keep the app id, and updates install over the current app. "
             "Only take the line that refuses this ID out of tools/release.sh.")

root = pathlib.Path(__file__).resolve().parent.parent
project = root / "ios/DossierTap/project.yml"
s, n = re.subn(r"DEVELOPMENT_TEAM: \w+.*", f"DEVELOPMENT_TEAM: {team} # the paid team", project.read_text(encoding="utf-8"))
if n != 1: sys.exit("project.yml has no single DEVELOPMENT_TEAM line; nothing was changed")
project.write_text(s, encoding="utf-8", newline="\n")

# The app, its widgets, Watch app, app group, iCloud container and the test tools. ios/Dossier is the retired app.
changed = 0
for name in subprocess.check_output(["git", "ls-files", "-z", "ios/DossierTap", "tools"], cwd=root, text=True).split("\0"):
    path = root / name
    if not name or path == pathlib.Path(__file__).resolve() or not path.is_file(): continue
    data = path.read_bytes()
    if OLD.encode() in data:
        path.write_bytes(data.replace(OLD.encode(), NEW.encode())); changed += 1
print(f"Team {team}, app id {NEW}, {changed} files changed. Next: bash tools/release.sh {team}")
