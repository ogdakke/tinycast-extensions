import AppKit
import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host

/// Lists the running apps; choosing one keeps the Mac awake until it quits.
struct AppPicker: Command {
    let caffeine: Caffeine

    private static let refresh = "refresh"
    private static let startPrefix = "while:"

    func show(on host: Host) async {
        do {
            let items = try await caffeine.apps().map { app in
                ExtensionUI.List.Item(
                    id: app.bundleID, title: app.name, image: Self.icon(of: app.bundleID),
                    actions: [.init(id: Self.startPrefix + app.bundleID, title: "Stay Awake While Open")])
            }
            host.render(
                .list(
                    .init(
                        sections: items.isEmpty ? [] : [.init(items: items)],
                        searchPlaceholder: "Stay awake while an app is open",
                        emptyState: .init(kind: items.isEmpty ? .noData : .noMatches, title: "No open apps"))))
        } catch {
            host.render(.failure("Couldn't list the open apps", error, retry: Self.refresh))
        }
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        guard case .action(let action) = input else { return }
        guard action.hasPrefix(Self.startPrefix) else { return await show(on: host) }
        do {
            let id = String(action.dropFirst(Self.startPrefix.count))
            let name = try await caffeine.apps().first { $0.bundleID == id }?.name ?? id
            try await caffeine.start(.whileApplication(bundleID: id))
            await host.close(hud: "Awake while \(name) is open")
        } catch {
            await host.showHUD(explain(error))
            await show(on: host)
        }
    }

    private static func icon(of bundleID: String) -> ExtensionUI.Image {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { .init(.fileIcon($0.path)) } ?? .symbol("app")
    }
}
