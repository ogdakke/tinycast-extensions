import ExtensionKit

let host = Host.standardIO()
await host.run([
    "output": DevicePicker(direction: .output, devices: HostOutputs(host: host)),
    "input": DevicePicker(direction: .input, devices: SystemInputs()),
])
