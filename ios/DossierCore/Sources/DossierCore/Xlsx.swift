import Foundation

// Reading an Excel workbook (.xlsx) for import, with no outside library: an .xlsx is a zip of XML files. This
// reads the zip (stored or deflated entries), the shared strings, the cell styles (to tell dates from numbers)
// and every sheet in workbook order. The result is text the importer already reads: a CSV when the first sheet has
// an exercise column (a Strong/Hevy style table), else the cells as log lines. Nothing is written anywhere.

/// What an Excel file turned into.
public enum XlsxImport: Equatable, Sendable {
    /// A table with an exercise column, as CSV text for `convertCSV`.
    case csv(String)
    /// A log typed into cells, one line per row, cells of a row joined with a space.
    case log(String)
}

/// Whether `data` starts like a zip file (an .xlsx, .docx, ...).
public func looksLikeZip(_ data: Data) -> Bool {
    data.count >= 4 && Array(data.prefix(4)) == [0x50, 0x4B, 0x03, 0x04]
}

/// The workbook in `data` as text to import, or nil when it is not a readable .xlsx.
public func readXlsx(_ data: Data) -> XlsxImport? {
    guard let zip = ZipArchive(data) else { return nil }
    func xml(_ path: String) -> String? { zip.file(path).map { String(decoding: $0, as: UTF8.self) } }
    guard let workbook = xml("xl/workbook.xml") else { return nil }
    let strings = xml("xl/sharedStrings.xml").map(sharedStrings) ?? []
    let dateStyles = xml("xl/styles.xml").map(dateStyleIndexes) ?? []
    let base1904 = XML.elements(workbook, "workbookPr").contains { ["1", "true"].contains($0.attrs["date1904"] ?? "") }

    var paths: [String] = []
    let rels = xml("xl/_rels/workbook.xml.rels").map { text in
        Dictionary(XML.elements(text, "Relationship").compactMap { r -> (String, String)? in
            guard let id = r.attrs["Id"], let target = r.attrs["Target"] else { return nil }
            return (id, target)
        }, uniquingKeysWith: { a, _ in a })
    } ?? [:]
    for sheet in XML.elements(workbook, "sheet") {
        guard let id = sheet.attrs["r:id"] ?? sheet.attrs["id"], let target = rels[id] else { continue }
        let path = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target
        paths.append(path)
    }
    if paths.isEmpty { paths = zip.names.filter { $0.hasPrefix("xl/worksheets/") && $0.hasSuffix(".xml") }.sorted() }

    let reader = CellReader(strings: strings, dateStyles: dateStyles, base1904: base1904)
    let sheets = paths.compactMap(xml).map(reader.rows)
    guard let first = sheets.first(where: { !$0.isEmpty }) else { return .log("") }

    // A table: the first non-empty row of the first sheet names an exercise column.
    let header = first[0].map { $0.text.trimmingCharacters(in: .whitespaces).lowercased() }
    if header.contains(where: { ["exercise name", "exercise_title", "exercise"].contains($0) }) {
        var rows: [[String]] = [first[0].map(\.text)]
        for sheet in sheets where !sheet.isEmpty {
            let sameHeader = sheet[0].map { $0.text.trimmingCharacters(in: .whitespaces).lowercased() } == header
            for (i, row) in sheet.enumerated() where !(i == 0 && sameHeader) {
                rows.append(row.map { $0.tableText })
            }
        }
        return .csv(rows.map { $0.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n")
    }

    let blocks = sheets.filter { !$0.isEmpty }.map { sheet in
        sheet.map { row in
            row.map { $0.logText.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
        }.joined(separator: "\n")
    }
    return .log(blocks.joined(separator: "\n\n") + "\n")
}

private func csvField(_ s: String) -> String {
    guard s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return s }
    return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
}

// MARK: - Cells

private struct Cell {
    var text: String
    /// Set when the cell is a date: (year, month, day, minutes since midnight).
    var date: (Int, Int, Int, Int)?

    /// "2024-01-05 07:30" for a dated table row, which `convertCSV` reads.
    var tableText: String {
        guard let (y, m, d, minutes) = date else { return text }
        return String(format: "%04d-%02d-%02d %02d:%02d", y, m, d, minutes / 60, minutes % 60)
    }

    /// "1/5/24" for a date typed into a log, the log's own date format.
    var logText: String {
        guard let (y, m, d, _) = date else { return text }
        return "\(m)/\(d)/" + String(format: "%02d", y % 100)
    }
}

private struct CellReader {
    let strings: [String]
    let dateStyles: Set<Int>
    let base1904: Bool

    /// The rows of a sheet, top to bottom, cells placed by column (gaps are empty cells). Empty rows are dropped.
    func rows(_ sheet: String) -> [[Cell]] {
        var out: [[Cell]] = []
        for rowXML in XML.blocks(sheet, "row") {
            var row: [Cell] = []
            for c in XML.blocks(rowXML.inner, "c") {
                let column = c.attrs["r"].map(columnIndex) ?? row.count
                let cell = read(c)
                if column >= row.count { row += Array(repeating: Cell(text: ""), count: column - row.count + 1) }
                row[column] = cell
            }
            while let last = row.last, last.text.isEmpty { row.removeLast() }
            if !row.isEmpty { out.append(row) }
        }
        return out
    }

    private func read(_ c: XML.Block) -> Cell {
        let type = c.attrs["t"] ?? "n"
        let value = XML.blocks(c.inner, "v").first.map { XML.decode($0.inner) }
        switch type {
        case "s":
            guard let i = value.flatMap({ Int($0.trimmingCharacters(in: .whitespaces)) }), strings.indices.contains(i)
            else { return Cell(text: "") }
            return Cell(text: strings[i])
        case "inlineStr":
            return Cell(text: XML.blocks(c.inner, "t").map { XML.decode($0.inner) }.joined())
        case "b":
            return Cell(text: value == "1" ? "TRUE" : "FALSE")
        case "str", "e":
            return Cell(text: value ?? "")
        default:
            guard let raw = value?.trimmingCharacters(in: .whitespaces), let number = Double(raw) else {
                return Cell(text: value ?? "")
            }
            if let style = c.attrs["s"].flatMap(Int.init), dateStyles.contains(style), let date = serialDate(number) {
                return Cell(text: raw, date: date)
            }
            return Cell(text: jsNumber(number))
        }
    }

    /// An Excel day number as a calendar date: days since 1899-12-30 (or 1904-01-01), the fraction is the time.
    private func serialDate(_ serial: Double) -> (Int, Int, Int, Int)? {
        guard serial >= 1, serial < 2_958_466 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let start = base1904 ? DateComponents(year: 1904, month: 1, day: 1) : DateComponents(year: 1899, month: 12, day: 30)
        guard let origin = calendar.date(from: start),
              let day = calendar.date(byAdding: .day, value: Int(serial.rounded(.down)), to: origin) else { return nil }
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        let minutes = Int(((serial - serial.rounded(.down)) * 1440).rounded())
        return (parts.year ?? 1900, parts.month ?? 1, parts.day ?? 1, min(minutes, 1439))
    }
}

/// "A1" is 0, "C7" is 2, "AA3" is 26.
private func columnIndex(_ ref: String) -> Int {
    var n = 0
    for u in ref.unicodeScalars {
        let v = u.value | 0x20
        guard (0x61...0x7A).contains(v) else { break }
        // XFD, the last column a sheet can have: a damaged reference must not ask for more.
        n = min(n * 26 + Int(v - 0x61 + 1), 16_384)
    }
    return max(0, n - 1)
}

private func sharedStrings(_ xml: String) -> [String] {
    XML.blocks(xml, "si").map { si in
        // Rich text has several runs; phonetic hints (rPh) are not part of the text.
        let body = XML.removingBlocks(si.inner, "rPh")
        return XML.blocks(body, "t").map { XML.decode($0.inner) }.joined()
    }
}

/// The cell style indexes (positions in cellXfs) whose number format shows a date.
private func dateStyleIndexes(_ xml: String) -> Set<Int> {
    var custom: [Int: String] = [:]
    for f in XML.elements(xml, "numFmt") {
        if let id = f.attrs["numFmtId"].flatMap(Int.init), let code = f.attrs["formatCode"] { custom[id] = XML.decode(code) }
    }
    guard let xfs = XML.blocks(xml, "cellXfs").first else { return [] }
    var out = Set<Int>()
    for (i, xf) in XML.elements(xfs.inner, "xf").enumerated() {
        guard let id = xf.attrs["numFmtId"].flatMap(Int.init) else { continue }
        if (14...22).contains(id) || (27...36).contains(id) || (45...47).contains(id) || (50...58).contains(id) {
            out.insert(i)
        } else if let code = custom[id], isDateFormat(code) {
            out.insert(i)
        }
    }
    return out
}

/// A format code that shows a date: it has d, m or y outside quotes and brackets ("[Red]", "[$-409]").
private func isDateFormat(_ code: String) -> Bool {
    var quoted = false
    var bracket = false
    var previous: Character = " "
    for ch in code {
        defer { previous = ch }
        if previous == "\\" { continue }
        if ch == "\"" { quoted.toggle(); continue }
        if quoted { continue }
        if ch == "[" { bracket = true; continue }
        if ch == "]" { bracket = false; continue }
        if bracket { continue }
        if "dDyY".contains(ch) { return true }
        if "mM".contains(ch), !code.lowercased().contains("h") { return true }
    }
    return false
}

// MARK: - A small XML reader

/// Just enough XML for the files of a workbook: elements by local name (any namespace prefix), their attributes,
/// and their inner text. No DTDs; CDATA is kept as text.
enum XML {
    struct Block {
        let attrs: [String: String]
        let inner: String
    }

    /// Every `<name ...>` start or empty tag, with its attributes.
    static func elements(_ xml: String, _ name: String) -> [Block] {
        scan(xml, name, wantInner: false)
    }

    /// Every `<name ...>...</name>` (or `<name/>`, with empty inner text).
    static func blocks(_ xml: String, _ name: String) -> [Block] {
        scan(xml, name, wantInner: true)
    }

    static func removingBlocks(_ xml: String, _ name: String) -> String {
        var out = ""
        var rest = Substring(xml)
        while let open = findTag(rest, name) {
            out += rest[..<open.start]
            if open.selfClosing {
                rest = rest[open.end...]
            } else if let close = findClose(rest[open.end...], name) {
                rest = rest[close.upperBound...]
            } else {
                rest = rest[open.end...]
            }
        }
        return out + rest
    }

    private struct Tag {
        let start: Substring.Index
        let end: Substring.Index
        let attrs: [String: String]
        let selfClosing: Bool
    }

    private static func scan(_ xml: String, _ name: String, wantInner: Bool) -> [Block] {
        var out: [Block] = []
        var rest = Substring(xml)
        while let tag = findTag(rest, name) {
            if !wantInner || tag.selfClosing {
                out.append(Block(attrs: tag.attrs, inner: ""))
                rest = rest[tag.end...]
                continue
            }
            let body = rest[tag.end...]
            if let close = findClose(body, name) {
                out.append(Block(attrs: tag.attrs, inner: String(body[..<close.lowerBound])))
                rest = body[close.upperBound...]
            } else {
                out.append(Block(attrs: tag.attrs, inner: String(body)))
                break
            }
        }
        return out
    }

    /// The next start tag whose local name is `name` ("c" matches `<c` and `<x:c`, not `<col`).
    private static func findTag(_ s: Substring, _ name: String) -> Tag? {
        var i = s.startIndex
        while let lt = s[i...].firstIndex(of: "<") {
            var j = s.index(after: lt)
            guard j < s.endIndex else { return nil }
            let first = s[j]
            if first == "/" || first == "?" || first == "!" {
                i = j
                continue
            }
            while j < s.endIndex, !" \t\r\n/>".contains(s[j]) { j = s.index(after: j) }
            let qualified = s[s.index(after: lt)..<j]
            let local = qualified.split(separator: ":").last.map(String.init) ?? ""
            guard let gt = s[j...].firstIndex(of: ">") else { return nil }
            if local == name {
                let attrText = s[j..<gt]
                let selfClosing = attrText.hasSuffix("/")
                return Tag(start: lt, end: s.index(after: gt), attrs: attributes(attrText), selfClosing: selfClosing)
            }
            i = s.index(after: gt)
        }
        return nil
    }

    /// The matching close tag, counting nested elements of the same name.
    private static func findClose(_ s: Substring, _ name: String) -> Range<Substring.Index>? {
        var depth = 0
        var i = s.startIndex
        while let lt = s[i...].firstIndex(of: "<") {
            guard let gt = s[lt...].firstIndex(of: ">") else { return nil }
            let inside = s[s.index(after: lt)..<gt]
            let closing = inside.hasPrefix("/")
            let nameText = (closing ? inside.dropFirst() : inside).prefix { !" \t\r\n/>".contains($0) }
            let local = nameText.split(separator: ":").last.map(String.init) ?? ""
            if local == name {
                if closing {
                    if depth == 0 { return lt..<s.index(after: gt) }
                    depth -= 1
                } else if !inside.hasSuffix("/") {
                    depth += 1
                }
            }
            i = s.index(after: gt)
        }
        return nil
    }

    private static func attributes(_ s: Substring) -> [String: String] {
        var out: [String: String] = [:]
        var i = s.startIndex
        while i < s.endIndex {
            while i < s.endIndex, " \t\r\n/".contains(s[i]) { i = s.index(after: i) }
            let nameStart = i
            while i < s.endIndex, !"= \t\r\n/".contains(s[i]) { i = s.index(after: i) }
            let name = String(s[nameStart..<i])
            while i < s.endIndex, " \t\r\n".contains(s[i]) { i = s.index(after: i) }
            guard i < s.endIndex, s[i] == "=" else { if name.isEmpty { break } else { continue } }
            i = s.index(after: i)
            while i < s.endIndex, " \t\r\n".contains(s[i]) { i = s.index(after: i) }
            guard i < s.endIndex, s[i] == "\"" || s[i] == "'" else { break }
            let quote = s[i]
            i = s.index(after: i)
            let valueStart = i
            while i < s.endIndex, s[i] != quote { i = s.index(after: i) }
            out[name] = decode(String(s[valueStart..<i]))
            if i < s.endIndex { i = s.index(after: i) }
        }
        return out
    }

    /// Entities and CDATA decoded.
    static func decode(_ s: String) -> String {
        var text = s
        if text.contains("<![CDATA[") {
            text = text.replacingOccurrences(of: "<![CDATA[", with: "").replacingOccurrences(of: "]]>", with: "")
        }
        guard text.contains("&") else { return text }
        var out = ""
        var rest = Substring(text)
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            guard let semi = rest[amp...].firstIndex(of: ";"), rest.distance(from: amp, to: semi) <= 10 else {
                out += "&"
                rest = rest[rest.index(after: amp)...]
                continue
            }
            let entity = rest[rest.index(after: amp)..<semi]
            var replacement: String?
            switch entity {
            case "amp": replacement = "&"
            case "lt": replacement = "<"
            case "gt": replacement = ">"
            case "quot": replacement = "\""
            case "apos": replacement = "'"
            default:
                if entity.hasPrefix("#x") || entity.hasPrefix("#X"), let v = UInt32(entity.dropFirst(2), radix: 16) {
                    replacement = Unicode.Scalar(v).map { String(Character($0)) }
                } else if entity.hasPrefix("#"), let v = UInt32(entity.dropFirst()) {
                    replacement = Unicode.Scalar(v).map { String(Character($0)) }
                }
            }
            if let replacement {
                out += replacement
                rest = rest[rest.index(after: semi)...]
            } else {
                out += "&"
                rest = rest[rest.index(after: amp)...]
            }
        }
        return out + rest
    }
}

// MARK: - Zip

/// The files of a zip archive, read through its central directory. Stored and deflated entries only (that is all
/// Excel writes); no encryption or multi-disk archives.
struct ZipArchive {
    private struct Entry {
        let method: UInt16
        let compressedSize: Int
        let size: Int
        let localOffset: Int
    }

    private let bytes: [UInt8]
    private var entries: [String: Entry] = [:]
    var names: [String] { Array(entries.keys) }

    init?(_ data: Data) {
        bytes = [UInt8](data)
        guard bytes.count >= 22 else { return nil }
        // End of central directory: the last "PK\u{5}\u{6}", within the 64 KB comment limit of the end.
        var eocd: Int?
        var i = bytes.count - 22
        let lowest = max(0, bytes.count - 22 - 65_535)
        while i >= lowest {
            if bytes[i] == 0x50, bytes[i + 1] == 0x4B, bytes[i + 2] == 0x05, bytes[i + 3] == 0x06 { eocd = i; break }
            i -= 1
        }
        guard let eocd else { return nil }
        let count = Int(u16(eocd + 10))
        var p = Int(u32(eocd + 16))
        for _ in 0..<count {
            guard p + 46 <= bytes.count, u32(p) == 0x0201_4B50 else { return nil }
            let method = u16(p + 10)
            let compressed = Int(u32(p + 20))
            let size = Int(u32(p + 24))
            let nameLength = Int(u16(p + 28))
            let extraLength = Int(u16(p + 30))
            let commentLength = Int(u16(p + 32))
            let offset = Int(u32(p + 42))
            guard p + 46 + nameLength <= bytes.count else { return nil }
            let name = String(decoding: bytes[(p + 46)..<(p + 46 + nameLength)], as: UTF8.self)
            entries[name] = Entry(method: method, compressedSize: compressed, size: size, localOffset: offset)
            p += 46 + nameLength + extraLength + commentLength
        }
    }

    private func u16(_ at: Int) -> UInt16 { UInt16(bytes[at]) | UInt16(bytes[at + 1]) << 8 }
    private func u32(_ at: Int) -> UInt32 {
        UInt32(bytes[at]) | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]) << 16 | UInt32(bytes[at + 3]) << 24
    }

    /// The bytes of `name`, or nil when it is missing or cannot be read.
    func file(_ name: String) -> [UInt8]? {
        guard let e = entries[name], e.localOffset + 30 <= bytes.count, u32(e.localOffset) == 0x0403_4B50 else {
            return nil
        }
        let start = e.localOffset + 30 + Int(u16(e.localOffset + 26)) + Int(u16(e.localOffset + 28))
        guard start + e.compressedSize <= bytes.count else { return nil }
        let raw = Array(bytes[start..<(start + e.compressedSize)])
        switch e.method {
        case 0: return raw
        case 8: return inflate(raw, expected: e.size)
        default: return nil
        }
    }
}

