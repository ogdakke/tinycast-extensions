import ExtensionKit
import FoundationModels

/// Colors for a prompt, from the language model on this Mac.
actor PaletteGenerator: Command {
    private static let again = "again"
    private static let copyAll = "all"

    private let prompt: String
    private let history: StoredFile<[Color]>
    private let format: Color.Format
    private var swatches: [(name: String, color: Color)] = []

    init(prompt: String, history: StoredFile<[Color]>, format: Color.Format) {
        self.prompt = prompt
        self.history = history
        self.format = format
    }

    func show(on host: Host) async {
        host.render(.list(.init(sections: [], isLoading: true, searchPlaceholder: prompt)))
        do {
            swatches = try await Self.swatches(for: prompt)
            host.render(.list(list()))
        } catch {
            host.render(.failure("Couldn't generate colors", error, retry: Self.again))
        }
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        guard case .action(let action) = input else { return }
        if action == Self.again { return await show(on: host) }
        let chosen = action == Self.copyAll ? swatches.map(\.color) : [Color(hex: String(action.suffix(7)))].compactMap(\.self)
        let format = Color.Format(rawValue: String(action.prefix { $0 != ":" })) ?? format
        guard let first = chosen.first else { return }
        // Reversed, so the first color ends up first.
        try? history.save(chosen.reversed().reduce(history.load() ?? []) { ColorHistory.adding($1, to: $0) })
        await host.copy(
            chosen.map { $0.text(as: format) }.joined(separator: "\n"),
            hud: chosen.count == 1 ? "Copied \(first.text(as: format))" : "Copied \(chosen.count) colors")
    }

    private func list() -> ExtensionUI.List {
        .init(
            sections: [
                .init(
                    items: swatches.enumerated().map { index, swatch in
                        .init(
                            id: String(index), title: swatch.name, subtitle: swatch.color.text(as: format),
                            image: swatch.color.image,
                            actions: swatch.color.copyActions(first: format) + [
                                .init(id: Self.copyAll, title: "Copy All"),
                                .init(
                                    id: Self.again, title: "Generate Again",
                                    shortcut: .init(key: "r", modifiers: [.command])),
                            ])
                    })
            ],
            searchPlaceholder: prompt, emptyState: .init(kind: .noMatches, title: "No matching colors"))
    }

    private static func swatches(for prompt: String) async throws -> [(name: String, color: Color)] {
        switch SystemLanguageModel.default.availability {
        case .available: break
        case .unavailable(.appleIntelligenceNotEnabled):
            throw Problem("Turn on Apple Intelligence in System Settings to generate colors.")
        case .unavailable(.modelNotReady):
            throw Problem("Apple Intelligence is still downloading its model. Try again later.")
        case .unavailable:
            throw Problem("Apple Intelligence isn't available on this Mac.")
        }
        let session = LanguageModelSession(
            instructions: "You are a designer. Suggest a palette of distinct colors that fits the user's words.")
        let palette = try await session.respond(to: prompt, generating: Palette.self).content
        let swatches = palette.colors.compactMap { swatch in
            Color(hex: swatch.hex).map { (name: swatch.name, color: $0) }
        }
        guard !swatches.isEmpty else { throw Problem("The model didn't suggest any colors. Try other words.") }
        return swatches
    }
}

@Generable
private struct Palette {
    @Generable
    struct Swatch {
        @Guide(description: "A short, evocative name")
        let name: String
        @Guide(description: "The color as #RRGGBB", .pattern(/#[0-9A-F]{6}/))
        let hex: String
    }

    @Guide(description: "The palette, with its main color first", .count(4...8))
    let colors: [Swatch]
}
