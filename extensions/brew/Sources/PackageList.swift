import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

actor PackageList: Command {
    enum Screen: String {
        case search, installed, upgrades
    }

    private static let retry = "retry"
    private static let resultLimit = 100

    private let screen: Screen
    private let brewPath: String?
    private let jobs: JobScreen
    private let catalog: Catalog
    private var packages: [Package] = []
    private var installed: Set<String> = []
    private var query = ""
    private var hasLoaded = false

    init(screen: Screen, brewPath: String?, jobs: JobScreen, dataFolder: URL) {
        self.screen = screen
        self.brewPath = brewPath
        self.jobs = jobs
        catalog = Catalog(file: StoredFile("catalog.json", in: dataFolder))
    }

    func show(on host: Host) async {
        if await jobs.show(on: host) {
            // The job changes what is installed.
            hasLoaded = false
            return
        }
        if !hasLoaded {
            host.render(.list(await list(isLoading: true)))
            do {
                try await load()
            } catch {
                return host.render(.failure("Homebrew didn't answer", error, retry: Self.retry))
            }
        }
        host.render(.list(await list()))
    }

    private func load() async throws {
        let brew = try Brew(path: brewPath)
        installed = brew.installedIDs()
        packages =
            switch screen {
            case .search: try await catalog.packages()
            case .installed: try await brew.packages()
            case .upgrades: try await brew.upgrades()
            }
        hasLoaded = true
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        switch input {
        case .search(let text, _):
            guard host.screen == nil, screen == .search, text != query else { return }
            query = text
            await show(on: host)
        case .action(let action):
            do {
                try await perform(action, on: host)
            } catch {
                await host.showHUD(explain(error))
            }
        default:
            break
        }
    }

    // MARK: Actions

    private func perform(_ action: String, on host: Host) async throws {
        if try await jobs.handle(action, on: host) { return }
        switch action {
        case Self.retry:
            hasLoaded = false
            await show(on: host)
        case "upgrade-all":
            try await jobs.start("Upgrading everything", ["upgrade"], on: host)
        default:
            let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, let package = packages.first(where: { $0.id == parts[1] }) else { return }
            try await perform(parts[0], on: package, host: host)
        }
    }

    private func perform(_ verb: String, on package: Package, host: Host) async throws {
        let target = ["--\(package.kind.rawValue)", package.name]
        switch verb {
        case "install":
            try await jobs.start("Installing \(package.title)", ["install"] + target, on: host)
        case "upgrade":
            try await jobs.start("Upgrading \(package.title)", ["upgrade"] + target, on: host)
        case "uninstall":
            let confirmed = try await host.request(
                .confirm(
                    title: "Uninstall \(package.title)?", message: "This runs brew uninstall \(package.name).",
                    destructiveLabel: "Uninstall"))
            guard confirmed == .bool(true) else { return }
            try await jobs.start("Uninstalling \(package.title)", ["uninstall"] + target, on: host)
        case "copy":
            await host.copy(package.name, hud: "Copied \(package.name)")
        case "open":
            if let homepage = package.homepage { await host.open(homepage) }
        default:
            break
        }
    }

    // MARK: Drawing

    private func list(isLoading: Bool = false) async -> ExtensionUI.List {
        let shown =
            screen == .search ? Package.search(packages, for: query, limit: Self.resultLimit) : packages
        var sections = await jobs.row
        for (kind, title) in [(Package.Kind.formula, "Formulae"), (.cask, "Casks")] {
            let items = shown.filter { $0.kind == kind }.map(item)
            if !items.isEmpty { sections.append(.init(title: title, items: items)) }
        }
        return .init(
            sections: sections, isLoading: isLoading, handlesSearch: screen == .search,
            searchPlaceholder: screen == .search ? "Search formulae and casks" : "Search \(screen.rawValue)",
            emptyState: isLoading ? nil : emptyState)
    }

    private var emptyState: ExtensionUI.EmptyState {
        switch screen {
        case .search where query.isEmpty: .init(kind: .noData, title: "Type to search Homebrew")
        case .upgrades where packages.isEmpty: .init(kind: .noData, title: "Everything is up to date")
        case .installed where packages.isEmpty: .init(kind: .noData, title: "Nothing is installed")
        default: .init(kind: .noMatches, title: "No matching packages")
        }
    }

    private func item(for package: Package) -> ExtensionUI.List.Item {
        let shortName = package.name.split(separator: "/").last.map(String.init) ?? package.name
        let isInstalled = screen != .search || installed.contains("\(package.kind.rawValue)/\(shortName)")
        var accessories: [ExtensionUI.List.Accessory] = []
        switch screen {
        case .search:
            if isInstalled { accessories.append(.tag("Installed", color: .green)) }
            if let version = package.version { accessories.append(.text(version)) }
        case .installed:
            if let version = package.installedVersion { accessories.append(.text(version)) }
        case .upgrades:
            accessories.append(.text("\(package.installedVersion ?? "?") → \(package.version ?? "?")"))
        }

        func action(_ verb: String, _ title: String, role: ExtensionUI.Action.Role? = nil) -> ExtensionUI.Action {
            .init(id: "\(verb):\(package.id)", title: title, role: role)
        }
        var actions: [ExtensionUI.Action] = []
        switch screen {
        case .search:
            if !isInstalled { actions.append(action("install", "Install")) }
        case .upgrades:
            actions.append(action("upgrade", "Upgrade"))
            actions.append(
                .init(
                    id: "upgrade-all", title: "Upgrade All",
                    shortcut: .init(key: "u", modifiers: [.command, .shift])))
        case .installed:
            break
        }
        if package.homepage?.scheme == "https" { actions.append(action("open", "Open Homepage")) }
        actions.append(action("copy", "Copy Name"))
        if isInstalled { actions.append(action("uninstall", "Uninstall", role: .destructive)) }

        return .init(
            id: package.id, title: package.title, subtitle: package.summary,
            image: .symbol(package.kind == .formula ? "terminal" : "macwindow"),
            accessories: accessories, keywords: [package.name], actions: actions)
    }
}
