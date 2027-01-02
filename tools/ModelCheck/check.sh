#!/bin/bash
# check.sh [STEPS] [SEEDS...]: builds the app's model and checks it by using it (see README.md). Needs Swift and Python on
# Linux; about three minutes from nothing.
set -eo pipefail
cd "$(dirname "$0")"
steps=${1:-150}; shift || true
seeds=(${@:-1 2 3 4})
# Around noon, whenever this runs: a workout in the small hours still belongs to the day before.
export TZ="Etc/GMT$(printf %+d $((10#$(date -u +%H) - 12)))"

python3 prepare.py
swift build --product Check ${SCRATCH:+--scratch-path "$SCRATCH"}
check=$(realpath "${SCRATCH:-.build}/debug/Check")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for years in 1 2 16; do python3 ../LaunchTour/make-log.py "$work/$years.txt" $years > /dev/null; done
# run FOLDER LOG ARGUMENTS...: the check with a home folder of its own.
run() {
    mkdir -p "$work/$1/Documents"
    [ -z "$2" ] || cp "$2" "$work/$1/Documents/Dossier log.txt"
    ICLOUD="$work/$1-icloud" HOME="$work/$1" CFFIXED_USER_HOME="$work/$1" "$check" "${@:3}"
}

echo "== Taps on a log of 16 years against one of 2"
run speed "" speed "$work/2.txt" "$work/16.txt"

echo "== Several exercises added at once"
run adding "$work/1.txt" adding

echo "== Exercises skipped, a later one logged"
run skipping "$work/1.txt" skipping
run skippingNew "" skipping

echo "== Planks from Log cardio"
run holds "$work/1.txt" holds

echo "== Enough for a muscle"
python3 - > "$work/legs.txt" <<'END'
from datetime import date, timedelta
for ago, calves in ((23, "Seated Calf Raises"), (17, "Calf Raises"), (11, "Seated Calf Raises"), (4, "Seated Calf Raises")):
    d = date.today() - timedelta(days=ago)
    print(f"{d.month}/{d.day}/{d:%y}\nLegs\nRDLs-300-8/300-8/\nLeg press-400-8/400-8/\n{calves}-200-8/200-8/\nLeg curls-200-8/200-8/\n")
END
run enough "$work/legs.txt" enough

echo "== Rest days on Today"
run restDays "" restDays

echo "== Classes in setup"
run classes "" classes

echo "== Workout colors"
run colors "$work/1.txt" colors

echo "== Every step of the tutorial"
run tutorial "" tutorial

echo "== Drop sets"
run drops "$work/1.txt" drops

echo "== Log set, Undo, Log set, Undo"
run backAndForth "$work/1.txt" backAndForth

echo "== Clear day and its Undo"
run clearing "$work/1.txt" clearing

echo "== A workout deleted from Today's name list"
run removing "$work/1.txt" removing

echo "== Today's workout switched for another"
run switching "$work/1.txt" switching

echo "== Filled warm-ups, undone and deleted"
run warmups "$work/1.txt" warmups

echo "== Rest after a superset round"
run supersets "$work/1.txt" supersets

echo "== The RPE of a planned set"
run rpe "$work/1.txt" rpe

echo "== Workouts from a coach"
run coach "$work/1.txt" coach

echo "== The notes of a plan"
run planNotes "$work/1.txt" planNotes

echo "== Light, Maintain and Normal on Today"
python3 - > "$work/short.txt" <<'END'
from datetime import date, timedelta
d = date.today() - timedelta(days=2)
print(f"{d.month}/{d.day}/{d:%y}\nPush\nBench-135-8/135-8/135-7/\nDb lat raises-15-12/15-12/\nDips-10/9/\n")
END
run effortsLong "$work/2.txt" efforts
run effortsShort "$work/short.txt" efforts
run effortsNew "" efforts

echo "== Numbers not logged when iOS closes the app"
run unlogged "$work/1.txt" unlogged

echo "== A rest when iOS closes the app"
run rests "$work/1.txt" rests

echo "== The heart rate of a class"
run hearts "$work/1.txt" hearts

echo "== Two workouts on a day, over midnight and 4 am, and a log changed from outside"
run sessions "$work/1.txt" sessions

echo "== The only workout deleted, with a copy in iCloud"
run emptied "" emptied

echo "== A new phone used before iCloud lists the old log"
for how in late during none; do run "joined$how" "" joined "$how"; done

echo "== Damaged logs"
running=()
for seed in 1 2 3 4; do run "damaged$seed" "$work/1.txt" damaged "$seed" 250 & running+=($!); done
for one in "${running[@]}"; do wait "$one"; done

echo "== Used at random, with days going by and flights to other time zones"
running=()
for seed in 91 92 94 95; do TRAVEL=1 run "travel$seed" "$work/1.txt" random "$seed" 90 | sed "s/^/$seed: /" & running+=($!); done
for one in "${running[@]}"; do wait "$one"; done

echo "== Killed while logging"
run killed "$work/1.txt" killed 20

echo "== Used at random"
running=()
for seed in "${seeds[@]}"; do
    # Every fourth starts with an empty log.
    log=$work/1.txt
    [ $((seed % 4)) != 0 ] || log=
    run "random$seed" "$log" random "$seed" "$steps" | sed "s/^/$seed: /" & running+=($!)
done
for one in "${running[@]}"; do wait "$one"; done
