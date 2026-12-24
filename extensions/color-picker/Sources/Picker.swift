import ExtensionKit

/// The macOS eyedropper.
struct Picker: Sendable {
    let history: StoredFile<[Color]>
    let format: Color.Format

    /// Copies the color the user clicks and returns it as text, or nil if they cancel.
    func pick(on host: Host) async throws -> String? {
        guard case .text(let hex)? = try await host.request(.sampleColor), let color = Color(hex: hex)
        else { return nil }
        let text = color.text(as: format)
        try await host.request(.copy(text: text))
        try history.save(ColorHistory.adding(color, to: history.load() ?? []))
        return text
    }
}

/// Shows a color wheel to point the eyedropper at.
struct Wheel: Command {
    let picker: Picker

    func show(on host: Host) async {
        host.render(
            .detail(
                .init(
                    markdown: "![Color wheel](wheel.png?height=340)", isLoading: false,
                    actions: [.init(id: "pick", title: "Pick a Color")])))
        await pick(on: host)
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        if case .action = input { await pick(on: host) }
    }

    private func pick(on host: Host) async {
        do {
            if let text = try await picker.pick(on: host) { await host.close(hud: "Copied \(text)") }
        } catch {
            await host.showHUD(explain(error))
        }
    }
}
