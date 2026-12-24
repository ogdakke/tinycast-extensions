import ExtensionKit

/// Favorite and recent colors in the menu bar.
struct ColorMenu: Command {
    private static let limit = 9

    let history: StoredFile<[Color]>
    let favorites: StoredFile<[Color]>
    let copying: CopyStyle

    func show(on host: Host) async {
        let starred = favorites.load() ?? []
        let recent = (history.load() ?? []).filter { !starred.contains($0) }
        let sections = [("Favorites", starred), ("Recent Colors", recent)].filter { !$0.1.isEmpty }
        host.render(
            .menuBar(
                .init(
                    image: .symbol("eyedropper"), tooltip: "Picked colors",
                    sections: sections.isEmpty
                        ? [.init(items: [.label("No colors yet")])]
                        : sections.map { title, colors in
                            .init(
                                title: title,
                                items: colors.prefix(Self.limit).map { color in
                                    .init(
                                        title: color.text(as: copying.format), image: color.image,
                                        kind: .action(
                                            id: "\(copying.format.rawValue):\(color.hex)", shortcut: nil,
                                            alternate: nil, isChecked: false))
                                })
                        })))
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        if case .action(let action) = input { _ = try? await copying.perform(action, on: host) }
        await show(on: host)
    }
}
