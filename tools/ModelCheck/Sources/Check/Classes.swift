@testable import DossierCore
import Foundation
@testable import Model

/// Setup's question about classes, from an empty log: what Today offers and opens on after each answer.
@MainActor func classes() {
    let m = opened()
    func expect(_ holds: Bool, _ what: String) {
        if !holds { fail("\(what): opens on \(m.selectedChoice?.name ?? "nothing"), offers \(m.offeredDays.map(\.name))") }
    }
    func offers(_ name: String) -> Bool { m.offeredDays.contains { $0.name == name } }
    m.setClasses([])
    m.setSplit(.pushPullLegs)
    let usual = m.offeredDays
    expect(m.selectedChoice?.name == "Push" && offers("Core class") && offers("Pilates"), "no classes changes nothing")

    m.setClasses([.pilates])
    expect(m.selectedChoice?.name == "Push" && offers("Pilates") && !offers("Core class"), "lifting with Pilates")
    expect(m.classesTaken == [.pilates] && !m.mostlyClasses, "setup opened again has Pilates picked")

    m.setClasses([])
    expect(m.offeredDays == usual, "taken back")

    m.setClasses([.solidCore, .pilates])
    m.setMostlyClasses([.solidCore, .pilates])
    expect(m.selectedChoice?.name == "Core class" && m.mostlyClasses, "mostly classes")
    expect(!offers("Push") && offers("Pilates") && offers("Cardio"), "no lifting days nobody asked for")
    m.setCustomSplit(["Pilates", "Core class"])
    m.setMostlyClasses([.solidCore, .pilates])
    expect(m.prefs.customSplit == ["Pilates", "Core class"], "the user's own order stays")
    expect(m.selectedChoice?.name == "Pilates", "opens on the first of them")

    m.begin("Pilates")
    expect(m.classToLog?.name == "Pilates" && !m.today.started, "Log opens the class card, no workout")
    m.classToLog = nil
    m.logClass(CardioEntry(activity: .pilates, place: .indoor, minutes: 50), name: "Pilates")
    expect(m.workoutFinished && m.today.day == "Pilates", "the class is logged")
    expect(m.suggestedDayTypes(through: m.todayDate.adding(days: 1))[m.todayDate.adding(days: 1)] == "Core class", "the other one is next")
    expect(m.weekStrip().first { $0.isToday }?.state == .done("Pilates"), "it is done in the week")

    // A class in the log is never taken off the list, and the answers outlive the app.
    m.setClasses([.solidCore])
    expect(offers("Pilates"), "a logged class stays")
    Disk.finish()
    let again = AppModel()
    if again.offeredDays != m.offeredDays || !again.mostlyClasses { fail("after opening the app again: \(again.offeredDays.map(\.name))") }

    m.setSplit(.upperLower)
    expect(m.offeredDays.contains { $0.name == "Upper" } && !m.mostlyClasses, "back to lifting")
    print("Setup's answer about classes is what Today offers.")
}
