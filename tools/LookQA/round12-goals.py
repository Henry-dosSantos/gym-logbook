"""Temporary: goals for the twelfth round's pictures: one reached, two whose day has passed, one under way."""
import datetime, json, sys
day = lambda n: (datetime.datetime.combine(datetime.date.today(), datetime.time()) + datetime.timedelta(days=n) - datetime.datetime(2001, 1, 1)).total_seconds() + 5 * 3600
goal = lambda w, r, n, mode="actual": {"weight": w, "reps": r, "date": day(n), "mode": mode}
json.dump({"goals": {
    "bench": goal(255, 3, 12),
    "squats": goal(365, 5, -5),
    "single arm incline dumbbell rear delt rows": goal(360, 6, -5, "estimated"),
    "weighted chin ups": goal(360, 6, -5, "estimated"),
    "rdls": goal(405, 8, 70, "estimated"),
}, "celebrated": {"bench": True}}, open(sys.argv[1], "w"))
