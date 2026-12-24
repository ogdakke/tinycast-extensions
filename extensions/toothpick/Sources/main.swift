import ExtensionKit

let host = Host.standardIO()
await host.run { start in
    start.command == "devices" ? DeviceList() : nil
}
