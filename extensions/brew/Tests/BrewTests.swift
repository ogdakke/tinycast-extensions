import Foundation
import Testing

@testable import brew

struct BrewTests {
    private static func formula(_ name: String, _ summary: String = "") -> Package {
        .init(
            kind: .formula, name: name, title: name, summary: summary, homepage: nil, version: "1",
            installedVersion: nil)
    }

    @Test func ranksAnExactNameThenAPrefixThenTheRest() {
        let packages = [
            Self.formula("legit", "Git workflow helper"), Self.formula("tig", "Text interface for Git"),
            Self.formula("git-lfs"), Self.formula("git"), Self.formula("wget"),
        ]
        #expect(
            Package.search(packages, for: "GIT", limit: 10).map(\.name) == ["git", "git-lfs", "legit", "tig"])
        #expect(Package.search(packages, for: "git lfs", limit: 10).map(\.name) == ["git-lfs"])
        #expect(Package.search(packages, for: " ", limit: 10).isEmpty)
    }

    @Test func readsInstalledPackages() throws {
        let json = """
            {"formulae": [{"name": "wget", "full_name": "wget", "desc": "Retriever",
                "homepage": "https://www.gnu.org/software/wget/", "versions": {"stable": "1.25.0", "bottle": true},
                "installed": [{"version": "1.24.5"}], "disabled": false}],
             "casks": [{"token": "zed", "full_token": "zed", "name": ["Zed"], "desc": null,
                "homepage": "https://zed.dev/", "version": "0.200.0", "installed": "0.199.0"}]}
            """
        let packages = try JSONDecoder().decode(BrewInfo.self, from: Data(json.utf8)).packages
        #expect(packages.map(\.id) == ["formula/wget", "cask/zed"])
        #expect(packages.map(\.title) == ["wget", "Zed"])
        #expect(packages.map(\.installedVersion) == ["1.24.5", "0.199.0"])
    }

    @Test func leavesOutAPinnedFormula() throws {
        let json = """
            {"formulae": [
                {"name": "node", "installed_versions": ["24.0.0"], "current_version": "25.0.0", "pinned": true},
                {"name": "wget", "installed_versions": ["1.24.5"], "current_version": "1.25.0", "pinned": false}],
             "casks": [{"name": "zed", "installed_versions": ["0.199.0"], "current_version": "0.200.0"}]}
            """
        let packages = try JSONDecoder().decode(BrewOutdated.self, from: Data(json.utf8)).packages
        #expect(packages.map(\.name) == ["wget", "zed"])
    }

    @Test func tidiesProgressBarsAndColors() {
        #expect(Job.tidy("\u{1B}[34m==>\u{1B}[0m Go\n 1%\r 50%\r100%\ndone\n", lines: 10) == "==> Go\n100%\ndone")
    }

    @Test func quotesForTheShell() {
        #expect(Job.quoted("it's") == #"'it'\''s'"#)
    }

    /// A stand-in brew, so nothing on this Mac changes.
    private func fakeBrew(_ script: String) throws -> (brew: Brew, folder: URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "brew-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let executable = folder.appending(path: "brew")
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        return (try Brew(path: executable.path), folder)
    }

    private func waitForEnd(of job: Job, in folder: URL) async throws -> Job.State {
        for _ in 0..<100 where job.state(in: folder) == .running {
            try await Task.sleep(for: .milliseconds(50))
        }
        return job.state(in: folder)
    }

    @Test func aJobRecordsItsOutputAndStatus() async throws {
        let (brew, folder) = try fakeBrew(#"echo "$@"; exit 3"#)
        defer { try? FileManager.default.removeItem(at: folder) }
        let job = try Job.start("Installing x", ["install", "--formula", "x"], with: brew, in: folder)
        #expect(Job.last(in: folder) == job)
        #expect(try await waitForEnd(of: job, in: folder) == .ended(status: 3))
        #expect(job.output(in: folder) == "install --formula x")
    }

    @Test func oneJobRunsAtATimeAndCanBeStopped() async throws {
        let (brew, folder) = try fakeBrew("exec sleep 30")
        defer { try? FileManager.default.removeItem(at: folder) }
        let job = try Job.start("Upgrading", ["upgrade"], with: brew, in: folder)
        #expect(throws: (any Error).self) { try Job.start("Another", ["upgrade"], with: brew, in: folder) }
        // The wrapper needs a moment to set its trap.
        try await Task.sleep(for: .milliseconds(300))
        job.stop()
        #expect(try await waitForEnd(of: job, in: folder) != .running)
    }
}
