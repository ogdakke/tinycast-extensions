import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

/// One entry of `brew services list --json`.
struct Service: Decodable, Equatable {
    let name: String
    /// `started`, `scheduled`, `none`, `stopped`, `error` and a few more.
    let status: String

    var isRunning: Bool { ["started", "scheduled"].contains(status) }
}

struct ServiceList: Command {
    let brewPath: String?

    private static let refresh = "refresh"
    private static let progress = ["start": "Starting", "stop": "Stopping", "restart": "Restarting"]
    private static let result = ["start": "Started", "stop": "Stopped", "restart": "Restarted"]

    func show(on host: Host) async {
        host.render(.list(.init(sections: [], isLoading: true, searchPlaceholder: "Search services")))
        do {
            let data = try await Brew(path: brewPath).output(of: ["services", "list", "--json"])
            let services = try JSONDecoder().decode([Service].self, from: data)
            host.render(.list(Self.list(of: services)))
        } catch {
            host.render(.failure("Couldn't list the services", error, retry: Self.refresh))
        }
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        guard case .action(let action) = input else { return }
        let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2, let progress = Self.progress[parts[0]], let result = Self.result[parts[0]] {
            await host.showHUD("\(progress) \(parts[1])…")
            do {
                try await Brew(path: brewPath).run(["services", parts[0], parts[1]])
                await host.showHUD("\(result) \(parts[1])")
            } catch {
                await host.showHUD(explain(error))
            }
        }
        await show(on: host)
    }

    private static func list(of services: [Service]) -> ExtensionUI.List {
        let refresh = ExtensionUI.Action(
            id: refresh, title: "Refresh", shortcut: .init(key: "r", modifiers: [.command]))
        func item(for service: Service) -> ExtensionUI.List.Item {
            let verbs = service.isRunning ? ["stop", "restart"] : ["start"]
            return ExtensionUI.List.Item(
                id: service.name, title: service.name, image: .symbol("gearshape.2"),
                accessories: [
                    .tag(
                        service.status == "none" ? "Stopped" : service.status.capitalized,
                        color: service.isRunning ? .green : service.status == "error" ? .red : .gray)
                ],
                actions: verbs.map { .init(id: "\($0):\(service.name)", title: $0.capitalized) } + [refresh])
        }
        return .init(
            sections: [("Running", true), ("Stopped", false)].map { title, isRunning in
                .init(title: title, items: services.filter { $0.isRunning == isRunning }.map(item))
            }.filter { !$0.items.isEmpty },
            searchPlaceholder: "Search services",
            emptyState: .init(
                kind: services.isEmpty ? .noData : .noMatches,
                title: services.isEmpty ? "No installed package has a service" : "No matching services"))
    }
}
