import CoreBluetooth
import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import IOBluetooth

struct BluetoothDevice: Equatable, Sendable {
    let address: String
    let name: String
    let isConnected: Bool
    let symbol: String

    /// The device with this address or name, or else the first whose name contains the text.
    static func best(for text: String, in devices: [BluetoothDevice]) -> BluetoothDevice? {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        let address = DeviceDetails.key(text)
        return devices.first { DeviceDetails.key($0.address) == address }
            ?? devices.first { $0.name.localizedCaseInsensitiveCompare(text) == .orderedSame }
            ?? devices.first { $0.name.localizedCaseInsensitiveContains(text) }
    }
}

/// Tinycast has no Bluetooth host call, so this goes straight to IOBluetooth, which wants one thread.
@MainActor
enum Bluetooth {
    private static let timeout = Duration.seconds(8)

    static func pairedDevices() throws -> [BluetoothDevice] {
        // Tinycast asks for this process: macOS counts an extension as part of the app.
        guard ![.denied, .restricted].contains(CBManager.authorization) else {
            throw Problem("Allow Bluetooth for Tinycast in System Settings, under Privacy & Security.")
        }
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        return paired.compactMap { device in
            guard let address = device.addressString else { return nil }
            return BluetoothDevice(
                address: address, name: device.name ?? address, isConnected: device.isConnected(),
                symbol: symbol(major: Int(device.deviceClassMajor), minor: Int(device.deviceClassMinor)))
        }
        .sorted {
            $0.isConnected != $1.isConnected
                ? $0.isConnected : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// Connects or disconnects, or does whichever changes the device when `connected` is nil. Returns
    /// the message to show.
    static func toggle(_ address: String, to connected: Bool? = nil, on host: Host) async throws -> String {
        guard let device = try pairedDevices().first(where: { $0.address == address }) else {
            throw Problem("That device is no longer paired.")
        }
        let connects = connected ?? !device.isConnected
        await host.showHUD(connects ? "Connecting to \(device.name)…" : "Disconnecting \(device.name)…")
        try await setConnected(connects, address: address)
        return connects ? "Connected to \(device.name)" : "Disconnected \(device.name)"
    }

    static func setConnected(_ connected: Bool, address: String) async throws {
        guard let device = IOBluetoothDevice(addressString: address) else {
            throw Problem("That device is no longer paired.")
        }
        guard device.isConnected() != connected else { return }
        let result = connected ? device.openConnection() : device.closeConnection()
        guard result == kIOReturnSuccess else {
            throw Problem(connected ? "The device didn't connect. Is it on and nearby?" : "The device didn't disconnect.")
        }
        // Success only means the request went out.
        let deadline = ContinuousClock.now + timeout
        while device.isConnected() != connected {
            guard ContinuousClock.now < deadline else {
                throw Problem(connected ? "The device didn't connect in time." : "The device stayed connected.")
            }
            try await Task.sleep(for: .milliseconds(200))
        }
    }

    /// Major and minor classes from the Bluetooth Assigned Numbers.
    nonisolated static func symbol(major: Int, minor: Int) -> String {
        switch major {
        case 1: "laptopcomputer"
        case 2: "iphone"
        case 4: "headphones"
        case 5:
            // The top two bits say keyboard or pointer; the low four name a game controller.
            if minor & 0x10 != 0 { "keyboard" }
            else if minor & 0x20 != 0 { "computermouse" }
            else if [1, 2].contains(minor & 0x0F) { "gamecontroller" }
            else { "dot.radiowaves.left.and.right" }
        default: "dot.radiowaves.left.and.right"
        }
    }
}
