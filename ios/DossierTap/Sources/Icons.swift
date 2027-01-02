import SwiftUI

// One action, one icon, across the app. Where Apple has a standard one, that one
// (developer.apple.com/design/human-interface-guidelines/icons, "Standard icons").
//
//   change something that is there (plan, workout, name)   pencil
//   write a note, or a message to us                       square.and.pencil; a note already written: note.text
//   add                                                    plus
//   delete for good                                        trash; trash.fill on red
//   take off a list, nothing deleted                       minus, minus.circle (a swiped name on Today: trash.fill on red)
//   put back what was just done                            arrow.uturn.backward
//   back to how it was set at first                        arrow.counterclockwise
//   the same workout again                                 repeat
//   one of two, the other way round                        arrow.left.arrow.right
//   filter                                                 line.3.horizontal.decrease
//   an exercise's progress                                 chart.line.uptrend.xyaxis
//   rest, of any kind                                      timer
//   an exercise or set counted by time                     stopwatch
//   skip, on or back                                       forward.end, backward.end (.fill on a player's or round button)
//
// An icon is as heavy as the words beside it: in a `Label` it is by itself, else give it the same weight.
// Few of them move, and only to say that something changed. `.contentTransition(.symbolEffect(.replace))` where one icon
// takes another's place. Nothing on Log set, Undo or Skip, which are tapped too often for it.

/// The icon of a button that opens a note: it turns into the pencil on a line once there is one to change.
struct NoteIcon: View {
    let written: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: written ? "pencil.line" : "square.and.pencil")
            .contentTransition(.symbolEffect(.replace))
            .animation(reduceMotion ? nil : Theme.snappy, value: written)
    }
}

/// Finish's flag: it hops once as the last planned set is logged, and stays still when that set is undone.
struct FinishIcon: View {
    let ready: Bool
    @State private var hops = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "flag.checkered")
            .symbolEffect(.bounce, value: hops)
            .onChange(of: ready) { _, now in
                if now, !reduceMotion { hops += 1 }
            }
    }
}
