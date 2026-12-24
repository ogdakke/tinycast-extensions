import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

/// Stays awake until the time typed in the launcher. Without one, it asks in a form.
struct UntilCommand: Command {
    let caffeine: Caffeine
    let time: String

    func show(on host: Host) async {
        guard !time.trimmingCharacters(in: .whitespaces).isEmpty else {
            return host.render(.form(Self.form(for: .now + 3600)))
        }
        do {
            guard let end = Caffeine.date(at: time) else { throw Problem("Write a time such as 17:30 or 5pm.") }
            try await caffeine.start(.until(end))
            await host.close(hud: "Awake until \(Caffeine.clock(end))")
        } catch {
            await host.showHUD(explain(error))
            host.render(.form(Self.form(for: .now + 3600)))
        }
    }

    func submit(
        _ action: String, _ values: [String: ExtensionUI.Form.Value], on host: Host
    ) async throws {
        guard case .text(let day)? = values["day"], case .text(let time)? = values["time"],
            let end = Self.date(day, time)
        else { throw Problem("Choose a day and a time.") }
        guard end > .now else {
            throw ExtensionUI.Form.Rejection(fieldErrors: ["time": "Choose a time that hasn't passed."])
        }
        try await caffeine.start(.until(end))
        await host.close(hud: "Awake until \(Caffeine.clock(end))")
    }

    /// Joins the values of a date field, `yyyy-MM-dd`, and a time field, `HH:mm`.
    static func date(_ day: String, _ time: String, calendar: Calendar = .current) -> Date? {
        let day = day.split(separator: "-").compactMap { Int($0) }
        guard day.count == 3, let minute = Schedule.minute(of: time) else { return nil }
        return calendar.date(
            from: .init(year: day[0], month: day[1], day: day[2], hour: minute / 60, minute: minute % 60))
    }

    private static func form(for date: Date) -> ExtensionUI.Form {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour], from: date)
        let day = String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        return .init(
            fields: [
                .init(id: "day", title: "Day", kind: .date(value: day)),
                .init(id: "time", title: "Time", kind: .time(value: Schedule.text(of: parts.hour! * 60))),
            ],
            actions: [.init(id: "start", title: "Caffeinate")])
    }
}
