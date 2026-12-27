import XCTest
@testable import DossierCore

final class PlacesTests: XCTestCase {
    private let temple = Place("Iron Temple")!
    private let now = local(2026, 12, 2, 18)

    private func tags(_ dayLine: String) -> DayTags {
        tagsOf(parseDoc("12/1/26\n\(dayLine)\nBench-200-5/\n").entries[0])
    }

    func testOwnPlaceIsReadFromItsTag() {
        XCTAssertEqual(tags("Push (place: Iron Temple)"), DayTags(place: temple))
        XCTAssertEqual(tags("Push (light, place: Iron Temple)"), DayTags(effort: .light, place: temple))
        XCTAssertEqual(tags("Push (Place:iron  temple)"), DayTags(place: temple))
        XCTAssertEqual(tags("Push (place: Light House)").effort, .full, "a tag word in the name is part of the name")
        XCTAssertEqual(tags("Push (place: home)").place, .home)
        XCTAssertEqual(tagsOf(parseDoc("12/1 Pull (place: Gym #2)\nRows-180-8/\n").entries[0]).place.title, "Gym #2")
    }

    func testNotesAreStillNotes() {
        for note in ["(at 11 pm)", "(nice place: loved it)", "(place: )", "(place)", "(light, felt great)", "(iron temple)"] {
            XCTAssertEqual(tags("Push " + note), DayTags(), note)
        }
    }

    /// Names with numbers, slashes and dashes must never turn the day line into an exercise or a date.
    func testAnyNameKeepsTheDayAndItsSets() {
        for name in ["24/7 Fitness", "Gym-2-10", "12/3 Club", "Bench-200-5/", "Crunch: Midtown", "Superset: Gym", "健身房", "O'Brien’s #2", "max", "5x5", "Dad's (garage), back"] {
            let place = Place(name)!
            for effort in Effort.allCases {
                let text = logSet(startDay("", "Push", now, effort: effort, place: place), "Bench",
                                  SetInput(weight: .number(200), reps: 5), defaultSettings, now)
                let doc = parseDoc(text)
                XCTAssertEqual(doc.entries.count, 1, name)
                XCTAssertEqual(doc.entries[0].dayKey, "push", name)
                XCTAssertEqual(tagsOf(doc.entries[0]), DayTags(effort: effort, place: place), name)
                XCTAssertEqual(todayState(doc, defaultSettings, now).exercises.map(\.name), ["Bench"], name)
                XCTAssertEqual(setTags(text, DayTags(), now), logSet(startDay("", "Push", now), "Bench",
                               SetInput(weight: .number(200), reps: 5), defaultSettings, now), "taken off again: \(name)")
            }
        }
    }

    func testRenameChangesOnlyTheTag() {
        let log = "11/2/26\nPush (home) felt good (at 11 pm)\nBench (home bench)-200-5/\n\n11/9/26\nPush (light, place: Iron Temple)\n"
            + "Bench-170-5/\nNote: Iron Temple, place: busy\n\n11/16 Legs (place: iron temple)\nSquat-300-5/\n\n11/23/26\nPush\nBench-205-5/\n"
        let gold = Place("Gold's")!
        let renamed = renamePlace(log, from: temple, to: gold)
        XCTAssertEqual(renamed, log.replacingOccurrences(of: "(light, place: Iron Temple)", with: "(light, place: Gold's)")
            .replacingOccurrences(of: "(place: iron temple)", with: "(place: Gold's)"))
        XCTAssertEqual(renamePlace(renamed, from: gold, to: temple), log.replacingOccurrences(of: "iron temple", with: "Iron Temple"))
        XCTAssertEqual(renamePlace(log, from: .home, to: gold), log.replacingOccurrences(of: "Push (home)", with: "Push (place: Gold's)"))
        XCTAssertEqual(renamePlace(log, from: .gym, to: gold), log)
        XCTAssertEqual(renamePlace(log, from: temple, to: .gym), log)
        XCTAssertEqual(customPlaces(parseDoc(log)), [temple])
        XCTAssertEqual(workoutCount(parseDoc(log), at: temple), 2)
    }

    /// Two gyms: machines keep their own numbers, a barbell counts at both when the weight is close.
    func testOwnPlaceFollowsThePlaceRule() {
        let log = "11/2/26\nPush\nBench-290-4/\nChest press machine-200-8/\n\n11/9/26\nPush (place: Iron Temple)\nBench-295-3/\n"
            + "Chest press machine-120-8/\n"
        let doc = parseDoc(log), s = defaultSettings
        XCTAssertEqual(lastTime(doc, s, "Bench", now)?.date, "11/9")
        XCTAssertEqual(lastTime(doc, s, "Chest press machine", now)?.date, "11/2")
        XCTAssertEqual(lastTime(doc, s, "Chest press machine", now, place: temple)?.date, "11/9")
        XCTAssertEqual(lastTime(doc, s, "Chest press machine", now, place: Place("New")!)?.date, "11/2", "never been there: the gym's")
        XCTAssertEqual(progressPlaces(doc, s, "bench"), [.gym, temple])
        XCTAssertEqual(progressPoints(doc, s, "bench", now, place: temple).count, 1)
        XCTAssertTrue(readableExport(doc, s, now).contains("· Push · Iron Temple"))
    }

