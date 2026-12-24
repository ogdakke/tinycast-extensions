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

        var url: URL? { Article.url(of: path) }
    }

    let documents: [Document]
}

/// Lists the results. A page to read is on a screen named by its path.
actor DocsSearch: Command {
    private static let retry = "retry"
    private static let languages = [
        ("en-US", "English"), ("es", "Español"), ("fr", "Français"), ("ja", "日本語"), ("ko", "한국어"),
        ("pt-BR", "Português"), ("ru", "Русский"), ("zh-CN", "简体中文"), ("zh-TW", "繁體中文"),
    ]

    private let opensBrowser: Bool
    private let languageFile: StoredFile<String>
    private var language: String
    private var query = ""
    private var documents: [SearchResponse.Document] = []
    private var search: Task<Void, Never>?

    init(opensBrowser: Bool, language file: StoredFile<String>) {
        self.opensBrowser = opensBrowser
        languageFile = file
        language = file.load() ?? "en-US"
    }

    func show(on host: Host) async {
        if let path = host.screen {
            await showArticle(at: path, on: host)
        } else {
            render(on: host)
        }
    }

    private func showArticle(at path: String, on host: Host) async {
        let actions = [
            ExtensionUI.Action(id: "open:\(path)", title: "Open in Browser"),
            .init(id: "link:\(path)", title: "Copy Link", shortcut: .init(key: "l", modifiers: [.command])),
        ]
        host.render(.detail(.init(markdown: "", isLoading: true, actions: actions)))
        do {
            guard let source = Article.source(of: path) else { throw Problem("This page can only be read in a browser.") }
            let text = String(decoding: try await Web.data(from: source), as: UTF8.self)
            // Escape may have left this screen while the page loaded.
            guard host.screen == path else { return }
            host.render(.detail(.init(markdown: Article.markdown(from: text, at: path), actions: actions)))
        } catch {
            guard host.screen == path else { return }
            host.render(.detail(.init(markdown: "### Couldn't load this page\n\n\(explain(error))", actions: actions)))
        }
    }

    func preview(of item: String) async throws -> ExtensionUI.Detail? {
        guard let document = documents.first(where: { $0.path == item }), let url = document.url else { return nil }
        // Guides have no support data, and the summary is worth showing without it.
        let page = try? await Web.data(from: url.appending(path: "index.json"))
        let support = page.flatMap { try? JSONDecoder().decode(Support.Page.self, from: $0) }?.doc.baseline
        return .init(markdown: "### \(document.title)\n\n\(document.summary)", metadata: support?.metadata)
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        switch input {
        case .search(let text, let filterID):
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let chosen = filterID ?? language
            guard host.screen == nil, text != query || chosen != language else { return }
            query = text
            if chosen != language {
                language = chosen
                try? languageFile.save(chosen)
            }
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
        let (query, language) = (query, language)
        search = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            do {
                let data = try await Web.data(from: Self.url(for: query, language: language))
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

    static func url(for query: String, language: String) -> URL {
        URL(string: "https://developer.mozilla.org/api/v1/search")!.appending(queryItems: [
            .init(name: "q", value: query), .init(name: "locale", value: language),
        ])
    }

    private func render(on host: Host, isLoading: Bool = false, failure: (any Error)? = nil) {
        // A search can end after the user opened one of its earlier results.
        guard host.screen == nil else { return }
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
                    sections: documents.isEmpty ? [] : [.init(items: documents.map(item))],
                    isLoading: isLoading, handlesSearch: true, searchPlaceholder: "Search MDN Web Docs",
                    filter: .init(
                        title: "Language", options: Self.languages.map { .init(id: $0.0, title: $0.1) }),
                    emptyState: emptyState, showsPreview: true, controls: .init(initialFilterID: language))))
    }

    private func item(for document: SearchResponse.Document) -> ExtensionUI.List.Item {
        let read = ExtensionUI.Action(id: "read:\(document.path)", title: "Read")
        let open = ExtensionUI.Action(id: "open:\(document.path)", title: "Open in Browser")
        return .init(
            id: document.path, title: document.title, image: .symbol("doc.text"),
            actions: (opensBrowser ? [open, read] : [read, open]) + [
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
        case "read":
            do { try await host.push(document.path) } catch { await host.showHUD(explain(error)) }
        case "open": await host.open(url)
        case "link": await host.copy(url.absoluteString, hud: "Copied link")
        case "markdown": await host.copy("[\(document.title)](\(url.absoluteString))", hud: "Copied link")
        default: break
        }
    }
}
