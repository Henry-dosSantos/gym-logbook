import Foundation

/// The log with its weights in another unit, stored as a weight typed in that unit is (`WeightScale.stored`). Reps, RPE,
/// notes, bands and cardio stay. Nil when a line has weights that can't be read one by one ("155x3"): left as they
/// are, they would be wrong in the other unit.
public func logInUnits(_ text: String, from: String, to: String) -> String? {
    guard from != to else { return text }
    let scale = WeightScale(from: to, to: from)
    var out = text
    // From the end, so what is still to come stays where it was read.
    for line in parseDoc(text).lines.reversed() where line.kind == .exercise {
        if line.shorthand != nil { return nil }
        guard let entries = line.sets, !entries.isEmpty else { continue }
        let sets = entries.compactMap(SetInput.logged)
        guard sets.contains(where: { $0.weight?.value != nil || $0.drops.contains { $0.weight?.value != nil } }) else {
            if entries.contains(where: { $0.weight?.value != nil }) { return nil }
            continue
        }
        let raw = (line.setsText ?? "").jsSplit("/"), read = lineNotes(line.text) ?? LineNotes()
        guard sets.count == entries.count, raw.count == sets.count,
              read.sets.isEmpty || read.sets.count == sets.count else { return nil }
        let written = sets.indices.map { i -> String in
            var set = sets[i].plain
            set.weight = scale.input(set.weight)
            var words = SetWords(read.sets.isEmpty ? nil : read.sets[i])
            for d in words.drops.indices { words.drops[d].weight = scale.input(words.drops[d].weight) }
            return (sets[i].weight?.value == nil ? raw[i] : set.logText) + (words.written.map { " (\($0))" } ?? "")
        }
        let own = read.exercise.filter { !line.warmup || !["warm-up", "warmup", "warm up"].contains($0.lowercased()) }
        let head = (line.name ?? "") + (line.warmup ? " (warm-up)" : "")
            + (own.isEmpty ? "" : " (\(own.joined(separator: "; ")))")
        out = splice(out, line.from, line.to, head + "-" + written.joined(separator: "/") + "/")
    }
    return out
}
