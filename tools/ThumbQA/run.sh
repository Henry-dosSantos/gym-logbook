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
if 'class SidewaysDrag' in open(S+'SwipeToDelete.swift').read():
    f=S+'SwipeToDelete.swift'
    sub(S+'DayEditor.swift','                    guard !HoldGate.justHeld else { return }\n','                    guard !HoldGate.justHeld else { return }\n                    let t = CACurrentMediaTime(); Probe.note("plan row tapped")\n                    DispatchQueue.main.async { Probe.note("plan row laid out after \\(Int((CACurrentMediaTime() - t) * 1000)) ms") }\n')
    sub(S+'DayEditor.swift','        let found = find()\n        bodyweights[exercise] = found\n','        let t = CACurrentMediaTime(), found = find()\n        Probe.note("bodyweight looked up in \\(Int((CACurrentMediaTime() - t) * 1000)) ms")\n        bodyweights[exercise] = found\n')
    sub(f,'            finger = touch\n','            Probe.note("land \\(ObjectIdentifier(self).hashValue % 9973) state \\(state.rawValue) held \\(finger != nil) y \\(Int(touch.location(in: nil).y))")\n            finger = touch\n')
    sub(f,'        case .undecided: break\n','        case .undecided: Probe.note("wait \\(Int(travel.dx)),\\(Int(travel.dy))")\n')
    sub(f,'        case .upright: state = .failed\n','        case .upright: state = .failed; Probe.note("scroll \\(Int(travel.dx)),\\(Int(travel.dy))")\n')
    sub(f,'        guard state == .possible else {\n','        Probe.note("move \\(Int(travel.dx)),\\(Int(travel.dy)) state \\(state.rawValue)")\n        guard state == .possible else {\n')
    sub(f,'        claimed.add(other)\n        return false\n','        claimed.add(other)\n        Probe.note("kept from \\(type(of: other))")\n        return false\n')
    sub(f,'!(other is SidewaysDrag) else { return answer }\n','!(other is SidewaysDrag) else {\n            if answer { Probe.note("prevented by \\(type(of: other)) state \\(other.state.rawValue), mine \\(state.rawValue)") }\n            return answer\n        }\n')
    sub(f,'        // A finger that rested before it lifted is not flicking.\n','        Probe.note("lift \\(Int(travel.dx)) state \\(state.rawValue)")\n        // A finger that rested before it lifted is not flicking.\n')
    sub(f,'        let dx = drag.travel.dx\n','        let dx = drag.travel.dx\n        Probe.note("row told state \\(drag.state.rawValue) \\(Int(dx))")\n')
    sub(f,'        super.reset()\n','        super.reset(); Probe.note("reset")\n')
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
  sed 's/^/QA NOTE /' "$d/Documents/notes.txt"
  sed 's/^/QA PROBE /' "$d/Documents/probe.txt"
  bash tools/LaunchTour/run-ci.sh motion || status=1
  xcrun simctl shutdown "$udid"; xcrun simctl delete "$udid"
}
case "${2:-both}" in se|both)
one "iPhone SE (3rd generation)" dark yes "plan_card_opens$|after_bounce|days_flick_left_up|plan_slant_right_up|warm-ups_flick_right_up|row_open|warm-up_open|chart_slant_right_up|chart_dot|hold_zoom" ;; esac
case "${2:-both}" in max|both)
one "iPhone 18 Pro Max" light "" "plan_card_opens|row_open|warm-up_open|chart_dot" ;; esac
exit $status
