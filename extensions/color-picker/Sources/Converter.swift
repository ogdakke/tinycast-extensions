import ExtensionKit

/// Shows the color written in the search field in every format.
actor Converter: Command {
    private let copying: CopyStyle
    private var text: String

    init(text: String, copying: CopyStyle) {
        self.text = text
        self.copying = copying
    }

    func show(on host: Host) async {
        let color = Color(text: text)
        let items = color.map { color in
            Color.Format.allCases.map { format in
                ExtensionUI.List.Item(
                    id: format.rawValue, title: color.text(as: format), subtitle: format.title, image: color.image,
                    actions: CopyStyle(format: format, pastes: copying.pastes).actions(for: color))
            }
        }
        host.render(
            .list(
                .init(
                    sections: items.map { [.init(items: $0)] } ?? [], handlesSearch: true,
                    searchPlaceholder: text.isEmpty ? "#FF6363, rgb(255 99 99) or hsl(0 100% 69%)" : text,
                    emptyState: .init(
                        kind: text.isEmpty ? .noData : .noMatches,
                        title: text.isEmpty ? "Type a color" : "That isn't a hex, rgb() or hsl() color"))))
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        switch input {
        case .search(let query, _):
            // The field starts empty, which must not discard the text typed in the launcher.
            guard !query.isEmpty, query != text else { return }
            text = query
            await show(on: host)
        case .action(let action):
            do {
                _ = try await copying.perform(action, on: host)
            } catch {
                await host.showHUD(explain(error))
            }
        default: break
        }
    }
}
