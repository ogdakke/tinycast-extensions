import ExtensionKit

struct ColorHistory: Command {
    private static let limit = 100

    let file: StoredFile<[Color]>
    let format: Color.Format

    /// The newest first, each color once.
    static func adding(_ color: Color, to colors: [Color]) -> [Color] {
        Array(([color] + colors.filter { $0 != color }).prefix(limit))
    }

    func show(on host: Host) async {
        let items = (file.load() ?? []).map { color in
            ExtensionUI.List.Item(
                id: color.hex, title: color.text(as: format),
                image: color.image,
                keywords: Color.Format.allCases.map { color.text(as: $0) },
                actions: color.copyActions(first: format) + [
                    .init(id: "remove:\(color.hex)", title: "Remove", role: .destructive),
                    .init(id: "clear", title: "Remove All", role: .destructive),
                ])
        }
        host.render(
            .list(
                .init(
                    sections: items.isEmpty ? [] : [.init(items: items)],
                    searchPlaceholder: "Search picked colors",
                    emptyState: .init(
                        kind: items.isEmpty ? .noData : .noMatches,
                        title: items.isEmpty ? "No colors yet" : "No matching colors",
                        message: items.isEmpty ? "Run Pick Color to add one." : nil))))
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        guard case .action(let action) = input else { return }
        let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2, let color = Color(hex: parts[1]) {
            if let format = Color.Format(rawValue: parts[0]) {
                let text = color.text(as: format)
                return await host.copy(text, hud: "Copied \(text)")
            }
            await save((file.load() ?? []).filter { $0 != color }, on: host)
        } else if action == "clear" {
            let confirmed = try? await host.request(
                .confirm(
                    title: "Remove all colors?", message: "This empties your picked colors.",
                    destructiveLabel: "Remove All"))
            guard confirmed == .bool(true) else { return }
            await save([], on: host)
        }
    }

    private func save(_ colors: [Color], on host: Host) async {
        do {
            try file.save(colors)
        } catch {
            await host.showHUD(explain(error))
        }
        await show(on: host)
    }
}

extension Color {
    var image: ExtensionUI.Image { .symbol("circle.fill", tint: .init(red: red, green: green, blue: blue)) }

    /// One per format. The id is the format, a colon and the hex value.
    func copyActions(first format: Format) -> [ExtensionUI.Action] {
        ([format] + Format.allCases.filter { $0 != format }).map {
            .init(id: "\($0.rawValue):\(hex)", title: "Copy \($0.title)")
        }
    }
}
