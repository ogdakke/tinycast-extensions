import ExtensionKit

let host = Host.standardIO()
await host.run { start in
    let path: String? =
        if case .text(let path)? = start.preferences["brew-path"], !path.isEmpty { path } else { nil }
    let jobs = JobScreen(brewPath: path, folder: start.dataFolder)
    return switch start.command {
    case "services": ServiceList(brewPath: path)
    case "taps": TapList(brewPath: path, jobs: jobs)
    case "doctor": Doctor(brewPath: path, dataFolder: start.dataFolder)
    default:
        PackageList.Screen(rawValue: start.command).map {
            PackageList(screen: $0, brewPath: path, jobs: jobs, dataFolder: start.dataFolder)
        }
    }
}
