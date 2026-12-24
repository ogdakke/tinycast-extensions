import ExtensionKit

#if canImport(CoreAudio)
    import CoreAudio

    /// Tinycast has no host call for inputs, so these go straight to Core Audio.
    struct SystemInputs: AudioDevices {
        func all() async throws -> [AudioDevice] {
            let system = AudioHardwareSystem.shared
            let current = try system.defaultInputDevice?.uid
            return try system.devices.compactMap { device in
                // A device can be unplugged between listing it and reading it.
                guard (try? device.canBeDefaultInputDevice) == true, let uid = try? device.uid,
                    let name = try? device.name
                else { return nil }
                return AudioDevice(uid: uid, name: name, isDefault: uid == current)
            }
        }

        func select(uid: String) async throws {
            let system = AudioHardwareSystem.shared
            guard let device = try system.device(forUID: uid) else {
                throw ExtensionWire.HostCallError.deviceUnavailable
            }
            try system.setDefaultInputDevice(device)
        }
    }
#else
    /// Lets the package build and test off macOS.
    struct SystemInputs: AudioDevices {
        func all() async throws -> [AudioDevice] { [] }
        func select(uid: String) async throws { throw ExtensionWire.HostCallError.deviceUnavailable }
    }
#endif
