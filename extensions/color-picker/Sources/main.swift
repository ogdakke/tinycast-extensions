import ExtensionKit

let host = Host.standardIO()
await host.run { start in
    let history = StoredFile<[Color]>("colors.json", in: start.dataFolder)
    let format: Color.Format =
        if case .text(let name)? = start.preferences["format"] { .init(rawValue: name) ?? .hex } else { .hex }
    let picker = Picker(history: history, format: format)
    return switch start.command {
    case "pick":
        Action { host in try await picker.pick(on: host).map { "Copied \($0)" } }
    case "colors": ColorHistory(file: history, format: format)
    case "wheel": Wheel(picker: picker)
    case "generate":
        PaletteGenerator(prompt: start.arguments?["prompt"] ?? "", history: history, format: format)
    default: nil
    }
}
