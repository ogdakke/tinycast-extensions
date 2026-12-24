import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

actor LogoGrid: Command {
    private static let retry = "retry"
    private static let everything = "all"
    private static let pinnedID = "pinned"
    private static let recentID = "recent"
    private static let recentLimit = 12
    private static let columns = 6
    /// Points on each side of a logo, about a quarter of its tile.
    private static let inset = 27.0
    private static let day: TimeInterval = 86_400

    private let file: StoredFile<[Logo]>
    private let thumbnails: Thumbnails
    private var logos: [Logo] = []
    private var filter = everything
    private let folder: URL
    /// Ids, in the order they are shown.
    private let pinned: StoredFile<[Int]>
    private let recent: StoredFile<[Int]>
    /// Runs a package without installing it, such as `npx`.
    private let packageRunner: String

    init(dataFolder: URL, packageRunner: String) {
        folder = dataFolder
        self.packageRunner = packageRunner
        pinned = StoredFile("pinned.json", in: dataFolder)
        recent = StoredFile("recent.json", in: dataFolder)
        file = StoredFile("logos.json", in: dataFolder)
        thumbnails = Thumbnails(folder: dataFolder)
    }

    func show(on host: Host) async {
        if logos.isEmpty, let saved = file.load(newerThan: Self.day) { logos = saved }
        if logos.isEmpty {
            host.render(.grid(.init(sections: [], columns: Self.columns, isLoading: true)))
            do {
                logos = try JSONDecoder().decode(
                    [Logo].self, from: await Web.data(from: URL(string: "https://api.svgl.app")!))
                try? file.save(logos)
            } catch {
                // An old list beats none when svgl can't be reached.
                guard let saved = file.load() else {
                    return host.render(.failure("Couldn't load the logos", error, retry: Self.retry))
                }
                logos = saved
            }
        }
        host.render(.grid(grid()))
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        switch input {
        case .search(_, let filterID):
            guard let filterID, filterID != filter else { return }
            filter = filterID
            host.render(.grid(grid()))
        case .action(Self.retry):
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

    nonisolated func image(for key: String) async -> String? {
        guard let url = URL(string: key) else { return nil }
        return await thumbnails.path(for: url)
    }

    // MARK: Drawing

    private func grid() -> ExtensionUI.Grid {
        let categories = Set(logos.flatMap(\.categories)).sorted()
        let pins = pinned.load() ?? []
        let sections =
            [Self.pinnedID, Self.recentID].compactMap { section($0, pins) }
            + (filter == Self.everything ? categories : [filter]).compactMap { section($0, pins) }
        // Pinned and recent logos are sections of the whole list, and filters of their own.
        let shown = filter == Self.everything ? sections : sections.filter { $0.title == Self.title(of: filter) }
        let names = [Self.everything, Self.pinnedID, Self.recentID] + categories
        return .init(
            sections: shown,
            columns: Self.columns,
            searchPlaceholder: "Search \(logos.count) logos",
            filter: .init(title: "Category", options: names.map { .init(id: $0, title: Self.title(of: $0)) }),
            emptyState: .init(kind: .noMatches, title: "No matching logos"),
            layout: .init(inset: Self.inset))
    }

    private static func title(of filter: String) -> String {
        switch filter {
        case everything: "All"
        case pinnedID: "Pinned"
        case recentID: "Recently Used"
        default: filter
        }
    }

    /// `name` is a category, `pinnedID` or `recentID`.
    private func section(_ name: String, _ pins: [Int]) -> ExtensionUI.Grid.Section? {
        func logos(_ ids: [Int]) -> [Logo] { ids.compactMap { id in self.logos.first { $0.id == id } } }
        let members =
            switch name {
            case Self.pinnedID: logos(pins)
            case Self.recentID: logos(recent.load() ?? [])
            default: self.logos.filter { $0.categories.contains(name) }
            }
        guard !members.isEmpty else { return nil }
        return .init(
            title: Self.title(of: name), subtitle: String(members.count),
            items: members.map { logo in
                .init(
                    // A logo can be in several sections.
                    id: "\(name)/\(logo.id)",
                    image: .init(
                        .deferred(logo.route.light.absoluteString),
                        darkSource: logo.route.dark.map { .deferred($0.absoluteString) }, altText: logo.title),
                    title: logo.title, keywords: logo.categories,
                    actions: Self.actions(for: logo, pinnedAt: pins.firstIndex(of: logo.id), of: pins.count))
            })
    }

    /// Each action id is a verb, `light` or `dark`, and the logo's id.
    static func actions(for logo: Logo, pinnedAt place: Int?, of pinCount: Int) -> [ExtensionUI.Action] {
        func copies(
            _ verb: String, _ noun: String, _ artwork: Logo.Artwork, key: String? = nil, darkKey: String? = nil
        ) -> [ExtensionUI.Action] {
            let shortcut = key.map { ExtensionUI.Shortcut(key: $0, modifiers: [.command]) }
            guard artwork.dark != nil else {
                return [.init(id: "\(verb) light \(logo.id)", title: "Copy \(noun)", shortcut: shortcut)]
            }
            return [
                .init(id: "\(verb) light \(logo.id)", title: "Copy Light \(noun)", shortcut: shortcut),
                .init(
                    id: "\(verb) dark \(logo.id)", title: "Copy Dark \(noun)",
                    shortcut: darkKey.map { .init(key: $0, modifiers: [.command]) }
                        ?? key.map { .init(key: $0, modifiers: [.command, .shift]) }),
            ]
        }
        func action(_ verb: String, _ title: String, _ shortcut: ExtensionUI.Shortcut? = nil) -> ExtensionUI.Action {
            .init(id: "\(verb) light \(logo.id)", title: title, shortcut: shortcut)
        }
        let keys = [Component.tsx: "t", .jsx: "j"]
        var actions = copies("svg", "SVG", logo.route, key: "l", darkKey: "d")
        actions += copies("file", "SVG File", logo.route)
        if let wordmark = logo.wordmark { actions += copies("wordmark", "Wordmark SVG", wordmark) }
        actions.append(action("shadcn", "Copy shadcn/ui Install Command"))
        for component in [Component.tsx, .jsx] {
            actions += copies(component.rawValue, component.title, logo.route, key: keys[component])
        }
        actions.append(
            .submenu(
                "Copy Other Component", id: "components",
                actions: Component.allCases.filter { keys[$0] == nil }.flatMap {
                    copies($0.rawValue, $0.title, logo.route)
                }))
        actions += copies("link", "Link to SVG", logo.route)
        if let wordmark = logo.wordmark { actions += copies("wordmark-link", "Link to Wordmark", wordmark) }
        if let place {
            actions.append(action("unpin", "Unpin", .init(key: "p", modifiers: [.command, .shift])))
            if place > 0 { actions.append(action("up", "Move Up in Pinned")) }
            if place < pinCount - 1 { actions.append(action("down", "Move Down in Pinned")) }
        } else {
            actions.append(action("pin", "Pin", .init(key: "p", modifiers: [.command, .shift])))
        }
        actions += [
            action("title", "Copy Title"),
            action("open", "Open SVG in Browser", .init(key: "o", modifiers: [.command])),
        ]
        if logo.url?.scheme == "https" { actions.append(action("website", "Visit Website")) }
        if logo.brandURL?.scheme == "https" {
            actions.append(action("brand", "Visit Brand Website", .init(key: "b", modifiers: [.command])))
        }
        actions.append(
            action("category", "Show Category on svgl", .init(key: "s", modifiers: [.command])))
        return actions
    }

    // MARK: Actions

    private func perform(_ action: String, on host: Host) async throws {
        let parts = action.split(separator: " ").map(String.init)
        guard parts.count == 3, let logo = logos.first(where: { String($0.id) == parts[2] }) else { return }
        func file(of artwork: Logo.Artwork?) throws -> URL {
            guard let artwork else { throw Problem("This logo has no wordmark.") }
            return parts[1] == "dark" ? artwork.dark ?? artwork.light : artwork.light
        }
        let route = try file(of: logo.route)
        switch parts[0] {
        case "pin", "unpin", "up", "down":
            try pinned.save(Self.moving(logo.id, parts[0], in: pinned.load() ?? []))
            host.render(.grid(grid()))
        case "svg":
            await host.copy(try await svg(at: route), hud: "Copied SVG")
        case "file":
            // Its name is what Finder shows after a paste.
            let name = route.lastPathComponent
            guard name.wholeMatch(of: /[A-Za-z0-9_][A-Za-z0-9._-]*/) != nil else {
                throw Problem("This logo's file has an unusual name.")
            }
            try Data(try await svg(at: route).utf8).write(to: folder.appending(path: name), options: .atomic)
            try await host.request(.copyFile(stagedName: name))
            await host.close(hud: "Copied \(name)")
        case "wordmark":
            await host.copy(try await svg(at: file(of: logo.wordmark)), hud: "Copied wordmark SVG")
        case "shadcn":
            let command = "\(packageRunner) shadcn@latest add @svgl/\(logo.shadcnName)"
            await host.copy(command, hud: "Copied \(command)")
        case "link":
            await host.copy(route.absoluteString, hud: "Copied link")
        case "wordmark-link":
            await host.copy(try file(of: logo.wordmark).absoluteString, hud: "Copied link")
        case "title":
            await host.copy(logo.title, hud: "Copied \(logo.title)")
        case "open":
            await host.open(route)
        case "website":
            if let url = logo.url { await host.open(url) }
        case "brand":
            if let url = logo.brandURL { await host.open(url) }
        case "category":
            let category = logo.categories.contains(filter) ? filter : logo.categories.first ?? ""
            await host.open(URL(string: "https://svgl.app/directory")!.appending(path: category.lowercased()))
        case let name:
            guard let component = Component(rawValue: name) else { return }
            await host.copy(
                try await component.code(for: svg(at: route), name: logo.title), hud: "Copied \(component.title)")
        }
        if !["pin", "unpin", "up", "down"].contains(parts[0]) {
            let others = (recent.load() ?? []).filter { $0 != logo.id }
            try recent.save(Array(([logo.id] + others).prefix(Self.recentLimit)))
        }
    }

    static func moving(_ id: Int, _ verb: String, in ids: [Int]) -> [Int] {
        var ids = ids
        guard let place = ids.firstIndex(of: id) else { return verb == "pin" ? ids + [id] : ids }
        switch verb {
        case "unpin": ids.remove(at: place)
        case "up" where place > 0: ids.swapAt(place, place - 1)
        case "down" where place < ids.count - 1: ids.swapAt(place, place + 1)
        default: break
        }
        return ids
    }

    private func svg(at url: URL) async throws -> String {
        Component.prefixingIDs(in: String(decoding: try await Web.data(from: url), as: UTF8.self), from: url)
    }
}
