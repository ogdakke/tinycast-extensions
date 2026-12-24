import ExtensionKit

let host = Host.standardIO()
await host.run { start in
    let history = StoredFile<[Color]>("colors.json", in: start.dataFolder)
    let format: Color.Format =
        if case .text(let name)? = start.preferences["format"] { .init(rawValue: name) ?? .hex } else { .hex }
    let favorites = StoredFile<[Color]>("favorites.json", in: start.dataFolder)
    let copying = CopyStyle(format: format, pastes: start.preferences["primary-action"] == .text("paste"))
    let picker = Picker(history: history, format: format)
    return switch start.command {
    case "pick":
        Action { host in try await picker.pick(on: host).map { "Copied \($0)" } }
    case "colors": 
        ColorHistory(picker: picker, favorites: favorites, dataFolder: start.dataFolder, copying: copying)
    case "convert": Converter(text: start.arguments?["color"] ?? "", copying: copying)
    case "menu": ColorMenu(history: history, favorites: favorites, copying: copying)
    case "wheel": Wheel(picker: picker)
    case "generate":
        PaletteGenerator(prompt: start.arguments?["prompt"] ?? "", history: history, copying: copying)
    default: nil
    }
}
