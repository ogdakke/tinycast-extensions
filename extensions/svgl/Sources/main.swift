import ExtensionKit

let host = Host.standardIO()
await host.run { start in
    start.command == "search" ? LogoGrid(dataFolder: start.dataFolder) : nil
}
