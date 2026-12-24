import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

let host = Host.standardIO()
await host.run { start in
    var modes: [ExtensionWire.PowerMode] = [.idleSystem]
    if start.preferences["keep-display-on"] != .bool(false) { modes.append(.idleDisplay) }
    if start.preferences["keep-disk-on"] != .bool(false) { modes.append(.idleDisk) }
    let caffeine = Caffeine(host: host, modes: modes)
    return switch start.command {
    case "caffeinate":
        Action { _ in
            try await caffeine.start(.manual())
            return "Keeping your Mac awake"
        }
    case "decaffeinate": Action { _ in try await caffeine.stopEverything() }
    case "blockers": BlockerList()
    case "toggle":
        Action { _ in
            let status = try await caffeine.status()
            guard status.manual == nil, status.runningSchedule == nil else {
                return try await caffeine.stopEverything()
            }
            try await caffeine.start(.manual())
            return "Keeping your Mac awake"
        }
    case "for":
        Action { _ in
            let length = start.arguments ?? [:]
            guard
                let seconds = Caffeine.seconds(
                    hours: length["hours"], minutes: length["minutes"], seconds: length["seconds"])
            else { throw Problem("Fill in the hours, minutes or seconds with whole numbers.") }
            let end = Date.now + TimeInterval(seconds)
            // A repeated `.duration` equals the running one, and Tinycast wouldn't restart it.
            try await caffeine.start(.until(end))
            return "Awake until \(Caffeine.clock(end))"
        }
    case "until": UntilCommand(caffeine: caffeine, time: start.arguments?["time"] ?? "")
    case "schedules": ScheduleList(caffeine: caffeine)
    case "while": AppPicker(caffeine: caffeine)
    case "status": StatusMenu(caffeine: caffeine, hidesWhenOff: start.preferences["hide-when-off"] == .bool(true))
    default: nil
    }
}
