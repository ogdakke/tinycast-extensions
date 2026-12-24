import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

struct StatusMenu: Command {
    let caffeine: Caffeine

    private static let durations = [15, 30, 60, 120, 240, 480]

    func show(on host: Host) async {
        let current = try? await caffeine.current()
        host.render(.menuBar(Self.menu(for: current)))
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        guard case .action(let action) = input else { return }
        do {
            if action == "off" {
                try await caffeine.stop()
            } else if action == "on" {
                try await caffeine.start(.manual())
            } else if let minutes = Int(action) {
                try await caffeine.start(.until(.now + TimeInterval(minutes * 60)))
            }
        } catch {
            await host.showHUD(explain(error))
        }
        await show(on: host)
    }

    static func menu(for assertion: ExtensionWire.PowerStatus.Assertion?) -> ExtensionUI.MenuBar {
        let status = assertion.map(describe) ?? "Your Mac can sleep"
        return .init(
            image: .symbol(assertion == nil ? "cup.and.saucer" : "cup.and.saucer.fill"),
            tooltip: status,
            sections: [
                .init(items: [
                    .label(status),
                    assertion == nil
                        ? .action(id: "on", title: "Keep Awake") : .action(id: "off", title: "Let It Sleep"),
                ]),
                .init(
                    title: "Keep Awake For",
                    items: durations.map { minutes in
                        .action(
                            id: String(minutes),
                            title: minutes < 60
                                ? "\(minutes) minutes" : minutes == 60 ? "1 hour" : "\(minutes / 60) hours")
                    }),
            ])
    }

    private static func describe(_ assertion: ExtensionWire.PowerStatus.Assertion) -> String {
        if case .whileApplication(let id) = assertion.definition.trigger { return "Awake while \(id) is open" }
        return assertion.endsAt.map { "Awake until \(Caffeine.clock($0))" } ?? "Awake until you stop it"
    }
}
