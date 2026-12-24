import AppKit
import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host

/// The picked colors as swatches, favorites first.
struct ColorHistory: Command {
    private static let limit = 100

    let picker: Picker
    let favorites: StoredFile<[Color]>
    let dataFolder: URL
    let copying: CopyStyle

    /// The newest first, each color once.
    static func adding(_ color: Color, to colors: [Color]) -> [Color] {
        Array(([color] + colors.filter { $0 != color }).prefix(limit))
    }

    func show(on host: Host) async {
        let starred = favorites.load() ?? []
        let others = (picker.history.load() ?? []).filter { !starred.contains($0) }
        let sections = [("Favorites", starred), ("History", others)].filter { !$0.1.isEmpty }
        let isEmpty = sections.isEmpty
        host.render(
            .grid(
                .init(
                    sections: sections.map { title, colors in
                        .init(title: title, items: colors.map { item(for: $0, isFavorite: title == "Favorites") })
                    },
                    columns: 5,
                    searchPlaceholder: "Search picked colors",
                    emptyState: .init(
                        kind: isEmpty ? .noData : .noMatches,
                        title: isEmpty ? "No colors yet" : "No matching colors",
                        action: isEmpty ? Self.pick : nil),
                    layout: .init(aspectRatio: 1.5, contentMode: .fill))))
    }

    private static let pick = ExtensionUI.Action(
        id: "pick", title: "Pick Color", shortcut: .init(key: "n", modifiers: [.command]))

    private func item(for color: Color, isFavorite: Bool) -> ExtensionUI.Grid.Item {
        .init(
            id: color.hex, image: .init(.deferred(color.hex), altText: color.hex),
            title: color.text(as: copying.format),
            keywords: Color.Format.allCases.map { color.text(as: $0) },
            actions: copying.actions(for: color) + [
                .init(
                    id: "star:\(color.hex)", title: isFavorite ? "Remove from Favorites" : "Add to Favorites",
                    shortcut: .init(key: "f", modifiers: [.command, .shift])),
                Self.pick,
                .init(id: "remove:\(color.hex)", title: "Remove", role: .destructive),
                .init(id: "clear", title: "Remove All but Favorites", role: .destructive),
            ])
    }

    func image(for key: String) async -> String? {
        guard let color = Color(hex: key) else { return nil }
        let name = "swatch-\(key.dropFirst()).png"
        let file = dataFolder.appending(path: name)
        if FileManager.default.fileExists(atPath: file.path) { return name }
        guard let png = color.swatch, (try? png.write(to: file, options: .atomic)) != nil else { return nil }
        return name
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        guard case .action(let action) = input else { return }
        do {
            if try await copying.perform(action, on: host) { return }
            let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
            let starred = favorites.load() ?? []
            let history = picker.history.load() ?? []
            if parts.count == 2, let color = Color(hex: parts[1]) {
                if parts[0] == "star", starred.contains(color) {
                    try favorites.save(starred.filter { $0 != color })
                    // It goes back among the others, even if it had dropped out of them.
                    try picker.history.save(Self.adding(color, to: history))
                } else if parts[0] == "star" {
                    try favorites.save(starred + [color])
                } else {
                    try favorites.save(starred.filter { $0 != color })
                    try picker.history.save(history.filter { $0 != color })
                }
            } else if action == "pick" {
                if let text = try await picker.pick(on: host) { await host.showHUD("Copied \(text)") }
            } else if action == "clear" {
                let confirmed = try await host.request(
                    .confirm(
                        title: "Remove all colors?", message: "Your favorites stay.",
                        destructiveLabel: "Remove All"))
                guard confirmed == .bool(true) else { return }
                try picker.history.save([])
            }
        } catch {
            await host.showHUD(explain(error))
        }
        await show(on: host)
    }
}

/// How the settings say to hand over a color.
struct CopyStyle: Sendable {
    let format: Color.Format
    let pastes: Bool

    /// Each id is a format or `paste`, a colon and the hex value.
    func actions(for color: Color) -> [ExtensionUI.Action] {
        let copy = ExtensionUI.Action(id: "\(format.rawValue):\(color.hex)", title: "Copy \(format.title)")
        let paste = ExtensionUI.Action(id: "paste:\(color.hex)", title: "Paste to Active App")
        let formats = Color.Format.allCases.map {
            ExtensionUI.Action(id: "\($0.rawValue):\(color.hex)", title: "\($0.title): \(color.text(as: $0))")
        }
        return (pastes ? [paste, copy] : [copy, paste])
            + [.submenu("Copy As", id: "copy-as", actions: formats)]
    }

    /// Whether the action was one of these.
    func perform(_ action: String, on host: Host) async throws -> Bool {
        let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let color = Color(hex: parts[1]) else { return false }
        if let format = Color.Format(rawValue: parts[0]) {
            let text = color.text(as: format)
            await host.copy(text, hud: "Copied \(text)")
        } else if parts[0] == "paste" {
            try await host.request(.paste(text: color.text(as: format)))
        } else {
            return false
        }
        return true
    }
}

extension Color {
    var image: ExtensionUI.Image { .symbol("circle.fill", tint: .init(red: red, green: green, blue: blue)) }

    /// A one-color PNG.
    var swatch: Data? {
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 12, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        for x in 0..<12 {
            for y in 0..<8 {
                var pixel = [Int(red), Int(green), Int(blue), 255]
                bitmap.setPixel(&pixel, atX: x, y: y)
            }
        }
        return bitmap.representation(using: .png, properties: [:])
    }
}
