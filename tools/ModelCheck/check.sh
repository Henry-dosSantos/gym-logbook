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

echo "== Planks from Log cardio"
run holds "$work/1.txt" holds

echo "== Classes in setup"
run classes "" classes

echo "== Drop sets"
run drops "$work/1.txt" drops

echo "== Filled warm-ups, undone and deleted"
run warmups "$work/1.txt" warmups

echo "== Rest after a superset round"
run supersets "$work/1.txt" supersets

echo "== The heart rate of a class"
run hearts "$work/1.txt" hearts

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
