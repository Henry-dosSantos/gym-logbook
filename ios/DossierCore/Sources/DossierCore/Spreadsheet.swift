import Foundation

// The whole log as an Excel workbook (.xlsx), one row for each set, for charts of one's own. An .xlsx is a zip of XML
// files; this writes both, with no outside library. Xlsx.swift reads what is written here, and the columns are named as
// `convertCSV` looks for them, so the file can be imported again.

/// The log as a workbook with one sheet, oldest workout first. Weights are in `units`; the date cells are real dates, and
/// numbers are numbers. The columns after Reps are there only when the log has something for them.
public func spreadsheetExport(_ doc: Doc, _ settings: Settings, _ now: Date, units: String = "lb",
                              calendar: Calendar = .log, from storedUnit: String? = nil) -> Data {
    let rows = spreadsheetRows(doc, settings, now, scale: WeightScale(from: storedUnit ?? units, to: units),
                               calendar: calendar)
    return SheetWriter(columns: SheetColumn.all(units: units).filter { column in
        column.always || rows.contains { column.cell($0) != nil }
    }, rows: rows).workbook()
}

/// One set, one drop of it, or one cardio bout.
struct SheetRow {
    var day: Date
    var workout: String?
    var session: Int?
    var exercise: String
    var set: Int?
    var weight: SheetCell?
    var reps: SheetCell?
    var type: String?
    var perHand = false
    var seconds: Double?
    var distance: Double?
    var distanceUnit: String?
    var rpe: Double?
    var effort: String?
    var place: String?
    var notes: String?
    /// A class: when it began ("18:00") and its time in each heart rate zone (`HeartZone.text`).
    var classStart: String?
    var zones: String?
}

enum SheetCell: Equatable {
    case number(Double)
    case text(String)
    case day(Date)
}

func spreadsheetRows(_ doc: Doc, _ settings: Settings, _ now: Date, scale: WeightScale,
                     calendar: Calendar = .log) -> [SheetRow] {
    let dates = entryDates(doc, now, calendar: calendar)
    let aliases = aliasIndex(settings.aliases)
    let places = Set(doc.entries.map { tagsOf($0).place.title })
    var rows: [SheetRow] = []

    var sessions: [Date: Int] = [:]
    for entry in doc.entries {
        let date = calendar.startOfDay(for: dates[entry.index])
        sessions[date, default: 0] += 1
        let session = sessions[date] ?? 1
        let tags = tagsOf(entry)
        func start(_ exercise: String, _ number: Int?) -> SheetRow {
            var out = SheetRow(day: dates[entry.index], workout: entry.dayRaw, exercise: exercise, set: number)
            if session > 1 { out.session = session }
            // The place says something only once there is more than one.
            if places.count > 1 { out.place = tags.place.title }
            switch tags.effort {
            case .full: break
            case .light: out.effort = "Light"
            case .maintain: out.effort = "Maintain"
            }
            return out
        }
        func filled(_ exercise: String, _ number: Int, _ set: SetInput) -> SheetRow {
            var out = start(exercise, number)
            switch set.weight {
            case nil: break
            case .max: out.weight = .text("Max")
            case let .band(band): out.weight = .text(band.phrase)
            case let .number(n): out.weight = .number(scale.shown(n))
            }
            out.perHand = set.pair
            switch set.measure {
            case let .seconds(n): out.seconds = n
            case let .distance(n, unit):
                out.distance = n
                out.distanceUnit = unit
            case nil: out.reps = set.failure ? .text("Failure") : .number(set.count)
            }
            return out
        }

        for exercise in readExercises(entry, aliases, includeWarmups: true) {
            let name = properName(plainName(exercise.name))
            for (i, set) in warmups(entry, exercise.name, settings).enumerated() {
                var warm = filled(name, i + 1, set)
                warm.type = "Warm-up"
                rows.append(warm)
            }
            let first = rows.count
            for (i, set) in exercise.sets.enumerated() {
                var work = filled(name, i + 1, set)
                work.rpe = exercise.rpe(i)
                work.notes = exercise.setNote(i)
                rows.append(work)
                // Rows of their own under their set, with its number.
                for drop in set.drops {
                    var less = filled(name, i + 1, drop)
                    less.type = "Drop set"
                    rows.append(less)
                }
            }
            // The exercise's own note, on its first set.
            if let note = exercise.note, rows.indices.contains(first) {
                rows[first].notes = [note, rows[first].notes].compactMap { $0 }.joined(separator: "; ")
            }
        }
        // "Cable row-3x8-10": no weights or single sets to give, so what was written.
        for line in countingLines(entry) where line.shorthand != nil {
            var written = start(properName(plainName(line.name ?? "")), nil)
            written.notes = line.setsText
            rows.append(written)
        }
        for bout in cardioEntries(entry) {
            var cardio = start(bout.name, 1)
            cardio.seconds = (bout.minutes * 60).rounded()
            cardio.distance = bout.distance
            cardio.distanceUnit = bout.distance == nil ? nil : bout.distanceUnit ?? "mi"
            cardio.notes = bout.summary
            cardio.classStart = bout.startTime
            cardio.zones = bout.heartRateZones.map(HeartZone.text)
            rows.append(cardio)
        }
    }
    return rows
}

