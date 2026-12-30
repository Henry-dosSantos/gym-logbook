import Foundation

// Dates in the log are Gregorian whatever calendar the iPhone is set to (`Calendar.log`), and so is every date written on
// screen: left to the iPhone's own calendar, Thailand's said 2569 over a month of 2026 and Saudi Arabia's "21 Rajab" over
// December 30. These stand in for Foundation's of the same name in every file of the app, its widgets and the share sheet,
// so nothing has to remember it. Language, order and 12 or 24 hours stay the iPhone's.

private extension Calendar {
    static var written: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        calendar.timeZone = .current
        return calendar
    }
}

extension FormatStyle where Self == Date.FormatStyle {
    static var dateTime: Date.FormatStyle { Date.FormatStyle(calendar: .written) }
}

extension Date {
    func formatted(date: FormatStyle.DateStyle, time: FormatStyle.TimeStyle) -> String {
        formatted(FormatStyle(date: date, time: time, calendar: .written))
    }
}
