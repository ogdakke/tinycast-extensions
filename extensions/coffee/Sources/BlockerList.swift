import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

/// A process that keeps the Mac or its display awake, from `pmset -g assertions`.
struct Blocker: Equatable {
    let processID: String
    let process: String
    /// How long, as `hh:mm:ss`.
    let age: String
    let blocksDisplay: Bool
    let reason: String

    static func read(_ text: String) -> [Blocker] {
        text.split(separator: "\n").compactMap { line in
            guard
                let match = line.firstMatch(
                    of: /pid ([0-9]+)\((.+?)\): \[0x[0-9a-f]+\] ([0-9:]+) (\w*Sleep\w*) named: "(.*)"/)
            else { return nil }
            return .init(
                processID: String(match.1), process: String(match.2), age: String(match.3),
                blocksDisplay: match.4.contains("Display"), reason: String(match.5))
        }
    }
}

struct BlockerList: Command {
    private static let refresh = "refresh"

    func show(on host: Host) async {
        do {
            let blockers = Blocker.read(try await Self.assertions())
            let refresh = ExtensionUI.Action(
                id: Self.refresh, title: "Refresh", shortcut: .init(key: "r", modifiers: [.command]))
            let items = blockers.enumerated().map { index, blocker in
                ExtensionUI.List.Item(
                    id: String(index), title: blocker.process, subtitle: blocker.reason,
                    image: .symbol(blocker.blocksDisplay ? "display" : "desktopcomputer"),
                    accessories: [.text(blocker.age), .tag(blocker.blocksDisplay ? "Display" : "Mac", color: .orange)],
                    keywords: [blocker.processID], actions: [refresh])
            }
            host.render(
                .list(
                    .init(
                        sections: items.isEmpty ? [] : [.init(items: items)],
                        searchPlaceholder: "Search what keeps this Mac awake",
                        emptyState: .init(
                            kind: items.isEmpty ? .noData : .noMatches,
                            title: items.isEmpty ? "Nothing keeps this Mac awake" : "No matching processes",
                            action: refresh))))
        } catch {
            host.render(.failure("Couldn't read the sleep blockers", error, retry: Self.refresh))
        }
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        if case .action = input { await show(on: host) }
    }

    private static func assertions() async throws -> String {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/pmset")
        process.arguments = ["-g", "assertions"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        return try String(decoding: pipe.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
    }
}
