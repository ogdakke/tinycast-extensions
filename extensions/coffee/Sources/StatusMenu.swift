import AppKit
import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host

struct StatusMenu: Command {
    let caffeine: Caffeine
    let hidesWhenOff: Bool

    private static let durations = [15, 30, 60, 120, 240, 480]

    func show(on host: Host) async {
        let status = try? await caffeine.status()
        if hidesWhenOff, let status, status.manual == nil, status.runningSchedule == nil {
            return host.render(.menuBar(.hidden))
        }
        host.render(.menuBar(Self.menu(manual: status?.manual, schedule: status?.runningSchedule)))
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        guard case .action(let action) = input else { return }
        do {
            if action == "off" {
                try await caffeine.stop()
            } else if action == "on" {
                try await caffeine.start(.manual())
            } else if let id = UUID(uuidString: action) {
                guard let schedule = try await caffeine.status().schedules.first(where: { $0.id == id }) else { return }
                try await caffeine.start(schedule.paused(true).trigger, id: id)
            } else if let minutes = Int(action) {
                try await caffeine.start(.until(.now + TimeInterval(minutes * 60)))
            }
        } catch {
            await host.showHUD(explain(error))
        }
        await show(on: host)
    }

    static func menu(manual: PowerStatus.Assertion?, schedule: Schedule?) -> ExtensionUI.MenuBar {
        let scheduled = schedule?.endsAt.map { "Awake on a schedule until \(Caffeine.clock($0))" }
        let status = manual.map(describe) ?? scheduled ?? "Your Mac can sleep"
        var controls: [ExtensionUI.MenuBar.Item] = [
            .label(status),
            manual == nil
                ? .action(id: "on", title: "Keep Awake") : .action(id: "off", title: "Let It Sleep"),
        ]
        if let schedule {
            controls.append(.action(id: schedule.id.uuidString, title: "Pause \(schedule.title)"))
        }
        return .init(
            image: .symbol(manual == nil && schedule == nil ? "cup.and.saucer" : "cup.and.saucer.fill"),
            tooltip: status,
            sections: [
                .init(items: controls),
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

    private static func describe(_ assertion: PowerStatus.Assertion) -> String {
        if case .whileApplication(let id) = assertion.definition.trigger {
            let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            return "Awake while \(app?.deletingPathExtension().lastPathComponent ?? id) is open"
        }
        return assertion.endsAt.map { "Awake until \(Caffeine.clock($0))" } ?? "Awake until you stop it"
    }
}
