import ExtensionKit

/// Lists the paired devices, and follows them while it is open.
actor DeviceList: Command {
    private static let interval = Duration.seconds(1)
    /// How many intervals pass between two looks at the battery levels.
    private static let detailsEvery = 15
    private static let reconnectDelay = Duration.seconds(2)
    private static let refresh = "refresh"

    private let favorites: Favorites
    /// Nil when macOS wouldn't list them.
    private var devices: [BluetoothDevice]?
    private var details: [String: DeviceDetails] = [:]
    private var watch: Task<Void, Never>?

    init(favorites: Favorites) {
        self.favorites = favorites
    }

    func show(on host: Host) async {
        do {
            devices = try await Bluetooth.pairedDevices()
            render(on: host)
        } catch {
            devices = nil
            host.render(.failure("Couldn't list Bluetooth devices", error, retry: Self.refresh))
        }
        // Tinycast stops this process with the screen, which ends the watch.
        if watch == nil { watch = Task { await follow(on: host) } }
    }

    /// Draws again only when something changed.
    private func follow(on host: Host) async {
        var untilDetails = 0
        while !Task.isCancelled {
            // After an error, the devices count as changed once macOS lists them again.
            if let now = try? await Bluetooth.pairedDevices(), now != devices {
                devices = now
                render(on: host)
                untilDetails = 0
            }
            if untilDetails == 0 {
                // These take a moment, so the list comes first.
                let now = await DeviceDetails.all()
                if now != details {
                    details = now
                    render(on: host)
                }
                untilDetails = Self.detailsEvery
            }
            untilDetails -= 1
            try? await Task.sleep(for: Self.interval)
        }
    }

    private func render(on host: Host) {
        guard let devices else { return }
        let favorites = favorites.addresses
        let starred = favorites.compactMap { address in devices.first { $0.address == address } }
        let others = devices.filter { !favorites.contains($0.address) }
        let sections = [("Favorites", starred), (starred.isEmpty ? nil : "Other Devices", others)]
        host.render(
            .list(
                .init(
                    sections: sections.filter { !$0.1.isEmpty }.map { title, devices in
                        .init(
                            title: title,
                            items: devices.map {
                                Self.item(
                                    for: $0, details: details[DeviceDetails.key($0.address)],
                                    favorite: favorites.firstIndex(of: $0.address))
                            })
                    },
                    searchPlaceholder: "Search paired devices",
                    emptyState: .init(
                        kind: devices.isEmpty ? .noData : .noMatches,
                        title: devices.isEmpty ? "No paired devices" : "No matching devices",
                        action: .init(id: Self.refresh, title: "Refresh")))))
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        guard case .action(let action) = input else { return }
        let parts = action.split(separator: " ", maxSplits: 1).map(String.init)
        do {
            if parts.count == 2 {
                switch parts[0] {
                case "connect", "disconnect":
                    await host.showHUD(
                        try await Bluetooth.toggle(parts[1], to: parts[0] == "connect", on: host))
                case "reconnect":
                    _ = try await Bluetooth.toggle(parts[1], to: false, on: host)
                    try await Task.sleep(for: Self.reconnectDelay)
                    await host.showHUD(try await Bluetooth.toggle(parts[1], to: true, on: host))
                case "copy":
                    return await host.copy(parts[1], hud: "Copied \(parts[1])")
                case "favorite": try favorites.add(parts[1])
                case "first": try favorites.add(parts[1], first: true)
                case "unfavorite": try favorites.remove(parts[1])
                default: break
                }
            }
        } catch {
            await host.showHUD(explain(error))
        }
        await show(on: host)
    }

    /// `favorite` is the device's place among the favorites, from 0.
    private static func item(
        for device: BluetoothDevice, details: DeviceDetails?, favorite: Int?
    ) -> ExtensionUI.List.Item {
        var stars: [ExtensionUI.Action] = []
        if favorite != 0 { stars.append(.init(id: "first \(device.address)", title: "Make First Favorite")) }
        stars.append(
            favorite == nil
                ? .init(id: "favorite \(device.address)", title: "Add to Favorites")
                : .init(id: "unfavorite \(device.address)", title: "Remove from Favorites"))
        return .init(
            id: device.address, title: device.name, subtitle: details?.kind, image: .symbol(device.symbol),
            accessories: (device.isConnected ? details?.batteries.map { .text($0) } ?? [] : [])
                + (device.isConnected ? [.tag("Connected", color: .green)] : [])
                + (favorite.map { [.text("Favorite \($0 + 1)")] } ?? []),
            actions: [
                device.isConnected
                    ? .init(id: "disconnect \(device.address)", title: "Disconnect")
                    : .init(id: "connect \(device.address)", title: "Connect")
            ] + stars + [
                .init(
                    id: "reconnect \(device.address)", title: "Reconnect",
                    shortcut: .init(key: "r", modifiers: [.command])),
                .init(
                    id: "copy \(device.name)", title: "Copy Name",
                    shortcut: .init(key: "c", modifiers: [.command, .shift])),
                .init(id: "copy \(device.address)", title: "Copy Address"),
                .init(id: refresh, title: "Refresh List"),
            ])
    }
}
