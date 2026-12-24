import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

actor LogoGrid: Command {
    private static let retry = "retry"
    private static let everything = "all"
    private static let columns = 6
    /// Points on each side of a logo, about a quarter of its tile.
    private static let inset = 27.0
    private static let day: TimeInterval = 86_400

    private let file: StoredFile<[Logo]>
    private let thumbnails: Thumbnails
    private var logos: [Logo] = []
    private var category = everything

    init(dataFolder: URL) {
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
            guard let filterID, filterID != category else { return }
            category = filterID
            host.render(.grid(grid()))
        case .action(Self.retry):
            await show(on: host)
        case .action(let action):
            await perform(action, on: host)
        default:
            break
        }
    }

    nonisolated func image(for key: String) async -> String? {
        guard let url = URL(string: key) else { return nil }
        return await thumbnails.path(for: url)
    }

    private func grid() -> ExtensionUI.Grid {
        let shown = category == Self.everything ? logos : logos.filter { $0.categories.contains(category) }
        let names = Set(logos.flatMap(\.categories)).sorted()
        return .init(
            sections: [.init(items: shown.map(Self.item))],
            columns: Self.columns,
            searchPlaceholder: "Search \(shown.count) logos",
            filter: .init(
                title: "Category",
                options: [.init(id: Self.everything, title: "All Categories")]
                    + names.map { .init(id: $0, title: $0) }),
            emptyState: .init(kind: .noMatches, title: "No matching logos"),
            layout: .init(inset: Self.inset))
    }

    private static func item(for logo: Logo) -> ExtensionUI.Grid.Item {
        .init(
            id: String(logo.id),
            image: .init(
                .deferred(logo.route.light.absoluteString),
                darkSource: logo.route.dark.map { .deferred($0.absoluteString) }, altText: logo.title),
            title: logo.title,
            keywords: logo.categories,
            actions: actions(for: logo))
    }

    /// Each action id is a verb, a space and the URL it works on.
    static func actions(for logo: Logo) -> [ExtensionUI.Action] {
        func copies(_ artwork: Logo.Artwork, _ noun: String) -> [ExtensionUI.Action] {
            guard let dark = artwork.dark else {
                return [.init(id: "svg \(artwork.light.absoluteString)", title: "Copy \(noun)")]
            }
            return [
                .init(id: "svg \(artwork.light.absoluteString)", title: "Copy \(noun) for Light Backgrounds"),
                .init(id: "svg \(dark.absoluteString)", title: "Copy \(noun) for Dark Backgrounds"),
            ]
        }
        var actions = copies(logo.route, "SVG")
        if let wordmark = logo.wordmark { actions += copies(wordmark, "Wordmark SVG") }
        actions.append(
            .init(
                id: "react \(logo.route.light.absoluteString)", title: "Copy React Component",
                shortcut: .init(key: "r", modifiers: [.command])))
        actions.append(
            .init(
                id: "link \(logo.route.light.absoluteString)", title: "Copy Link to SVG",
                shortcut: .init(key: "l", modifiers: [.command])))
        if let url = logo.url, url.scheme == "https" {
            actions.append(
                .init(
                    id: "open \(url.absoluteString)", title: "Open Website",
                    shortcut: .init(key: "o", modifiers: [.command])))
        }
        return actions
    }

    private func perform(_ action: String, on host: Host) async {
        let parts = action.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2, let url = URL(string: parts[1]) else { return }
        switch parts[0] {
        case "svg": await copyText(at: url, hud: "Copied SVG", on: host)
        case "react": await copyText(at: Logo.component(of: url), hud: "Copied React component", on: host)
        case "link": await host.copy(url.absoluteString, hud: "Copied link")
        case "open": await host.open(url)
        default: break
        }
    }

    private func copyText(at url: URL, hud: String, on host: Host) async {
        do {
            let text = String(decoding: try await Web.data(from: url), as: UTF8.self)
            await host.copy(text, hud: hud)
        } catch {
            await host.showHUD(explain(error))
        }
    }
}
