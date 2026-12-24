import ExtensionKit
import Foundation

/// The brew command that changes something. It runs apart from this process, which Tinycast stops
/// when the palette closes, and leaves its output and exit status in the data folder.
struct Job: Codable, Equatable, Sendable {
    enum State: Equatable {
        case running
        case ended(status: Int32)
    }

    let title: String
    /// One brew command each. A failed one doesn't stop the next.
    let steps: [[String]]
    let processID: pid_t

    /// Passes SIGTERM on to brew, and records how it ended.
    private static func script(for steps: [[String]], brew: String) -> String {
        """
        status=0
        trap 'stopped=1; kill "$child"' TERM
        run() {
            [ -z "$stopped" ] || return
            "$@" >> "$JOB_LOG" 2>&1 < /dev/null &
            child=$!
            wait "$child"
            code=$?
            [ "$code" = 0 ] || status=$code
        }
        \(steps.map { "run " + ([brew] + $0).map(Brew.quoted).joined(separator: " ") }.joined(separator: "\n"))
        echo "$status" > "$JOB_STATUS"
        """
    }

    private static func file(in folder: URL) -> StoredFile<Job> { .init("job.json", in: folder) }
    private static func log(in folder: URL) -> URL { folder.appending(path: "job.log") }
    private static func status(in folder: URL) -> URL { folder.appending(path: "job.status") }

    static func last(in folder: URL) -> Job? { file(in: folder).load() }

    static func start(_ title: String, _ steps: [[String]], with brew: Brew, in folder: URL) throws -> Job {
        if let last = last(in: folder), last.state(in: folder) == .running {
            throw Problem("\(last.title) is still running.")
        }
        try? FileManager.default.removeItem(at: status(in: folder))
        try Data().write(to: log(in: folder))
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", script(for: steps, brew: brew.executable.path)]
        process.environment = brew.environment.merging(
            ["JOB_LOG": log(in: folder).path, "JOB_STATUS": status(in: folder).path]) { $1 }
        // Its own pipes would break when this process goes.
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        let job = Job(title: title, steps: steps, processID: process.processIdentifier)
        try file(in: folder).save(job)
        return job
    }

    func state(in folder: URL) -> State {
        if let text = try? String(contentsOf: Self.status(in: folder), encoding: .utf8),
            let status = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines))
        {
            return .ended(status: status)
        }
        // No status and no process: it was killed, or the Mac restarted.
        return kill(processID, 0) == 0 ? .running : .ended(status: -1)
    }

    func stop() {
        kill(processID, SIGTERM)
    }

    /// The end of the output, without the frames a progress bar overwrote.
    func output(in folder: URL, lines: Int = 200) -> String {
        guard let data = try? Data(contentsOf: Self.log(in: folder)) else { return "" }
        return Self.tidy(String(decoding: data.suffix(64 << 10), as: UTF8.self), lines: lines)
    }

    static func tidy(_ text: String, lines: Int) -> String {
        text.replacing(/\u{1B}\[[0-9;?]*[A-Za-z]/, with: "")
            .replacing("\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.split(separator: "\r").last ?? "" }
            .suffix(lines).joined(separator: "\n")
            .trimmingCharacters(in: .newlines)
    }
}
