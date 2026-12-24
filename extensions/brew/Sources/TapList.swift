import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

/// One entry of `brew tap-info --json=v1`.
struct Tap: Decodable, Equatable {
    let name: String
    let installed: Bool
    let official: Bool
    /// Missing before Homebrew 7, which asks before it runs code from a new tap.
    let trusted: Bool?
    /// Full names, such as `user/repo/formula`.
    let formulaNames: [String]
    let caskTokens: [String]
    let remote: String?

    private enum CodingKeys: String, CodingKey {
        case name, installed, official, trusted, remote
        case formulaNames = "formula_names"
        case caskTokens = "cask_tokens"
    }

    static func isName(_ text: String) -> Bool {
        text.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9_.-]*\/[A-Za-z0-9][A-Za-z0-9_.-]*/) != nil
    }
}

/// Lists the taps. A tap's packages are on a screen of its name, and adding one on a screen named `add`.
actor TapList: Command {
    private static let refresh = "refresh"
    private static let add = "add"

    private let brewPath: String?
    private let jobs: JobScreen
    private var taps: [Tap] = []

    init(brewPath: String?, jobs: JobScreen) {
        self.brewPath = brewPath
        self.jobs = jobs
    }

    func show(on host: Host) async {
        if await jobs.show(on: host) { return }
        if host.screen == Self.add { return host.render(.form(Self.form)) }
        if let tap = taps.first(where: { $0.name == host.screen }) {
            return host.render(.list(Self.packages(of: tap)))
        }
        host.render(.list(.init(sections: [], isLoading: true, searchPlaceholder: "Search taps")))
        do {
            let data = try await Brew(path: brewPath).output(of: ["tap-info", "--json=v1", "--installed"])
            // Homebrew's own taps are in there too, though they only exist as an API.
            taps = try JSONDecoder().decode([Tap].self, from: data).filter(\.installed)
            host.render(.list(await list()))
        } catch {
            host.render(.failure("Couldn't list the taps", error, retry: Self.refresh))
        }
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        guard case .action(let action) = input else { return }
        do {
            if try await jobs.handle(action, on: host) { return }
            if action == Self.add { return try await host.push(Self.add) }
            let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return await show(on: host) }
            try await perform(parts[0], parts[1], on: host)
        } catch {
            await host.showHUD(explain(error))
        }
    }

    private func perform(_ verb: String, _ name: String, on host: Host) async throws {
        switch verb {
        case "formula", "cask":
            try await jobs.start("Installing \(name)", ["install", "--\(verb)", name], on: host)
        case "show":
            try await host.push(name)
        case "copy":
            await host.copy(name, hud: "Copied \(name)")
        case "open":
            if let url = taps.first(where: { $0.name == name })?.remote.flatMap(URL.init) { await host.open(url) }
        case "trust":
            guard
                try await confirm(
                    "Trust \(name)?", "Homebrew will run code from this tap, including what its owner adds later.",
                    "Trust", on: host)
            else { return }
            try await Brew(path: brewPath).run(["trust", "--tap", name])
            await show(on: host)
        case "untrust":
            try await Brew(path: brewPath).run(["untrust", "--tap", name])
            await show(on: host)
        case "remove":
            guard
                try await confirm(
                    "Remove \(name)?", "Homebrew refuses while packages from this tap are installed.",
                    "Remove", on: host)
            else { return }
            try await jobs.start("Removing \(name)", ["untap", name], on: host)
        default:
            break
        }
    }

    private func confirm(_ title: String, _ message: String, _ label: String, on host: Host) async throws -> Bool {
        try await host.request(.confirm(title: title, message: message, destructiveLabel: label)) == .bool(true)
    }

    func submit(
        _ action: String, _ values: [String: ExtensionUI.Form.Value], on host: Host
    ) async throws {
        let (name, url) = try Self.newTap(from: values)
        try await jobs.start("Adding \(name)", ["tap", name] + (url.map { [$0] } ?? []), on: host, replacing: true)
    }

    static func newTap(from values: [String: ExtensionUI.Form.Value]) throws -> (name: String, url: String?) {
        func text(_ id: String) -> String {
            guard case .text(let text)? = values[id] else { return "" }
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let name = text("name")
        let url = text("url")
        guard Tap.isName(name) else {
            throw ExtensionUI.Form.Rejection(fieldErrors: ["name": "Write it as user/repo."])
        }
        guard url.isEmpty || (url.hasPrefix("https://") && URL(string: url)?.host() != nil) else {
            throw ExtensionUI.Form.Rejection(fieldErrors: ["url": "Use an https address."])
        }
        return (name, url.isEmpty ? nil : url)
    }

    // MARK: Drawing

    private static let form = ExtensionUI.Form(
        fields: [
            .init(id: "name", title: "Tap", kind: .text(value: "", placeholder: "user/repo")),
            .init(
                id: "url", title: "Git URL", kind: .text(value: "", placeholder: "Optional"),
                description: "Only for a tap that isn't at github.com/user/homebrew-repo."),
        ],
        actions: [.init(id: "add", title: "Add Tap")])

    private func list() async -> ExtensionUI.List {
        let add = ExtensionUI.Action(
            id: Self.add, title: "Add Tap", shortcut: .init(key: "n", modifiers: [.command]))
        let items = taps.map { tap in
            var actions: [ExtensionUI.Action] = [.init(id: "show:\(tap.name)", title: "Show Packages"), add]
            if let trusted = tap.trusted, !tap.official {
                actions.append(
                    trusted
                        ? .init(id: "untrust:\(tap.name)", title: "Stop Trusting")
                        : .init(id: "trust:\(tap.name)", title: "Trust"))
            }
            if tap.remote?.hasPrefix("https://") == true {
                actions.append(.init(id: "open:\(tap.name)", title: "Open Repository"))
            }
            actions.append(.init(id: "copy:\(tap.name)", title: "Copy Name"))
            actions.append(.init(id: "remove:\(tap.name)", title: "Remove", role: .destructive))
            return ExtensionUI.List.Item(
                id: tap.name, title: tap.name,
                subtitle: "Formulae: \(tap.formulaNames.count), casks: \(tap.caskTokens.count)",
                image: .symbol("spigot"),
                accessories: tap.official
                    ? [.tag("Official", color: .blue)]
                    : tap.trusted.map {
                        [$0 ? .tag("Trusted", color: .green) : .tag("Not trusted", color: .orange)]
                    },
                actions: actions)
        }
        return .init(
            sections: await jobs.row + (items.isEmpty ? [] : [.init(items: items)]),
            searchPlaceholder: "Search taps",
            emptyState: .init(
                kind: items.isEmpty ? .noData : .noMatches,
                title: items.isEmpty ? "No taps yet" : "No matching taps", action: add))
    }

    private static func packages(of tap: Tap) -> ExtensionUI.List {
        func section(_ title: String, _ kind: String, _ names: [String]) -> ExtensionUI.List.Section {
            .init(
                title: title,
                items: names.map { name in
                    .init(
                        id: "\(kind):\(name)", title: String(name.split(separator: "/").last ?? ""),
                        image: .symbol(kind == "formula" ? "terminal" : "macwindow"),
                        actions: [
                            .init(id: "\(kind):\(name)", title: "Install"),
                            .init(id: "copy:\(name)", title: "Copy Name"),
                        ])
                })
        }
        return .init(
            sections: [
                section("Formulae", "formula", tap.formulaNames), section("Casks", "cask", tap.caskTokens),
            ].filter { !$0.items.isEmpty },
            searchPlaceholder: "Search \(tap.name)",
            emptyState: .init(kind: .noMatches, title: "No matching packages"))
    }
}