    func testListOffersAndRemembersPlaces() throws {
        var list = PlaceList()
        XCTAssertEqual(list.offered(logged: []), [.gym, .apartment, .home])
        XCTAssertEqual(list.offered(logged: [temple]), [.gym, .apartment, .home, temple])
        list.add(temple); list.add(temple); list.add(.gym)
        XCTAssertEqual(list.places, [.apartment, .home, temple])
        list.remove(temple); list.remove(.apartment); list.remove(.gym)
        XCTAssertEqual(list.offered(logged: [temple]), [.gym, .home], "a place taken off stays off while the log has it")
        XCTAssertEqual(list.removable(logged: [temple]), [temple, .apartment])
        XCTAssertEqual(list.removable(logged: []), [.apartment])
        list.add(temple)
        let gold = Place("Gold's")!
        list.rename(temple, to: gold)
        XCTAssertEqual(list.places, [.home, gold])
        XCTAssertEqual(try JSONDecoder().decode(PlaceList.self, from: JSONEncoder().encode(list)), list)
    }

    func testEveryPlaceCanHaveAnyIcon() throws {
        var list = PlaceList()
        XCTAssertEqual([Place.gym, .apartment, .home, temple].map(list.icon), ["dumbbell", "building.2", "house", "mappin"])
        for place in [Place.gym, .home, temple] {
            list.setIcon("tree", of: place)
            XCTAssertEqual(list.icon(of: place), "tree")
        }
        XCTAssertEqual(list.icon(of: .apartment), "building.2")
        XCTAssertEqual(try JSONDecoder().decode(PlaceList.self, from: JSONEncoder().encode(list)), list)
        // The icon it came with is no pick.
        list.setIcon("dumbbell", of: .gym); list.setIcon("house", of: .home); list.setIcon("mappin", of: temple)
        XCTAssertEqual(list, PlaceList())
        // A newer version's icon that this one doesn't have.
        list.setIcon("no.such.icon", of: .home)
        XCTAssertEqual(list.icon(of: .home), "house")
    }

    func testIconStaysWithItsPlace() {
        var list = PlaceList()
        list.add(temple)
        list.setIcon("flame", of: temple)
        list.remove(temple); list.add(temple)
        XCTAssertEqual(list.icon(of: temple), "flame", "taken off and put back")
        let gold = Place("Gold's")!, garage = Place("Garage")!
        list.setIcon("star", of: gold)
        list.rename(temple, to: gold)
        XCTAssertEqual(list.icon(of: gold), "flame", "not one left from an earlier place of that name")
        XCTAssertEqual(list.icon(of: temple), "mappin")
        list.rename(.home, to: garage)
        XCTAssertEqual(list.icon(of: garage), "house")
        list.rename(garage, to: Place("GARAGE")!)
        XCTAssertEqual(list.icon(of: garage), "house", "only its capitals changed")
        XCTAssertEqual(list.icon(of: .home), "house")
    }

    /// Lists saved before there was a choice of icons keep their places.
    func testListFromBeforeIcons() throws {
        let old = Data(#"{"places":["home","Iron Temple"],"removed":["apartment"]}"#.utf8)
        let list = try JSONDecoder().decode(PlaceList.self, from: old)
        XCTAssertEqual(list.places, [.home, temple])
        XCTAssertEqual(list.removed, [.apartment])
        XCTAssertEqual(list.icon(of: temple), "mappin")
    }

    func testIconSearch() {
        let all = PlaceIcon.all
        XCTAssertGreaterThan(all.count, 200)
        XCTAssertEqual(Set(all.map(\.symbol)).count, all.count, "an icon is listed twice")
        XCTAssertEqual(Set(all.map(\.name)).count, all.count, "two icons sound the same to VoiceOver")
        for usual in ["dumbbell", "building.2", "house", "mappin"] { XCTAssertTrue(PlaceIcon.has(usual), usual) }
        func found(_ typed: String) -> [String] { PlaceIcon.matching(typed).map(\.symbol) }
        XCTAssertEqual(found("  ").count, all.count)
        XCTAssertTrue(found("SWIM").contains("figure.pool.swim"))
        XCTAssertEqual(found("jump rope"), ["figure.jumprope"])
        XCTAssertEqual(found("beach umb"), ["beach.umbrella"])
        XCTAssertEqual(found("zzz"), [])
    }

    func testNamesAndFiles() throws {
        XCTAssertNil(Place(" ( ) "))
        XCTAssertEqual(Place("APARTMENT"), .apartment)
        XCTAssertEqual(typedPlace("iron temple", known: [])?.title, "Iron Temple")
        XCTAssertEqual(typedPlace("IRON temple", known: [temple])?.title, "Iron Temple")
        XCTAssertEqual(typedPlace("gold's of LA", known: [])?.title, "Gold's of LA")
        // A long name in a log is never cut, or two places could become one.
        let long = String(repeating: "a", count: 60)
        XCTAssertEqual(tags("Push (place: \(long))").place.title, long)
        XCTAssertNotEqual(tags("Push (place: \(long) East)").place, tags("Push (place: \(long) West)").place)
        // Files from when there were only the three.
        XCTAssertEqual(try JSONDecoder().decode([Place].self, from: Data(#"["gym","apartment","home"]"#.utf8)), Place.builtIn)
        XCTAssertEqual(String(decoding: try JSONEncoder().encode([Place.home, temple]), as: UTF8.self), #"["home","Iron Temple"]"#)
    }

    func testImportKeepsThePlace() {
        let log = "11/9/26\nPush (light, place: 24/7 Fitness)\nBench-295-3/\n"
        XCTAssertEqual(tagsOf(parseDoc(log).entries[0]).place.title, "24/7 Fitness")
    }
}
