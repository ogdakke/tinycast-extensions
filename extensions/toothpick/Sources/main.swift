import ExtensionKit

let host = Host.standardIO()
await host.run { start in
    let favorites = Favorites(file: StoredFile("favorites.json", in: start.dataFolder))
    if start.command == "devices" { return DeviceList(favorites: favorites) }
    if let connects = ["connect": true, "disconnect": false, "toggle": nil][start.command] {
        return Action { host in
            let wanted = start.arguments?["device"] ?? ""
            guard let device = BluetoothDevice.best(for: wanted, in: try await Bluetooth.pairedDevices()) else {
                throw Problem("No paired device matches “\(wanted)”.")
            }
            return try await Bluetooth.toggle(device.address, to: connects, on: host)
        }
    }
    guard let match = start.command.wholeMatch(of: /toggle-favorite-([1-3])/), let place = Int(match.1) else {
        return nil
    }
    return Action { host in
        let addresses = favorites.addresses
        guard addresses.count >= place else {
            throw Problem("There is no favorite \(place) yet. Add one in Bluetooth Devices.")
        }
        return try await Bluetooth.toggle(addresses[place - 1], on: host)
    }
}
