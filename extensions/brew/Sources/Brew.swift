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

    private func output(of arguments: [String]) async throws -> Data {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        return try await withCheckedThrowingContinuation { continuation in
            // Read off the cooperative pool: this blocks for as long as brew runs.
            Thread.detachNewThread {
                let data = (try? pipe.fileHandleForReading.readToEnd()) ?? nil
                process.waitUntilExit()
                // Newer versions of `outdated` exit with 1 when something is outdated.
                if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: Problem("brew \(arguments[0]) failed. See Live Logs."))
                }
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
