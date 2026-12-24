import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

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
    private static let volumeStep: Float = 0.05

    func show(on host: Host) async {
        do {
            host.render(.list(list(of: Self.sorted(try await devices.all()))))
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
        } else {
            await perform(action, on: host)
        }
    }

    /// The device in use first, the others by name.
    static func sorted(_ devices: [AudioDevice]) -> [AudioDevice] {
        devices.sorted {
            $0.isDefault != $1.isDefault
                ? $0.isDefault : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private func perform(_ action: String, on host: Host) async {
        let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return }
        if parts[0] == "copy" { return await host.copy(parts[1], hud: "Copied \(parts[1])") }
        let volume = DeviceVolume(uid: parts[1], direction: direction)
        do {
            switch parts[0] {
            case "louder": try volume.change(by: Self.volumeStep)
            case "quieter": try volume.change(by: -Self.volumeStep)
            case "mute": try volume.toggleMute()
            default: return
            }
        } catch {
            await host.showHUD(explain(error))
        }
        await show(on: host)
    }

    private func select(uid: String, on host: Host) async {
        do {
            let name = try await devices.all().first { $0.uid == uid }?.name
            try await devices.select(uid: uid)
            await host.showHUD("Sound \(direction.rawValue): \(name ?? uid)")
        } catch {
            await host.showHUD(explain(error))
        }
        await show(on: host)
    }

    private func list(of devices: [AudioDevice]) -> ExtensionUI.List {
        let symbol = direction == .output ? "speaker.wave.2" : "mic"
        let items = devices.map { device in
            let volume = DeviceVolume(uid: device.uid, direction: direction)
            let (level, isMuted) = (volume.level, volume.isMuted)
            var actions: [ExtensionUI.Action] = [
                .init(id: Self.selectPrefix + device.uid, title: "Use for Sound \(direction.title)")
            ]
            if let isMuted {
                actions.append(
                    .init(
                        id: "mute:\(device.uid)", title: isMuted ? "Unmute" : "Mute",
                        shortcut: .init(key: "m", modifiers: [.command, .shift])))
            }
            if level != nil {
                actions += [
                    .init(
                        id: "louder:\(device.uid)", title: "Turn Up Volume",
                        shortcut: .init(key: "=", modifiers: [.command])),
                    .init(
                        id: "quieter:\(device.uid)", title: "Turn Down Volume",
                        shortcut: .init(key: "-", modifiers: [.command])),
                ]
            }
            actions += [
                .init(
                    id: "copy:\(device.name)", title: "Copy Device Name",
                    shortcut: .init(key: "c", modifiers: [.command, .shift])),
                .init(id: Self.refresh, title: "Refresh", shortcut: .init(key: "r", modifiers: [.command])),
            ]
            var accessories: [ExtensionUI.List.Accessory] = []
            if isMuted == true {
                accessories.append(.icon(.symbol("speaker.slash"), tooltip: "Muted"))
            } else if let level {
                accessories.append(.text(level.formatted(.percent.precision(.fractionLength(0)))))
            }
            if device.isDefault {
                accessories.append(.icon(.symbol("checkmark", tint: .green), tooltip: "Current device"))
            }
            return ExtensionUI.List.Item(
                id: device.uid, title: device.name, image: .symbol(symbol),
                accessories: accessories, actions: actions)
        }
        return .init(
            sections: items.isEmpty ? [] : [.init(items: items)],
            searchPlaceholder: "Search \(direction.rawValue) devices",
            emptyState: .init(
                kind: devices.isEmpty ? .noData : .noMatches,
                title: "No \(direction.rawValue) devices"))
    }
}