/// Without what stands in brackets behind it ("(flat)", "(warm-up)").
private func plainName(_ name: String) -> String {
    var out = ""
    var depth = 0
    for c in name {
        if c == "(" { depth += 1 } else if c == ")" { depth = max(0, depth - 1) } else if depth == 0 { out.append(c) }
    }
    return out.trimmingCharacters(in: .whitespaces).collapsingJSSpaces()
}

struct SheetColumn {
    let title: String
    /// In characters, as Excel counts it.
    let width: Int
    var always = false
    let cell: (SheetRow) -> SheetCell?

    static func all(units: String) -> [SheetColumn] {
        func text(_ s: String?) -> SheetCell? { s.flatMap { $0.isEmpty ? nil : .text($0) } }
        func number(_ n: Double?) -> SheetCell? { n.map { .number($0) } }
        return [
            SheetColumn(title: "Date", width: 13, always: true) { .day($0.day) },
            SheetColumn(title: "Workout", width: 18, always: true) { text($0.workout) },
            SheetColumn(title: "Exercise", width: 30, always: true) { text($0.exercise) },
            SheetColumn(title: "Set", width: 6, always: true) { number($0.set.map(Double.init)) },
            SheetColumn(title: "Weight (\(units))", width: 13, always: true) { $0.weight },
            SheetColumn(title: "Reps", width: 8, always: true) { $0.reps },
            SheetColumn(title: "Workout session", width: 17) { number($0.session.map(Double.init)) },
            SheetColumn(title: "Set type", width: 10) { text($0.type) },
            SheetColumn(title: "Per hand", width: 10) { $0.perHand ? .text("Yes") : nil },
            SheetColumn(title: "Seconds", width: 9) { number($0.seconds) },
            SheetColumn(title: "Distance", width: 9) { number($0.distance) },
            SheetColumn(title: "Distance unit", width: 13) { text($0.distanceUnit) },
            SheetColumn(title: "RPE", width: 6) { number($0.rpe) },
            SheetColumn(title: "Effort", width: 10) { text($0.effort) },
            SheetColumn(title: "Place", width: 12) { text($0.place) },
            SheetColumn(title: "Notes", width: 40) { text($0.notes) },
            // Not "Start time": in other apps' files that says which workout a row belongs to.
            SheetColumn(title: "Class start", width: 11) { text($0.classStart) },
            SheetColumn(title: "Heart rate zones", width: 40) { text($0.zones) },
        ]
    }
}

// MARK: - The workbook

private struct SheetWriter {
    let columns: [SheetColumn]
    let rows: [SheetRow]

    func workbook() -> Data {
        var zip = ZipWriter()
        zip.add("[Content_Types].xml", Self.head + """
            <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
            <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
            <Default Extension="xml" ContentType="application/xml"/>\
            <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>\
            <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>\
            <Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>\
            </Types>
            """)
        zip.add("_rels/.rels", Self.head + """
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
            <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>\
            </Relationships>
            """)
        zip.add("xl/workbook.xml", Self.head + """
            <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">\
            <sheets><sheet name="Sets" sheetId="1" r:id="rId1"/></sheets></workbook>
            """)
        zip.add("xl/_rels/workbook.xml.rels", Self.head + """
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
            <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>\
            <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>\
            </Relationships>
            """)
        // Style 1 is a date ("Dec 17, 2026"), style 2 the bold first row.
        zip.add("xl/styles.xml", Self.head + """
            <styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">\
            <numFmts count="1"><numFmt numFmtId="164" formatCode="mmm\\ d\\,\\ yyyy"/></numFmts>\
            <fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>\
            <fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>\
            <borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>\
            <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>\
            <cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>\
            <xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyAlignment="1"><alignment horizontal="left"/></xf>\
            <xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>\
            <cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>\
            </styleSheet>
            """)
        zip.add("xl/worksheets/sheet1.xml", sheet())
        return zip.finish()
    }

    private static let head = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"# + "\n"

