import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

/// The screen that shows a job's output. Every list in this extension opens it to change something.
actor JobScreen {
    static let id = "job"

    private let brewPath: String?
    private let folder: URL
    private var follow: Task<Void, Never>?

    init(brewPath: String?, folder: URL) {
        self.brewPath = brewPath
        self.folder = folder
    }

    /// Starts a job and opens its output.
    func start(_ title: String, _ arguments: [String], on host: Host, replacing: Bool = false) async throws {
        try await start(title, steps: [arguments], on: host, replacing: replacing)
    }

    func start(_ title: String, steps: [[String]], on host: Host, replacing: Bool = false) async throws {
        _ = try Job.start(title, steps, with: Brew(path: brewPath), in: folder)
        try await host.push(Self.id, replacing: replacing)
    }

    /// Draws the output if this is the current screen, and keeps it current until the job ends.
    func show(on host: Host) -> Bool {
        follow?.cancel()
        guard host.screen == Self.id, let job = Job.last(in: folder) else { return false }
        follow = Task {
            while !Task.isCancelled, host.screen == Self.id {
                let state = job.state(in: folder)
                host.render(.detail(detail(of: job, state)))
                guard state == .running else { return }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        return true
    }

    /// Whether the action was one of this screen's, or the row's.
    func handle(_ action: String, on host: Host) async throws -> Bool {
        if action == Self.id {
            try await host.push(Self.id)
            return true
        }
        guard host.screen == Self.id, let job = Job.last(in: folder) else { return false }
        switch action {
        case "stop": job.stop()
        case "back": try await host.pop()
        case "copy-output": await host.copy(job.output(in: folder), hud: "Copied output")
        case "terminal":
            let brew = try Brew(path: brewPath)
            try brew.openInTerminal(
                job.steps.map { ([brew.executable.path] + $0).map(Brew.quoted).joined(separator: " ") }
                    .joined(separator: "\n"), folder: folder)
            _ = try? await host.request(.closePalette)
        default: return false
        }
        return true
    }

    /// Leads back to a job that is still running.
    var row: [ExtensionUI.List.Section] {
        guard let job = Job.last(in: folder), job.state(in: folder) == .running else { return [] }
        return [
            .init(items: [
                .init(
                    id: Self.id, title: "\(job.title)…", image: .symbol("hourglass"),
                    actions: [.init(id: Self.id, title: "Show Output")])
            ])
        ]
    }

    private func detail(of job: Job, _ state: Job.State) -> ExtensionUI.Detail {
        let heading =
            switch state {
            case .running: "\(job.title)…"
            case .ended(0): "\(job.title): done"
            case .ended: "\(job.title): failed"
            }
        let copy = ExtensionUI.Action(id: "copy-output", title: "Copy Output")
        let back = ExtensionUI.Action(id: "back", title: "Go Back")
        let terminal = ExtensionUI.Action(id: "terminal", title: "Try Again in Terminal")
        return .init(
            markdown: "### \(heading)\n\n\(Brew.fenced(job.output(in: folder)))",
            isLoading: state == .running,
            actions: state == .running
                ? [copy, .init(id: "stop", title: "Stop", role: .destructive)]
                : state == .ended(status: 0) ? [back, copy] : [terminal, back, copy])
    }
}
