import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

actor PackageList: Command {
    enum Screen: String {
        case search, installed, upgrades
    }

    private static let retry = "retry"
    private static let showJob = "job"
    private static let resultLimit = 100

    private let screen: Screen
    private let brewPath: String?
    private let folder: URL
    private let catalog: Catalog
    private var packages: [Package] = []
    private var installed: Set<String> = []
    private var query = ""
    private var hasLoaded = false
    /// Set while the screen shows a job's output.
    private var job: Job?
    private var follow: Task<Void, Never>?

    init(screen: Screen, brewPath: String?, dataFolder: URL) {
        self.screen = screen
        self.brewPath = brewPath
        folder = dataFolder
        catalog = Catalog(file: StoredFile("catalog.json", in: dataFolder))
    }

    func show(on host: Host) async {
        if job != nil { return renderJob(on: host) }
        if !hasLoaded {
            host.render(.list(list(isLoading: true)))
            do {
                try await load()
            } catch {
                return host.render(.failure("Homebrew didn't answer", error, retry: Self.retry))
            }
        }
        host.render(.list(list()))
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
            guard job == nil, screen == .search, text != query else { return }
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
        switch action {
        case Self.retry, "back":
            follow?.cancel()
            job = nil
            hasLoaded = false
            await show(on: host)
        case Self.showJob:
            guard let last = Job.last(in: folder) else { return }
            watch(last, on: host)
        case "stop":
            job?.stop()
        case "copy-output":
            guard let job else { return }
            await host.copy(job.output(in: folder), hud: "Copied output")
        case "terminal":
            guard let job else { return }
            try job.openInTerminal(with: Brew(path: brewPath), in: folder)
            _ = try? await host.request(.closePalette)
        case "upgrade-all":
            try start("Upgrading everything", ["upgrade"], on: host)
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
            try start("Installing \(package.title)", ["install"] + target, on: host)
        case "upgrade":
            try start("Upgrading \(package.title)", ["upgrade"] + target, on: host)
        case "uninstall":
            let confirmed = try await host.request(
                .confirm(
                    title: "Uninstall \(package.title)?", message: "This runs brew uninstall \(package.name).",
                    destructiveLabel: "Uninstall"))
            guard confirmed == .bool(true) else { return }
            try start("Uninstalling \(package.title)", ["uninstall"] + target, on: host)
        case "copy":
            await host.copy(package.name, hud: "Copied \(package.name)")
        case "open":
            if let homepage = package.homepage { await host.open(homepage) }
        default:
            break
        }
    }

    private func start(_ title: String, _ arguments: [String], on host: Host) throws {
        watch(try Job.start(title, arguments, with: Brew(path: brewPath), in: folder), on: host)
    }

    /// Shows a job's output and keeps it current until the job ends.
    private func watch(_ job: Job, on host: Host) {
        self.job = job
        follow?.cancel()
        follow = Task {
            while !Task.isCancelled {
                renderJob(on: host)
                guard job.state(in: folder) == .running else { return }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    // MARK: Drawing

    private func renderJob(on host: Host) {
        guard let job else { return }
        let state = job.state(in: folder)
        let output = job.output(in: folder)
        let heading =
            switch state {
            case .running: "\(job.title)…"
            case .ended(0): "\(job.title): done"
            case .ended: "\(job.title): failed"
            }
        let copy = ExtensionUI.Action(id: "copy-output", title: "Copy Output")
        let back = ExtensionUI.Action(id: "back", title: "Back to Packages")
        let terminal = ExtensionUI.Action(id: "terminal", title: "Try Again in Terminal")
        host.render(
            .detail(
                .init(
                    // Four backticks, so brew's own output can't close the block.
                    markdown: "### \(heading)\n\n````\n\(output)\n````",
                    isLoading: state == .running,
                    actions: state == .running
                        ? [copy, .init(id: "stop", title: "Stop", role: .destructive)]
                        : state == .ended(status: 0) ? [back, copy] : [terminal, back, copy])))
    }

    private func list(isLoading: Bool = false) -> ExtensionUI.List {
        let shown =
            screen == .search ? Package.search(packages, for: query, limit: Self.resultLimit) : packages
        var sections: [ExtensionUI.List.Section] = []
        if let job = Job.last(in: folder), job.state(in: folder) == .running {
            sections.append(
                .init(items: [
                    .init(
                        id: Self.showJob, title: "\(job.title)…", image: .symbol("hourglass"),
                        actions: [.init(id: Self.showJob, title: "Show Output")])
                ]))
        }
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
