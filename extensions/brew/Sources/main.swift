import ExtensionKit

let host = Host.standardIO()
await host.run { start in
    guard let screen = PackageList.Screen(rawValue: start.command) else { return nil }
    let path: String? =
        if case .text(let path)? = start.preferences["brew-path"], !path.isEmpty { path } else { nil }
    return PackageList(screen: screen, brewPath: path, dataFolder: start.dataFolder)
}
