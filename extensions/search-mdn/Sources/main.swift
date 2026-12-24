import ExtensionKit

let host = Host.standardIO()
await host.run { start in
    guard start.command == "search" else { return nil }
    return DocsSearch(
        opensBrowser: start.preferences["return-key"] == .text("open in browser"),
        language: StoredFile("language.json", in: start.dataFolder))
}
