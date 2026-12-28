import XCTest
@testable import DossierCore

// The heart rate of a class: which workout of the Watch was it, its zones, and the line it goes on.

final class ClassHeartTests: XCTestCase {
    private let now = local(2026, 12, 25, 20)
    private let heart = ClassHeart(average: 132, highest: 168, zones: [HeartZone(from: nil, seconds: 300), HeartZone(from: 131, seconds: 1200)])

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { local(2026, 12, day, hour).addingTimeInterval(Double(minute) * 60) }
    private func core(_ start: String?, minutes: Double = 50) -> CardioEntry {
        CardioEntry(activity: .solidCore, place: .indoor, minutes: minutes, classType: "S 50 · Full body", startTime: start)
    }
    private func rec(_ id: String, _ from: Date, _ minutes: Double, studio: Bool = false) -> ClassRecording {
        ClassRecording(id: id, start: from, end: from.addingTimeInterval(minutes * 60), studio: studio)
    }

    func testClassesWithoutOne() {
        let done = core("18:00").with(heart)
        let log = "12/10/26\nSolid Core\n\(core("18:00").logText)\n\n12/23/26\nSolid Core\n\(done.logText)\n\n12/24/26\nPush\nBench-135-5/\n"
            + "{cardio}{\"activity\":\"walk\",\"minutes\":20,\"place\":\"indoor\"}\n\n12/25/26\nSolid Core\n\(core("18:05").logText)\n"
        let week = classesToRead(parseDoc(log), now, since: DayDate(now).adding(days: -7))
        XCTAssertEqual(week.map(\.start), [at(25, 18, 5)])
        XCTAssertEqual(classesToRead(parseDoc(log), now).map(\.day.day), [25, 10])
    }

    func testStartAroundMidnight() {
        // Still the night of the 24th.
        XCTAssertEqual(classStart("00:30", on: DayDate(at(24, 12))), at(25, 0, 30))
        XCTAssertNil(classStart("25:00", on: DayDate(now)))
        XCTAssertNil(classStart(nil, on: DayDate(now)))
        // Logged just after midnight, as the new day's.
        let log = "12/25/26\nSolid Core\n\(core("23:30", minutes: 30).logText)\n"
        XCTAssertEqual(classesToRead(parseDoc(log), at(25, 0, 20)).first?.start, at(24, 23, 30))
    }

    func testWhichRecordingWasTheClass() {
        let day = DayDate(now), start = at(25, 18)
        // Begun a little early, and a short one before it.
        let all = [rec("before", at(25, 17, 40), 22), rec("class", at(25, 17, 55), 56), rec("night", at(25, 21), 50, studio: true)]
        XCTAssertEqual(recording(of: all, start: start, minutes: 50, on: day)?.id, "class")
        // The time is off by half an hour of a 50 minute class: too little shared to be sure.
        XCTAssertNil(recording(of: [rec("class", at(25, 18, 30), 50)], start: start, minutes: 50, on: day))
        XCTAssertNil(recording(of: [rec("late", at(25, 18, 47), 4)], start: start, minutes: 50, on: day))
        XCTAssertNil(recording(of: [], start: start, minutes: 50, on: day))
        // Without its time: the only studio workout of that day, about as long.
        XCTAssertEqual(recording(of: all, start: nil, minutes: 50, on: day)?.id, "night")
        XCTAssertNil(recording(of: all + [rec("other", at(25, 9), 45, studio: true)], start: nil, minutes: 50, on: day))
        XCTAssertNil(recording(of: all, start: nil, minutes: 50, on: day.adding(days: -1)))
    }

    func testZonesFromReadings() {
        let s = at(25, 18)
        func r(_ sec: Double, _ bpm: Double) -> (at: Date, bpm: Double) { (s.addingTimeInterval(sec), bpm) }
        // 100 for 5 s, exactly on a boundary for 10 s, then a gap of ten minutes that counts one, then the last 20 s.
        let zones = heartZones([r(0, 100), r(5, 130.6), r(15, 170), r(615, 120)], lows: [118, 130.6, 150], until: s.addingTimeInterval(635))
        XCTAssertEqual(zones, [HeartZone(from: nil, seconds: 5), HeartZone(from: 118, seconds: 20), HeartZone(from: 131, seconds: 10),
                               HeartZone(from: 150, seconds: 60)])
        XCTAssertEqual(heartZones([], lows: [118], until: s), [])
        XCTAssertEqual(heartZones([r(0, 100)], lows: [], until: s), [])
    }

    func testOnlyItsOwnLineChanges() {
        let morning = core("08:00"), evening = core("18:00")
        let log = "12/25/26\nSolid Core\n\(morning.logText)\nNote: hard\n\n12/25/26 #2\nSolid Core\n\(evening.logText)\n"
        let open = classesToRead(parseDoc(log), now)
        XCTAssertEqual(open.count, 2)
        let after = addHeart(log, heart, to: open[0], now)
        XCTAssertEqual(after, log.replacingOccurrences(of: evening.logText, with: evening.with(heart).logText))
        XCTAssertEqual(CardioEntry.read(evening.with(heart).logText)?.heartRateZones, heart.zones)
        // It has one now, and what iCloud gets is the log as it was.
        XCTAssertEqual(addHeart(after, heart, to: open[0], now), after)
        XCTAssertEqual(logForICloud(after), log)
        XCTAssertEqual(classesToRead(parseDoc(after), now).count, 1)
    }
}
