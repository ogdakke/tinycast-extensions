import ExtensionKit

struct DevicePicker: Command {
    enum Direction: String {
        case output, input

        var title: String { self == .output ? "Output" : "Input" }
    }

    let direction: Direction
    let devices: any AudioDevices

    // An action event carries only the action's id, so the id has to name the device.
    private static let selectPrefix = "select:"
    private static let refresh = "refresh"

    func show(on host: Host) async {
        do {
            host.render(.list(list(of: try await devices.all())))
        } catch {
            host.render(
                .failure("Couldn't list \(direction.rawValue) devices", error, retry: Self.refresh))
        }
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        guard case .action(let action) = input else { return }
        if action == Self.refresh {
            await show(on: host)
        } else if action.hasPrefix(Self.selectPrefix) {
            await select(uid: String(action.dropFirst(Self.selectPrefix.count)), on: host)
        }
    }

    private func select(uid: String, on host: Host) async {
        do {
            let name = try await devices.all().first { $0.uid == uid }?.name
            try await devices.select(uid: uid)
            await host.close(hud: "Sound \(direction.rawValue): \(name ?? uid)")
        } catch {
            await host.showHUD(explain(error))
            await show(on: host)
        }
    }

    private func list(of devices: [AudioDevice]) -> ExtensionUI.List {
        let symbol = direction == .output ? "speaker.wave.2" : "mic"
        let items = devices.map { device in
            ExtensionUI.List.Item(
                id: device.uid, title: device.name, image: .symbol(symbol),
                accessories: device.isDefault
                    ? [.icon(.symbol("checkmark", tint: .green), tooltip: "Current device")] : nil,
                actions: [
                    .init(id: Self.selectPrefix + device.uid, title: "Use for Sound \(direction.title)"),
                    .init(
                        id: Self.refresh, title: "Refresh",
                        shortcut: .init(key: "r", modifiers: [.command])),
                ])
        }
        return .init(
            sections: items.isEmpty ? [] : [.init(items: items)],
            searchPlaceholder: "Search \(direction.rawValue) devices",
            emptyState: .init(
                kind: devices.isEmpty ? .noData : .noMatches,
                title: "No \(direction.rawValue) devices"))
    }
}
