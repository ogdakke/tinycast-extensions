import ExtensionKit
import Foundation
import Testing

@testable import coffee

struct CoffeeTests {
    @Test(arguments: [
        ("45", 2700), ("45m", 2700), ("2h", 7200), ("1h30m", 5400), ("1h 30", 5400), (" 2H ", 7200),
    ])
    func readsADuration(_ text: String, _ seconds: Int) {
        #expect(Caffeine.seconds(in: text) == seconds)
    }

    @Test(arguments: ["", "0", "0h0m", "soon", "30s", "-5", "m", "99999"])
    func refusesAnythingElse(_ text: String) {
        #expect(Caffeine.seconds(in: text) == nil)
    }

    /// Afternoon in UTC: 2026-01-05 is a Monday.
    @Test(arguments: [
        ("17:30", "2026-01-05T17:30:00Z"), ("17.30", "2026-01-05T17:30:00Z"), ("5pm", "2026-01-05T17:00:00Z"),
        ("5", "2026-01-05T17:00:00Z"), ("5am", "2026-01-06T05:00:00Z"), ("05:00", "2026-01-06T05:00:00Z"),
        ("12", "2026-01-06T00:00:00Z"), ("12pm", "2026-01-06T12:00:00Z"), ("0:15", "2026-01-06T00:15:00Z"),
    ])
    func readsATime(_ text: String, _ expected: String) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let now = try Date("2026-01-05T14:56:00Z", strategy: .iso8601)
        #expect(Caffeine.date(at: text, after: now, calendar: calendar) == (try Date(expected, strategy: .iso8601)))
    }

    @Test(arguments: ["", "24:00", "13pm", "0am", "17:60", "noon"])
    func refusesOtherTimes(_ text: String) {
        #expect(Caffeine.date(at: text) == nil)
    }

    @Test func readsAScheduleForm() throws {
        let values: [String: ExtensionUI.Form.Value] = [
            "days": .texts(["friday", "monday"]), "start": .text("22:00"), "end": .text("06:30"),
        ]
        let schedule = try ScheduleList.schedule(from: values, id: UUID())
        #expect(Set(schedule.days) == [.monday, .friday])
        #expect((schedule.start, schedule.end) == (1320, 390))
        #expect(throws: ExtensionUI.Form.Rejection.self) {
            try ScheduleList.schedule(from: values.merging(["days": .texts([])]) { $1 }, id: UUID())
        }
        #expect(throws: ExtensionUI.Form.Rejection.self) {
            try ScheduleList.schedule(from: values.merging(["end": .text("22:00")]) { $1 }, id: UUID())
        }
    }
}
