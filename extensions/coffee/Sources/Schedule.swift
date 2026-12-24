import ExtensionKit
import Foundation

/// Weekdays and hours to stay awake. Tinycast starts and stops it on time by itself.
struct Schedule: Equatable, Sendable {
    typealias Weekday = ExtensionWire.Weekday

    let id: UUID
    let days: [Weekday]
    /// Minutes after midnight. An end before the start is on the next day.
    let start: Int
    let end: Int
    let isPaused: Bool
    /// Set while the schedule keeps the Mac awake.
    var endsAt: Date?

    init(id: UUID = UUID(), days: [Weekday], start: Int, end: Int, isPaused: Bool = false) {
        self.id = id
        self.days = days
        self.start = start
        self.end = end
        self.isPaused = isPaused
    }

    init?(_ assertion: PowerStatus.Assertion) {
        guard case .schedule(let schedule) = assertion.definition.trigger else { return nil }
        self.init(
            id: assertion.definition.id, days: schedule.weekdays, start: schedule.startMinute,
            end: schedule.endMinute, isPaused: schedule.isPaused)
        endsAt = assertion.activeModes.isEmpty ? nil : assertion.endsAt
    }

    var trigger: ExtensionWire.PowerTrigger {
        .schedule(.init(weekdays: days, startMinute: start, endMinute: end, isPaused: isPaused))
    }

    func paused(_ isPaused: Bool) -> Schedule {
        .init(id: id, days: days, start: start, end: end, isPaused: isPaused)
    }

    var title: String {
        switch Set(days) {
        case Set(Weekday.allCases): "Every day"
        case [.monday, .tuesday, .wednesday, .thursday, .friday]: "Weekdays"
        case [.saturday, .sunday]: "Weekends"
        default: Self.week.filter(days.contains).map { $0.name(in: \.shortWeekdaySymbols) }.joined(separator: ", ")
        }
    }

    /// All seven days, from the one this Mac's calendar starts with.
    static var week: [Weekday] {
        let first = Calendar.current.firstWeekday - 1
        return Array(Weekday.allCases[first...] + Weekday.allCases[..<first])
    }

    /// `HH:mm`, as a form's time field reads and writes it.
    static func text(of minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    static func minute(of text: String) -> Int? {
        guard let match = text.wholeMatch(of: /([0-9]{2}):([0-9]{2})/), let hour = Int(match.1),
            let minute = Int(match.2), hour < 24, minute < 60
        else { return nil }
        return hour * 60 + minute
    }
}

extension ExtensionWire.Weekday {
    func name(in symbols: KeyPath<Calendar, [String]>) -> String {
        Calendar.current[keyPath: symbols][Self.allCases.firstIndex(of: self)!]
    }
}