    private func sheet() -> String {
        let letters = columns.indices.map(Self.letter)
        let end = "\(letters.last ?? "A")\(rows.count + 1)"
        var out = Self.head
        out += #"<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">"#
        out += "<dimension ref=\"A1:\(end)\"/>"
        // The first row stays in sight.
        out += #"<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>"#
        out += "<cols>"
        for (i, column) in columns.enumerated() {
            out += "<col min=\"\(i + 1)\" max=\"\(i + 1)\" width=\"\(column.width)\" customWidth=\"1\"/>"
        }
        out += "</cols><sheetData><row r=\"1\">"
        for (i, column) in columns.enumerated() { out += Self.text(column.title, at: letters[i] + "1", style: 2) }
        out += "</row>"
        for (r, row) in rows.enumerated() {
            let n = String(r + 2)
            out += "<row r=\"\(n)\">"
            for (i, column) in columns.enumerated() {
                let at = letters[i] + n
                switch column.cell(row) {
                case nil: break
                case let .number(value)? where value.isFinite: out += "<c r=\"\(at)\"><v>\(jsNumber(value))</v></c>"
                case .number?: break
                case let .text(words)?: out += Self.text(words, at: at)
                case let .day(date)?: out += "<c r=\"\(at)\" s=\"1\"><v>\(Self.serial(date))</v></c>"
                }
            }
            out += "</row>"
        }
        out += "</sheetData><autoFilter ref=\"A1:\(end)\"/></worksheet>"
        return out
    }

    private static func text(_ words: String, at: String, style: Int? = nil) -> String {
        let s = style.map { " s=\"\($0)\"" } ?? ""
        return "<c r=\"\(at)\"\(s) t=\"inlineStr\"><is><t xml:space=\"preserve\">\(escaped(words))</t></is></c>"
    }

    /// XML has no place for control characters at all: Excel calls the file damaged.
    private static func escaped(_ words: String) -> String {
        var out = ""
        for scalar in words.unicodeScalars {
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\t", "\n": out += " "
            case _ where scalar.value < 0x20 || scalar.value == 0xFFFE || scalar.value == 0xFFFF: break
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    /// 0 is "A", 26 is "AA".
    private static func letter(_ index: Int) -> String {
        var n = index, out = ""
        repeat {
            out = String(UnicodeScalar(UInt8(65 + n % 26))) + out
            n = n / 26 - 1
        } while n >= 0
        return out
    }

    /// Excel's day number: days since December 30, 1899, by the calendar day alone.
    private static func serial(_ date: Date) -> Int {
        let day = DayDate(date)
        // Days from civil (Howard Hinnant), so no time zone or daylight saving change moves a date.
        let y = day.month <= 2 ? day.year - 1 : day.year
        let era = y / 400
        let yoe = y - era * 400
        let doy = (153 * (day.month + (day.month > 2 ? -3 : 9)) + 2) / 5 + day.day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468 + 25_569
    }
}

// MARK: - Zip

/// Files packed into a zip. Deflated where the system can (Apple's), stored as they are elsewhere.
private struct ZipWriter {
    private var out = Data()
    private var directory = Data()
    private var count = 0

    mutating func add(_ name: String, _ contents: String) {
        let raw = Data(contents.utf8)
        var body = raw, method = 0
        #if canImport(Darwin)
        // Apple's "zlib" is the bare DEFLATE a zip wants, with no header around it.
        if let packed = try? (raw as NSData).compressed(using: .zlib) as Data, packed.count < raw.count {
            (body, method) = (packed, 8)
        }
        #endif
        let title = Data(name.utf8), offset = out.count
        // Version 2.0, names in UTF-8, dated January 1, 1980 (a zip's first day).
        var common = Data()
        common.put(20, 2)
        common.put(0x0800, 2)
        common.put(method, 2)
        common.put(0, 2)
        common.put(0x21, 2)
        common.put(Int(crc32(raw)), 4)
        common.put(body.count, 4)
        common.put(raw.count, 4)
        common.put(title.count, 2)
        common.put(0, 2)
        out.put(0x0403_4B50, 4)
        out.append(common)
        out.append(title)
        out.append(body)
        directory.put(0x0201_4B50, 4)
        directory.put(20, 2)
        directory.append(common)
        // No comment, disk 0, no attributes.
        directory.put(0, 2)
        directory.put(0, 2)
        directory.put(0, 2)
        directory.put(0, 4)
        directory.put(offset, 4)
        directory.append(title)
        count += 1
    }

    func finish() -> Data {
        var all = out
        all.append(directory)
        all.put(0x0605_4B50, 4)
        all.put(0, 2)
        all.put(0, 2)
        all.put(count, 2)
        all.put(count, 2)
        all.put(directory.count, 4)
        all.put(out.count, 4)
        all.put(0, 2)
        return all
    }

    private static let table: [UInt32] = (0..<256).map { n in
        (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }

    private func crc32(_ data: Data) -> UInt32 {
        let table = Self.table
        return ~data.reduce(~UInt32(0)) { crc, byte in table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
    }
}

private extension Data {
    /// The low `size` bytes of `value`, lowest first.
    mutating func put(_ value: Int, _ size: Int) {
        for i in 0..<size { append(UInt8(truncatingIfNeeded: value >> (8 * i))) }
    }
}
