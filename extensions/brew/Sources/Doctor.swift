import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

/// `brew doctor --json`, which Homebrew 7 added.
struct DoctorReport: Decodable {
    struct Finding: Decodable, Equatable {
        struct Remediation: Decodable, Equatable {
            let commands: [String]
            let text: String
        }

        let text: String
        let links: [String]
        let remediation: Remediation?

        var title: String {
            let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "Problem"
            return line.replacing(#/^Warning: /#, with: "")
        }

        var commands: [String] { remediation?.commands ?? [] }
    }

    let findings: [Finding]
}

/// Lists what `brew doctor` finds. Each finding has a screen named by its place in the list.
actor Doctor: Command {
    private static let again = "again"

    private let brewPath: String?
    private let folder: URL
    /// Kept, because a check takes a while.
    private var findings: [DoctorReport.Finding]?

    init(brewPath: String?, dataFolder: URL) {
        self.brewPath = brewPath
        folder = dataFolder
    }

    func show(on host: Host) async {
        if let findings {
            guard let place = host.screen.flatMap({ Int($0) }), findings.indices.contains(place) else {
                return host.render(.list(Self.list(of: findings)))
            }
            return host.render(.detail(Self.detail(of: findings[place], place)))
        }
        host.render(.list(.init(sections: [], isLoading: true, searchPlaceholder: "Checking Homebrew…")))
        do {
            let data = try await Brew(path: brewPath).output(of: ["doctor", "--json"])
            guard let report = try? JSONDecoder().decode(DoctorReport.self, from: data) else {
                throw Problem("This needs Homebrew 7 or later.")
            }
            findings = report.findings
            host.render(.list(Self.list(of: report.findings)))
        } catch {
            host.render(.failure("Couldn't check Homebrew", error, retry: Self.again))
        }
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        guard case .action(let action) = input else { return }
        let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let place = Int(parts[1]), let findings, findings.indices.contains(place) else {
            findings = nil
            return await show(on: host)
        }
        let finding = findings[place]
        do {
            switch parts[0] {
            case "show": try await host.push(parts[1])
            case "copy": await host.copy(finding.text, hud: "Copied")
            case "fix":
                let commands = finding.commands.joined(separator: "\n")
                let answer = try await host.request(
                    .confirm(title: "Run this in Terminal?", message: commands, destructiveLabel: "Run"))
                guard answer == .bool(true) else { return }
                // In Terminal, because some fixes ask for a password.
                try Brew(path: brewPath).openInTerminal(commands, folder: folder)
                _ = try? await host.request(.closePalette)
            default: break
            }
        } catch {
            await host.showHUD(explain(error))
        }
    }

    private static func actions(for finding: DoctorReport.Finding, _ place: Int) -> [ExtensionUI.Action] {
        (finding.commands.isEmpty ? [] : [.init(id: "fix:\(place)", title: "Run Fix in Terminal")])
            + [.init(id: "copy:\(place)", title: "Copy Text")]
    }

    private static func detail(of finding: DoctorReport.Finding, _ place: Int) -> ExtensionUI.Detail {
        let fix = finding.remediation.map { remediation in
            let text = remediation.text.trimmingCharacters(in: .newlines)
            return Brew.fenced(text.isEmpty ? remediation.commands.joined(separator: "\n") : text)
        }
        let parts = [Brew.fenced(finding.text.trimmingCharacters(in: .newlines)), fix].compactMap(\.self)
        return .init(
            markdown: (parts + finding.links.map { "<\($0)>" }).joined(separator: "\n\n"), isLoading: false,
            actions: actions(for: finding, place))
    }

    private static func list(of findings: [DoctorReport.Finding]) -> ExtensionUI.List {
        let again = ExtensionUI.Action(
            id: again, title: "Check Again", shortcut: .init(key: "r", modifiers: [.command]))
        let items = findings.enumerated().map { place, finding in
            ExtensionUI.List.Item(
                id: String(place), title: finding.title,
                image: .symbol("exclamationmark.triangle", tint: .orange),
                actions: [.init(id: "show:\(place)", title: "Show Details")] + actions(for: finding, place) + [again])
        }
        return .init(
            sections: items.isEmpty ? [] : [.init(items: items)], searchPlaceholder: "Search problems",
            emptyState: .init(
                kind: items.isEmpty ? .noData : .noMatches,
                title: items.isEmpty ? "Your system is ready to brew" : "No matching problems", action: again))
    }
}
