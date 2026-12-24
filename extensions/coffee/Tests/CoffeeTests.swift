import ExtensionKit
import Foundation
import Testing

@testable import coffee

struct CoffeeTests {
    @Test func addsUpALength() {
        #expect(Caffeine.seconds(hours: "1", minutes: " 30 ", seconds: nil) == 5400)
        #expect(Caffeine.seconds(hours: "", minutes: "", seconds: "45") == 45)
        #expect(Caffeine.seconds(hours: nil, minutes: nil, seconds: nil) == nil)
        #expect(Caffeine.seconds(hours: "0", minutes: "0", seconds: "0") == nil)
        #expect(Caffeine.seconds(hours: "1", minutes: "x", seconds: nil) == nil)
        #expect(Caffeine.seconds(hours: "-1", minutes: "90", seconds: nil) == nil)
    }

    @Test func readsSleepBlockers() {
        let text = """
            Assertion status system-wide:
               PreventUserIdleDisplaySleep    1
            Listed by owning process:
               pid 512(coreaudiod): [0x0001f] 00:12:34 PreventUserIdleSystemSleep named: "com.apple.audio.context"
               pid 99(Google Chrome He): [0x2ab] 01:00:00 NoDisplaySleepAssertion named: "Playing video"
               pid 100(powerd): [0x2ac] 01:00:00 UserIsActive named: "x"
            """
        let blockers = Blocker.read(text)
        #expect(blockers.map(\.process) == ["coreaudiod", "Google Chrome He"])
        #expect(blockers.map(\.blocksDisplay) == [false, true])
    }

    @Test func joinsADayAndATime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        #expect(
            UntilCommand.date("2026-01-05", "17:30", calendar: calendar)
                == (try Date("2026-01-05T17:30:00Z", strategy: .iso8601)))
        #expect(UntilCommand.date("", "17:30") == nil)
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
