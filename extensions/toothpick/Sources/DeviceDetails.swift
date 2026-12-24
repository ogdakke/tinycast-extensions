import Foundation

/// What System Information knows about a device and IOBluetooth doesn't tell.
struct DeviceDetails: Equatable, Sendable {
    /// Such as `Headphones`.
    let kind: String?
    /// Such as `80%` or `Case 60%`.
    let batteries: [String]

    private struct Report: Decodable {
        struct Controller: Decodable {
            let connected: [[String: Properties]]?
            let others: [[String: Properties]]?

            private enum CodingKeys: String, CodingKey {
                case connected = "device_connected"
                case others = "device_not_connected"
            }
        }

        struct Properties: Decodable {
            let address: String?
            let kind: String?
            let main: String?
            let left: String?
            let right: String?
            let enclosure: String?

            private enum CodingKeys: String, CodingKey {
                case address = "device_address"
                case kind = "device_minorType"
                case main = "device_batteryLevelMain"
                case left = "device_batteryLevelLeft"
                case right = "device_batteryLevelRight"
                case enclosure = "device_batteryLevelCase"
            }
        }

        let controllers: [Controller]

        private enum CodingKeys: String, CodingKey {
            case controllers = "SPBluetoothDataType"
        }
    }

    /// The two sources write an address as `AA:BB` and `aa-bb`.
    static func key(_ address: String) -> String {
        address.lowercased().filter(\.isHexDigit)
    }

    /// Details by address key, empty when System Information fails.
    static func all() async -> [String: DeviceDetails] {
        await withCheckedContinuation { continuation in
            Thread.detachNewThread {
                let process = Process()
                process.executableURL = URL(filePath: "/usr/sbin/system_profiler")
                process.arguments = ["SPBluetoothDataType", "-json"]
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                guard (try? process.run()) != nil else { return continuation.resume(returning: [:]) }
                let data = (try? pipe.fileHandleForReading.readToEnd()) ?? nil
                process.waitUntilExit()
                continuation.resume(returning: read(data ?? Data()))
            }
        }
    }

    static func read(_ json: Data) -> [String: DeviceDetails] {
        guard let report = try? JSONDecoder().decode(Report.self, from: json) else { return [:] }
        let devices = report.controllers.flatMap { ($0.connected ?? []) + ($0.others ?? []) }.flatMap(\.values)
        return Dictionary(
            devices.compactMap { device in
                guard let address = device.address else { return nil }
                let levels = [
                    ("", device.main), ("Left ", device.left), ("Right ", device.right), ("Case ", device.enclosure),
                ]
                let batteries = levels.compactMap { name, level in level.map { name + $0 } }
                return (key(address), DeviceDetails(kind: device.kind, batteries: batteries))
            }, uniquingKeysWith: { first, _ in first })
    }
}
