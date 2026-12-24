import ExtensionKit

let host = Host.standardIO()
await host.run { start in
    switch start.command {
    case "output": DevicePicker(direction: .output, devices: HostOutputs(host: host))
    case "input": DevicePicker(direction: .input, devices: SystemInputs())
    default: nil
    }
}
