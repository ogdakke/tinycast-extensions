import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

struct SearchResponse: Decodable {
    struct Document: Decodable {
        let title: String
        let summary: String
        let path: String

        private enum CodingKeys: String, CodingKey {
            case title, summary
            case path = "mdn_url"
        }

        var url: URL? { URL(string: "https://developer.mozilla.org\(path)") }
    }

    let documents: [Document]
}

actor DocsSearch: Command {
    private static let retry = "retry"

    private var query = ""
    private var documents: [SearchResponse.Document] = []
    private var search: Task<Void, Never>?

    func show(on host: Host) async {
        render(on: host)
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        switch input {
        case .search(let text, _):
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text != query else { return }
            query = text
            startSearch(on: host)
        case .action(Self.retry):
            startSearch(on: host)
        case .action(let action):
            await perform(action, on: host)
        default:
            break
        }
    }

    /// Runs beside later messages, so the next key press can replace it.
    private func startSearch(on host: Host) {
        search?.cancel()
        guard !query.isEmpty else {
            documents = []
            return render(on: host)
        }
        render(on: host, isLoading: true)
        let query = query
        search = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            do {
                let data = try await Web.data(from: Self.url(for: query))
                let found = try JSONDecoder().decode(SearchResponse.self, from: data).documents
                guard !Task.isCancelled else { return }
                documents = found
                render(on: host)
            } catch {
                guard !Task.isCancelled else { return }
                documents = []
                render(on: host, failure: error)
            }
        }
    }

    static func url(for query: String) -> URL {
        URL(string: "https://developer.mozilla.org/api/v1/search")!.appending(queryItems: [
            .init(name: "q", value: query), .init(name: "locale", value: "en-US"),
        ])
    }

    private func render(on host: Host, isLoading: Bool = false, failure: (any Error)? = nil) {
        let emptyState: ExtensionUI.EmptyState? =
            if let failure {
                .init(
                    kind: .failure, title: "Couldn't search MDN", message: explain(failure),
                    action: .init(id: Self.retry, title: "Try Again"))
            } else if query.isEmpty {
                .init(kind: .noData, title: "Type to search MDN")
            } else if isLoading {
                nil
            } else {
                .init(kind: .noMatches, title: "No results for “\(query)”")
            }
        host.render(
            .list(
                .init(
                    sections: documents.isEmpty ? [] : [.init(items: documents.map(Self.item))],
                    isLoading: isLoading, handlesSearch: true, searchPlaceholder: "Search MDN Web Docs",
                    emptyState: emptyState)))
    }

    private static func item(for document: SearchResponse.Document) -> ExtensionUI.List.Item {
        .init(
            id: document.path, title: document.title,
            subtitle: document.summary.split(whereSeparator: \.isWhitespace).joined(separator: " "),
            image: .symbol("doc.text"),
            actions: [
                .init(id: "open:\(document.path)", title: "Open in Browser"),
                .init(
                    id: "link:\(document.path)", title: "Copy Link",
                    shortcut: .init(key: "l", modifiers: [.command])),
                .init(
                    id: "markdown:\(document.path)", title: "Copy Markdown Link",
                    shortcut: .init(key: "l", modifiers: [.command, .shift])),
            ])
    }

    private func perform(_ action: String, on host: Host) async {
        let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let document = documents.first(where: { $0.path == parts[1] }),
            let url = document.url
        else { return }
        switch parts[0] {
        case "open": await host.open(url)
        case "link": await host.copy(url.absoluteString, hud: "Copied link")
        case "markdown": await host.copy("[\(document.title)](\(url.absoluteString))", hud: "Copied link")
        default: break
        }
    }
}
