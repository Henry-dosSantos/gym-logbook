import Foundation

/// How large the numbers in some words are, so their digits roll up as a number grows and down as it shrinks. Compared
/// only with another reading of the same words: "2:15" is 135, and in "185 × 8" the weight decides and the reps break a
/// tie.
public func rollValue(_ words: String) -> Double {
    let glyphs = Array(words)
    func digit(_ at: Int) -> Double? {
        guard glyphs.indices.contains(at), glyphs[at].isASCII else { return nil }
        return glyphs[at].wholeNumberValue.map(Double.init)
    }
    var numbers: [Double] = [], at = 0
    while at < glyphs.count, numbers.count < 3 {
        guard digit(at) != nil else { at += 1; continue }
        // "8-10" is a range; "-5" is less than none.
        let before = at > 0 ? glyphs[at - 1] : " "
        let negative = (before == "-" || before == "\u{2212}") && digit(at - 2) == nil
        var number = 0.0, part = 0.0
        while true {
            if let next = digit(at) {
                if part == 0 { number = number * 10 + next } else { number += next * part; part /= 10 }
                at += 1
            } else if at < glyphs.count, digit(at + 1) != nil, glyphs[at] == "." || glyphs[at] == "," || glyphs[at] == ":" {
                if glyphs[at] == ":" {
                    // Minutes and seconds, or hours before them.
                    guard let tens = digit(at + 1), let ones = digit(at + 2) else { break }
                    number = number * 60 + tens * 10 + ones
                    at += 3
                } else {
                    // "1,250" is one number; "132,5" is how some countries write 132.5.
                    let groups = glyphs[at] == "," && digit(at + 2) != nil && digit(at + 3) != nil && digit(at + 4) == nil
                    if !groups { part = 0.1 }
                    at += 1
                }
            } else {
                break
            }
        }
        numbers.append(negative ? -number : number)
    }
    return numbers.reversed().reduce(0) { $1 + $0 / 100_000 }
}

/// Some words with each number in them as "#": alike for "Set 2 of 3" and "Set 3 of 3", where only a digit changes, and
/// not for "Log set" and "Next: Bench Press". Numbers are read as `rollValue` reads them: "62.5" and "65" are both one.
public func wordsAround(_ words: String) -> String {
    let glyphs = Array(words)
    func digit(_ at: Int) -> Bool { glyphs.indices.contains(at) && glyphs[at].isASCII && glyphs[at].isNumber }
    var shape = "", at = 0
    while at < glyphs.count {
        guard digit(at) else {
            shape.append(glyphs[at])
            at += 1
            continue
        }
        while digit(at) || at < glyphs.count && ".,:".contains(glyphs[at]) && digit(at + 1) { at += 1 }
        shape.append("#")
    }
    return shape
}
