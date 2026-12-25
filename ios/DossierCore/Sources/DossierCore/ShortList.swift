/// The exercises of a workout in one short line: "Bench, Incline DB and 2 more". As many names as fit in `limit`
/// characters with the number left over, never one cut off; with a first name too long for it, only how many there are.
public func shortList(_ names: [String], limit: Int = 32) -> String {
    guard !names.isEmpty else { return "" }
    for shown in stride(from: names.count, through: 1, by: -1) {
        let left = names.count - shown
        let head = names.prefix(shown)
        let line = left > 0 ? head.joined(separator: ", ") + " and \(left) more"
            : shown == 1 ? head[0] : head.dropLast().joined(separator: ", ") + " and " + head[shown - 1]
        if line.count <= limit { return line }
    }
    return names.count == 1 ? "1 exercise" : "\(names.count) exercises"
}
