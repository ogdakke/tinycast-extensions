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
    private static let everything = "all"
    /// Starts the id of the screen with one package's details.
    private static let details = "details:"

    private let screen: Screen
    private let brewPath: String?
    private let jobs: JobScreen
    private let folder: URL
    private let catalog: Catalog
    private var packages: [Package] = []
    private var installed: Set<String> = []
    private var query = ""
    private var filter = everything
    /// The upgrades the user left out. Everything starts selected.
    private var deselected: Set<String> = []
    private var hasLoaded = false

    init(screen: Screen, brewPath: String?, jobs: JobScreen, dataFolder: URL) {
        self.screen = screen
        self.brewPath = brewPath
        self.jobs = jobs
        folder = dataFolder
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
        guard let id = host.screen, id.hasPrefix(Self.details),
            let package = packages.first(where: { $0.id == id.dropFirst(Self.details.count) })
        else { return host.render(.list(await list())) }
        host.render(.detail(detail(of: package, nil)))
        do {
            let info = try await Brew(path: brewPath).details(of: package)
            // Escape may have left this screen while brew was busy.
            guard host.screen == id else { return }
            host.render(.detail(detail(of: package, info)))
        } catch {
            guard host.screen == id else { return }
            host.render(.failure("Couldn't load the details", error, retry: Self.retry))
        }
    }

    private func isSelected(_ package: Package) -> Bool {
        package.isPinned != true && !deselected.contains(package.id)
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
        case .search(let text, let filterID):
            let filterID = filterID ?? filter
            guard host.screen == nil, filterID != filter || (screen == .search && text != query) else { return }
            query = text
            filter = filterID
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
        case "upgrade-selected":
            let chosen = packages.filter(isSelected)
            guard !chosen.isEmpty else { return }
            try await jobs.start(
                "Upgrading \(chosen.count == 1 ? chosen[0].title : "\(chosen.count) packages")",
                steps: Self.upgradeSteps(for: chosen), on: host)
        default:
            let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, let package = packages.first(where: { $0.id == parts[1] }) else { return }
            try await perform(parts[0], on: package, host: host)
        }
    }

    /// Formulae and casks apart, because a name can belong to both.
    static func upgradeSteps(for packages: [Package]) -> [[String]] {
        [Package.Kind.formula, .cask].compactMap { kind in
            let names = packages.filter { $0.kind == kind }.map(\.name)
            return names.isEmpty ? nil : ["upgrade", "--\(kind.rawValue)"] + names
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
        case "select":
            if deselected.remove(package.id) == nil { deselected.insert(package.id) }
            await show(on: host)
        case "details":
            try await host.push(Self.details + package.id)
        case "pin", "unpin":
            try await Brew(path: brewPath).run([verb] + target)
            await host.showHUD("\(verb == "pin" ? "Pinned" : "Unpinned") \(package.title)")
            hasLoaded = false
            await show(on: host)
        case "finder":
            let process = Process()
            process.executableURL = URL(filePath: "/usr/bin/open")
            process.arguments = ["-R", try Brew(path: brewPath).folder(of: package).path]
            try process.run()
            _ = try? await host.request(.closePalette)
        case "copy-install", "copy-upgrade", "copy-uninstall":
            let command = (["brew", String(verb.dropFirst("copy-".count))] + target).joined(separator: " ")
            await host.copy(command, hud: "Copied \(command)")
        case "terminal-install", "terminal-upgrade", "terminal-uninstall":
            let brew = try Brew(path: brewPath)
            let command = [brew.executable.path, String(verb.dropFirst("terminal-".count))] + target
            try brew.openInTerminal(command.map(Brew.quoted).joined(separator: " "), folder: folder)
            _ = try? await host.request(.closePalette)
        case "copy":
            await host.copy(package.name, hud: "Copied \(package.name)")
        case "open":
            if let homepage = package.homepage { await host.open(homepage) }
        default:
            break
        }
    }

    // MARK: Drawing

    private var options: [ExtensionUI.Filter.Option] {
        var options: [ExtensionUI.Filter.Option] = [
            .init(id: Self.everything, title: "All"), .init(id: "formula", title: "Formulae"),
            .init(id: "cask", title: "Casks"),
        ]
        if screen == .installed {
            options.insert(.init(id: "yours", title: "Installed by You"), at: 1)
            options.append(.init(id: "dependency", title: "Dependencies"))
        }
        return options
    }

    private func passesFilter(_ package: Package) -> Bool {
        switch filter {
        case "yours": package.isDependency != true
        case "dependency": package.isDependency == true
        case "formula", "cask": package.kind.rawValue == filter
        default: true
        }
    }

    private func list(isLoading: Bool = false) async -> ExtensionUI.List {
        let candidates = packages.filter(passesFilter)
        let shown =
            screen == .search ? Package.search(candidates, for: query, limit: Self.resultLimit) : candidates
        var sections = await jobs.row
        for (kind, title) in [(Package.Kind.formula, "Formulae"), (.cask, "Casks")] {
            let members = shown.filter { $0.kind == kind && $0.isPinned != true }
            sections.append(.init(title: title, items: members.map(item)))
        }
        sections.append(.init(title: "Pinned", items: shown.filter { $0.isPinned == true }.map(item)))
        return .init(
            sections: sections.filter { !$0.items.isEmpty }, isLoading: isLoading, handlesSearch: screen == .search,
            searchPlaceholder: screen == .search ? "Search formulae and casks" : "Search \(screen.rawValue)",
            filter: .init(title: "Show", options: options),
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

    private func isInstalled(_ package: Package) -> Bool {
        screen != .search || installed.contains("\(package.kind.rawValue)/\(package.shortName)")
    }

    private func item(for package: Package) -> ExtensionUI.List.Item {
        var accessories: [ExtensionUI.List.Accessory] = []
        var image = ExtensionUI.Image.symbol(package.kind == .formula ? "terminal" : "macwindow")
        switch screen {
        case .search:
            if isInstalled(package) { accessories.append(.tag("Installed", color: .green)) }
            if let version = package.version { accessories.append(.text(version)) }
        case .installed:
            if package.isDependency == true { accessories.append(.tag("Dependency", color: .gray)) }
            if let version = package.installedVersion { accessories.append(.text(version)) }
        case .upgrades:
            accessories.append(.text("\(package.installedVersion ?? "?") → \(package.version ?? "?")"))
            if package.isPinned == true {
                image = .symbol("pin")
            } else {
                image = isSelected(package) ? .symbol("checkmark.circle.fill", tint: .green) : .symbol("circle")
            }
        }
        return .init(
            id: package.id, title: package.title, subtitle: package.summary, image: image,
            accessories: accessories, keywords: [package.name], actions: actions(for: package))
    }

    private func actions(for package: Package, inDetails: Bool = false) -> [ExtensionUI.Action] {
        func action(
            _ verb: String, _ title: String, _ shortcut: ExtensionUI.Shortcut? = nil,
            role: ExtensionUI.Action.Role? = nil
        ) -> ExtensionUI.Action {
            .init(id: "\(verb):\(package.id)", title: title, shortcut: shortcut, role: role)
        }
        let isInstalled = isInstalled(package)
        var actions: [ExtensionUI.Action] = []
        if !isInstalled {
            actions.append(action("install", "Install", .init(key: "i", modifiers: [.command])))
        }
        if screen == .upgrades {
            let count = packages.filter(isSelected).count
            if count > 0, !inDetails {
                actions.append(.init(id: "upgrade-selected", title: "Upgrade Selected (\(count))"))
            }
            if package.isPinned != true {
                if !inDetails {
                    actions.append(
                        action(
                            "select", isSelected(package) ? "Deselect" : "Select",
                            .init(key: "s", modifiers: [.command])))
                }
                actions.append(
                    action("upgrade", "Upgrade Only This", .init(key: "u", modifiers: [.command, .shift])))
            }
        }
        if !inDetails { actions.append(action("details", "Show Details", .init(key: "d", modifiers: [.command]))) }
        if isInstalled {
            actions.append(action("finder", "Show in Finder"))
            actions.append(
                package.isPinned == true
                    ? action("unpin", "Unpin", .init(key: "p", modifiers: [.command, .shift]))
                    : action("pin", "Pin", .init(key: "p", modifiers: [.command, .shift])))
        }
        if package.homepage?.scheme == "https" {
            actions.append(action("open", "Open Homepage", .init(key: "o", modifiers: [.command])))
        }
        actions.append(action("copy", "Copy Name", .init(key: "c", modifiers: [.command, .shift])))
        let command = isInstalled ? screen == .upgrades ? "upgrade" : "uninstall" : "install"
        actions += [
            action("copy-\(command)", "Copy \(command.capitalized) Command"),
            action("terminal-\(command)", "Run \(command.capitalized) in Terminal"),
        ]
        if isInstalled { actions.append(action("uninstall", "Uninstall", role: .destructive)) }
        if !inDetails {
            actions.append(
                .init(id: Self.retry, title: "Refresh", shortcut: .init(key: "r", modifiers: [.command])))
        }
        return actions
    }

    private func detail(of package: Package, _ info: BrewInfo?) -> ExtensionUI.Detail {
        let (formula, cask) = (info?.formulae.first, info?.casks.first)
        let caveats = formula?.caveats ?? cask?.caveats
        var metadata: [ExtensionUI.Detail.Metadata] = []
        if let homepage = package.homepage, homepage.scheme == "https" {
            metadata.append(.link(label: "Homepage", title: homepage.host() ?? homepage.absoluteString, url: homepage))
        }
        func add(_ label: String, _ value: String?) {
            if let value { metadata.append(.text(label: label, value: value)) }
        }
        add("Kind", package.kind == .formula ? "Formula" : "Cask")
        add("Tap", formula?.tap ?? cask?.tap)
        add("License", formula?.license)
        add("Version", package.version ?? info?.packages.first?.version)
        add("Installed", package.installedVersion ?? info?.packages.first?.installedVersion)
        if let dependencies = formula?.dependencies, !dependencies.isEmpty {
            metadata.append(
                .tags(
                    label: "Dependencies",
                    values: dependencies.map {
                        .init($0, color: installed.contains("formula/\($0)") ? .green : .gray)
                    }))
        }
        let summary = package.summary ?? info?.packages.first?.summary
        return .init(
            markdown: ["# \(package.title)", summary, caveats.map { "### Caveats\n\n\(Brew.fenced($0))" }]
                .compactMap(\.self).joined(separator: "\n\n"),
            isLoading: info == nil, actions: actions(for: package, inDetails: true), metadata: metadata)
    }
}