// MARK: - Inflate (RFC 1951)

/// The most one file in a zip may decompress to. A workout log's sheet is a few MB at most; past this the file is
/// treated as unreadable instead of filling memory (a damaged or hostile size field, or a zip bomb).
let inflateLimit = 64 << 20

/// Raw DEFLATE data decompressed, or nil when it is malformed or larger than `limit`. `expected` (the size the
/// zip claims) only sizes the buffer, and never past `limit`.
func inflate(_ input: [UInt8], expected: Int = 0, limit: Int = inflateLimit) -> [UInt8]? {
    var state = Inflater(input: input, limit: limit)
    state.out.reserveCapacity(min(max(expected, input.count * 3), limit))
    return state.run() ? state.out : nil
}

private struct Huffman {
    var counts = [Int](repeating: 0, count: 16)
    var symbols: [Int] = []

    init?(_ lengths: [Int]) {
        for l in lengths { counts[l] += 1 }
        counts[0] = 0
        var left = 1
        for len in 1..<16 {
            left <<= 1
            left -= counts[len]
            if left < 0 { return nil }
        }
        var offsets = [Int](repeating: 0, count: 16)
        for len in 1..<15 { offsets[len + 1] = offsets[len] + counts[len] }
        symbols = [Int](repeating: 0, count: lengths.count)
        for (symbol, l) in lengths.enumerated() where l != 0 {
            symbols[offsets[l]] = symbol
            offsets[l] += 1
        }
    }
}

