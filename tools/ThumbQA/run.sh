#!/bin/bash
# Temporary: thumbs on two iPhones, with the opening probe. $1 = before|after
set -uo pipefail
git checkout HEAD -- ios/DossierTap/Sources ios/DossierCore ios/DossierTap/project.yml
if [ "$1" = before ]; then git checkout 6b8dd84 -- ios/DossierTap/Sources ios/DossierCore ios/DossierTap/project.yml; fi
S=ios/DossierTap/Sources
cp tools/ThumbQA/Probe.swift $S/Probe.swift
python3 - <<'P'
import re
def sub(p,a,b):
    t=open(p).read(); assert a in t,(p,a); open(p,'w').write(t.replace(a,b,1))
S='ios/DossierTap/Sources/'
sub(S+'CardCover.swift','        guard !visible else { return }\n','        guard !visible else { return }\n        Probe.start(tall ? "tall card" : "card")\n')
sub(S+'DayEditor.swift','        editor.cardCloseGuard {','        let _ = Probe.hit("editor")\n        editor.cardCloseGuard {')
sub(S+'DayEditor.swift','        let open = expanded == exercise.id\n','        let _ = Probe.hit("row")\n        let open = expanded == exercise.id\n')
P
status=0
one() {
  export TOUR_DEVICE="$1" TOUR_LOOK="$2" TOUR_LONG="$3" TOUR_ONLY=thumbs QA_DIR=/tmp/launchtour
  export TOUR_FILM="${4}" TOUR_FILM_BIG="plan_card_opens"
  rm -rf /tmp/launchtour/shots /tmp/launchtour/udid
  echo "##### $1 $2"
  bash tools/LaunchTour/run-ci.sh build || { status=1; xcrun simctl delete "$(cat $QA_DIR/udid)"; return 1; }
  bash tools/LaunchTour/run-ci.sh tour || status=1
  udid=$(cat $QA_DIR/udid); d=$(xcrun simctl get_app_container "$udid" com.henrydossantos.dossier.tap data)
  sed 's/^/QA PROBE /' "$d/Documents/probe.txt"
  bash tools/LaunchTour/run-ci.sh motion || status=1
  xcrun simctl shutdown "$udid"; xcrun simctl delete "$udid"
}
case "${2:-both}" in se|both)
one "iPhone SE (3rd generation)" dark yes "plan_card_opens$|days_flick_left_up|plan_slant_right_up|warm-ups_flick_right_up|one_week|whole_month|across_days" ;; esac
case "${2:-both}" in max|both)
one "iPhone 18 Pro Max" light "" "plan_card_opens|years_and_months" ;; esac
exit $status
