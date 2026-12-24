"""Temporary: a file to import and earlier versions of the log: python round5-copies.py LOG BACKUPS IMPORT"""
import datetime, os, re, sys
log, folder, out = sys.argv[1:]
text = open(log).read()
parts = re.split(r"(?m)^(?=\d{1,2}/\d{1,2}(?:/\d+)?)", text)
head, days = parts[0], parts[1:]
open(out, "w").write(text)
os.makedirs(folder, exist_ok=True)
today = datetime.date.today()
for i in range(14):
    d = today - datetime.timedelta(days=i + (i > 3) * 2)
    body = head + "".join(days[:len(days) - i])
    open(f"{folder}/Dossier log {d}.txt", "w").write(body)
for name, reason in (("09.12.44", "import"), ("08.02.10", "import original"), ("07.30.00", "icloud conflict")):
    open(f"{folder}/Dossier log {today} {name} before {reason}.txt", "w").write(text)
print("QA copies", len(days), "workouts")
