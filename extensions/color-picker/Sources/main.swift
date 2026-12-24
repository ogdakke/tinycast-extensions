import ExtensionKit

let host = Host.standardIO()
await host.run { start in
    let history = StoredFile<[Color]>("colors.json", in: start.dataFolder)
    let format: Color.Format =
        if case .text(let name)? = start.preferences["format"] { .init(rawValue: name) ?? .hex } else { .hex }
    return switch start.command {
    case "pick":
        Action { host in
            guard case .text(let hex)? = try await host.request(.sampleColor), let color = Color(hex: hex)
            else { return nil }
            let text = color.text(as: format)
            try await host.request(.copy(text: text))
            try history.save(ColorHistory.adding(color, to: history.load() ?? []))
            return "Copied \(text)"
        }
    case "colors": ColorHistory(file: history, format: format)
    default: nil
    }
}
