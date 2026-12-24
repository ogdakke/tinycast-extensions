import ExtensionKit

struct AudioDevice: Codable, Equatable {
    let uid: String
    let name: String
    let isDefault: Bool
}

protocol AudioDevices: Sendable {
    func all() async throws -> [AudioDevice]
    func select(uid: String) async throws
}

/// Outputs go through Tinycast's own host calls.
struct HostOutputs: AudioDevices {
    let host: Host

    func all() async throws -> [AudioDevice] {
        try await host.request(.audioOutputs, as: [AudioDevice].self)
    }

    func select(uid: String) async throws {
        try await host.request(.setAudioOutput(uid: uid))
    }
}
