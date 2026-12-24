import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

/// The one power assertion this extension keeps. Tinycast holds it, so it outlives this process.
struct Caffeine: Sendable {
    private static let id = UUID(uuidString: "6E4B0C1A-6B0E-4D0B-9C52-0B8C5F1E7A11")!

    let host: Host
    let keepsDisplayOn: Bool

    func current() async throws -> ExtensionWire.PowerStatus.Assertion? {
        Self.ours(in: try await status())
    }

    func start(_ trigger: ExtensionWire.PowerTrigger) async throws {
        let assertion = ExtensionWire.PowerAssertion(
            id: Self.id, reason: "Caffeinated with Coffee",
            modes: keepsDisplayOn ? [.idleSystem, .idleDisplay] : [.idleSystem], trigger: trigger)
        try await host.request(.setPowerAssertion(assertion, generation: status().generation))
        await refreshMenu()
    }

    func stop() async throws {
        try await host.request(.releasePowerAssertion(id: Self.id, generation: status().generation))
        await refreshMenu()
    }

    func apps() async throws -> [ExtensionWire.PowerApplication] {
        try await host.request(.powerApplications, as: [ExtensionWire.PowerApplication].self)
    }

    private func status() async throws -> ExtensionWire.PowerStatus {
        try await host.request(.powerStatus, as: ExtensionWire.PowerStatus.self)
    }

    /// Fails when the menu bar item is hidden, which is fine.
    private func refreshMenu() async {
        _ = try? await host.request(.invalidateMenuBar(command: "status"))
    }

    static func ours(in status: ExtensionWire.PowerStatus) -> ExtensionWire.PowerStatus.Assertion? {
        status.assertions.first { $0.definition.id == id }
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

    static func clock(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(date: .abbreviated, time: .shortened)
    }
}