private struct Inflater {
    let input: [UInt8]
    var position = 0
    var bitBuffer = 0
    var bitCount = 0
    var out: [UInt8] = []
    var failed = false
    let limit: Int

    init(input: [UInt8], limit: Int) {
        self.input = input
        self.limit = limit
    }

    private static let lengthBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99,
                                     115, 131, 163, 195, 227, 258]
    private static let lengthExtra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let distanceBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769,
                                       1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    private static let distanceExtra = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11,
                                        12, 12, 13, 13]
    private static let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

    mutating func bits(_ n: Int) -> Int {
        while bitCount < n {
            guard position < input.count else {
                failed = true
                return 0
            }
            bitBuffer |= Int(input[position]) << bitCount
            position += 1
            bitCount += 8
        }
        let value = bitBuffer & ((1 << n) - 1)
        bitBuffer >>= n
        bitCount -= n
        return value
    }

    mutating func decode(_ h: Huffman) -> Int? {
        var code = 0
        var first = 0
        var index = 0
        for len in 1..<16 {
            code |= bits(1)
            if failed { return nil }
            let count = h.counts[len]
            if code - count < first { return h.symbols[index + (code - first)] }
            index += count
            first += count
            first <<= 1
            code <<= 1
        }
        return nil
    }

    mutating func run() -> Bool {
        var last = 0
        repeat {
            last = bits(1)
            let type = bits(2)
            if failed { return false }
            switch type {
            case 0:
                bitBuffer = 0
                bitCount = 0
                guard position + 4 <= input.count else { return false }
                let len = Int(input[position]) | Int(input[position + 1]) << 8
                let nlen = Int(input[position + 2]) | Int(input[position + 3]) << 8
                guard len == (~nlen & 0xFFFF) else { return false }
                position += 4
                guard position + len <= input.count, out.count + len <= limit else { return false }
                out.append(contentsOf: input[position..<(position + len)])
                position += len
            case 1:
                var lengths = [Int](repeating: 8, count: 288)
                for i in 144..<256 { lengths[i] = 9 }
                for i in 256..<280 { lengths[i] = 7 }
                guard let lit = Huffman(lengths), let dist = Huffman([Int](repeating: 5, count: 30)),
                      codes(lit, dist) else { return false }
            case 2:
                guard dynamic() else { return false }
            default:
                return false
            }
        } while last == 0
        return !failed
    }

    mutating func dynamic() -> Bool {
        let nlen = bits(5) + 257
        let ndist = bits(5) + 1
        let ncode = bits(4) + 4
        if failed || nlen > 286 || ndist > 30 { return false }
        var lengths = [Int](repeating: 0, count: 19)
        for i in 0..<ncode { lengths[Self.order[i]] = bits(3) }
        guard let lencode = Huffman(lengths) else { return false }
        var all: [Int] = []
        while all.count < nlen + ndist {
            guard let symbol = decode(lencode) else { return false }
            if symbol < 16 {
                all.append(symbol)
            } else {
                var value = 0
                var repeatCount = 0
                if symbol == 16 {
                    guard let previous = all.last else { return false }
                    value = previous
                    repeatCount = 3 + bits(2)
                } else if symbol == 17 {
                    repeatCount = 3 + bits(3)
                } else {
                    repeatCount = 11 + bits(7)
                }
                guard all.count + repeatCount <= nlen + ndist else { return false }
                all += [Int](repeating: value, count: repeatCount)
            }
        }
        guard all[256] != 0, let lit = Huffman(Array(all[0..<nlen])), let dist = Huffman(Array(all[nlen...])) else {
            return false
        }
        return codes(lit, dist)
    }

    mutating func codes(_ lit: Huffman, _ dist: Huffman) -> Bool {
        while true {
            guard let symbol = decode(lit) else { return false }
            if symbol < 256 {
                guard out.count < limit else { return false }
                out.append(UInt8(symbol))
            } else if symbol == 256 {
                return true
            } else {
                let s = symbol - 257
                guard s < 29 else { return false }
                let length = Self.lengthBase[s] + bits(Self.lengthExtra[s])
                guard let d = decode(dist), d < 30 else { return false }
                let distance = Self.distanceBase[d] + bits(Self.distanceExtra[d])
                if failed || distance > out.count || out.count + length > limit { return false }
                let from = out.count - distance
                for k in 0..<length { out.append(out[from + k]) }
            }
        }
    }
}
