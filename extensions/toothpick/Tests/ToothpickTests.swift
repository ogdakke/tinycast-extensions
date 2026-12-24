import ExtensionKit
import Foundation
import Testing

@testable import toothpick

struct ToothpickTests {
    @Test(arguments: [
        (4, 6, "headphones"), (5, 0x10, "keyboard"), (5, 0x20, "computermouse"), (5, 2, "gamecontroller"),
        (31, 0, "dot.radiowaves.left.and.right"),
    ])
    func picksASymbol(_ major: Int, _ minor: Int, _ symbol: String) {
        #expect(Bluetooth.symbol(major: major, minor: minor) == symbol)
    }

    @Test func keepsFavoritesInOrder() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "toothpick-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let favorites = Favorites(file: StoredFile("favorites.json", in: folder))
        try favorites.add("a")
        try favorites.add("b")
        try favorites.add("a")
        #expect(favorites.addresses == ["b", "a"])
        try favorites.add("a", first: true)
        try favorites.remove("b")
        #expect(favorites.addresses == ["a"])
    }

    @Test func readsBatteryLevels() {
        let json = """
            {"SPBluetoothDataType": [{"device_connected": [{"AirPods": {"device_address": "AA:BB:CC:DD:EE:FF",
              "device_minorType": "Headphones", "device_batteryLevelLeft": "80%", "device_batteryLevelCase": "60%"}}],
              "device_not_connected": [{"Mouse": {"device_address": "11:22:33:44:55:66"}}]}]}
            """
        let details = DeviceDetails.read(Data(json.utf8))
        #expect(
            details[DeviceDetails.key("aa-bb-cc-dd-ee-ff")]
                == DeviceDetails(kind: "Headphones", batteries: ["Left 80%", "Case 60%"]))
        #expect(details.count == 2)
    }

    @Test func findsADeviceByNameOrAddress() {
        let devices = ["AirPods Pro", "AirPods"].enumerated().map { index, name in
            BluetoothDevice(address: "aa-bb-cc-dd-ee-0\(index)", name: name, isConnected: false, symbol: "")
        }
        #expect(BluetoothDevice.best(for: "airpods", in: devices)?.name == "AirPods")
        #expect(BluetoothDevice.best(for: "pro", in: devices)?.name == "AirPods Pro")
        #expect(BluetoothDevice.best(for: "AA:BB:CC:DD:EE:01", in: devices)?.name == "AirPods")
        #expect(BluetoothDevice.best(for: "bee", in: devices) == nil)
        #expect(BluetoothDevice.best(for: " ", in: devices) == nil)
    }
}
