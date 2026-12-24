import ExtensionKit
import Foundation

/// The `brew` on this Mac.
struct Brew: Sendable {
    let executable: URL

    init(path: String?) throws {
        let candidates =
            path.map { [($0 as NSString).expandingTildeInPath] }
            ?? ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        guard let found = candidates.first(where: FileManager.default.isExecutableFile) else {
            throw Problem("Couldn't find brew. Set its path in the extension's settings.")
        }
        executable = URL(filePath: found)
    }

    private var bin: URL { executable.deletingLastPathComponent() }

    var environment: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "\(bin.path):/usr/bin:/bin:/usr/sbin:/sbin"
        environment["HOMEBREW_NO_COLOR"] = "1"
        environment["HOMEBREW_NO_EMOJI"] = "1"
        environment["HOMEBREW_NO_ENV_HINTS"] = "1"
        // Nobody can answer a question here.
        environment["HOMEBREW_NO_ASK"] = "1"
        return environment
    }

    func packages() async throws -> [Package] {
        try JSONDecoder().decode(BrewInfo.self, from: await output(of: ["info", "--json=v2", "--installed"])).packages
    }

    /// Everything brew knows about one package.
    func details(of package: Package) async throws -> BrewInfo {
        try JSONDecoder().decode(
            BrewInfo.self,
            from: await output(of: ["info", "--json=v2", "--\(package.kind.rawValue)", package.name]))
    }

    /// The folder that holds an installed package's versions.
    func folder(of package: Package) -> URL {
        bin.deletingLastPathComponent().appending(path: package.kind == .formula ? "Cellar" : "Caskroom")
            .appending(path: package.shortName)
    }

    func upgrades() async throws -> [Package] {
        try JSONDecoder().decode(BrewOutdated.self, from: await output(of: ["outdated", "--json=v2"])).packages
    }

    /// The ids of what is installed, read from disk because brew takes seconds to say.
    func installedIDs() -> Set<String> {
        let prefix = bin.deletingLastPathComponent()
        func names(in folder: String) -> [String] {
            (try? FileManager.default.contentsOfDirectory(atPath: prefix.appending(path: folder).path)) ?? []
        }
        return Set(names(in: "Cellar").map { "formula/\($0)" } + names(in: "Caskroom").map { "cask/\($0)" })
    }

    /// Runs a command that changes something quickly. Throws brew's own message when it fails.
    func run(_ arguments: [String]) async throws {
        let (data, status) = try await launch(arguments, includingErrors: true)
        guard status != 0 else { return }
        let lines = Job.tidy(String(decoding: data, as: UTF8.self), lines: 50).split(separator: "\n")
        throw Problem((lines.first { $0.hasPrefix("Error: ") } ?? lines.last).map(String.init) ?? "brew failed.")
    }

    /// What a command prints. Its exit status says nothing: `outdated` and `doctor` exit with 1 when
    /// they find something.
    func output(of arguments: [String]) async throws -> Data {
        let (data, _) = try await launch(arguments)
        guard !data.isEmpty else { throw Problem("brew \(arguments[0]) failed. See Live Logs.") }
        return data
    }

    /// Runs commands where they can ask for a password.
    func openInTerminal(_ commands: String, folder: URL) throws {
        let script = folder.appending(path: "brew.command")
        try Data("#!/bin/sh\nexport PATH=\(Self.quoted(bin.path)):\"$PATH\"\n\(commands)\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/open")
        process.arguments = ["-a", "Terminal", script.path]
        try process.run()
    }

    static func quoted(_ argument: String) -> String {
        "'" + argument.replacing("'", with: #"'\''"#) + "'"
    }

    /// A Markdown code block. Four backticks, so brew's own text can't close it.
    static func fenced(_ text: String) -> String { "````\n\(text)\n````" }

    private func launch(_ arguments: [String], includingErrors: Bool = false) async throws -> (Data, Int32) {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        if includingErrors { process.standardError = pipe }
        try process.run()
        return await withCheckedContinuation { continuation in
            // Read off the cooperative pool: this blocks for as long as brew runs.
            Thread.detachNewThread {
                let data = (try? pipe.fileHandleForReading.readToEnd()) ?? nil
                process.waitUntilExit()
                continuation.resume(returning: (data ?? Data(), process.terminationStatus))
            }
        }
    }
}

/// Every formula and cask Homebrew offers, from the lists its website publishes.
struct Catalog: Sendable {
    private static let day: TimeInterval = 86_400

    let file: StoredFile<[Package]>

    func packages() async throws -> [Package] {
        if let saved = file.load(newerThan: Self.day) { return saved }
        do {
            async let formulae = Web.data(from: URL(string: "https://formulae.brew.sh/api/formula.json")!)
            async let casks = Web.data(from: URL(string: "https://formulae.brew.sh/api/cask.json")!)
            let packages =
                try JSONDecoder().decode([BrewInfo.Formula].self, from: await formulae)
                .filter { $0.disabled != true }.map(\.package)
                + JSONDecoder().decode([BrewInfo.Cask].self, from: await casks)
                .filter { $0.disabled != true }.map(\.package)
            try? file.save(packages)
            return packages
        } catch {
            guard let saved = file.load() else { throw error }
            return saved
        }
    }
}
