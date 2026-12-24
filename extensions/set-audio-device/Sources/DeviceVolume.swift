import ExtensionKit

#if canImport(CoreAudio)
    import AudioToolbox
    import CoreAudio

    /// Tinycast has no host call for volume, so this goes straight to Core Audio. A device without
    /// a control, such as most displays, has no level or mute.
    struct DeviceVolume {
        private let device: AudioObjectID?
        private let scope: AudioObjectPropertyScope

        init(uid: String, direction: DevicePicker.Direction) {
            device = (try? AudioHardwareSystem.shared.device(forUID: uid))?.id
            scope = direction == .output ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeInput
        }

        var level: Float? { read(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, default: Float(0)) }

        var isMuted: Bool? { read(kAudioDevicePropertyMute, default: UInt32(0)).map { $0 != 0 } }

        func change(by step: Float) throws {
            guard let level else { throw Problem("This device controls its own volume.") }
            try write(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, min(max(level + step, 0), 1))
        }

        func toggleMute() throws {
            guard let isMuted else { throw Problem("This device can't be muted here.") }
            try write(kAudioDevicePropertyMute, UInt32(isMuted ? 0 : 1))
        }

        private func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
            .init(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        }

        private func read<Value: BitwiseCopyable>(
            _ selector: AudioObjectPropertySelector, default empty: Value
        ) -> Value? {
            var address = self.address(selector)
            var value = empty
            var size = UInt32(MemoryLayout<Value>.size)
            guard let device, AudioObjectHasProperty(device, &address),
                AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr
            else { return nil }
            return value
        }

        private func write<Value: BitwiseCopyable>(
            _ selector: AudioObjectPropertySelector, _ newValue: Value
        ) throws {
            var address = self.address(selector)
            var value = newValue
            guard let device,
                AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value)
                    == noErr
            else { throw Problem("Couldn't change this device's volume.") }
        }
    }
#else
    /// Lets the package build and test off macOS.
    struct DeviceVolume {
        let level: Float? = nil
        let isMuted: Bool? = nil

        init(uid: String, direction: DevicePicker.Direction) {}
        func change(by step: Float) throws {}
        func toggleMute() throws {}
    }
#endif
