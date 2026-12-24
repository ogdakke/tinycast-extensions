import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

typealias PowerStatus = ExtensionWire.PowerStatus

/// The power assertions this extension keeps: one the user turns on and off, and one per schedule.
/// Tinycast holds them, so they outlive this process.
struct Caffeine: Sendable {
    static let manualID = UUID(uuidString: "6E4B0C1A-6B0E-4D0B-9C52-0B8C5F1E7A11")!

    let host: Host
    let keepsDisplayOn: Bool

    func start(_ trigger: ExtensionWire.PowerTrigger, id: UUID = Self.manualID) async throws {
        let assertion = ExtensionWire.PowerAssertion(
            id: id, reason: "Caffeinated with Coffee",
            modes: keepsDisplayOn ? [.idleSystem, .idleDisplay] : [.idleSystem], trigger: trigger)
        try await host.request(.setPowerAssertion(assertion, generation: status().generation))
        await refreshMenu()
    }

    func stop(id: UUID = Self.manualID) async throws {
        try await host.request(.releasePowerAssertion(id: id, generation: status().generation))
        await refreshMenu()
    }

    func apps() async throws -> [ExtensionWire.PowerApplication] {
        try await host.request(.powerApplications, as: [ExtensionWire.PowerApplication].self)
    }

    func status() async throws -> PowerStatus {
        try await host.request(.powerStatus, as: PowerStatus.self)
    }

    /// Fails when the menu bar item is hidden, which is fine.
    private func refreshMenu() async {
        _ = try? await host.request(.invalidateMenuBar(command: "status"))
    }

    /// Reads `45`, `45m`, `2h` and `1h30m`. A bare number is minutes.
    static func seconds(in text: String) -> Int? {
        let text = text.lowercased().filter { !$0.isWhitespace }
        guard let match = text.wholeMatch(of: /(?:([0-9]{1,3})h)?(?:([0-9]{1,4})m?)?/) else { return nil }
        let hours = match.1.flatMap { Int($0) } ?? 0
        let minutes = match.2.flatMap { Int($0) } ?? 0
        let seconds = hours * 3600 + minutes * 60
        return seconds > 0 ? seconds : nil
    }

    /// The next time the clock reads `17:30`, `17.30`, `5pm` or `5`. Without am or pm, an hour up to
    /// 12 means whichever comes first.
    static func date(at text: String, after now: Date = .now, calendar: Calendar = .current) -> Date? {
        let text = text.lowercased().filter { !$0.isWhitespace }
        guard let match = text.wholeMatch(of: /([0-9]{1,2})(?:[:.]([0-5][0-9]))?(am|pm)?/),
            let hour = Int(match.1), hour < 24
        else { return nil }
        let minute = match.2.flatMap { Int($0) } ?? 0
        let hours: [Int]
        if let half = match.3 {
            guard (1...12).contains(hour) else { return nil }
            hours = [hour % 12 + (half == "pm" ? 12 : 0)]
        } else if (1...12).contains(hour), !match.1.hasPrefix("0") {
            hours = [hour % 12, hour % 12 + 12]
        } else {
            hours = [hour]
        }
        return hours.compactMap {
            calendar.nextDate(
                after: now, matching: DateComponents(hour: $0, minute: minute, second: 0),
                matchingPolicy: .nextTime)
        }.min()
    }

    static func clock(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(date: .abbreviated, time: .shortened)
    }
}

extension ExtensionWire.PowerStatus {
    var manual: Assertion? { assertions.first { $0.definition.id == Caffeine.manualID } }

    var schedules: [Schedule] { assertions.compactMap(Schedule.init) }

    /// The schedule that keeps the Mac awake now, the one that ends last if there are several.
    var runningSchedule: Schedule? {
        schedules.filter { $0.endsAt != nil }.max { $0.endsAt! < $1.endsAt! }
    }
}
