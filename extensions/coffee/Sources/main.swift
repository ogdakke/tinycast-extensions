import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

let host = Host.standardIO()
await host.run { start in
    let keepsDisplayOn = start.preferences["keep-display-on"] != .bool(false)
    let caffeine = Caffeine(host: host, keepsDisplayOn: keepsDisplayOn)
    return switch start.command {
    case "toggle":
        Action { _ in
            guard try await caffeine.current() == nil else {
                try await caffeine.stop()
                return "Your Mac can sleep again"
            }
            try await caffeine.start(.manual())
            return "Keeping your Mac awake"
        }
    case "for":
        Action { _ in
            guard let seconds = Caffeine.seconds(in: start.arguments?["duration"] ?? "") else {
                throw Problem("Write a duration such as 45m, 2h or 1h30m.")
            }
            let end = Date.now + TimeInterval(seconds)
            // A repeated `.duration` equals the running one, and Tinycast wouldn't restart it.
            try await caffeine.start(.until(end))
            return "Awake until \(Caffeine.clock(end))"
        }
    case "while": AppPicker(caffeine: caffeine)
    case "status": StatusMenu(caffeine: caffeine)
    default: nil
    }
}
