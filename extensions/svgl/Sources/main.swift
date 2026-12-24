import ExtensionKit

let host = Host.standardIO()
await host.run { start in
    guard start.command == "search" else { return nil }
    let runners = ["pnpm": "pnpm dlx", "npm": "npx", "yarn": "yarn", "bun": "bunx --bun"]
    var runner = "pnpm dlx"
    if case .text(let name)? = start.preferences["package-manager"] { runner = runners[name] ?? runner }
    return LogoGrid(dataFolder: start.dataFolder, packageRunner: runner)
}
