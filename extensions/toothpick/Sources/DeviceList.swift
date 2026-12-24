import ExtensionKit

struct DeviceList: Command {
    private static let refresh = "refresh"

    func show(on host: Host) async {
        do {
            let devices = try await Bluetooth.pairedDevices()
            host.render(
                .list(
                    .init(
                        sections: devices.isEmpty ? [] : [.init(items: devices.map(Self.item))],
                        searchPlaceholder: "Search paired devices",
                        emptyState: .init(
                            kind: devices.isEmpty ? .noData : .noMatches,
                            title: devices.isEmpty ? "No paired devices" : "No matching devices",
                            action: .init(id: Self.refresh, title: "Refresh")))))
        } catch {
            host.render(.failure("Couldn't list Bluetooth devices", error, retry: Self.refresh))
        }
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        guard case .action(let action) = input else { return }
        let parts = action.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2, ["connect", "disconnect"].contains(parts[0]) else {
            return await show(on: host)
        }
        let connects = parts[0] == "connect"
        do {
            let name = try await Bluetooth.pairedDevices().first { $0.address == parts[1] }?.name ?? parts[1]
            await host.showHUD(connects ? "Connecting to \(name)…" : "Disconnecting \(name)…")
            try await Bluetooth.setConnected(connects, address: parts[1])
            await host.close(hud: connects ? "Connected to \(name)" : "Disconnected \(name)")
        } catch {
            await host.showHUD(explain(error))
            await show(on: host)
        }
    }

    private static func item(for device: BluetoothDevice) -> ExtensionUI.List.Item {
        .init(
            id: device.address, title: device.name, image: .symbol(device.symbol),
            accessories: device.isConnected ? [.tag("Connected", color: .green)] : nil,
            actions: [
                device.isConnected
                    ? .init(id: "disconnect \(device.address)", title: "Disconnect")
                    : .init(id: "connect \(device.address)", title: "Connect"),
                .init(
                    id: refresh, title: "Refresh", shortcut: .init(key: "r", modifiers: [.command])),
            ])
    }
}
