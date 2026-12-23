"""Made-up logs and a Strong-style CSV: python3 make-files.py OUTDIR. Prints the day the import adds to."""
import datetime, sys
out = sys.argv[1]
d = datetime.date.today() - datetime.timedelta(days=2)
long_name = "Single Arm Incline Dumbbell Rear Delt Row"
rows = ["Date,Workout Name,Exercise Name,Set Order,Weight,Reps,Distance,Seconds"]
def row(day, w, e, i, wt, r, dist, s): rows.append(f"{day} 18:00:00,{w},{e},{i},{wt},{r},{dist},{s}")
row(d, "Push", "Bench Press", 1, 185, 5, 0, 0)
row(d, "Push", "Bench Press", 2, 185, 5, 0, 0)
row(d, "Core and carries", "Plank", 1, 0, 0, 0, 60)
row(d, "Core and carries", "Plank", 2, 25, 0, 0, 150)
row(d, "Core and carries", "Farmers Walk", 1, 70, 0, 40, 0)
row(d, "Core and carries", long_name, 1, 35, 0, 0, 45)
row(d, "Core and carries", "Running", 1, 0, 0, 3.1, 1500)
row(d - datetime.timedelta(days=30), "Pull", "Row", 1, 135, 8, 0, 0)
row(d - datetime.timedelta(days=30), "Pull", "Row", 2, 0, 0, 0, 0)
open(f"{out}/import.csv", "w").write("\n".join(rows) + "\n")
lines = []
names = ["Push", "Pull", "Legs"]
lifts = {"Push": "Bench Press-185-5/185-5/", "Pull": "Row-135-8/135-8/", "Legs": "Squat-225-5/225-5/"}
for i in range(300, -1, -1):
    day = d - datetime.timedelta(days=3 * i)
    w = names[(-i) % 3]
    lines += [f"{day.month}/{day.day}/{day.year % 100}", w, lifts[w], f"{long_name}-35s-10/35s-9/", ""]
open(f"{out}/log.txt", "w").write("\n".join(lines))

# For Today: a rear delt row on every Pull, a day with planks and carries, a day of planks alone. Pull comes next.
cycle = [("Pull", ["Pull ups-10/9/8/", f"{long_name}-35-10/35-10/", "Row-135-8/135-8/135-8/"]),
         ("Core and carries", ["Plank-60s/25-60s/", "Hanging Leg Raises-12/12/", "Farmers Walk-70-40m/70-40m/", "Cable Crunches-60-12/60-12/"]),
         ("Planks", ["Plank-60s/60s/", "Side Plank-30s/30s/"]),
         ("Push", ["Bench Press-185-5/185-5/", "Incline DB-60s-8/60s-8/", "Tricep Pushdowns-60-10/60-10/"])]
today, lines = datetime.date.today(), []
for i in range(300, 0, -1):
    day = today - datetime.timedelta(days=i)
    w, ls = cycle[-i % 4]
    lines += [f"{day.month}/{day.day}/{day.year % 100}", w, *ls, ""]
open(f"{out}/today.txt", "w").write("\n".join(lines))
print(d.strftime("%B ") + str(d.day))
